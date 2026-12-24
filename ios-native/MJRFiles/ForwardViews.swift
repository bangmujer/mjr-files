import SwiftUI
import UIKit

// MARK: - Forward (ala NeoServer)

struct ForwardPreset: Identifiable {
    let name: String
    let icon: String
    let accent: Color
    let type: ForwardType
    let bindHost: String
    let bindPort: Int
    let targetHost: String
    let targetPort: Int
    var id: String { name }
}

let forwardPresets: [ForwardPreset] = [
    ForwardPreset(name: "SOCKS5 Proxy", icon: "network",
                  accent: MJRAccent.cyan,
                  type: .dynamic, bindHost: "127.0.0.1", bindPort: 1080,
                  targetHost: "", targetPort: 0),
    ForwardPreset(name: "Web", icon: "globe",
                  accent: MJRAccent.blue,
                  type: .local, bindHost: "127.0.0.1", bindPort: 80,
                  targetHost: "127.0.0.1", targetPort: 80),
    ForwardPreset(name: "MySQL", icon: "cylinder",
                  accent: MJRAccent.orange,
                  type: .local, bindHost: "127.0.0.1", bindPort: 3306,
                  targetHost: "127.0.0.1", targetPort: 3306),
    ForwardPreset(name: "PostgreSQL", icon: "cylinder.split.1x2",
                  accent: MJRAccent.indigo,
                  type: .local, bindHost: "127.0.0.1", bindPort: 5432,
                  targetHost: "127.0.0.1", targetPort: 5432),
    ForwardPreset(name: "Redis", icon: "memorychip",
                  accent: MJRAccent.red,
                  type: .local, bindHost: "127.0.0.1", bindPort: 6379,
                  targetHost: "127.0.0.1", targetPort: 6379),
    ForwardPreset(name: "MongoDB", icon: "leaf",
                  accent: MJRAccent.green,
                  type: .local, bindHost: "127.0.0.1", bindPort: 27017,
                  targetHost: "127.0.0.1", targetPort: 27017),
    ForwardPreset(name: "Jupyter", icon: "book",
                  accent: MJRAccent.amber,
                  type: .local, bindHost: "127.0.0.1", bindPort: 8888,
                  targetHost: "127.0.0.1", targetPort: 8888),
    ForwardPreset(name: "VNC", icon: "display",
                  accent: MJRAccent.purple,
                  type: .local, bindHost: "127.0.0.1", bindPort: 5900,
                  targetHost: "127.0.0.1", targetPort: 5900),
    ForwardPreset(name: "Reverse Tunnel", icon: "arrow.uturn.left",
                  accent: MJRAccent.pink,
                  type: .remote, bindHost: "127.0.0.1", bindPort: 8080,
                  targetHost: "127.0.0.1", targetPort: 8080),
]

struct ForwardListView: View {
    @EnvironmentObject var store: Store
    @ObservedObject var manager = ForwardManager.shared
    @State private var search = ""
    @State private var editingRule: ForwardRule?
    @State private var creatingRule: ForwardRule?
    @State private var deletingRule: ForwardRule?
    @State private var noServerMessage: String?

    var sshProfiles: [HostProfile] {
        store.profiles.filter { $0.isSSH }
    }

    var filteredRules: [ForwardRule] {
        manager.rules.filter { rule in
            search.isEmpty
                || rule.name.localizedCaseInsensitiveContains(search)
                || rule.listenAddress.contains(search)
                || String(rule.bindPort).contains(search)
                || String(rule.targetPort).contains(search)
                || serverName(rule)
                    .localizedCaseInsensitiveContains(search)
        }
    }

    func serverName(_ rule: ForwardRule) -> String {
        store.profiles.first { $0.id == rule.profileId }?.name
            ?? "(server terhapus)"
    }

