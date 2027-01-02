import SwiftUI
import AppKit
import Crypto
import Foundation
import UniformTypeIdentifiers
import Darwin

// MARK: - Settings + editor server
//
// MacSettingsView dipakai dua tempat: bagian Settings di
// sidebar dan scene Settings macOS (⌘,). Isi: daftar server
// (edit/hapus/tambah), group, tampilan/tema, provider AI
// (AIStore shim, kunci sama dengan iOS), MJR Agent Desktop
// lengkap (endpoint/token/generate/pairing/device manual/
// mode per device), pembaruan GitHub (MacUpdate.swift),
// dan About. Editor server (MacServerEditorView) setara
// ProfileEditor iOS: semua ProfileType, failover, proxy
// SOCKS5/HTTP, saved key + generate Ed25519 + impor PEM,
// startup script (opening shell), tmux, Wake-on-LAN.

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
    @State private var approvalMode: String =
        AIStore.approvalMode
    @State private var alwaysAllowed: [String] =
        AIStore.alwaysAllowedTools
    @State private var toolStepLimit: Int =
        AIStore.toolStepLimit
    // Agent Desktop
    @State private var agentEndpoint: String = ""
    @State private var agentToken: String = ""
    @State private var agentBusy = false
    @State private var agentStatus: String = ""
    @State private var manualName: String = ""
    @State private var manualEndpoint: String = ""

    var body: some View {
        Form {
            serverSection
            groupSection
            appearanceSection
            aiSection
            aiApprovalSection
            // Default Multi Agent chat baru (enable,
            // batas putaran, provider/model per peran);
            // section mandiri di MacAIMulti.swift.
            MacMultiAgentSettingsSection()
            agentSection
            MacUpdateSection()
            aboutSection
        }
        .formStyle(.grouped)
        .navigationTitle("Settings")
        // Tema diterapkan ke jendela Settings ini; root app
        // (MacRootView/MJRFilesMacApp) juga harus memasang
        // .preferredColorScheme(store.colorScheme) supaya
        // seluruh app ikut — nilai persistennya di sini.
        .preferredColorScheme(store.colorScheme)
        .onAppear {
            loadAIFields()
            agentEndpoint = agent.endpoint
            agentToken = agent.token
        }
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

    // MARK: Tampilan / tema (kunci "theme" sama iOS)

    private var appearanceSection: some View {
        Section("Tampilan") {
            Picker("Color Scheme", selection: $store.theme) {
                Text("Sistem").tag("system")
                Text("Terang").tag("light")
                Text("Gelap").tag("dark")
            }
            .pickerStyle(.segmented)
            .onChange(of: store.theme) { _, newValue in
                UserDefaults.standard.set(newValue,
                                          forKey: "theme")
            }
            Text("Sistem mengikuti Appearance macOS. "
                 + "Pilihan tersimpan dan dipakai app "
                 + "setiap dibuka.")
                .font(.caption)
                .foregroundStyle(.secondary)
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
                    + "“Selalu izinkan” hanya untuk "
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

    // MARK: Agent Desktop (pairing lengkap)

    private func macCopy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    private func saveAgentSettings() {
        agent.endpoint = agentEndpoint
        agent.token = agentToken
        agent.saveSettings()
        agentEndpoint = agent.endpoint
        agentToken = agent.token
    }

    private var agentSection: some View {
        Section("MJR Agent Desktop") {
            Text("AI Chat dan terminal bisa menjalankan "
                 + "perintah di Mac/Windows lewat Relay "
                 + "(agent connect keluar ke relay VPS, "
                 + "tanpa port inbound) atau Langsung "
                 + "(LAN/Tailscale, tanpa VPS). Mode per "
                 + "device Relay/Langsung/Otomatis. Siapa "
                 + "pun yang memegang token bisa "
                 + "menjalankan shell di device: "
                 + "perlakukan token seperti password. "
                 + "Akses penuh level user desktop tanpa "
                 + "batas folder, tanpa elevasi "
                 + "root/admin otomatis.")
                .font(.caption)
                .foregroundStyle(.secondary)
            TextField("Endpoint relay VPS (opsional), mis. "
                      + "https://relay.example.com",
                      text: $agentEndpoint)
                .font(.body.monospaced())
            SecureField("Token (sama untuk Relay + Langsung)",
                        text: $agentToken)
            HStack(spacing: 8) {
                Button("Simpan") {
                    saveAgentSettings()
                    agentStatus = "Endpoint tersimpan, "
                        + "token di Keychain."
                }
                Button("Tes Relay") {
                    saveAgentSettings()
                    agentBusy = true
                    Task {
                        agentStatus = await agent
                            .testRelayConnection()
                        await agent.refreshDevices()
                        agentBusy = false
                    }
                }
                .disabled(agentBusy)
                Button("Tes Langsung") {
                    saveAgentSettings()
                    agentBusy = true
                    Task {
                        agentStatus =
                            await testDirectAll()
                        agentBusy = false
                    }
                }
                .disabled(agentBusy)
                if agentBusy {
                    ProgressView().controlSize(.small)
                }
            }
            HStack(spacing: 8) {
                Button {
                    let generated = agent.generateToken()
                    agentEndpoint = agent.endpoint
                    agentToken = generated
                    macCopy(generated)
                    agentStatus = "Token baru dibuat, "
                        + "disimpan di Keychain, dan "
                        + "disalin. Pasang token yang sama "
                        + "di agent desktop "
                        + "(MJR_AGENT_TOKEN) dan, bila "
                        + "memakai relay, di relay "
                        + "(MJR_RELAY_TOKEN), lalu Tes "
                        + "koneksi. Token lama tidak "
                        + "berlaku lagi."
                } label: {
                    Label("Generate token",
                          systemImage: "wand.and.stars")
                }
                Button {
                    let value = agentToken.isEmpty
                        ? agent.token : agentToken
                    if value.isEmpty {
                        agentStatus = "Token masih kosong."
                    } else {
                        macCopy(value)
                        agentStatus =
                            "Token disalin untuk pairing."
                    }
                } label: {
                    Label("Salin token",
                          systemImage: "doc.on.doc")
                }
                Button {
                    agentBusy = true
                    Task {
                        await agent.refreshDevices()
                        agentBusy = false
                    }
                } label: {
                    Label("Refresh Device",
                          systemImage: "arrow.clockwise")
                }
                .disabled(agentBusy)
            }
            if agent.relayConnected != nil
                || agent.directConnected != nil {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Relay: "
                         + agentPathText(agent.relayConnected))
                        .font(.caption.bold())
                    Text("Langsung: "
                         + agentPathText(agent.directConnected))
                        .font(.caption.bold())
                }
            }
            if !agentStatus.isEmpty {
                Text(agentStatus)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }
            if !agent.status.isEmpty {
                Text(agent.status)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            agentDeviceRows
            agentManualAdd
            DisclosureGroup("Cara pairing (perintah salin)") {
                agentPairingBlock(
                    title: "Mode Langsung (tanpa VPS)",
                    commands: agentDirectNote,
                    note: "Endpoint langsung diisi per "
                        + "device di atas; token sama "
                        + "dengan relay.")
                agentPairingBlock(
                    title: "1. Relay di VPS (opsional)",
                    commands: agentRelayCommands,
                    note: "Endpoint app adalah alamat "
                        + "HTTPS relay tanpa /agent. "
                        + "Tanpa relay pun mode Langsung "
                        + "tetap jalan.")
                agentPairingBlock(
                    title: "2. Agent di Mac",
                    commands: agentMacCommands,
                    note: "Ganti relay.example.com "
                        + "dengan host relay kamu. Shell "
                        + "terdeteksi otomatis "
                        + "(zsh/bash/sh).")
                agentPairingBlock(
                    title: "3. Agent di Windows (PowerShell)",
                    commands: agentWindowsCommands,
                    note: "Shell terdeteksi otomatis "
                        + "(PowerShell/pwsh/cmd/WSL).")
            }
        }
    }

    private func agentPathText(_ value: Bool?) -> String {
        switch value {
        case .some(true): return "terhubung"
        case .some(false): return "gagal / putus"
        case .none: return "belum dites"
        }
    }

    private func testDirectAll() async -> String {
        let targets = agent.devices.filter {
            !agent.directEndpoint(for: $0.id).isEmpty
        }
        if targets.isEmpty {
            return "Belum ada endpoint langsung: isi "
                + "endpoint langsung satu device di bawah "
                + "atau tambah device manual dulu."
        }
        var results: [String] = []
        for device in targets {
            let result = await agent
                .testDirectConnection(deviceId: device.id)
            results.append(device.name + " — " + result)
        }
        return results.joined(separator: "\n")
    }

    @ViewBuilder
    private var agentDeviceRows: some View {
        if agent.devices.isEmpty {
            Text("Belum ada device. Tambah device "
                 + "langsung manual di bawah (tanpa VPS), "
                 + "atau jalankan relay di VPS dan "
                 + "mjr_agent.py di Mac/Windows dengan "
                 + "token yang sama, lalu Tes koneksi.")
                .font(.caption)
                .foregroundStyle(.secondary)
        } else {
            ForEach(agent.devices) { device in
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 10) {
                        MacStatusDot(color: device.online
                                     ? .green : .gray)
                        VStack(alignment: .leading,
                               spacing: 2) {
                            Text(device.name + " · Agent")
                            Text(agentDeviceLine(device))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text(device.online
                             ? "Online" : "Offline")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        if device.manualFlag {
                            Button(role: .destructive) {
                                agent.removeManualDevice(
                                    device.id)
                                agentStatus = "Device "
                                    + "manual \(device.name) "
                                    + "dihapus dari app."
                            } label: {
                                Image(systemName: "trash")
                            }
                            .help("Hapus device manual")
                        }
                    }
                    MacAgentConnectionControls(
                        deviceId: device.id)
                }
                .padding(.vertical, 4)
            }
        }
    }

    private func agentDeviceLine(
        _ device: AgentDevice) -> String {
        var parts: [String] = []
        if !device.detailText.isEmpty {
            parts.append(device.detailText)
        }
        if device.online {
            parts.append("online"
                         + (device.pathLabel.isEmpty
                            ? "" : " · " + device.pathLabel))
        } else {
            parts.append("offline · terakhir "
                         + device.lastSeenText)
        }
        parts.append("mode "
                     + agent.mode(for: device.id).label)
        if device.manualFlag { parts.append("manual") }
        if !device.shells.isEmpty {
            parts.append(device.shells
                .map { $0.label }.joined(separator: "/"))
        }
        return parts.joined(separator: " · ")
    }

    @ViewBuilder
    private var agentManualAdd: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Tambah device langsung (tanpa relay)")
                .font(.subheadline.bold())
            TextField("Nama device, mis. MacBook",
                      text: $manualName)
            TextField("Endpoint langsung, mis. 192.168.1.10 "
                      + "atau 100.x.y.z",
                      text: $manualEndpoint)
                .font(.body.monospaced())
            Button {
                saveAgentSettings()
                let id = agent.addManualDevice(
                    name: manualName,
                    directEndpoint: manualEndpoint)
                manualName = ""
                manualEndpoint = ""
                agentStatus = "Device manual ditambah; "
                    + "mengetes Langsung…"
                agentBusy = true
                Task {
                    agentStatus = await agent
                        .testDirectConnection(deviceId: id)
                    await agent.refreshDevices()
                    agentBusy = false
                }
            } label: {
                Label("Tambah + Tes Langsung",
                      systemImage: "plus.circle")
            }
            .disabled(agentBusy
                      || manualEndpoint.trimmingCharacters(
                            in: .whitespaces).isEmpty)
            Text("Device manual tetap tampil di picker "
                 + "target walau relay/VPS tidak ada. "
                 + "Mode bawaannya Otomatis; jalurnya "
                 + "Langsung saja sampai device itu "
                 + "terlihat di relay.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 4)
    }

    private var agentRelayCommands: String {
        """
        export MJR_RELAY_TOKEN=TOKEN_DARI_APP
        python3 backend/agent_relay.py
        # bind bawaan 127.0.0.1:8793 — taruh TLS/tunnel
        # di depannya, jangan ekspos HTTP polos.
        # Relay/VPS OPSIONAL bila memakai mode Langsung.
        """
    }

    private var agentMacCommands: String {
        """
        export MJR_AGENT_TOKEN=TOKEN_DARI_APP
        python3 desktop/mjr_agent.py --init \\
          --relay wss://relay.example.com/agent \\
          --name "MacBook"
        python3 desktop/mjr_agent.py
        """
    }

    private var agentWindowsCommands: String {
        """
        $env:MJR_AGENT_TOKEN="TOKEN_DARI_APP"
        py desktop\\mjr_agent.py --init `
          --relay wss://relay.example.com/agent `
          --name "PC Windows"
        py desktop\\mjr_agent.py
        """
    }

    private var agentDirectNote: String {
        """
        Mode Langsung (tanpa VPS): jalankan server
        langsung agent di desktop (port bawaan 8794,
        token yang sama), lalu isi endpoint langsung
        device itu di atas dengan IP LAN/Tailscale
        desktop, mis. 192.168.1.10 atau 100.x.y.z.
        Tetap jalan walau VPS/relay mati atau expired.
        Hanya LAN/Tailscale: jangan port-forward port
        agent ke internet publik tanpa TLS.
        """
    }

    @ViewBuilder
    private func agentPairingBlock(
        title: String, commands: String,
        note: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.subheadline.bold())
            Text(commands)
                .font(.caption.monospaced())
                .textSelection(.enabled)
                .frame(maxWidth: .infinity,
                       alignment: .leading)
                .padding(10)
                .background(
                    Color.secondary.opacity(0.12),
                    in: RoundedRectangle(cornerRadius: 10))
            Button {
                macCopy(commands)
                agentStatus = "Perintah \(title) disalin. "
                    + "Ganti TOKEN_DARI_APP dengan token "
                    + "pairing kamu."
            } label: {
                Label("Salin perintah",
                      systemImage: "doc.on.doc")
            }
            Text(note)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 4)
    }

    // MARK: About

    private var aboutSection: some View {
        Section("Tentang") {
            LabeledContent(
                "MJR Files",
                value: MacUpdateManager.shared.currentVersion
                    + (MacUpdateManager.shared
                        .currentBuild.isEmpty
                       ? "" : " ("
                           + MacUpdateManager.shared
                               .currentBuild + ")"))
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

// Kontrol koneksi satu device Agent: mode
// Relay/Langsung/Otomatis, endpoint langsung, salin URL,
// tes per jalur. Padanan AgentConnectionControls iOS.
struct MacAgentConnectionControls: View {
    let deviceId: String
    @ObservedObject var agent = AgentDesktopStore.shared
    @State private var directText: String = ""
    @State private var busy = false
    @State private var result: String = ""

    private var modeBinding: Binding<AgentConnectionMode> {
        Binding(
            get: { agent.mode(for: deviceId) },
            set: { newMode in
                agent.setMode(newMode, for: deviceId)
                result = "Mode device ini: "
                    + "\(newMode.label)."
            })
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Picker("Mode koneksi", selection: modeBinding) {
                ForEach(AgentConnectionMode.allCases) { mode in
                    Text(mode.label).tag(mode)
                }
            }
            .pickerStyle(.segmented)
            TextField("Endpoint langsung, mis. 192.168.1.10 "
                      + "atau 100.x.y.z (Tailscale)",
                      text: $directText)
                .font(.body.monospaced())
            Text("Tanpa port = 8794, tanpa skema = http://. "
                 + "Hanya LAN/Tailscale — jangan "
                 + "port-forward port agent ke internet "
                 + "publik tanpa TLS.")
                .font(.caption)
                .foregroundStyle(.secondary)
            HStack(spacing: 8) {
                Button("Simpan endpoint") {
                    saveDirect()
                    result = directText.isEmpty
                        ? "Endpoint langsung dikosongkan."
                        : "Endpoint langsung tersimpan: "
                            + directText
                }
                Button("Salin URL") {
                    let value = AgentDesktopStore
                        .normalizedDirectEndpoint(directText)
                    if value.isEmpty {
                        result = "Endpoint langsung "
                            + "masih kosong."
                    } else {
                        NSPasteboard.general
                            .clearContents()
                        NSPasteboard.general.setString(
                            value, forType: .string)
                        result = "URL langsung disalin: "
                            + value
                    }
                }
                .disabled(directText.isEmpty)
            }
            HStack(spacing: 8) {
                Button("Tes Langsung") {
                    saveDirect()
                    busy = true
                    Task {
                        result = await agent
                            .testDirectConnection(
                                deviceId: deviceId)
                        busy = false
                    }
                }
                .disabled(busy)
                Button("Tes Relay") {
                    busy = true
                    Task {
                        result = await agent
                            .testRelayConnection()
                        busy = false
                    }
                }
                .disabled(busy)
                Button("Tes keduanya") {
                    saveDirect()
                    busy = true
                    Task {
                        result = await agent
                            .testBothConnections(
                                deviceId: deviceId)
                        busy = false
                    }
                }
                .disabled(busy)
                if busy {
                    ProgressView().controlSize(.small)
                }
            }
            if !result.isEmpty {
                Text(result)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }
        }
        .onAppear {
            directText = agent.directEndpoint(for: deviceId)
        }
    }

    private func saveDirect() {
        agent.setDirectEndpoint(directText, for: deviceId)
        directText = agent.directEndpoint(for: deviceId)
    }
}

// MARK: - Saved key (keys_v1, format sama dengan iOS)
//
// SavedKey/generateEd25519Key iOS tinggal di
// FeatureViews.swift yang tidak ikut target Mac, jadi
// padanannya di sini dengan nama berprefix Mac supaya
// tidak bentrok bila file itu suatu saat ikut. Format
// Codable + kunci UserDefaults keys_v1 identik.

struct MacSavedKey: Identifiable, Codable {
    var id = UUID().uuidString
    var name: String
    var pem: String
    var publicKey: String = ""

    var fingerprint: String {
        let parts = publicKey.split(separator: " ")
        guard parts.count >= 2,
              let blob = Data(base64Encoded: String(parts[1]))
        else { return "SHA256:—" }
        let hash = SHA256.hash(data: blob)
        let b64 = Data(hash).base64EncodedString()
            .replacingOccurrences(of: "=", with: "")
        return "SHA256:\(b64)"
    }
}

private func macSSHString(_ data: Data) -> Data {
    var out = Data()
    var length = UInt32(data.count).bigEndian
    withUnsafeBytes(of: &length) {
        out.append(contentsOf: $0)
    }
    out.append(data)
    return out
}

func macGenerateEd25519Key(name: String) -> MacSavedKey {
    let key = Curve25519.Signing.PrivateKey()
    let pub = key.publicKey.rawRepresentation
    let seed = key.rawRepresentation
    var blob = Data()
    blob.append(macSSHString(Data("ssh-ed25519".utf8)))
    blob.append(macSSHString(pub))
    let publicLine =
        "ssh-ed25519 \(blob.base64EncodedString()) \(name)"

    var privateSection = Data()
    let check = UInt32.random(in: 0...UInt32.max)
    var checkBE = check.bigEndian
    withUnsafeBytes(of: &checkBE) {
        privateSection.append(contentsOf: $0)
    }
    withUnsafeBytes(of: &checkBE) {
        privateSection.append(contentsOf: $0)
    }
    privateSection.append(
        macSSHString(Data("ssh-ed25519".utf8)))
    privateSection.append(macSSHString(pub))
    privateSection.append(macSSHString(seed + pub))
    privateSection.append(macSSHString(Data(name.utf8)))
    var pad: UInt8 = 1
    while privateSection.count % 8 != 0 {
        privateSection.append(pad)
        pad += 1
    }

    var body = Data("openssh-key-v1\0".utf8)
    body.append(macSSHString(Data("none".utf8)))
    body.append(macSSHString(Data("none".utf8)))
    body.append(macSSHString(Data()))
    var one = UInt32(1).bigEndian
    withUnsafeBytes(of: &one) {
        body.append(contentsOf: $0)
    }
    body.append(macSSHString(blob))
    body.append(macSSHString(privateSection))

    let b64 = body.base64EncodedString()
    var lines: [String] = []
    var index = b64.startIndex
    while index < b64.endIndex {
        let next = b64.index(index, offsetBy: 70,
                             limitedBy: b64.endIndex)
            ?? b64.endIndex
        lines.append(String(b64[index..<next]))
        index = next
    }
    let pem = "-----BEGIN OPENSSH PRIVATE KEY-----\n"
        + lines.joined(separator: "\n")
        + "\n-----END OPENSSH PRIVATE KEY-----\n"
    return MacSavedKey(name: name, pem: pem,
                       publicKey: publicLine)
}

// MARK: - Wake-on-LAN (UDP broadcast port 9)

enum MacWakeOnLAN {
    static func parseMAC(_ raw: String) -> [UInt8]? {
        let cleaned = raw.trimmingCharacters(
            in: .whitespaces)
            .replacingOccurrences(of: "-", with: ":")
        let parts = cleaned.split(separator: ":")
        guard parts.count == 6 else { return nil }
        var bytes: [UInt8] = []
        for part in parts {
            guard part.count == 2,
                  let value = UInt8(part, radix: 16)
            else { return nil }
            bytes.append(value)
        }
        return bytes
    }

    static func send(mac raw: String) throws {
        guard let mac = parseMAC(raw) else {
            throw RemoteError.message(
                "MAC address tidak valid: pakai format "
                + "AA:BB:CC:DD:EE:FF")
        }
        var packet = [UInt8](repeating: 0xFF, count: 6)
        for _ in 0..<16 { packet.append(contentsOf: mac) }
        let fd = socket(AF_INET, SOCK_DGRAM, 0)
        guard fd >= 0 else {
            throw RemoteError.message(
                "Gagal membuat socket UDP untuk WOL.")
        }
        defer { close(fd) }
        var broadcast: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_BROADCAST,
                   &broadcast,
                   socklen_t(MemoryLayout<Int32>.size))
        var addr = sockaddr_in()
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = UInt16(9).bigEndian
        addr.sin_addr.s_addr = inet_addr("255.255.255.255")
        let sent = packet.withUnsafeBytes { buffer in
            withUnsafePointer(to: &addr) { pointer in
                pointer.withMemoryRebound(
                    to: sockaddr.self, capacity: 1) {
                    sendto(fd, buffer.baseAddress,
                           buffer.count, 0, $0,
                           socklen_t(MemoryLayout<
                               sockaddr_in>.size))
                }
            }
        }
        guard sent == packet.count else {
            throw RemoteError.message(
                "Magic packet gagal terkirim "
                + "(errno \(errno)). Perangkat harus "
                + "satu LAN dengan Mac ini.")
        }
    }
}

