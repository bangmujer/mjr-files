import SwiftUI

// Jendela utama konsep A: sidebar translusen lebar (server +
// bagian), kolom tengah daftar server, detail per bagian.
// Toolbar native: search, refresh, tambah server.
struct MacRootView: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var appState: MacAppState
    @EnvironmentObject var metrics: MacMetricsPoller

    @State private var columnVisibility =
        NavigationSplitViewVisibility.all
    @State private var confirmDelete: HostProfile?

    var selectedProfile: HostProfile? {
        guard let id = appState.selectedProfileId else { return nil }
        return store.profiles.first { $0.id == id }
    }

    var body: some View {
        NavigationSplitView(columnVisibility: $columnVisibility) {
            sidebar
                .navigationSplitViewColumnWidth(
                    min: 220, ideal: 250, max: 320)
        } content: {
            serverColumn
                .navigationSplitViewColumnWidth(
                    min: 240, ideal: 280, max: 380)
        } detail: {
            detail
        }
        .navigationTitle("MJR Files")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    appState.refresh()
                } label: {
                    Label("Refresh", systemImage: "arrow.clockwise")
                }
                .help("Refresh (⌘R)")
            }
            ToolbarItem(placement: .primaryAction) {
                Button {
                    appState.showNewServer = true
                } label: {
                    Label("Server Baru", systemImage: "plus")
                }
                .help("Server Baru (⌘N)")
            }
        }
        .searchable(text: $appState.searchText,
                    placement: .toolbar,
                    prompt: "Cari server")
        .sheet(isPresented: $appState.showNewServer) {
            MacServerEditorView(profile: nil)
                .environmentObject(store)
                .environmentObject(appState)
        }
        .sheet(item: $appState.editingProfile) { profile in
            MacServerEditorView(profile: profile)
                .environmentObject(store)
                .environmentObject(appState)
        }
        .confirmationDialog(
            "Hapus server ini?",
            isPresented: Binding(
                get: { confirmDelete != nil },
                set: { if !$0 { confirmDelete = nil } }),
            presenting: confirmDelete
        ) { profile in
            Button("Hapus \(profile.name)", role: .destructive) {
                if appState.selectedProfileId == profile.id {
                    appState.selectedProfileId = nil
                }
                store.delete(profile)
                confirmDelete = nil
            }
            Button("Batal", role: .cancel) { confirmDelete = nil }
        } message: { profile in
            Text("\(profile.name) (\(profile.detail)) akan dihapus "
                 + "dari daftar server di Mac ini.")
        }
        .onAppear {
            if appState.selectedProfileId == nil {
                appState.selectedProfileId =
                    store.profiles.first(where: { $0.isSSH })?.id
                    ?? store.profiles.first?.id
            }
            metrics.start(profiles: store.profiles)
            ForwardManager.shared.configure(
                profiles: store.profiles, foregroundResume: false)
        }
        .onChange(of: store.profiles) { _, profiles in
            metrics.updateProfiles(profiles)
            ForwardManager.shared.configure(
                profiles: profiles, foregroundResume: false)
            if let id = appState.selectedProfileId,
               !profiles.contains(where: { $0.id == id }) {
                appState.selectedProfileId = profiles.first?.id
            }
        }
        .onChange(of: appState.refreshToken) { _, _ in
            metrics.refreshNow()
        }
    }

    // MARK: Sidebar

    private var sidebar: some View {
        List(selection: sidebarSelection) {
            Section("Server") {
                if store.profiles.isEmpty {
                    Text("Belum ada server")
                        .foregroundStyle(.secondary)
                }
                ForEach(store.profiles) { profile in
                    HStack(spacing: 8) {
                        MacStatusDot(
                            color: metrics.statusColor(
                                for: profile.id))
                        VStack(alignment: .leading, spacing: 3) {
                            Text(profile.name)
                                .lineLimit(1)
                            Text(profile.detail)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }
                    .padding(.vertical, 3)
                    .frame(minHeight: 38)
                    .tag(SidebarItem.server(profile.id))
                    .contextMenu {
                        Button("Edit Server") {
                            appState.editingProfile = profile
                        }
                        Button("Hapus Server", role: .destructive) {
                            confirmDelete = profile
                        }
                    }
                }
            }
            Section("Bagian") {
                ForEach(MacSection.allCases) { section in
                    Label(section.title,
                          systemImage: section.systemImage)
                        .tag(SidebarItem.section(section))
                }
            }
        }
        .listStyle(.sidebar)
    }

    // Satu selection untuk dua jenis baris sidebar: memilih
    // server tidak mengganti bagian, memilih bagian tidak
    // mengganti server terpilih.
    private enum SidebarItem: Hashable {
        case server(String)
        case section(MacSection)
    }

    private var sidebarSelection: Binding<SidebarItem?> {
        Binding(
            get: { .section(appState.section) },
            set: { item in
                switch item {
                case .server(let id):
                    appState.selectedProfileId = id
                case .section(let section):
                    appState.section = section
                case nil:
                    break
                }
            })
    }

    // MARK: Kolom tengah: daftar server

    private var filteredProfiles: [HostProfile] {
        let query = appState.searchText
            .trimmingCharacters(in: .whitespaces)
            .lowercased()
        guard !query.isEmpty else { return store.profiles }
        return store.profiles.filter {
            $0.name.lowercased().contains(query)
                || $0.host.lowercased().contains(query)
                || $0.user.lowercased().contains(query)
        }
    }

    private var serverColumn: some View {
        List(selection: $appState.selectedProfileId) {
            if filteredProfiles.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text(store.profiles.isEmpty
                         ? "Belum ada server"
                         : "Tidak ada server yang cocok")
                        .font(.headline)
                    Text(store.profiles.isEmpty
                         ? "Tambah server SSH pertama dengan tombol +."
                         : "Ubah kata pencarian di toolbar.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                    if store.profiles.isEmpty {
                        Button("Tambah Server") {
                            appState.showNewServer = true
                        }
                    }
                }
                .padding(.vertical, 8)
            }
            ForEach(store.groups) { group in
                let members = filteredProfiles.filter {
                    $0.groupId == group.id
                }
                if !members.isEmpty {
                    Section(group.name) {
                        ForEach(members) { profile in
                            serverRow(profile)
                        }
                    }
                }
            }
            let ungrouped = filteredProfiles.filter { profile in
                profile.groupId == nil
                    || !store.groups.contains {
                        $0.id == profile.groupId
                    }
            }
            if !ungrouped.isEmpty {
                Section(store.groups.isEmpty ? "Server" : "Tanpa Group") {
                    ForEach(ungrouped) { profile in
                        serverRow(profile)
                    }
                }
            }
        }
        .listStyle(.inset)
        .navigationTitle("Server")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    appState.showNewServer = true
                } label: {
                    Image(systemName: "plus")
                }
                .help("Tambah server")
            }
        }
    }

    private func serverRow(_ profile: HostProfile) -> some View {
        HStack(spacing: 10) {
            MacStatusDot(color: metrics.statusColor(for: profile.id))
            VStack(alignment: .leading, spacing: 3) {
                Text(profile.name)
                    .font(.body.weight(.medium))
                    .lineLimit(1)
                Text(profile.detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                if let sample = metrics.latest[profile.id] {
                    Text("CPU \(Int(sample.cpuPercent.rounded()))% · "
                         + "RAM \(Int(sample.memPercent.rounded()))% · "
                         + "Disk \(Int(sample.diskPercent.rounded()))%")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                } else if let error = metrics.errors[profile.id] {
                    Text(error)
                        .font(.caption2)
                        .foregroundStyle(.red)
                        .lineLimit(2)
                }
            }
            Spacer()
            if !profile.isSSH {
                Text(profile.type.rawValue.uppercased())
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 6)
        .frame(minHeight: 56)
        .fixedSize(horizontal: false, vertical: true)
        .tag(profile.id)
        .contextMenu {
            Button("Edit Server") {
                appState.editingProfile = profile
            }
            Menu("Pindah ke Group") {
                Button("Tanpa Group") {
                    var copy = profile
                    copy.groupId = nil
                    store.upsert(copy)
                }
                ForEach(store.groups) { group in
                    Button(group.name) {
                        var copy = profile
                        copy.groupId = group.id
                        store.upsert(copy)
                    }
                }
            }
            Divider()
            Button("Hapus Server", role: .destructive) {
                confirmDelete = profile
            }
        }
    }

    // MARK: Detail

    @ViewBuilder
    private var detail: some View {
        switch appState.section {
        case .metrics:
            MacMetricsView(profile: selectedProfile)
        case .terminal:
            MacTerminalView(profile: selectedProfile)
        case .sftp:
            MacSFTPView(profile: selectedProfile)
        case .container:
            MacContainerView(profile: selectedProfile)
        case .aiChat:
            MacAIChatView(profile: selectedProfile)
        case .browser:
            MacBrowserView()
        case .script:
            MacScriptView(profile: selectedProfile)
        case .forward:
            MacForwardView()
        case .settings:
            MacSettingsView()
        }
    }
}
