import SwiftUI
import Network

// MARK: - Jump badge

// Badge oranye "Jump" ala NeoServer untuk server yang disambung
// lewat bastion. Dipakai daftar Server, Terminal, dan row SFTP.
struct JumpBadge: View {
    var body: some View {
        HStack(spacing: 3) {
            Image(systemName: "arrow.triangle.branch")
                .font(.system(size: 9, weight: .bold))
            Text("Jump")
                .font(.caption2.bold())
        }
        .foregroundStyle(.orange)
        .padding(.horizontal, 7)
        .padding(.vertical, 2)
        .background(Color.orange.opacity(0.16), in: Capsule())
    }
}

// MARK: - Wake-on-LAN

enum WakeOnLAN {
    // Terima "AA:BB:CC:DD:EE:FF", "AA-BB-...", "AABB.CCDD.EEFF",
    // atau 12 digit hex polos.
    static func parseMAC(_ raw: String) -> [UInt8]? {
        let hex = raw.filter { $0.isHexDigit }
        guard hex.count == 12 else { return nil }
        var bytes: [UInt8] = []
        var index = hex.startIndex
        for _ in 0..<6 {
            let next = hex.index(index, offsetBy: 2)
            guard let byte = UInt8(hex[index..<next], radix: 16)
            else { return nil }
            bytes.append(byte)
            index = next
        }
        return bytes
    }

    // Magic packet: 6 byte 0xFF + MAC diulang 16 kali, dikirim UDP
    // broadcast 255.255.255.255 port 9 lewat Network framework.
    // Perangkat tujuan harus satu LAN dan WOL aktif di BIOS/OS-nya;
    // iOS bisa meminta izin Local Network saat pertama kali.
    static func send(mac raw: String) async throws {
        guard let mac = parseMAC(raw) else {
            throw RemoteError.message(
                "MAC address tidak valid: pakai format "
                + "AA:BB:CC:DD:EE:FF")
        }
        var packet = [UInt8](repeating: 0xFF, count: 6)
        for _ in 0..<16 { packet += mac }
        guard let port = NWEndpoint.Port(rawValue: 9) else {
            throw RemoteError.message("Port WOL tidak valid")
        }
        let connection = NWConnection(
            host: NWEndpoint.Host("255.255.255.255"),
            port: port, using: .udp)
        defer { connection.cancel() }
        try await withCheckedThrowingContinuation {
            (cont: CheckedContinuation<Void, Error>) in
            let box = ResumeOnce(cont)
            connection.stateUpdateHandler = { state in
                switch state {
                case .ready:
                    connection.send(
                        content: Data(packet),
                        completion: .contentProcessed { error in
                            if let error {
                                box.resume(.failure(error))
                            } else {
                                box.resume(.success(()))
                            }
                        })
                case .failed(let error):
                    box.resume(.failure(error))
                case .waiting(let error):
                    box.resume(.failure(RemoteError.message(
                        "Jaringan lokal tidak siap untuk broadcast: "
                        + error.localizedDescription)))
                default:
                    break
                }
            }
            connection.start(queue: .global(qos: .utility))
            DispatchQueue.global(qos: .utility)
                .asyncAfter(deadline: .now() + 5) {
                    box.resume(.failure(RemoteError.message(
                        "Timeout mengirim magic packet WOL")))
                }
        }
    }
}

// MARK: - Server / Group (ala NeoServer)

struct ServerListView: View {
    @EnvironmentObject var store: Store
    @State private var segment = 0   // 0 Server, 1 Group
    @State private var search = ""
    @State private var selectedGroupId: String?   // nil = ALL
    @State private var addingProfile = false
    @State private var editingProfile: HostProfile?
    @State private var addingGroup = false
    @State private var editingGroup: ServerGroup?
    @State private var deletingGroup: ServerGroup?

    var sshProfiles: [HostProfile] {
        store.profiles.filter { $0.isSSH }
    }

    var filteredServers: [HostProfile] {
        sshProfiles.filter { profile in
            if let selectedGroupId, profile.groupId != selectedGroupId {
                return false
            }
            return search.isEmpty
                || profile.name.localizedCaseInsensitiveContains(search)
                || profile.detail.localizedCaseInsensitiveContains(search)
        }
    }

