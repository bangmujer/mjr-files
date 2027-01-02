import SwiftUI
import Foundation

// MARK: - Settings + editor server
//
// MacSettingsView dipakai dua tempat: bagian Settings di
// sidebar dan scene Settings macOS (⌘,). Isi: daftar server
// (edit/hapus/tambah), group, provider AI (AIStore shim,
// kunci sama dengan iOS), daftar device MJR Agent Desktop
// (baca saja dari AgentDesktopStore + refresh), dan About.

struct MacSettingsView: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var appState: MacAppState
    @ObservedObject private var agent = AgentDesktopStore.shared

    @State private var provider: String = AIStore.provider
    @State private var baseURL: String = AIStore.baseURL
    @State private var model: String = AIStore.model
    @State private var apiKey: String = ""
    @State private var keyLoadedFor: String = ""
    @State private var aiStatus: String?
    @State private var newGroupName: String = ""
    @State private var agentRefreshing = false
    @State private var approvalMode: String =
        AIStore.approvalMode
    @State private var alwaysAllowed: [String] =
        AIStore.alwaysAllowedTools
    @State private var toolStepLimit: Int =
        AIStore.toolStepLimit

    var body: some View {
        Form {
            serverSection
            groupSection
            aiSection
            aiApprovalSection
            // Default Multi Agent chat baru (enable,
            // batas putaran, provider/model per peran);
            // section mandiri di MacAIMulti.swift.
            MacMultiAgentSettingsSection()
            agentSection
            aboutSection
        }
        .formStyle(.grouped)
        .navigationTitle("Settings")
        .onAppear { loadAIFields() }
    }

    // MARK: Server

    private var serverSection: some View {
        Section("Server") {
            if store.profiles.isEmpty {
                Text("Belum ada server.")
                    .foregroundStyle(.secondary)
            }
            ForEach(store.profiles) { profile in
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(profile.name)
                        Text(profile.detail)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Edit") {
                        appState.editingProfile = profile
                    }
                    Button("Hapus", role: .destructive) {
                        store.delete(profile)
                    }
                }
            }
            Button {
                appState.showNewServer = true
            } label: {
                Label("Tambah Server", systemImage: "plus")
            }
        }
    }

    private var groupSection: some View {
        Section("Group Server") {
            if store.groups.isEmpty {
                Text("Belum ada group. Group mengelompokkan "
                     + "server di kolom tengah.")
                    .foregroundStyle(.secondary)
            }
            ForEach(store.groups) { group in
                HStack {
                    Text(group.name)
                    Text("\(store.groupMembers(group.id).count) server")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Hapus", role: .destructive) {
                        store.deleteGroup(group)
                    }
                }
            }
            HStack {
                TextField("Nama group baru", text: $newGroupName)
                Button("Tambah Group") {
                    let name = newGroupName.trimmingCharacters(
                        in: .whitespaces)
                    guard !name.isEmpty else { return }
                    store.upsertGroup(ServerGroup(name: name))
                    newGroupName = ""
                }
                .disabled(newGroupName.trimmingCharacters(
                    in: .whitespaces).isEmpty)
            }
        }
    }

    // MARK: AI

    private var aiSection: some View {
        Section("AI Provider") {
            Picker("Provider", selection: $provider) {
                ForEach(AIStore.providers) { preset in
                    Text(preset.name).tag(preset.id)
                }
            }
            .onChange(of: provider) { _, newValue in
                AIStore.provider = newValue
                loadAIFields()
            }
            Text(AIStore.preset(for: provider).note)
                .font(.caption)
                .foregroundStyle(.secondary)
            TextField("Base URL", text: $baseURL)
                .font(.body.monospaced())
            HStack {
                TextField("Model", text: $model)
                    .font(.body.monospaced())
                Menu("Model preset") {
                    ForEach(AIStore.preset(for: provider)
                        .defaultModels, id: \.self) { item in
                        Button(item) { model = item }
                    }
                }
                .disabled(AIStore.preset(for: provider)
                    .defaultModels.isEmpty)
                .frame(width: 130)
            }
            SecureField("API Key", text: $apiKey)
            Text(apiKey.isEmpty
                 ? "API key belum diisi untuk provider ini."
                 : "API key tersimpan di Keychain "
                    + "(tidak ditampilkan di log).")
                .font(.caption)
                .foregroundStyle(.secondary)
            HStack {
                Button("Simpan Pengaturan AI") { saveAI() }
                if let aiStatus {
                    Text(aiStatus)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    // Persetujuan tool AI: kunci sama dengan iOS
    // (ai_approval_mode / ai_always_allowed_tools /
    // ai_tool_step_limit).
    private var aiApprovalSection: some View {
        Section("Persetujuan Tool AI") {
            Picker("Mode", selection: $approvalMode) {
                Text("Tanya setiap tool").tag("ask")
                Text("Otomatis (tanpa tanya)").tag("auto")
            }
            .onChange(of: approvalMode) { _, newValue in
                AIStore.approvalMode = newValue
            }
            Text(approvalMode == "auto"
                 ? "Semua tool AI jalan tanpa persetujuan, "
                    + "termasuk run_script dan aksi panel."
                 : "Setiap tool minta persetujuan; pilihan "
                    + "\u201cSelalu izinkan\u201d hanya untuk "
                    + "tool itu.")
                .font(.caption)
                .foregroundStyle(.secondary)
            Picker("Batas langkah tool",
                   selection: $toolStepLimit) {
                Text("Tanpa batas").tag(0)
                Text("25").tag(25)
                Text("50").tag(50)
                Text("100").tag(100)
            }
            .onChange(of: toolStepLimit) { _, newValue in
                AIStore.toolStepLimit = newValue
            }
            if alwaysAllowed.isEmpty {
                Text("Belum ada tool yang selalu diizinkan.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(alwaysAllowed, id: \.self) { tool in
                    HStack {
                        Text(tool)
                            .font(.body.monospaced())
                        Spacer()
                        Button("Cabut") {
                            alwaysAllowed.removeAll { $0 == tool }
                            AIStore.alwaysAllowedTools =
                                alwaysAllowed
                        }
                    }
                }
                Button("Cabut Semua", role: .destructive) {
                    alwaysAllowed = []
                    AIStore.alwaysAllowedTools = []
                }
            }
        }
        .onAppear {
            approvalMode = AIStore.approvalMode
            alwaysAllowed = AIStore.alwaysAllowedTools
            toolStepLimit = AIStore.toolStepLimit
        }
    }

    private func loadAIFields() {
        provider = AIStore.provider
        baseURL = AIStore.baseURL
        model = AIStore.model
        apiKey = AIStore.apiKey
        keyLoadedFor = provider
        aiStatus = nil
    }

    private func saveAI() {
        AIStore.provider = provider
        AIStore.baseURL = baseURL.trimmingCharacters(
            in: .whitespaces)
        AIStore.model = model.trimmingCharacters(
            in: .whitespaces)
        // Hanya tulis key bila field memang dimuat untuk
        // provider ini, supaya key provider lain tidak tertimpa.
        if keyLoadedFor == provider {
            AIStore.apiKey = apiKey.trimmingCharacters(
                in: .whitespaces)
        }
        aiStatus = "Tersimpan untuk "
            + AIStore.preset(for: provider).name + "."
    }

    // MARK: Agent Desktop (baca saja)

    private var agentSection: some View {
        Section("MJR Agent Desktop") {
            if !agent.status.isEmpty {
                Text(agent.status)
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            if agent.devices.isEmpty {
                Text("Belum ada device Agent Desktop yang "
                     + "diketahui. Konfigurasi relay/token "
                     + "Agent diatur dari app iOS; di Mac ini "
                     + "daftar device hanya ditampilkan.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            ForEach(agent.devices) { device in
                HStack(spacing: 10) {
                    MacStatusDot(color: device.online
                                 ? .green : .gray)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(device.name)
                        Text(device.detailText.isEmpty
                             ? (device.online
                                ? "Online" : "Offline")
                             : device.detailText)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Text(device.online ? "Online" : "Offline")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            Button {
                agentRefreshing = true
                Task {
                    await agent.refreshDevices()
                    await MainActor.run {
                        agentRefreshing = false
                    }
                }
            } label: {
                if agentRefreshing {
                    ProgressView().controlSize(.small)
                } else {
                    Label("Refresh Device",
                          systemImage: "arrow.clockwise")
                }
            }
            .disabled(agentRefreshing)
        }
    }

    // MARK: About

    private var aboutSection: some View {
        Section("Tentang") {
            LabeledContent("MJR Files", value: "0.3.75 (110)")
            LabeledContent("Platform",
                           value: "macOS native (SwiftUI)")
            Text("Server, SFTP, Terminal, Metrics, Container, "
                 + "AI Chat, Browser, Script, dan Forward "
                 + "memakai engine yang sama dengan app iOS. "
                 + "Kredensial server dan API key AI tersimpan "
                 + "di Keychain.")
                .font(.callout)
                .foregroundStyle(.secondary)
        }
    }
}

// MARK: - Editor server

struct MacServerEditorView: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var appState: MacAppState
    @Environment(\.dismiss) var dismiss
    var profile: HostProfile?

    @State private var name: String = ""
    @State private var host: String = ""
    @State private var port: String = "22"
    @State private var user: String = "root"
    @State private var password: String = ""
    @State private var privateKey: String = ""
    @State private var path: String = "/"
    @State private var groupId: String = ""
    @State private var bastionId: String = ""
    @State private var containerType: String = "docker"
    @State private var enableMetrics: Bool = true
    @State private var enableContainer: Bool = true
    @State private var tmuxAttach: Bool = false
    @State private var error: String?
    @State private var testing = false
    @State private var testResult: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(profile == nil ? "Server Baru" : "Edit Server")
                .font(.title3.weight(.semibold))
                .padding([.horizontal, .top], 18)
            Form {
                TextField("Nama", text: $name)
                TextField("Host", text: $host)
                    .font(.body.monospaced())
                TextField("Port", text: $port)
                TextField("User", text: $user)
                SecureField("Password", text: $password)
                VStack(alignment: .leading, spacing: 6) {
                    Text("Private Key (PEM/OpenSSH, kosongkan "
                         + "bila pakai password)")
                        .font(.callout)
                    TextEditor(text: $privateKey)
                        .font(.caption.monospaced())
                        .frame(height: 110)
                        .border(Color.secondary.opacity(0.3))
                }
                TextField("Path awal SFTP", text: $path)
                    .font(.body.monospaced())
                Picker("Group", selection: $groupId) {
                    Text("Tanpa Group").tag("")
                    ForEach(store.groups) { group in
                        Text(group.name).tag(group.id)
                    }
                }
                Picker("Bastion / Jump Host", selection: $bastionId) {
                    Text("Tanpa Bastion").tag("")
                    ForEach(store.profiles.filter {
                        $0.isSSH && $0.id != profile?.id
                    }) { item in
                        Text("\(item.name) (\(item.detail))")
                            .tag(item.id)
                    }
                }
                Picker("Container Type", selection: $containerType) {
                    Text("Docker").tag("docker")
                    Text("Podman").tag("podman")
                }
                Toggle("Metrics aktif", isOn: $enableMetrics)
                Toggle("Container aktif", isOn: $enableContainer)
                Toggle("tmux auto-attach di Terminal",
                       isOn: $tmuxAttach)
                if let error {
                    Text(error)
                        .foregroundStyle(.red)
                        .font(.callout)
                }
                if let testResult {
                    Text(testResult)
                        .font(.callout)
                        .textSelection(.enabled)
                }
            }
            .formStyle(.grouped)
            HStack(spacing: 10) {
                Button("Batal") { dismiss() }
                Button {
                    testConnection()
                } label: {
                    if testing {
                        ProgressView().controlSize(.small)
                    } else {
                        Text("Tes Koneksi")
                    }
                }
                .disabled(testing)
                Spacer()
                Button("Simpan") { save() }
                    .keyboardShortcut(.defaultAction)
            }
            .padding(18)
        }
        .frame(width: 560, height: 680)
        .onAppear { load() }
    }

    private func load() {
        guard let profile else { return }
        name = profile.name
        host = profile.host
        port = String(profile.port)
        user = profile.user
        password = profile.password
        privateKey = profile.privateKey
        path = profile.path
        groupId = profile.groupId ?? ""
        bastionId = profile.bastionId ?? ""
        containerType = profile.resolvedContainerType
        enableMetrics = profile.metricsEnabled
        enableContainer = profile.containerEnabled
        tmuxAttach = profile.tmuxAttachEnabled
    }

    private func draftProfile() -> HostProfile? {
        let trimmedName = name.trimmingCharacters(
            in: .whitespaces)
        let trimmedHost = host.trimmingCharacters(
            in: .whitespaces)
        guard !trimmedName.isEmpty else {
            error = "Nama server wajib diisi."
            return nil
        }
        guard !trimmedHost.isEmpty else {
            error = "Host wajib diisi."
            return nil
        }
        guard let portValue = Int(port),
              (1...65535).contains(portValue) else {
            error = "Port harus 1–65535."
            return nil
        }
        error = nil
        var draft = profile ?? HostProfile(
            name: trimmedName, type: .vps)
        draft.name = trimmedName
        if profile == nil { draft.type = .vps }
        draft.host = trimmedHost
        draft.port = portValue
        draft.user = user.trimmingCharacters(in: .whitespaces)
        draft.password = password
        draft.privateKey = privateKey
        draft.path = path.trimmingCharacters(in: .whitespaces)
            .isEmpty ? "/" : path
        draft.groupId = groupId.isEmpty ? nil : groupId
        draft.bastionId = bastionId.isEmpty ? nil : bastionId
        draft.containerType = containerType
        draft.enableMetrics = enableMetrics
        draft.enableContainer = enableContainer
        draft.tmuxAttach = tmuxAttach
        return draft
    }

    private func save() {
        guard let draft = draftProfile() else { return }
        store.upsert(draft)
        appState.selectedProfileId = draft.id
        dismiss()
    }

    private func testConnection() {
        guard let draft = draftProfile() else { return }
        testing = true
        testResult = nil
        Task {
            do {
                let remote = Remote(profile: draft)
                let captured = try await remote.runCaptured(
                    "echo MJR_OK; hostname; uname -sr")
                await remote.close()
                await MainActor.run {
                    testing = false
                    testResult = captured.output
                        .contains("MJR_OK")
                        ? "Koneksi OK:\n" + captured.output
                        : "Terhubung, output tidak dikenal:\n"
                            + captured.output
                }
            } catch {
                await MainActor.run {
                    testing = false
                    testResult = "Gagal: "
                        + error.localizedDescription
                }
            }
        }
    }
}
