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
    // Favorit server: id profil, persisten UserDefaults.
    // Urutan tampil mengikuti urutan store.profiles.
    @State private var favoriteIds: Set<String> = Set(
        UserDefaults.standard.stringArray(
            forKey: "favorite_server_ids_v1") ?? [])

    private func isFavorite(_ profile: HostProfile) -> Bool {
        favoriteIds.contains(profile.id)
    }

    private func toggleFavorite(_ profile: HostProfile) {
        if favoriteIds.contains(profile.id) {
            favoriteIds.remove(profile.id)
        } else {
            favoriteIds.insert(profile.id)
        }
        UserDefaults.standard.set(
            Array(favoriteIds),
            forKey: "favorite_server_ids_v1")
    }

    private var favoriteProfiles: [HostProfile] {
        store.profiles.filter { favoriteIds.contains($0.id) }
    }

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
        .preferredColorScheme(store.colorScheme)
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
            let alive = Set(profiles.map(\.id))
            if !favoriteIds.isSubset(of: alive) {
                favoriteIds.formIntersection(alive)
                UserDefaults.standard.set(
                    Array(favoriteIds),
                    forKey: "favorite_server_ids_v1")
            }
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
            if !favoriteProfiles.isEmpty {
                Section("Favorit") {
                    ForEach(favoriteProfiles) { profile in
                        sidebarRow(profile)
                            .id("fav-" + profile.id)
                    }
                }
            }
            Section("Server") {
                if store.profiles.isEmpty {
                    Text("Belum ada server")
                        .foregroundStyle(.secondary)
                }
                ForEach(store.profiles) { profile in
                    sidebarRow(profile)
                        .id("srv-" + profile.id)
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

    private func sidebarRow(_ profile: HostProfile) -> some View {
        HStack(spacing: 8) {
            MacStatusDot(
                color: metrics.statusColor(for: profile.id))
            VStack(alignment: .leading, spacing: 3) {
                Text(profile.name)
                    .lineLimit(1)
                Text(profile.detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer()
            if isFavorite(profile) {
                Image(systemName: "star.fill")
                    .font(.caption)
                    .foregroundStyle(.yellow)
                    .help("Server favorit")
            }
        }
        .padding(.vertical, 3)
        .frame(minHeight: 38)
        .tag(SidebarItem.server(profile.id))
        .contextMenu {
            Button {
                toggleFavorite(profile)
            } label: {
                Label(isFavorite(profile)
                      ? "Hapus dari Favorit"
                      : "Tambah ke Favorit",
                      systemImage: isFavorite(profile)
                          ? "star.slash" : "star")
            }
            Divider()
            Button("Edit Server") {
                appState.editingProfile = profile
            }
            Button("Hapus Server", role: .destructive) {
                confirmDelete = profile
            }
        }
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
            let favorites = filteredProfiles.filter {
                favoriteIds.contains($0.id)
            }
            if !favorites.isEmpty {
                Section("Favorit") {
                    ForEach(favorites) { profile in
                        serverRow(profile)
                            .id("fav-" + profile.id)
                    }
                }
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
                HStack(spacing: 5) {
                    Text(profile.name)
                        .font(.body.weight(.medium))
                        .lineLimit(1)
                    if isFavorite(profile) {
                        Image(systemName: "star.fill")
                            .font(.caption)
                            .foregroundStyle(.yellow)
                            .help("Server favorit")
                    }
                }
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
                        .lineLimit(4)
                        .fixedSize(horizontal: false,
                                   vertical: true)
                }
            }
            Spacer()
            if !profile.isSSH {
                Text(profile.type.rawValue.uppercased())
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 8)
        .frame(minHeight: 88)
        .listRowInsets(EdgeInsets(top: 2, leading: 8, bottom: 2, trailing: 8))
        .fixedSize(horizontal: false, vertical: true)
        .tag(profile.id)
        .contextMenu {
            Button {
                toggleFavorite(profile)
            } label: {
                Label(isFavorite(profile)
                      ? "Hapus dari Favorit"
                      : "Tambah ke Favorit",
                      systemImage: isFavorite(profile)
                          ? "star.slash" : "star")
            }
            Divider()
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