    var filteredGroups: [ServerGroup] {
        store.groups.filter {
            search.isEmpty
                || $0.name.localizedCaseInsensitiveContains(search)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            Picker("", selection: $segment) {
                Text("Server").tag(0)
                Text("Group").tag(1)
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 16)
            .padding(.vertical, 10)

            if segment == 0 {
                groupChips
                serverList
            } else {
                groupList
            }
        }
        .navigationTitle("Server")
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                EditButton()
                Button {
                    if segment == 0 {
                        addingProfile = true
                    } else {
                        addingGroup = true
                    }
                } label: {
                    Image(systemName: "plus")
                }
                .accessibilityLabel(segment == 0
                                    ? "Tambah server" : "Tambah group")
            }
        }
        .searchable(text: $search,
                    prompt: segment == 0 ? "Search Servers"
                                         : "Search Groups")
        .sheet(isPresented: $addingProfile) {
            ProfileEditor(profile: nil)
        }
        .sheet(item: $editingProfile) { profile in
            ProfileEditor(profile: profile)
        }
        .sheet(isPresented: $addingGroup) {
            ServerGroupEditorView(group: nil, initialMemberIds: [])
        }
        .sheet(item: $editingGroup) { group in
            ServerGroupEditorView(
                group: group,
                initialMemberIds: Set(
                    store.groupMembers(group.id).map(\.id)))
        }
        .confirmationDialog(
            "Hapus group \(deletingGroup?.name ?? "")?",
            isPresented: Binding(
                get: { deletingGroup != nil },
                set: { if !$0 { deletingGroup = nil } }),
            titleVisibility: .visible
        ) {
            Button("Hapus Group", role: .destructive) {
                if let group = deletingGroup {
                    store.deleteGroup(group)
                }
                deletingGroup = nil
            }
            Button("Batal", role: .cancel) { deletingGroup = nil }
        } message: {
            Text("Server anggotanya tidak ikut terhapus, hanya keluar "
                 + "dari group ini.")
        }
        .onChange(of: store.groups) { _, groups in
            if let selectedGroupId,
               !groups.contains(where: { $0.id == selectedGroupId }) {
                self.selectedGroupId = nil
            }
        }
    }

    var groupChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                chip(title: "ALL", selected: selectedGroupId == nil) {
                    selectedGroupId = nil
                }
                ForEach(store.groups) { group in
                    chip(title: group.name,
                         selected: selectedGroupId == group.id) {
                        selectedGroupId = group.id
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 4)
        }
    }

    func chip(title: String, selected: Bool,
              action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.subheadline.weight(selected ? .semibold : .regular))
                .padding(.horizontal, 14)
                .padding(.vertical, 7)
                .background(selected ? Color.blue
                                     : Color.primary.opacity(0.07),
                            in: Capsule())
                .foregroundStyle(selected ? Color.white : Color.primary)
        }
        .buttonStyle(.plain)
    }

    var serverList: some View {
        List {
            if filteredServers.isEmpty {
                Text(sshProfiles.isEmpty
                     ? "Belum ada server SSH. Ketuk + untuk menambah."
                     : "Tidak ada server di filter ini.")
                    .foregroundStyle(.secondary)
            }
            ForEach(filteredServers) { profile in
                Button {
                    editingProfile = profile
                } label: {
                    HStack(spacing: 12) {
                        OSLogoView(osId: UserDefaults.standard
                            .string(forKey: "osid_\(profile.id)") ?? "")
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 6) {
                                Text(profile.name).font(.headline)
                                if profile.hasBastion { JumpBadge() }
                            }
                            Text("\(profile.user)@\(profile.host)"
                                 + ":\(profile.port)")
                                .font(.subheadline.monospaced())
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.caption.bold())
                            .foregroundStyle(.tertiary)
                    }
                    .padding(.vertical, 2)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .swipeActions(edge: .trailing) {
                    Button(role: .destructive) {
                        store.delete(profile)
                    } label: {
                        Label("Hapus", systemImage: "trash")
                    }
                }
            }
            .onMove { source, destination in
                // Urutan ini urutan server global: Hosts/SFTP,
                // Metrics, dan Container mengikuti urutan yang sama.
                store.moveProfiles(
                    subsetIds: filteredServers.map(\.id),
                    from: source, to: destination)
            }
        }
        .listStyle(.insetGrouped)
    }

    var groupList: some View {
        List {
            if filteredGroups.isEmpty {
                Text(store.groups.isEmpty
                     ? "Belum ada group. Ketuk + untuk membuat group "
                       + "dan memilih server anggotanya."
                     : "Tidak ada group yang cocok dengan pencarian.")
                    .foregroundStyle(.secondary)
            }
            ForEach(filteredGroups) { group in
                Button {
                    editingGroup = group
                } label: {
                    HStack(spacing: 12) {
                        MJRIconTile(
                            systemName: "square.3.layers.3d",
                            accent: MJRAccent.indigo, size: 42)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(group.name).font(.headline)
                            Text("\(memberCount(group)) server")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.caption.bold())
                            .foregroundStyle(.tertiary)
                    }
                    .padding(.vertical, 2)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .swipeActions(edge: .trailing) {
                    Button(role: .destructive) {
                        deletingGroup = group
                    } label: {
                        Label("Hapus", systemImage: "trash")
                    }
                }
            }
            .onMove { source, destination in
                store.moveGroups(
                    subsetIds: filteredGroups.map(\.id),
                    from: source, to: destination)
            }
        }
        .listStyle(.insetGrouped)
    }

    func memberCount(_ group: ServerGroup) -> Int {
        store.groupMembers(group.id).filter { $0.isSSH }.count
    }
}

