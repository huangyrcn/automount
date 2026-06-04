import Foundation
import NetFS

public final class NetFSMounter: Mounter, @unchecked Sendable {
    private let healthTimeout: TimeInterval
    public init(healthTimeout: TimeInterval = 3.0) { self.healthTimeout = healthTimeout }

    private func expand(_ path: String) -> String {
        (path as NSString).expandingTildeInPath
    }

    public func mount(_ spec: MountSpec, on server: ServerProfile, password: String) async throws {
        let mountDir = expand(spec.mountPoint)
        try FileManager.default.createDirectory(
            atPath: mountDir, withIntermediateDirectories: true)
        // Refuse to mount over a non-empty, non-mount directory (don't shadow files).
        if !isMounted(spec),
           let contents = try? FileManager.default.contentsOfDirectory(atPath: mountDir),
           !contents.isEmpty {
            throw MountFailure.reason(.mountpointBusy)
        }

        // Run the blocking NetFSMountURLSync OFF the main actor. Capture only
        // Sendable primitives; build the (non-Sendable) CFDictionaries inside.
        let host = server.host, port = server.port
        let share = spec.share, user = server.username
        let status: Int32 = await Task.detached(priority: .userInitiated) {
            guard let url = URL(string: "smb://\(host):\(port)/\(share)") else {
                return Int32(EINVAL)
            }
            // NetFSMountURLSync requires CFMutableDictionary; build immutable
            // literals (CFString-keyed bridges cleanly) then make mutable copies.
            let openOptions = CFDictionaryCreateMutableCopy(
                nil, 0, [kNAUIOptionKey: kNAUIOptionNoUI] as CFDictionary)
            // Value MUST be boolean true (NetFS.h: "kNetFSMountAtMountDirKey =
            // true  Mount on the specified mountpath instead of below it.").
            // Passing a string here is ignored, so NetFS falls back to creating a
            // "<share> (<host>)" subdirectory under mountDir and mounting there —
            // which then breaks isMounted's exact-path check and trips the
            // mountpointBusy guard on the next reconcile.
            let mountOptions = CFDictionaryCreateMutableCopy(
                nil, 0, [kNetFSMountAtMountDirKey: true] as CFDictionary)
            return NetFSMountURLSync(
                url as CFURL,
                URL(fileURLWithPath: mountDir) as CFURL,
                user as CFString, password as CFString,
                openOptions, mountOptions, nil)
        }.value

        // Logging is gated. In DEBUG, log full diagnostics on both success and
        // failure. In release/ad-hoc builds, stay silent on success (don't flush
        // the local path every time a share mounts) and log only failures —
        // keeping the NetFS status code so users can report the problem.
        #if DEBUG
        NSLog("KeyMount: NetFSMountURLSync share=\(spec.share) -> \(mountDir) status=\(status)")
        #else
        if status != 0 {
            NSLog("KeyMount: mount failed share=\(spec.share) status=\(status)")
        }
        #endif

        switch status {
        case 0: return
        case Int32(EAUTH), Int32(EACCES): throw MountFailure.auth
        case Int32(ENOENT): throw MountFailure.reason(.shareNotFound)
        case Int32(EPERM): throw MountFailure.reason(.accessDenied)
        default: throw MountFailure.reason(.mountFailed)
        }
    }

    public func unmount(_ spec: MountSpec, force: Bool) async throws {
        let dir = expand(spec.mountPoint)
        let rc = Foundation.unmount(dir, force ? MNT_FORCE : 0)
        if rc != 0 { throw MountFailure.reason(.mountFailed) }
    }

    /// Mount-table only — never touches the SMB path. Safe when the server is down.
    public func isMounted(_ spec: MountSpec) -> Bool {
        let target = expand(spec.mountPoint)
        var mntbufp: UnsafeMutablePointer<statfs>?
        let count = getmntinfo_r_np(&mntbufp, MNT_NOWAIT)
        guard count > 0, let buffer = mntbufp else { return false }
        defer { free(mntbufp) }
        for fs in UnsafeBufferPointer(start: buffer, count: Int(count)) {
            let path = withUnsafeBytes(of: fs.f_mntonname) { raw -> String in
                String(cString: raw.bindMemory(to: CChar.self).baseAddress!)
            }
            if path == target { return true }
        }
        return false
    }

    /// Path-level probe — caller MUST ensure the server is reachable first.
    /// Runs in a detached task with a timeout; a timeout counts as unhealthy.
    public func isHealthy(_ spec: MountSpec) async -> Bool {
        let dir = expand(spec.mountPoint)
        let timeout = healthTimeout
        let probe = Task.detached(priority: .utility) { () -> Bool in
            var st = stat()
            return stat(dir, &st) == 0
        }
        let timer = Task.detached(priority: .utility) { () -> Bool in
            try? await Task.sleep(nanoseconds: UInt64(timeout * 1_000_000_000))
            return false
        }
        let result = await withTaskGroup(of: Bool.self) { group -> Bool in
            group.addTask { await probe.value }
            group.addTask { await timer.value }
            let first = await group.next() ?? false
            group.cancelAll()
            return first
        }
        return result
    }
}