// MARK: - Editor server (semua ProfileType)

struct MacServerEditorView: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var appState: MacAppState
    @Environment(\.dismiss) var dismiss
    var profile: HostProfile?

    @State private var draft: HostProfile
    @State private var pairCode = ""
    @State private var error: String?
    @State private var busy = false
    @State private var testing = false
    @State private var testResult: String?
    // 0 Password, 1 Private Key (pola iOS).
    @State private var authMode: Int
    @State private var savedKeys: [MacSavedKey] = []
    @State private var selectedKeyId: String
    @State private var newKeyName: String = ""
    @State private var generatedPublicKey: String = ""
    @State private var showKeyImporter = false
    @State private var wakeMessage: String?
    @State private var wakeFailed = false
    @State private var tofuPrompt: FtpCertTofuError?

    init(profile: HostProfile?) {
        self.profile = profile
        let initial = profile
            ?? HostProfile(name: "VPS", type: .vps)
        _draft = State(initialValue: initial)
        _authMode = State(
            initialValue: initial.privateKey
                .trimmingCharacters(
                    in: .whitespacesAndNewlines).isEmpty
                ? 0 : 1)
        _selectedKeyId = State(
            initialValue: initial.privateKeyId ?? "")
    }

    private var isExistingProfile: Bool {
        store.profiles.contains { $0.id == draft.id }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(profile == nil ? "Server Baru" : "Edit Server")
                .font(.title3.weight(.semibold))
                .padding([.horizontal, .top], 18)
            Form {
                Section("Jenis") {
                    Picker("Jenis", selection: $draft.type) {
                        Text("Backend API").tag(ProfileType.api)
                        Text("SFTP").tag(ProfileType.sftp)
                        Text("VPS").tag(ProfileType.vps)
                        Text("cPanel").tag(ProfileType.cpanel)
                        Text("DirectAdmin")
                            .tag(ProfileType.directadmin)
                        Text("Plesk").tag(ProfileType.plesk)
                        Text("FTP / FTPS").tag(ProfileType.ftp)
                        Text("WebDAV").tag(ProfileType.webdav)
                        Text("S3-compatible (R2 dll)")
                            .tag(ProfileType.s3)
                        Text("Cloudflare")
                            .tag(ProfileType.cloudflare)
                    }
                    TextField("Nama", text: $draft.name)
                }
                if draft.isPanel {
                    panelSection
                } else if draft.isApi {
                    apiSection
                } else {
                    sshSections
                }
                if let error {
                    Text(error)
                        .foregroundStyle(.red)
                        .font(.callout)
                        .textSelection(.enabled)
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
                .disabled(testing || busy)
                Spacer()
                Button(busy ? "Menyimpan…" : "Simpan") {
                    save()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(busy || testing)
            }
            .padding(18)
        }
        .frame(width: 640, height: 760)
        .onAppear { loadSavedKeys() }
        .onChange(of: selectedKeyId) { _, keyId in
            if let key = savedKeys.first(
                    where: { $0.id == keyId }) {
                draft.privateKey = key.pem
                draft.privateKeyId = key.id
                draft.privateKeyName = key.name
            }
        }
        .onChange(of: draft.privateKey) { _, pem in
            // PEM diedit manual sesudah memilih saved key:
            // kaitannya putus (pola iOS).
            if let key = savedKeys.first(
                    where: { $0.id == selectedKeyId }),
               pem.trimmingCharacters(
                   in: .whitespacesAndNewlines)
                   != key.pem.trimmingCharacters(
                       in: .whitespacesAndNewlines) {
                selectedKeyId = ""
                draft.privateKeyId = nil
                draft.privateKeyName = nil
            }
        }
        .fileImporter(
            isPresented: $showKeyImporter,
            allowedContentTypes: [.item],
            allowsMultipleSelection: false
        ) { result in
            importKeyFile(result)
        }
        .alert(
            tofuPrompt?.pinMismatch == true
                ? "Sertifikat FTPS berubah"
                : "Sertifikat FTPS tidak terpercaya",
            isPresented: Binding(
                get: { tofuPrompt != nil },
                set: { if !$0 { tofuPrompt = nil } })
        ) {
            Button("Batal", role: .cancel) { tofuPrompt = nil }
            Button("Percaya & simpan pin") {
                if let prompt = tofuPrompt {
                    draft.ftpCertPin = prompt.fingerprint
                    // Profile lama: pin langsung disimpan
                    // supaya browse SFTP ikut memakainya;
                    // profile baru ikut tersimpan saat
                    // Simpan.
                    if isExistingProfile {
                        store.upsert(draft)
                    }
                }
                tofuPrompt = nil
                testConnection()
            }
        } message: {
            if let prompt = tofuPrompt {
                let msg: String = prompt.reason
                    + "\n\nSubjek: " + prompt.subject
                    + "\nSHA-256:\n" + prompt.fingerprint
                    + "\n\nPercaya sertifikat ini dan "
                    + "simpan pin-nya di profile "
                    + "\(draft.name)?"
                Text(msg)
            }
        }
    }

    // MARK: Backend API

    private var apiSection: some View {
        Section("Backend API") {
            TextField("Alamat", text: $draft.apiBase)
                .font(.body.monospaced())
            TextField("Kode pairing 6 digit", text: $pairCode)
            if !draft.apiToken.isEmpty {
                Label("Sudah terhubung",
                      systemImage: "checkmark.circle")
                    .foregroundStyle(.green)
            }
            Text("Isi kode pairing lalu Simpan untuk "
                 + "menghubungkan; token hasil pairing "
                 + "disimpan di Keychain bersama profile.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    // MARK: Panel (cPanel/DirectAdmin/Plesk/FTP/WebDAV/
    // S3/Cloudflare) — field sama dengan iOS.

    private struct PanelFieldSpec: Identifiable {
        let key: String
        let label: String
        var secure: Bool = false
        var id: String { key }
    }

    private var panelFields: [PanelFieldSpec] {
        switch draft.type {
        case .cpanel:
            return [
                PanelFieldSpec(
                    key: "host",
                    label: "Domain hosting (contoh.com)"),
                PanelFieldSpec(key: "user",
                               label: "Username cPanel"),
                PanelFieldSpec(key: "apiToken",
                               label: "API Token cPanel",
                               secure: true),
                PanelFieldSpec(key: "port",
                               label: "Port (2083)"),
            ]
        case .directadmin:
            return [
                PanelFieldSpec(key: "host",
                               label: "Host DirectAdmin"),
                PanelFieldSpec(key: "user",
                               label: "Username"),
                PanelFieldSpec(
                    key: "password",
                    label: "Login Key / Password",
                    secure: true),
                PanelFieldSpec(key: "port",
                               label: "Port (2222)"),
            ]
        case .plesk:
            return [
                PanelFieldSpec(key: "host",
                               label: "Host Plesk"),
                PanelFieldSpec(key: "apiToken",
                               label: "API Key Plesk",
                               secure: true),
                PanelFieldSpec(key: "port",
                               label: "Port (8443)"),
            ]
        case .ftp:
            return [
                PanelFieldSpec(key: "host",
                               label: "Host FTP"),
                PanelFieldSpec(key: "user",
                               label: "Username"),
                PanelFieldSpec(key: "password",
                               label: "Password",
                               secure: true),
                PanelFieldSpec(
                    key: "port",
                    label: "Port (21 biasa/eksplisit "
                        + "· 990 implisit)"),
                PanelFieldSpec(key: "path",
                               label: "Folder awal"),
            ]
        case .webdav:
            return [
                PanelFieldSpec(key: "apiBase",
                               label: "URL WebDAV"),
                PanelFieldSpec(key: "user",
                               label: "Username"),
                PanelFieldSpec(key: "password",
                               label: "Password",
                               secure: true),
                PanelFieldSpec(key: "path",
                               label: "Folder awal"),
            ]
        case .s3:
            return [
                PanelFieldSpec(
                    key: "host",
                    label: "Endpoint S3 (https://…)"),
                PanelFieldSpec(
                    key: "apiBase",
                    label: "Region (auto / us-east-1)"),
                PanelFieldSpec(key: "user",
                               label: "Access Key ID"),
                PanelFieldSpec(key: "apiToken",
                               label: "Secret Access Key",
                               secure: true),
                PanelFieldSpec(
                    key: "path",
                    label: "Bucket awal (kosong = daftar)"),
            ]
        case .cloudflare:
            return [
                PanelFieldSpec(
                    key: "apiToken",
                    label: "API Token Cloudflare",
                    secure: true),
            ]
        default:
            return []
        }
    }

    private var panelNote: String {
        switch draft.type {
        case .cpanel:
            return "Token dibuat di cPanel → Manage API "
                + "Tokens. Disimpan di Keychain, tidak "
                + "ditampilkan ulang/dilog."
        case .directadmin:
            return "Pakai Login Key DirectAdmin (lebih "
                + "aman dari password akun). Disimpan "
                + "di Keychain."
        case .plesk:
            return "API key dibuat di Plesk → Tools & "
                + "Settings → API Keys. Disimpan di "
                + "Keychain."
        case .ftp:
            return "FTP biasa port 21 tanpa enkripsi. "
                + "FTPS eksplisit: AUTH TLS port 21. "
                + "FTPS implisit: TLS sejak connect, "
                + "port 990. Mode eksplisit tidak pernah "
                + "turun diam-diam ke plain. Tes "
                + "Koneksi dan browse file jalan dari "
                + "Mac (bagian SFTP); sertifikat "
                + "self-signed diminta konfirmasi pin "
                + "TOFU dulu."
        case .webdav:
            return "URL WebDAV penuh, mis. "
                + "https://contoh.com/remote.php/dav/"
                + "files/user. Password di Keychain. "
                + "Tes Koneksi dan browse file jalan "
                + "dari Mac (bagian SFTP)."
        case .s3:
            return "Endpoint mis. https://<account>"
                + ".r2.cloudflarestorage.com (R2), "
                + "https://s3.<region>.amazonaws.com "
                + "(AWS), atau MinIO/B2. Region R2 = "
                + "auto. Secret di Keychain. Tes "
                + "Koneksi dan browse bucket/file jalan "
                + "dari Mac (bagian SFTP)."
        case .cloudflare:
            return "API Token dari Cloudflare → My "
                + "Profile → API Tokens. Beri izin "
                + "sesuai menu yang mau dipakai. Token "
                + "disimpan di Keychain, tidak dilog."
        default:
            return ""
        }
    }

    private func panelBinding(
        _ key: String) -> Binding<String> {
        switch key {
        case "host": return $draft.host
        case "user": return $draft.user
        case "password": return $draft.password
        case "apiToken": return $draft.apiToken
        case "apiBase": return $draft.apiBase
        case "path": return $draft.path
        case "port":
            return Binding(
                get: { String(draft.port) },
                set: {
                    draft.port = Int(
                        $0.filter { $0.isNumber }) ?? 0
                })
        default: return $draft.name
        }
    }

    private var panelSection: some View {
        Section(panelSectionTitle) {
            if draft.type == .ftp {
                Picker("Mode koneksi", selection: Binding(
                    get: { draft.resolvedFtpMode },
                    set: { mode in
                        draft.ftpMode = mode
                        if [21, 990, 22, 0]
                            .contains(draft.port) {
                            draft.port = mode == "implicit"
                                ? 990 : 21
                        }
                    })) {
                    Text("FTP biasa").tag("plain")
                    Text("FTPS eksplisit (AUTH TLS)")
                        .tag("explicit")
                    Text("FTPS implisit").tag("implicit")
                }
                if draft.resolvedFtpMode != "plain" {
                    Picker("Proteksi data (PROT)",
                           selection: Binding(
                            get: { draft.resolvedFtpProt },
                            set: { draft.ftpProt = $0 })) {
                        Text("PROT P — data TLS "
                             + "(disarankan)").tag("P")
                        Text("PROT C — data polos")
                            .tag("C")
                    }
                    if draft.resolvedFtpProt == "C" {
                        Text("PROT C: login tetap TLS, "
                             + "tapi isi file lewat data "
                             + "channel TIDAK terenkripsi.")
                            .font(.caption)
                            .foregroundStyle(.red)
                    }
                    if let pin = draft.ftpCertPin,
                       !pin.isEmpty {
                        HStack {
                            Text("Pin sertifikat TOFU: "
                                 + String(pin.prefix(16))
                                 + "…")
                                .font(.caption.monospaced())
                            Spacer()
                            Button("Hapus pin",
                                   role: .destructive) {
                                draft.ftpCertPin = nil
                            }
                        }
                    }
                }
            }
            ForEach(panelFields) { field in
                if field.secure {
                    SecureField(field.label,
                                text: panelBinding(field.key))
                } else {
                    TextField(field.label,
                              text: panelBinding(field.key))
                        .font(field.key == "host"
                              || field.key == "apiBase"
                              ? .body.monospaced() : .body)
                }
            }
            Text(panelNote)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private var panelSectionTitle: String {
        switch draft.type {
        case .cpanel: return "Hosting cPanel"
        case .directadmin: return "DirectAdmin"
        case .plesk: return "Plesk"
        case .ftp: return "FTP / FTPS"
        case .webdav: return "WebDAV"
        case .s3: return "S3-compatible"
        case .cloudflare: return "Cloudflare"
        default: return "Panel"
        }
    }

    // MARK: SSH / SFTP / VPS

    private func optionalStringBinding(
        get: @escaping () -> String?,
        set: @escaping (String?) -> Void
    ) -> Binding<String> {
        Binding(get: { get() ?? "" },
                set: { set($0.isEmpty ? nil : $0) })
    }

    private var sshCandidates: [HostProfile] {
        store.profiles.filter {
            $0.isSSH && $0.id != draft.id
        }
    }

    private func bastionCandidates(
        currentId: String?) -> [HostProfile] {
        sshCandidates.filter { candidate in
            candidate.id == currentId
                || !bastionWouldCycle(
                    profileId: draft.id,
                    candidateId: candidate.id,
                    profiles: store.profiles)
        }
    }

    @ViewBuilder
    private var sshSections: some View {
        Section("SSH") {
            TextField("Host", text: $draft.host)
                .font(.body.monospaced())
            TextField("Port", text: Binding(
                get: { String(draft.port) },
                set: {
                    draft.port = Int(
                        $0.filter { $0.isNumber }) ?? 22
                }))
            TextField("User", text: $draft.user)
        }
        Section("Authentication") {
            Picker("", selection: $authMode) {
                Text("Password").tag(0)
                Text("Private Key").tag(1)
            }
            .pickerStyle(.segmented)
            if authMode == 0 {
                SecureField("Password",
                            text: $draft.password)
                Text("Mode Password: private key "
                     + "dikosongkan saat disimpan supaya "
                     + "auth benar-benar memakai password.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                Picker("Saved Key",
                       selection: $selectedKeyId) {
                    Text("Manual (editor PEM di bawah)")
                        .tag("")
                    ForEach(savedKeys) { key in
                        Text(key.name).tag(key.id)
                    }
                    if !selectedKeyId.isEmpty,
                       !savedKeys.contains(where: {
                           $0.id == selectedKeyId }) {
                        Text(draft.privateKeyName
                             ?? "Key tersimpan (tidak ada "
                                + "di daftar)")
                            .tag(selectedKeyId)
                    }
                }
                VStack(alignment: .leading, spacing: 6) {
                    Text("Private Key (PEM/OpenSSH)")
                        .font(.callout)
                    TextEditor(text: $draft.privateKey)
                        .font(.caption.monospaced())
                        .frame(height: 120)
                        .border(Color.secondary.opacity(0.3))
                }
                HStack(spacing: 8) {
                    TextField("Nama key baru",
                              text: $newKeyName)
                    Button("Generate Ed25519") {
                        generateKey()
                    }
                    Button("Impor File PEM…") {
                        showKeyImporter = true
                    }
                }
                if !generatedPublicKey.isEmpty {
                    Text("Public key (pasang ke "
                         + "~/.ssh/authorized_keys server):")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(generatedPublicKey)
                        .font(.caption.monospaced())
                        .textSelection(.enabled)
                    Button("Salin Public Key") {
                        NSPasteboard.general
                            .clearContents()
                        NSPasteboard.general.setString(
                            generatedPublicKey,
                            forType: .string)
                    }
                }
                if !savedKeys.isEmpty {
                    ForEach(savedKeys) { key in
                        HStack {
                            VStack(alignment: .leading,
                                   spacing: 2) {
                                Text(key.name)
                                Text(key.fingerprint)
                                    .font(.caption
                                        .monospaced())
                                    .foregroundStyle(
                                        .secondary)
                            }
                            Spacer()
                            if !key.publicKey.isEmpty {
                                Button("Salin Public") {
                                    NSPasteboard.general
                                        .clearContents()
                                    NSPasteboard.general
                                        .setString(
                                            key.publicKey,
                                            forType: .string)
                                }
                            }
                            Button(role: .destructive) {
                                savedKeys.removeAll {
                                    $0.id == key.id
                                }
                                saveSavedKeys()
                                if selectedKeyId == key.id {
                                    selectedKeyId = ""
                                    draft.privateKeyId = nil
                                    draft.privateKeyName = nil
                                }
                            } label: {
                                Image(systemName: "trash")
                            }
                            .help("Hapus saved key")
                        }
                    }
                }
            }
        }
        Section("SFTP") {
            TextField("SFTP Default DIR", text: $draft.path)
                .font(.body.monospaced())
            Text("Folder awal saat SFTP server ini dibuka.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        Section("Advanced") {
            Toggle("Enable Metrics", isOn: Binding(
                get: { draft.metricsEnabled },
                set: { draft.enableMetrics = $0 }))
            Toggle("Enable Container", isOn: Binding(
                get: { draft.containerEnabled },
                set: { draft.enableContainer = $0 }))
            Picker("Container Type", selection: Binding(
                get: { draft.resolvedContainerType },
                set: { draft.containerType = $0 })) {
                Text("Docker").tag("docker")
                Text("Podman").tag("podman")
            }
            .disabled(!draft.containerEnabled)
            Picker("Group", selection: optionalStringBinding(
                get: { draft.groupId },
                set: { draft.groupId = $0 })) {
                Text("Tanpa Group").tag("")
                ForEach(store.groups) { group in
                    Text(group.name).tag(group.id)
                }
                if let groupId = draft.groupId,
                   !groupId.isEmpty,
                   !store.groups.contains(where: {
                       $0.id == groupId }) {
                    Text("Group tidak ditemukan")
                        .tag(groupId)
                }
            }
            Picker("Proxy", selection: Binding(
                get: { draft.resolvedProxyType },
                set: { draft.proxyType = $0 })) {
                Text("Tanpa Proxy").tag("none")
                Text("SOCKS5").tag("socks5")
                Text("HTTP CONNECT").tag("http")
            }
            if draft.resolvedProxyType != "none" {
                TextField("Proxy Host",
                          text: optionalStringBinding(
                            get: { draft.proxyHost },
                            set: { draft.proxyHost = $0 }))
                    .font(.body.monospaced())
                TextField(draft.resolvedProxyType
                          == "socks5"
                          ? "Proxy Port (kosong = 1080)"
                          : "Proxy Port (kosong = 8080)",
                          text: Binding(
                            get: {
                                draft.proxyPort
                                    .map(String.init) ?? ""
                            },
                            set: {
                                let digits = $0.filter {
                                    $0.isNumber
                                }
                                draft.proxyPort =
                                    digits.isEmpty
                                    ? nil : Int(digits)
                            }))
                TextField("Proxy User (boleh kosong)",
                          text: optionalStringBinding(
                            get: { draft.proxyUser },
                            set: { draft.proxyUser = $0 }))
                SecureField("Proxy Password",
                            text: Binding(
                                get: {
                                    draft.proxyPassword ?? ""
                                },
                                set: {
                                    draft.proxyPassword =
                                        $0.isEmpty ? nil : $0
                                }))
                Text("Proxy hanya untuk koneksi langsung "
                     + "pertama: ke bastion terluar bila "
                     + "memakai bastion, atau ke server "
                     + "ini langsung. Password proxy "
                     + "disimpan di Keychain bersama "
                     + "kredensial server.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        Section("Bastion / Jump") {
            Picker("Bastion (Jump Host)",
                   selection: optionalStringBinding(
                    get: { draft.bastionId },
                    set: { draft.bastionId = $0 })) {
                Text("Tanpa Bastion (langsung)").tag("")
                ForEach(bastionCandidates(
                        currentId: draft.bastionId)) {
                    candidate in
                    Text("\(candidate.name) · "
                         + "\(candidate.host):"
                         + "\(candidate.port)")
                        .tag(candidate.id)
                }
            }
            Text("Server ini disambung lewat bastion "
                 + "terpilih (direct-tcpip). Pilihan yang "
                 + "membentuk siklus tidak ditampilkan "
                 + "dan ditolak saat simpan.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        Section("Failover") {
            TextField("Host backup (boleh kosong)",
                      text: optionalStringBinding(
                        get: { draft.failoverHost },
                        set: { draft.failoverHost = $0 }))
                .font(.body.monospaced())
            TextField("Port backup (kosong = 22)",
                      text: Binding(
                        get: {
                            draft.failoverPort
                                .map(String.init) ?? ""
                        },
                        set: {
                            let digits = $0.filter {
                                $0.isNumber
                            }
                            draft.failoverPort =
                                digits.isEmpty
                                ? nil : Int(digits)
                        }))
            Picker("Bastion failover",
                   selection: optionalStringBinding(
                    get: { draft.failoverBastionId },
                    set: { draft.failoverBastionId = $0 })) {
                Text("Tanpa Bastion (langsung)").tag("")
                ForEach(bastionCandidates(
                        currentId: draft.failoverBastionId)) {
                    candidate in
                    Text("\(candidate.name) · "
                         + "\(candidate.host):"
                         + "\(candidate.port)")
                        .tag(candidate.id)
                }
            }
            Text("Failover dicoba sekali hanya bila jalur "
                 + "utama gagal karena network/timeout/"
                 + "channel — bukan auth/host key. "
                 + "Kosongkan host dan bastion failover "
                 + "untuk mematikan.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        Section("Wake-on-LAN") {
            HStack(spacing: 8) {
                TextField("MAC Address (AA:BB:CC:DD:EE:FF)",
                          text: optionalStringBinding(
                            get: { draft.wolMAC },
                            set: { draft.wolMAC = $0 }))
                    .font(.body.monospaced())
                Button("Wake") { wake() }
                    .disabled((draft.wolMAC ?? "")
                        .trimmingCharacters(
                            in: .whitespaces).isEmpty)
            }
            if let wakeMessage {
                Text(wakeMessage)
                    .font(.caption)
                    .foregroundStyle(wakeFailed
                                     ? .red : .green)
            }
            Text("Magic packet UDP broadcast port 9. "
                 + "Perangkat harus satu LAN dengan Mac "
                 + "ini dan WOL aktif di BIOS/OS-nya.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        Section("Opening Shell / Startup Script") {
            Toggle("tmux auto-attach di Terminal",
                   isOn: Binding(
                    get: { draft.tmuxAttachEnabled },
                    set: { draft.tmuxAttach = $0 }))
            VStack(alignment: .leading, spacing: 6) {
                Text("Startup script (dijalankan sekali "
                     + "setiap Terminal dibuka)")
                    .font(.callout)
                TextEditor(text: optionalStringBinding(
                    get: { draft.startupScript },
                    set: { draft.startupScript = $0 }))
                    .font(.caption.monospaced())
                    .frame(height: 90)
                    .border(Color.secondary.opacity(0.3))
            }
            Text("tmux auto-attach menyambung sesi tmux "
                 + "persisten bernama mjr di server. Ini "
                 + "bukan Mosh: tetap TCP/SSH dan butuh "
                 + "tmux di server. Bila keduanya aktif, "
                 + "attach dikirim dulu lalu startup "
                 + "script berjalan di dalam tmux.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    // MARK: Saved keys

    private func loadSavedKeys() {
        if let data = UserDefaults.standard.data(
                forKey: "keys_v1"),
           let decoded = try? JSONDecoder().decode(
               [MacSavedKey].self, from: data) {
            savedKeys = decoded
        }
    }

    private func saveSavedKeys() {
        if let data = try? JSONEncoder()
            .encode(savedKeys) {
            UserDefaults.standard.set(data,
                                      forKey: "keys_v1")
        }
    }

    private func generateKey() {
        let name = newKeyName.trimmingCharacters(
            in: .whitespaces).isEmpty
            ? "key" : newKeyName.trimmingCharacters(
                in: .whitespaces)
        let key = macGenerateEd25519Key(name: name)
        savedKeys.append(key)
        saveSavedKeys()
        selectedKeyId = key.id
        draft.privateKey = key.pem
        draft.privateKeyId = key.id
        draft.privateKeyName = key.name
        generatedPublicKey = key.publicKey
        newKeyName = ""
        error = nil
    }

    private func importKeyFile(
        _ result: Result<[URL], Error>) {
        switch result {
        case .success(let urls):
            guard let url = urls.first else { return }
            let scoped = url.startAccessingSecurityScopedResource()
            defer {
                if scoped {
                    url.stopAccessingSecurityScopedResource()
                }
            }
            do {
                let pem = try String(contentsOf: url,
                                     encoding: .utf8)
                guard pem.contains("PRIVATE KEY") else {
                    error = "File \(url.lastPathComponent) "
                        + "tidak berisi private key PEM."
                    return
                }
                let name = newKeyName.trimmingCharacters(
                    in: .whitespaces).isEmpty
                    ? url.deletingPathExtension()
                        .lastPathComponent
                    : newKeyName.trimmingCharacters(
                        in: .whitespaces)
                let key = MacSavedKey(name: name, pem: pem)
                savedKeys.append(key)
                saveSavedKeys()
                selectedKeyId = key.id
                draft.privateKey = key.pem
                draft.privateKeyId = key.id
                draft.privateKeyName = key.name
                newKeyName = ""
                error = nil
            } catch {
                self.error = "Gagal membaca file key: "
                    + error.localizedDescription
            }
        case .failure(let failure):
            error = failure.localizedDescription
        }
    }

    private func wake() {
        let mac = (draft.wolMAC ?? "")
            .trimmingCharacters(in: .whitespaces)
        do {
            try MacWakeOnLAN.send(mac: mac)
            wakeMessage = "Magic packet terkirim ke "
                + "\(mac) (UDP broadcast port 9)."
            wakeFailed = false
        } catch {
            wakeMessage = error.localizedDescription
            wakeFailed = true
        }
    }

    // MARK: Validasi + normalisasi (pola iOS)

    private func sshValidationError() -> String? {
        if draft.name.trimmingCharacters(
                in: .whitespaces).isEmpty {
            return "Nama server kosong"
        }
        if draft.host.trimmingCharacters(
                in: .whitespaces).isEmpty {
            return "Host kosong"
        }
        if draft.user.trimmingCharacters(
                in: .whitespaces).isEmpty {
            return "User kosong"
        }
        if !(1...65535).contains(draft.port) {
            return "Port harus 1–65535"
        }
        if let failoverPort = draft.failoverPort,
           !(1...65535).contains(failoverPort) {
            return "Port backup harus 1–65535"
        }
        if let bastionId = draft.bastionId,
           !bastionId.isEmpty {
            if bastionId == draft.id {
                return "Server tidak bisa jadi bastion "
                    + "untuk dirinya sendiri"
            }
            if bastionWouldCycle(
                    profileId: draft.id,
                    candidateId: bastionId,
                    profiles: store.profiles) {
                return "Bastion terpilih membentuk "
                    + "siklus rantai jump"
            }
        }
        if let failoverBastionId = draft.failoverBastionId,
           !failoverBastionId.isEmpty {
            if failoverBastionId == draft.id {
                return "Server tidak bisa jadi bastion "
                    + "failover untuk dirinya sendiri"
            }
            if bastionWouldCycle(
                    profileId: draft.id,
                    candidateId: failoverBastionId,
                    profiles: store.profiles) {
                return "Bastion failover terpilih "
                    + "membentuk siklus rantai jump"
            }
        }
        if let mac = draft.wolMAC,
           !mac.trimmingCharacters(
               in: .whitespaces).isEmpty,
           MacWakeOnLAN.parseMAC(mac) == nil {
            return "MAC address WOL tidak valid: pakai "
                + "format AA:BB:CC:DD:EE:FF"
        }
        if draft.resolvedProxyType != "none" {
            if (draft.proxyHost ?? "")
                .trimmingCharacters(
                    in: .whitespaces).isEmpty {
                return "Proxy dipilih tetapi Proxy "
                    + "Host kosong"
            }
            if let proxyPort = draft.proxyPort,
               !(1...65535).contains(proxyPort) {
                return "Proxy Port harus 1–65535"
            }
            if draft.resolvedProxyType == "socks5",
               (draft.proxyUser ?? "").utf8.count > 255
                   || (draft.proxyPassword ?? "")
                       .utf8.count > 255 {
                return "User/password proxy SOCKS5 "
                    + "maksimal 255 byte"
            }
        }
        if authMode == 1,
           draft.privateKey.trimmingCharacters(
               in: .whitespacesAndNewlines).isEmpty {
            return "Mode Private Key dipilih tetapi "
                + "PEM kosong"
        }
        return nil
    }

    private func panelValidationError() -> String? {
        if draft.name.trimmingCharacters(
                in: .whitespaces).isEmpty {
            return "Nama server kosong"
        }
        func empty(_ value: String) -> Bool {
            value.trimmingCharacters(
                in: .whitespaces).isEmpty
        }
        switch draft.type {
        case .cpanel:
            if empty(draft.host) {
                return "Domain hosting kosong"
            }
            if empty(draft.user) {
                return "Username cPanel kosong"
            }
            if empty(draft.apiToken) {
                return "API Token cPanel kosong"
            }
        case .directadmin:
            if empty(draft.host) {
                return "Host DirectAdmin kosong"
            }
            if empty(draft.user) {
                return "Username kosong"
            }
            if empty(draft.password) {
                return "Login Key / Password kosong"
            }
        case .plesk:
            if empty(draft.host) {
                return "Host Plesk kosong"
            }
            if empty(draft.apiToken) {
                return "API Key Plesk kosong"
            }
        case .ftp:
            if empty(draft.host) { return "Host FTP kosong" }
            if empty(draft.user) {
                return "Username FTP kosong"
            }
        case .webdav:
            if empty(draft.apiBase) {
                return "URL WebDAV kosong"
            }
            if URL(string: draft.apiBase
                    .trimmingCharacters(
                        in: .whitespaces))?.host == nil {
                return "URL WebDAV tidak valid"
            }
        case .s3:
            if empty(draft.host) {
                return "Endpoint S3 kosong"
            }
            if empty(draft.user) {
                return "Access Key ID kosong"
            }
            if empty(draft.apiToken) {
                return "Secret Access Key kosong"
            }
        case .cloudflare:
            if empty(draft.apiToken) {
                return "API Token Cloudflare kosong"
            }
        default:
            break
        }
        if draft.port < 0 || draft.port > 65535 {
            return "Port harus 0–65535"
        }
        return nil
    }

    private func normalizeSSHDraft() {
        func clean(_ value: String?) -> String? {
            let trimmed = (value ?? "")
                .trimmingCharacters(in: .whitespaces)
            return trimmed.isEmpty ? nil : trimmed
        }
        draft.host = draft.host.trimmingCharacters(
            in: .whitespaces)
        draft.user = draft.user.trimmingCharacters(
            in: .whitespaces)
        draft.name = draft.name.trimmingCharacters(
            in: .whitespaces)
        draft.bastionId = clean(draft.bastionId)
        draft.failoverHost = clean(draft.failoverHost)
        draft.failoverBastionId =
            clean(draft.failoverBastionId)
        draft.wolMAC = clean(draft.wolMAC)
        draft.groupId = clean(draft.groupId)
        draft.proxyType = draft.resolvedProxyType
        draft.proxyHost = clean(draft.proxyHost)
        draft.proxyUser = clean(draft.proxyUser)
        if (draft.proxyPassword ?? "").isEmpty {
            draft.proxyPassword = nil
        }
        if (draft.startupScript ?? "")
            .trimmingCharacters(
                in: .whitespacesAndNewlines).isEmpty {
            draft.startupScript = nil
        }
        draft.containerType = draft.resolvedContainerType
        // Agent forwarding belum didukung library;
        // jangan simpan seolah aktif (pola iOS).
        draft.agentForwarding = nil
        if authMode == 0 {
            draft.privateKey = ""
            draft.privateKeyId = nil
            draft.privateKeyName = nil
            selectedKeyId = ""
        } else if let key = savedKeys.first(
                    where: { $0.id == selectedKeyId }),
                  draft.privateKey.trimmingCharacters(
                      in: .whitespacesAndNewlines)
                      == key.pem.trimmingCharacters(
                          in: .whitespacesAndNewlines) {
            draft.privateKeyId = key.id
            draft.privateKeyName = key.name
        } else if selectedKeyId.isEmpty {
            draft.privateKeyId = nil
            draft.privateKeyName = nil
        }
        if draft.path.trimmingCharacters(
                in: .whitespaces).isEmpty {
            draft.path = "/"
        }
    }

    private func normalizedPanelDraft() -> HostProfile {
        var probe = draft
        probe.name = probe.name.trimmingCharacters(
            in: .whitespaces)
        probe.host = probe.host.trimmingCharacters(
            in: .whitespaces)
        probe.user = probe.user.trimmingCharacters(
            in: .whitespaces)
        if probe.port == 22 || probe.port <= 0 {
            switch probe.type {
            case .cpanel: probe.port = 2083
            case .directadmin: probe.port = 2222
            case .plesk: probe.port = 8443
            case .ftp:
                probe.port = probe.resolvedFtpMode
                    == "implicit" ? 990 : 21
            default: break
            }
        }
        if probe.type == .s3
            && (probe.apiBase.contains("mjr-dev")
                || probe.apiBase.isEmpty) {
            probe.apiBase = "auto"
        }
        if probe.type == .webdav && probe.path == "/" {
            probe.path = ""
        }
        if probe.type == .ftp {
            probe.ftpMode = probe.resolvedFtpMode
            probe.ftpProt = probe.resolvedFtpProt
        }
        return probe
    }

    // MARK: Simpan + tes

    private func save() {
        error = nil
        if draft.isSSH {
            if let validation = sshValidationError() {
                error = validation
                return
            }
            normalizeSSHDraft()
        } else if draft.isPanel {
            if let validation = panelValidationError() {
                error = validation
                return
            }
            draft = normalizedPanelDraft()
        } else if draft.isApi {
            if draft.name.trimmingCharacters(
                    in: .whitespaces).isEmpty {
                error = "Nama server kosong"
                return
            }
            if draft.apiBase.trimmingCharacters(
                    in: .whitespaces).isEmpty {
                error = "Alamat backend kosong"
                return
            }
        }
        busy = true
        Task {
            do {
                if draft.isApi && !pairCode.isEmpty {
                    draft.apiToken = try await Remote.pair(
                        base: draft.apiBase, code: pairCode)
                }
                store.upsert(draft)
                appState.selectedProfileId = draft.id
                busy = false
                dismiss()
            } catch {
                self.error = error.localizedDescription
                busy = false
            }
        }
    }

    private func testConnection() {
        error = nil
        testResult = nil
        if draft.isSSH {
            if let validation = sshValidationError() {
                error = validation
                return
            }
            var probe = draft
            // Tes memakai auth sesuai mode terpilih
            // tanpa mengubah draft tersimpan.
            if authMode == 0 { probe.privateKey = "" }
            testing = true
            Task {
                do {
                    let remote = Remote(profile: probe)
                    let captured = try await remote
                        .runCaptured(
                            "echo MJR_OK; hostname; "
                            + "uname -sr")
                    await remote.close()
                    testing = false
                    testResult = captured.output
                        .contains("MJR_OK")
                        ? "Koneksi OK:\n" + captured.output
                        : "Terhubung, output tidak "
                            + "dikenal:\n" + captured.output
                } catch {
                    testing = false
                    testResult = "Gagal: "
                        + error.localizedDescription
                }
            }
            return
        }
        if draft.isApi {
            let base = draft.apiBase.trimmingCharacters(
                in: .whitespaces)
            guard let url = URL(string: base),
                  url.host != nil else {
                error = "Alamat backend tidak valid"
                return
            }
            testing = true
            Task {
                do {
                    var request = URLRequest(url: url)
                    request.timeoutInterval = 15
                    let (_, response) = try await URLSession
                        .shared.data(for: request)
                    testing = false
                    if let http = response
                        as? HTTPURLResponse {
                        testResult = "Backend menjawab "
                            + "HTTP \(http.statusCode) di "
                            + "\(base). Pairing tetap lewat "
                            + "kode 6 digit saat Simpan."
                    } else {
                        testResult = "Backend menjawab, "
                            + "respons tidak dikenal."
                    }
                } catch {
                    testing = false
                    testResult = "Gagal: "
                        + error.localizedDescription
                }
            }
            return
        }
        // Panel
        if let validation = panelValidationError() {
            error = validation
            return
        }
        let probe = normalizedPanelDraft()
        testing = true
        Task {
            do {
                switch probe.type {
                case .cpanel:
                    testResult = try await CPanelClient(
                        profile: probe).testConnection()
                case .directadmin:
                    testResult = try await DirectAdminClient(
                        profile: probe).testConnection()
                case .plesk:
                    testResult = try await PleskClient(
                        profile: probe).testConnection()
                case .cloudflare:
                    testResult = try await CloudflareClient(
                        profile: probe).testConnection()
                case .ftp, .webdav, .s3:
                    // Backend MacPanelsBackend: FTP/FTPS
                    // socket+TLS, WebDAV PROPFIND, S3
                    // SigV4 list bucket/prefix.
                    testResult = try await panelTestConnection(probe)
                default:
                    testResult = "OK"
                }
            } catch let tofu as FtpCertTofuError {
                // Sertifikat FTPS belum dipercaya: minta
                // konfirmasi pin TOFU, jangan diam-diam
                // menerima.
                tofuPrompt = tofu
            } catch {
                self.error = error.localizedDescription
            }
            testing = false
        }
    }
}
