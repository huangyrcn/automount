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

        // Check for conflicting mounts of the same share at other paths.
        // This happens when Finder (or the user) mounts the same share via a
        // different server identity (e.g. Bonjour name vs IP) to /Volumes/.
        // Try non-force unmount; if the mount is in use, report the conflict
        // so the user can handle it rather than silently failing to mount.
        let conflicts = await findAllConflictingMounts(
            share: spec.share, serverHost: server.host, targetPath: mountDir)
        for conflictPath in conflicts {
            NSLog("AutoMount: conflicting mount of '\(spec.share)' at \(conflictPath)")
            let rc = Foundation.unmount(conflictPath, 0)  // non-force
            if rc != 0 {
                NSLog("AutoMount: cannot unmount conflicting mount at \(conflictPath) (in use)")
                throw MountFailure.reason(.conflictMount(path: conflictPath))
            }
            NSLog("AutoMount: unmounted conflicting mount at \(conflictPath)")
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
        NSLog("AutoMount: NetFSMountURLSync share=\(spec.share) -> \(mountDir) status=\(status)")
        #else
        if status != 0 {
            NSLog("AutoMount: mount failed share=\(spec.share) status=\(status)")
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

    // MARK: - Conflict detection

    /// Parse an smbfs mount source string into (host, shareName).
    /// Input format: //user@host:port/share or //host/share etc.
    static func parseSMBSource(_ source: String) -> (host: String, share: String)? {
        guard source.hasPrefix("//") else { return nil }
        let rest = String(source.dropFirst(2))
        guard let slashIdx = rest.firstIndex(of: "/") else { return nil }
        let authority = String(rest[rest.startIndex..<slashIdx])
        let share = String(rest[slashIdx...].dropFirst())  // drop leading '/'
        guard !share.isEmpty else { return nil }

        // authority: "user@host:port" or "host:port" or "user@host" or "host"
        let hostPart: String
        if let atIdx = authority.firstIndex(of: "@") {
            hostPart = String(authority[authority.index(after: atIdx)...])
        } else {
            hostPart = authority
        }

        // Strip port suffix
        if let colonIdx = hostPart.firstIndex(of: ":") {
            return (String(hostPart[hostPart.startIndex..<colonIdx]), share)
        }
        return (hostPart, share)
    }

    /// Resolve a hostname to an IPv4 address string with a timeout.
    /// Returns nil on failure or timeout.
    static func resolveHost(_ host: String, timeout: TimeInterval = 2.0) async -> String? {
        let probe = Task.detached(priority: .utility) { () -> String? in
            var hints = addrinfo()
            hints.ai_family = AF_INET  // IPv4; home NAS is overwhelmingly IPv4
            var res: UnsafeMutablePointer<addrinfo>?
            guard getaddrinfo(host, nil, &hints, &res) == 0 else { return nil }
            defer { freeaddrinfo(res) }
            guard let first = res else { return nil }
            var buf = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))
            var addr = first.pointee.ai_addr!
                .withMemoryRebound(to: sockaddr_in.self, capacity: 1) { $0.pointee }
            inet_ntop(AF_INET, &addr.sin_addr, &buf, socklen_t(INET_ADDRSTRLEN))
            return String(cString: buf)
        }
        let timer = Task.detached(priority: .utility) { () -> String? in
            try? await Task.sleep(nanoseconds: UInt64(timeout * 1_000_000_000))
            return nil
        }
        return await withTaskGroup(of: String?.self) { group -> String? in
            group.addTask { await probe.value }
            group.addTask { await timer.value }
            let first = await group.next() ?? nil
            group.cancelAll()
            return first
        }
    }

    /// Scan the mount table for smbfs mounts of the same share on the same
    /// server (by resolved IP) at a different path. Returns conflicting
    /// mount-point paths.
    func findAllConflictingMounts(share: String, serverHost: String,
                                  targetPath: String) async -> [String] {
        guard let ourIP = await Self.resolveHost(serverHost) else { return [] }

        var mntbufp: UnsafeMutablePointer<statfs>?
        let count = getmntinfo_r_np(&mntbufp, MNT_NOWAIT)
        guard count > 0, let buffer = mntbufp else { return [] }
        defer { free(mntbufp) }

        var conflicts: [String] = []
        for fs in UnsafeBufferPointer(start: buffer, count: Int(count)) {
            let fstype = withUnsafeBytes(of: fs.f_fstypename) { raw -> String in
                String(cString: raw.bindMemory(to: CChar.self).baseAddress!)
            }
            guard fstype == "smbfs" else { continue }

            let mountOn = withUnsafeBytes(of: fs.f_mntonname) { raw -> String in
                String(cString: raw.bindMemory(to: CChar.self).baseAddress!)
            }
            guard mountOn != targetPath else { continue }

            let mountFrom = withUnsafeBytes(of: fs.f_mntfromname) { raw -> String in
                String(cString: raw.bindMemory(to: CChar.self).baseAddress!)
            }

            guard let (otherHost, otherShare) = Self.parseSMBSource(mountFrom)
                else { continue }
            guard otherShare == share else { continue }

            guard let otherIP = await Self.resolveHost(otherHost) else { continue }
            guard otherIP == ourIP else { continue }

            conflicts.append(mountOn)
        }
        return conflicts
    }
}