// MARK: - Editor Group

struct ServerGroupEditorView: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) var dismiss
    let group: ServerGroup?
    @State var name: String
    @State var memberIds: Set<String>
    @State var error: String?
    @State var confirmDelete = false

    init(group: ServerGroup?, initialMemberIds: Set<String>) {
        self.group = group
        _name = State(initialValue: group?.name ?? "")
        _memberIds = State(initialValue: initialMemberIds)
    }

    var sshProfiles: [HostProfile] {
        store.profiles.filter { $0.isSSH }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section(header: MJRSectionHeader(title: "Nama Group", systemName: "square.stack.3d.up", accent: MJRAccent.indigo)) {
                    TextField("mis. Produksi", text: $name)
                }
                Section {
                    if sshProfiles.isEmpty {
                        Text("Belum ada server SSH untuk dimasukkan.")
                            .foregroundStyle(.secondary)
                    }
                    ForEach(sshProfiles) { profile in
                        Button {
                            if memberIds.contains(profile.id) {
                                memberIds.remove(profile.id)
                            } else {
                                memberIds.insert(profile.id)
                            }
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: memberIds
                                        .contains(profile.id)
                                      ? "checkmark.circle.fill"
                                      : "circle")
                                    .foregroundStyle(memberIds
                                        .contains(profile.id)
                                        ? Color.blue : Color.secondary)
                                OSLogoView(osId: UserDefaults.standard
                                    .string(forKey: "osid_\(profile.id)")
                                    ?? "")
                                VStack(alignment: .leading, spacing: 2) {
                                    HStack(spacing: 6) {
                                        Text(profile.name)
                                            .foregroundStyle(.primary)
                                        if profile.hasBastion {
                                            JumpBadge()
                                        }
                                    }
                                    Text(memberSubtitle(profile))
                                        .font(.caption.monospaced())
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                                Spacer()
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                } header: {
                    Text("Server Anggota (\(memberIds.count))")
                } footer: {
                    Text("Satu server hanya di satu group: mencentang "
                         + "server yang sudah di group lain memindahkannya "
                         + "ke group ini.")
                }
                if let error {
                    Text(error).foregroundStyle(.red)
                }
                if group != nil {
                    Section {
                        Button("Hapus Group", role: .destructive) {
                            confirmDelete = true
                        }
                    }
                }
            }
            .navigationTitle(group == nil ? "Group Baru" : "Edit Group")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Batal") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Simpan") { save() }
                }
            }
            .confirmationDialog(
                "Hapus group \(group?.name ?? "")?",
                isPresented: $confirmDelete, titleVisibility: .visible
            ) {
                Button("Hapus Group", role: .destructive) {
                    if let group { store.deleteGroup(group) }
                    dismiss()
                }
                Button("Batal", role: .cancel) {}
            } message: {
                Text("Server anggotanya tidak ikut terhapus, hanya "
                     + "keluar dari group ini.")
            }
        }
    }

    func memberSubtitle(_ profile: HostProfile) -> String {
        var text = "\(profile.user)@\(profile.host):\(profile.port)"
        if let groupId = profile.groupId, groupId != group?.id,
           let other = store.groups.first(where: { $0.id == groupId }) {
            text += " · sekarang di \(other.name)"
        }
        return text
    }

    func save() {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else {
            error = "Nama group kosong"
            return
        }
        var saved = group ?? ServerGroup(name: trimmed)
        saved.name = trimmed
        store.upsertGroup(saved)
        store.assignGroupMembers(groupId: saved.id, memberIds: memberIds)
        dismiss()
    }
}