    var body: some View {
        List {
            Section {
                Text("iOS dapat menghentikan tunnel saat app di "
                     + "background/suspend; rule auto-start/berjalan "
                     + "akan disambung ulang otomatis saat app kembali "
                     + "foreground.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            if manager.rules.isEmpty {
                Section {
                    MJREmptyState(
                        title: "No Forward Rules",
                        systemName: "arrow.left.arrow.right",
                        accent: MJRAccent.pink,
                        message: "Buat tunnel Local, Dynamic "
                            + "SOCKS5, atau Remote lewat server "
                            + "SSH — termasuk lewat "
                            + "bastion/failover/proxy server itu.",
                        actionTitle: "Add Forward") { newRule() }
                }
            } else {
                Section {
                    if filteredRules.isEmpty {
                        Label("Tidak ada rule yang cocok dengan "
                              + "pencarian.",
                              systemImage: "magnifyingglass")
                            .foregroundStyle(.secondary)
                    }
                    ForEach(filteredRules) { rule in
                        ruleRow(rule)
                    }
                } header: {
                    MJRSectionHeader(
                        title: "Forward Rules",
                        systemName: "arrow.left.arrow.right",
                        accent: MJRAccent.pink)
                }
            }

            Section {
                LazyVGrid(
                    columns: [GridItem(.flexible()),
                              GridItem(.flexible()),
                              GridItem(.flexible())],
                    spacing: 10
                ) {
                    ForEach(forwardPresets) { preset in
                        Button {
                            usePreset(preset)
                        } label: {
                            VStack(spacing: 5) {
                                MJRIconTile(systemName: preset.icon,
                                            accent: preset.accent,
                                            size: 44)
                                Text(preset.name)
                                    .font(.caption.bold())
                                    .foregroundStyle(.primary)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.75)
                                Text(":\(preset.bindPort)")
                                    .font(.caption2.monospaced())
                                    .foregroundStyle(.secondary)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                            .background(Color.primary.opacity(0.05),
                                        in: RoundedRectangle(
                                            cornerRadius: 12))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .listRowSeparator(.hidden)
            } header: {
                MJRSectionHeader(title: "QUICK START",
                                 systemName: "bolt",
                                 accent: MJRAccent.amber)
            }
        }
        .navigationTitle("Forward")
        .toolbar {
            Button { newRule() } label: {
                Image(systemName: "plus")
            }
            .accessibilityLabel("Tambah forward rule")
        }
        .searchable(text: $search, prompt: "Search nama/port/server")
        .sheet(item: $creatingRule) { rule in
            ForwardRuleEditorView(rule: rule, isNew: true)
        }
        .sheet(item: $editingRule) { rule in
            ForwardRuleEditorView(rule: rule, isNew: false)
        }
        .confirmationDialog(
            "Hapus rule \(deletingRule?.name ?? "")?",
            isPresented: Binding(
                get: { deletingRule != nil },
                set: { if !$0 { deletingRule = nil } }),
            titleVisibility: .visible
        ) {
            Button("Hapus Rule", role: .destructive) {
                if let rule = deletingRule { manager.delete(rule) }
                deletingRule = nil
            }
            Button("Batal", role: .cancel) { deletingRule = nil }
        }
        .alert("Belum ada server SSH",
               isPresented: Binding(
                   get: { noServerMessage != nil },
                   set: { if !$0 { noServerMessage = nil } })) {
            Button("OK", role: .cancel) { noServerMessage = nil }
        } message: {
            Text(noServerMessage ?? "")
        }
        .task {
            manager.configure(profiles: store.profiles,
                              foregroundResume: false)
            while !Task.isCancelled {
                manager.refreshStats()
                try? await Task.sleep(nanoseconds: 1_000_000_000)
            }
        }
        .onChange(of: store.profiles) { _, profiles in
            manager.configure(profiles: profiles,
                              foregroundResume: false)
        }
    }

    func newRule() {
        guard let first = sshProfiles.first else {
            noServerMessage = "Tambah server SSH dulu di menu Server, "
                + "lalu buat forward rule lewat server itu."
            return
        }
        creatingRule = ForwardRule(
            name: "Forward", type: .local, profileId: first.id,
            bindHost: "127.0.0.1", bindPort: 8080,
            targetHost: "127.0.0.1", targetPort: 80)
    }

    func usePreset(_ preset: ForwardPreset) {
        guard let first = sshProfiles.first else {
            noServerMessage = "Tambah server SSH dulu di menu Server, "
                + "lalu pakai preset \(preset.name) lewat server itu."
            return
        }
        creatingRule = ForwardRule(
            name: preset.name, type: preset.type,
            profileId: first.id, bindHost: preset.bindHost,
            bindPort: preset.bindPort, targetHost: preset.targetHost,
            targetPort: preset.targetPort)
    }

    @ViewBuilder
    func ruleRow(_ rule: ForwardRule) -> some View {
        let status = manager.status(for: rule)
        HStack(alignment: .top, spacing: 12) {
            // Mono Ring: glyph per tipe forward, titik aksen =
            // identitas Forward (pink). Status dibaca dari ikon
            // status terpisah di baris bawah, bukan titik aksen.
            MJRIconTile(
                systemName: rule.type == .dynamic
                    ? "network"
                    : rule.type == .remote
                        ? "arrow.uturn.left"
                        : "arrow.right",
                accent: MJRAccent.pink, size: 42)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(rule.name).font(.headline)
                    Text(rule.type.label)
                        .font(.caption2.bold())
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(Color.blue.opacity(0.14),
                                    in: Capsule())
                        .foregroundStyle(.blue)
                    if rule.autoStart {
                        Text("Auto")
                            .font(.caption2.bold())
                            .padding(.horizontal, 6).padding(.vertical, 2)
                            .background(Color.green.opacity(0.16),
                                        in: Capsule())
                            .foregroundStyle(.green)
                    }
                }
                Text(rule.destinationText)
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
                Text("via \(serverName(rule))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                HStack(spacing: 5) {
                    Image(systemName: statusIcon(status.state))
                        .font(.caption)
                        .foregroundStyle(statusColor(status.state))
                        .accessibilityHidden(true)
                    Text(status.state.label)
                        .font(.caption.bold())
                        .foregroundStyle(statusColor(status.state))
                    Text("· \(status.activeConnections) koneksi · "
                         + "↑ \(byteText(status.bytesUp)) · "
                         + "↓ \(byteText(status.bytesDown))")
                        .font(.caption.monospaced())
                        .foregroundStyle(.secondary)
                }
                if !status.message.isEmpty {
                    Text(status.message)
                        .font(.caption)
                        .foregroundStyle(status.state == .error
                                         ? .red : .secondary)
                        .lineLimit(3)
                }
                if !rule.note.isEmpty {
                    Text(rule.note)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer()
            Toggle("", isOn: Binding(
                get: {
                    [.running, .starting, .reconnecting]
                        .contains(status.state)
                },
                set: { _ in manager.toggle(rule) }))
                .labelsHidden()
                .accessibilityLabel("Start/Stop \(rule.name)")
        }
        .padding(.vertical, 3)
        .contentShape(Rectangle())
        .onTapGesture { editingRule = rule }
        .contextMenu {
            Button {
                editingRule = rule
            } label: { Label("Edit", systemImage: "pencil") }
            Button {
                manager.duplicate(rule)
            } label: { Label("Duplikat", systemImage: "plus.square.on.square") }
            Button {
                UIPasteboard.general.string = rule.listenAddress
            } label: { Label("Salin Alamat", systemImage: "doc.on.doc") }
            if rule.isWebLike {
                Button {
                    openBrowser(rule)
                } label: { Label("Buka di Browser", systemImage: "safari") }
            }
            Button(role: .destructive) {
                deletingRule = rule
            } label: { Label("Hapus", systemImage: "trash") }
        }
        .swipeActions(edge: .trailing) {
            Button(role: .destructive) {
                deletingRule = rule
            } label: { Label("Hapus", systemImage: "trash") }
            Button {
                editingRule = rule
            } label: { Label("Edit", systemImage: "pencil") }
                .tint(.blue)
        }
    }

    func statusIcon(_ state: ForwardRunState) -> String {
        switch state {
        case .running: return "play.circle"
        case .starting, .reconnecting:
            return "arrow.clockwise.circle"
        case .error: return "exclamationmark.circle"
        case .stopped: return "stop.circle"
        }
    }

    func statusColor(_ state: ForwardRunState) -> Color {
        switch state {
        case .running: return .green
        case .starting, .reconnecting: return .orange
        case .error: return .red
        case .stopped: return .gray
        }
    }

    func byteText(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes,
                                  countStyle: .binary)
    }

    func openBrowser(_ rule: ForwardRule) {
        let host = (rule.bindHost == "0.0.0.0" || rule.bindHost == "::")
            ? "127.0.0.1" : rule.bindHost
        let authority = host.contains(":")
            ? "[\(host)]:\(rule.bindPort)"
            : "\(host):\(rule.bindPort)"
        if let url = URL(string: "http://\(authority)") {
            UIApplication.shared.open(url)
        }
    }
}

// MARK: - Editor rule

struct ForwardRuleEditorView: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) var dismiss
    @ObservedObject var manager = ForwardManager.shared
    let isNew: Bool
    @State var draft: ForwardRule
    @State var error: String?

    init(rule: ForwardRule, isNew: Bool) {
        self.isNew = isNew
        _draft = State(initialValue: rule)
    }

    var sshProfiles: [HostProfile] {
        store.profiles.filter { $0.isSSH }
    }

    func fieldRow<Content: View>(
        icon: String, accent: Color,
        @ViewBuilder content: () -> Content
    ) -> some View {
        HStack(spacing: 10) {
            MJRPlainIcon(systemName: icon, accent: accent, size: 20)
            content()
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    fieldRow(icon: "tag", accent: MJRAccent.pink) {
                        TextField("Nama", text: $draft.name)
                    }
                    Picker("Tipe", selection: $draft.type) {
                        ForEach(ForwardType.allCases, id: \.self) { type in
                            Text(type.label).tag(type)
                        }
                    }
                    .pickerStyle(.segmented)
                    Picker(selection: $draft.profileId) {
                        ForEach(sshProfiles) { profile in
                            Label(profile.name,
                                  systemImage: "server.rack")
                                .tag(profile.id)
                        }
                        if !sshProfiles.contains(
                            where: { $0.id == draft.profileId }) {
                            Label("(server terhapus)",
                                  systemImage: "questionmark.circle")
                                .tag(draft.profileId)
                        }
                    } label: {
                        Label("Server", systemImage: "server.rack")
                    }
                } header: {
                    MJRSectionHeader(
                        title: "Rule",
                        systemName: "arrow.left.arrow.right",
                        accent: MJRAccent.pink)
                }

                Section {
                    fieldRow(icon: "globe", accent: MJRAccent.cyan) {
                        TextField(draft.type == .remote
                                  ? "Bind address di server"
                                  : "Bind address lokal",
                                  text: $draft.bindHost)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                    }
                    fieldRow(icon: "number",
                             accent: MJRAccent.indigo) {
                        TextField(draft.type == .remote
                                  ? "Port di server" : "Port lokal",
                                  text: portBinding(\.bindPort))
                            .keyboardType(.numberPad)
                    }
                    if draft.type == .dynamic
                        && (draft.bindHost == "0.0.0.0"
                            || draft.bindHost == "::") {
                        Label("SOCKS5 ini tanpa auth dan bind ke semua "
                              + "interface: siapa pun di jaringan yang "
                              + "sama bisa memakai tunnel ini. Pakai "
                              + "127.0.0.1 kecuali memang sengaja.",
                              systemImage: "exclamationmark.triangle")
                            .font(.caption)
                            .foregroundStyle(.orange)
                    }
                    if draft.type != .remote && draft.bindPort < 1024
                        && draft.bindPort > 0 {
                        Text("Port lokal di bawah 1024: bila bind "
                             + "gagal, error persisnya ditampilkan di "
                             + "daftar rule — coba port ≥ 1024.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                } header: {
                    MJRSectionHeader(
                        title: draft.type == .remote
                            ? "Listen di Server" : "Listen Lokal",
                        systemName: "antenna.radiowaves.left.and.right",
                        accent: MJRAccent.cyan)
                } footer: {
                    Text(bindFooter)
                }

                if draft.type != .dynamic {
                    Section {
                        fieldRow(icon: "target",
                                 accent: MJRAccent.pink) {
                            TextField(draft.type == .remote
                                      ? "Host layanan lokal (HP/LAN)"
                                      : "Target host (dari sisi server)",
                                      text: $draft.targetHost)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                        }
                        fieldRow(icon: "number",
                                 accent: MJRAccent.indigo) {
                            TextField("Target port",
                                      text: portBinding(\.targetPort))
                                .keyboardType(.numberPad)
                        }
                    } header: {
                        MJRSectionHeader(title: "Tujuan",
                                         systemName: "target",
                                         accent: MJRAccent.pink)
                    } footer: {
                        Text(draft.type == .remote
                             ? "Koneksi yang masuk ke port server "
                               + "diteruskan ke layanan ini dari HP. "
                               + "Server SSH wajib AllowTcpForwarding; "
                               + "bind selain 127.0.0.1 juga butuh "
                               + "GatewayPorts di sshd server."
                             : "Alamat tujuan dijangkau dari server "
                               + "SSH, jadi 127.0.0.1 berarti layanan "
                               + "di server itu sendiri.")
                    }
                }

                Section {
                    Toggle(isOn: $draft.autoStart) {
                        Label("Auto-start", systemImage: "play.circle")
                    }
                    fieldRow(icon: "text.alignleft",
                             accent: MJRAccent.gray) {
                        TextField("Keterangan (opsional)",
                                  text: $draft.note)
                    }
                } header: {
                    MJRSectionHeader(title: "Opsi",
                                     systemName: "slider.horizontal.3",
                                     accent: MJRAccent.gray)
                } footer: {
                    Text("Auto-start menjalankan rule saat app dibuka "
                         + "dan menyambung ulang saat app kembali "
                         + "foreground. iOS dapat menghentikan tunnel "
                         + "saat app di background/suspend.")
                }

                if let error {
                    Text(error).foregroundStyle(.red)
                }
            }
            .navigationTitle(isNew ? "Forward Baru" : "Edit Forward")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Batal") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Simpan") { save() }
                }
            }
        }
    }

    var bindFooter: String {
        switch draft.type {
        case .local:
            return "App di HP menyambung ke alamat ini, lalu diteruskan "
                + "lewat SSH server ke tujuan."
        case .dynamic:
            return "Server SOCKS5 lokal tanpa auth (CONNECT saja; UDP "
                + "ASSOCIATE ditolak). Tujuan tiap koneksi dipilih "
                + "aplikasi pemakai proxy dan dijangkau dari server SSH."
        case .remote:
            return "Server SSH listen di alamat ini; koneksi masuk "
                + "diteruskan balik ke HP. Bind 127.0.0.1 hanya bisa "
                + "diakses dari server itu sendiri."
        }
    }

    func portBinding(
        _ keyPath: WritableKeyPath<ForwardRule, Int>) -> Binding<String> {
        Binding(
            get: { draft[keyPath: keyPath] == 0
                ? "" : String(draft[keyPath: keyPath]) },
            set: {
                draft[keyPath: keyPath] =
                    Int($0.filter { $0.isNumber }) ?? 0
            })
    }

    func save() {
        draft.name = draft.name.trimmingCharacters(in: .whitespaces)
        draft.bindHost = draft.bindHost
            .trimmingCharacters(in: .whitespaces)
        draft.targetHost = draft.targetHost
            .trimmingCharacters(in: .whitespaces)
        if draft.name.isEmpty {
            error = "Nama rule kosong"
            return
        }
        if !sshProfiles.contains(where: { $0.id == draft.profileId }) {
            error = "Pilih server SSH yang masih ada"
            return
        }
        if draft.bindHost.isEmpty {
            error = "Bind address kosong"
            return
        }
        if !(1...65535).contains(draft.bindPort) {
            error = "Bind port harus 1–65535"
            return
        }
        if draft.type != .dynamic {
            if draft.targetHost.isEmpty {
                error = "Target host kosong"
                return
            }
            if !(1...65535).contains(draft.targetPort) {
                error = "Target port harus 1–65535"
                return
            }
        }
        manager.upsert(draft)
        dismiss()
    }
}
