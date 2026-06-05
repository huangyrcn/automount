import SwiftUI
import AutoMountKit

struct PreferencesView: View {
    @EnvironmentObject var model: AppModel
    @State private var config = Config()
    @State private var password = ""
    @State private var selectedServerId: String?

    private let store = ConfigStore()
    private let creds = KeychainCredentialStore()

    var body: some View {
        HSplitView {
            serverList
            shareEditor
        }
        .frame(minWidth: 560, minHeight: 360)
        .onAppear { config = model.coordinator.config }
        .toggleStyle(.checkbox)
        .padding()
    }

    private var serverList: some View {
        VStack(alignment: .leading) {
            Text("Servers").font(.headline)
            List(selection: $selectedServerId) {
                ForEach(config.servers) { server in
                    Text(server.name).tag(server.id as String?)
                }
            }
            HStack {
                Button("Add NAS") { addServer() }
                Button("Remove") { removeSelectedServer() }
                    .disabled(selectedServerId == nil)
            }
            Toggle("Open at login", isOn: Binding(
                get: { LoginItem.isEnabled },
                set: { LoginItem.setEnabled($0) }))
        }.frame(width: 220)
    }

    @ViewBuilder private var shareEditor: some View {
        if let sid = selectedServerId,
           let idx = config.servers.firstIndex(where: { $0.id == sid }) {
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    TextField("Name", text: $config.servers[idx].name)
                    TextField("Host", text: $config.servers[idx].host)
                    TextField("Port", value: $config.servers[idx].port, format: .number)
                    TextField("Username", text: $config.servers[idx].username)
                    SecureField("Password (stored in Keychain)", text: $password)
                    Button("Save credential") {
                        try? creds.set(password, for: config.servers[idx]); password = ""
                    }.disabled(password.isEmpty)
                    Divider()
                    Text("Shares").font(.headline)
                    ForEach(config.mounts.filter { $0.serverId == sid }) { spec in
                        shareRow(spec)
                    }
                    Button("Add share") { addShare(serverId: sid) }
                    Spacer()
                    Button("Save & Apply") { persist() }
                }.padding()
            }
        } else {
            Text("Select or add a NAS").foregroundStyle(.secondary)
        }
    }

    private func shareRow(_ spec: MountSpec) -> some View {
        guard let i = config.mounts.firstIndex(where: { $0.id == spec.id })
        else { return AnyView(EmptyView()) }
        return AnyView(HStack {
            TextField("Name", text: $config.mounts[i].name)
            TextField("Share", text: $config.mounts[i].share)
            TextField("Mount point", text: $config.mounts[i].mountPoint)
            Toggle("", isOn: $config.mounts[i].enabled)
            Button("✕") { config.mounts.removeAll { $0.id == spec.id } }
        })
    }

    private func newId() -> String { UUID().uuidString.prefix(8).lowercased() }

    private func addServer() {
        let s = ServerProfile(id: newId(), name: "New NAS", host: "", username: "")
        config.servers.append(s); selectedServerId = s.id
    }
    private func removeSelectedServer() {
        guard let sid = selectedServerId,
              let server = config.servers.first(where: { $0.id == sid }) else { return }
        try? creds.delete(for: server)
        config.mounts.removeAll { $0.serverId == sid }
        config.servers.removeAll { $0.id == sid }
        selectedServerId = nil; persist()
    }
    private func addShare(serverId: String) {
        config.mounts.append(MountSpec(id: newId(), serverId: serverId,
            name: "New Share", share: "", mountPoint: "~/mount"))
    }
    private func persist() {
        try? store.save(config); model.reloadConfig()
    }
}
