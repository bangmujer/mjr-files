import SwiftUI
import Foundation

// MARK: - Forward (port forwarding SSH)
//
// UI di atas ForwardManager bersama: daftar rule, status,
// start/stop, tambah/edit/hapus/duplikat. Field editor
// mengikuti ForwardRule persis (type local/dynamic/remote,
// bindHost/bindPort, targetHost/targetPort, autoStart, note).

struct MacForwardView: View {
    @EnvironmentObject var store: Store
    @ObservedObject private var manager = ForwardManager.shared

    @State private var editingRule: ForwardRule?
    @State private var showNewRule = false
    @State private var confirmDelete: ForwardRule?

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Port Forwarding")
                        .font(.headline)
                    Text("Local, Dynamic SOCKS5, dan Remote "
                         + "lewat koneksi SSH server pilihan.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button {
                    manager.refreshStats()
                } label: {
                    Label("Refresh Status",
                          systemImage: "arrow.clockwise")
                }
                Button {
                    showNewRule = true
                } label: {
                    Label("Rule Baru", systemImage: "plus")
                }
                .disabled(store.profiles.filter(\.isSSH).isEmpty)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            Divider()
            if store.profiles.filter(\.isSSH).isEmpty {
                MacEmptyState(
                    systemImage: "arrow.left.arrow.right",
                    title: "Belum ada server SSH",
                    message: "Forward butuh server SSH. Tambah "
                        + "server dulu dengan ⌘N.")
            } else if manager.rules.isEmpty {
                MacEmptyState(
                    systemImage: "arrow.left.arrow.right",
                    title: "Belum ada rule forward",
                    message: "Buat rule Local (port Mac ke "
                        + "layanan di sisi server), Dynamic "
                        + "SOCKS5, atau Remote (port server ke "
                        + "layanan lokal).")
            } else {
                List {
                    ForEach(manager.rules) { rule in
                        ruleRow(rule)
                    }
                }
                .listStyle(.inset)
            }
        }
        .navigationTitle("Forward")
        .onAppear {
            manager.configure(profiles: store.profiles,
                              foregroundResume: false)
            manager.refreshStats()
        }
        .sheet(isPresented: $showNewRule) {
            MacForwardEditorView(rule: nil)
                .environmentObject(store)
        }
        .sheet(item: $editingRule) { rule in
            MacForwardEditorView(rule: rule)
                .environmentObject(store)
        }
        .confirmationDialog(
            "Hapus rule ini?",
            isPresented: Binding(
                get: { confirmDelete != nil },
                set: { if !$0 { confirmDelete = nil } }),
            presenting: confirmDelete
        ) { rule in
            Button("Hapus \(rule.name)", role: .destructive) {
                manager.delete(rule)
                confirmDelete = nil
            }
            Button("Batal", role: .cancel) { confirmDelete = nil }
        } message: { rule in
            Text("\(rule.destinationText) akan dihentikan "
                 + "dan dihapus.")
        }
    }

    private func ruleRow(_ rule: ForwardRule) -> some View {
        let status = manager.status(for: rule)
        let serverName = store.profiles
            .first { $0.id == rule.profileId }?.name
            ?? "server tidak ditemukan"
        return HStack(spacing: 12) {
            MacStatusDot(color: statusColor(status.state))
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 8) {
                    Text(rule.name)
                        .font(.body.weight(.semibold))
                    Text(rule.type.label)
                        .font(.caption2.weight(.semibold))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.secondary.opacity(0.14),
                                    in: Capsule())
                    if rule.autoStart {
                        Text("Auto-start")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
                Text("\(serverName) · \(rule.destinationText)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Text(statusLine(status))
                    .font(.caption)
                    .foregroundStyle(status.state == .error
                                     ? .red : .secondary)
                    .lineLimit(2)
                if !rule.note.isEmpty {
                    Text(rule.note)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer()
            Button(isActive(status.state) ? "Stop" : "Start") {
                manager.toggle(rule)
            }
            Menu {
                Button("Edit") { editingRule = rule }
                Button("Duplikat") { manager.duplicate(rule) }
                Divider()
                Button("Hapus", role: .destructive) {
                    confirmDelete = rule
                }
            } label: {
                Image(systemName: "ellipsis.circle")
            }
            .menuStyle(.borderlessButton)
            .frame(width: 32)
        }
        .padding(.vertical, 4)
    }

    private func isActive(_ state: ForwardRunState) -> Bool {
        state == .running || state == .starting
            || state == .reconnecting
    }

    private func statusColor(_ state: ForwardRunState) -> Color {
        switch state {
        case .running: return .green
        case .starting, .reconnecting: return .orange
        case .error: return .red
        case .stopped: return .gray
        }
    }

    private func statusLine(_ status: ForwardStatus) -> String {
        var parts = [status.state.label]
        if status.activeConnections > 0 {
            parts.append("\(status.activeConnections) koneksi")
        }
        if status.bytesUp > 0 || status.bytesDown > 0 {
            parts.append(
                "↑ \(MacFormat.bytes(status.bytesUp)) · "
                + "↓ \(MacFormat.bytes(status.bytesDown))")
        }
        if !status.message.isEmpty {
            parts.append(status.message)
        }
        return parts.joined(separator: " · ")
    }
}

struct MacForwardEditorView: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) var dismiss
    var rule: ForwardRule?

    @State private var name: String = ""
    @State private var type: ForwardType = .local
    @State private var profileId: String = ""
    @State private var bindHost: String = "127.0.0.1"
    @State private var bindPort: String = "8080"
    @State private var targetHost: String = "127.0.0.1"
    @State private var targetPort: String = "80"
    @State private var autoStart: Bool = false
    @State private var note: String = ""
    @State private var error: String?

    var sshProfiles: [HostProfile] {
        store.profiles.filter(\.isSSH)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(rule == nil ? "Rule Forward Baru" : "Edit Rule")
                .font(.title3.weight(.semibold))
                .padding([.horizontal, .top], 18)
            Form {
                TextField("Nama", text: $name)
                Picker("Jenis", selection: $type) {
                    ForEach(ForwardType.allCases, id: \.self) { kind in
                        Text(kind.label).tag(kind)
                    }
                }
                Picker("Server SSH", selection: $profileId) {
                    ForEach(sshProfiles) { profile in
                        Text("\(profile.name) (\(profile.detail))")
                            .tag(profile.id)
                    }
                }
                Section(type == .remote
                        ? "Dengar di server"
                        : "Dengar di Mac ini") {
                    TextField("Bind host", text: $bindHost)
                    TextField("Bind port", text: $bindPort)
                }
                if type != .dynamic {
                    Section(type == .local
                            ? "Tujuan dari sisi server"
                            : "Layanan lokal yang diekspos") {
                        TextField("Target host", text: $targetHost)
                        TextField("Target port", text: $targetPort)
                    }
                } else {
                    Text("Dynamic SOCKS5: tujuan ditentukan "
                         + "per koneksi oleh aplikasi yang "
                         + "memakai proxy ini.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                Toggle("Auto-start saat app dibuka",
                       isOn: $autoStart)
                TextField("Catatan", text: $note)
                if let error {
                    Text(error)
                        .foregroundStyle(.red)
                        .font(.callout)
                }
            }
            .formStyle(.grouped)
            HStack {
                Button("Batal") { dismiss() }
                Spacer()
                Button("Simpan") { save() }
                    .keyboardShortcut(.defaultAction)
            }
            .padding(18)
        }
        .frame(width: 520, height: 560)
        .onAppear { load() }
    }

    private func load() {
        if let rule {
            name = rule.name
            type = rule.type
            profileId = rule.profileId
            bindHost = rule.bindHost
            bindPort = String(rule.bindPort)
            targetHost = rule.targetHost
            targetPort = String(rule.targetPort)
            autoStart = rule.autoStart
            note = rule.note
        } else {
            profileId = sshProfiles.first?.id ?? ""
        }
    }

    private func save() {
        let trimmedName = name.trimmingCharacters(
            in: .whitespaces)
        guard !trimmedName.isEmpty else {
            error = "Nama rule wajib diisi."
            return
        }
        guard sshProfiles.contains(where: { $0.id == profileId })
        else {
            error = "Pilih server SSH."
            return
        }
        guard let bind = Int(bindPort), (1...65535).contains(bind)
        else {
            error = "Bind port harus 1–65535."
            return
        }
        var target = 0
        if type != .dynamic {
            guard let parsed = Int(targetPort),
                  (1...65535).contains(parsed) else {
                error = "Target port harus 1–65535."
                return
            }
            target = parsed
            guard !targetHost.trimmingCharacters(
                in: .whitespaces).isEmpty else {
                error = "Target host wajib diisi."
                return
            }
        }
        let saved = ForwardRule(
            id: rule?.id ?? UUID().uuidString,
            name: trimmedName,
            type: type,
            profileId: profileId,
            bindHost: bindHost.trimmingCharacters(
                in: .whitespaces).isEmpty
                ? "127.0.0.1"
                : bindHost.trimmingCharacters(
                    in: .whitespaces),
            bindPort: bind,
            targetHost: targetHost.trimmingCharacters(
                in: .whitespaces),
            targetPort: target,
            autoStart: autoStart,
            note: note.trimmingCharacters(in: .whitespaces))
        ForwardManager.shared.configure(
            profiles: store.profiles, foregroundResume: false)
        ForwardManager.shared.upsert(saved)
        dismiss()
    }
}
