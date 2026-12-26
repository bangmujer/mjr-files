import SwiftUI
import UIKit

// MARK: - Layar MJR Agent Desktop (v0.3.73)
//
// Settings section (dipakai menu Agent + Chat Settings),
// daftar device online/offline, terminal live per device
// (output streaming polling chunk relay, input perintah,
// pilihan shell, Kill), dan browse file device
// (list/baca/edit teks sederhana lewat API file relay).
// Agent connect OUT ke relay; tidak ada port inbound di
// Mac/Windows. Token hanya di Keychain. Akses penuh
// level user desktop: tanpa batas folder, path mana pun
// yang bisa diakses user desktop; tanpa elevasi
// root/admin otomatis. Pengaman: token, approval per
// alat di app, audit log di agent desktop.

private func agentDeviceIcon(_ device: AgentDevice) -> String {
    let os = device.os.lowercased()
    if os.contains("win") { return "pc" }
    if os.contains("darwin") || os.contains("mac") {
        return "laptopcomputer"
    }
    return "desktopcomputer"
}

private func agentOnlineDot(_ online: Bool) -> some View {
    Circle()
        .fill(online ? Color.green : Color.gray)
        .frame(width: 9, height: 9)
        .accessibilityLabel(online ? "Online" : "Offline")
}

// Section pengaturan MJR Agent Desktop. Ditaruh di dalam
// Form/List pemanggil (menu Agent, Chat Settings, dan
// Settings utama tinggal menyisipkan satu baris ini).
struct AgentDesktopSettingsSection: View {
    @ObservedObject var store = AgentDesktopStore.shared
    @State var endpointText: String = ""
    @State var tokenText: String = ""
    @State var busy = false
    @State var localStatus: String = ""

    private var relayCommands: String {
        """
        export MJR_RELAY_TOKEN=TOKEN_DARI_APP
        python3 backend/agent_relay.py
        # bind bawaan 127.0.0.1:8793 — taruh TLS/tunnel
        # di depannya, jangan ekspos HTTP polos.
        """
    }

    private var macCommands: String {
        """
        export MJR_AGENT_TOKEN=TOKEN_DARI_APP
        python3 desktop/mjr_agent.py --init \\
          --relay wss://relay.example.com/agent \\
          --name "MacBook"
        python3 desktop/mjr_agent.py
        """
    }

    private var windowsCommands: String {
        """
        $env:MJR_AGENT_TOKEN="TOKEN_DARI_APP"
        py desktop\\mjr_agent.py --init `
          --relay wss://relay.example.com/agent `
          --name "PC Windows"
        py desktop\\mjr_agent.py
        """
    }

    var body: some View {
        Section(header: MJRSectionHeader(
            title: "MJR Agent Desktop",
            systemName: "desktopcomputer",
            accent: MJRAccent.teal)) {
            Text("AI Chat dan terminal bisa menjalankan "
                 + "perintah di Mac/Windows kamu. Agent di "
                 + "desktop connect keluar (outbound) ke "
                 + "relay di VPS — tidak ada port inbound "
                 + "yang dibuka di desktop. Siapa pun yang "
                 + "memegang token app bisa menjalankan "
                 + "perintah shell di semua device online: "
                 + "perlakukan token seperti password dan "
                 + "pakai TLS/tunnel/Tailscale, jangan HTTP "
                 + "polos ke internet. Aksesnya penuh "
                 + "level user desktop — perintah dan file "
                 + "bisa ke path mana pun yang bisa diakses "
                 + "user itu, tanpa batas folder — tapi "
                 + "tanpa elevasi root/admin otomatis. "
                 + "Approval per alat di app tetap berlaku "
                 + "dan agent mencatat audit log di "
                 + "desktop.")
                .font(.footnote)
                .foregroundStyle(.secondary)
            TextField("Endpoint relay, mis. "
                      + "https://relay.example.com",
                      text: $endpointText)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .keyboardType(.URL)
            SecureField("Token (MJR_RELAY_TOKEN)",
                        text: $tokenText)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            HStack(spacing: 8) {
                Button {
                    save()
                    localStatus = "Endpoint tersimpan, "
                        + "token di Keychain."
                } label: {
                    Label("Simpan", systemImage: "key")
                }
                .buttonStyle(.bordered)
                Button {
                    save()
                    Task { await testConnection() }
                } label: {
                    Label("Tes koneksi",
                          systemImage:
                            "antenna.radiowaves.left.and.right")
                }
                .buttonStyle(.borderedProminent)
                .disabled(busy)
                if busy {
                    ProgressView().controlSize(.small)
                }
            }
            HStack(spacing: 8) {
                Button {
                    let generated = store.generateToken()
                    endpointText = store.endpoint
                    tokenText = generated
                    UIPasteboard.general.string = generated
                    localStatus = "Token baru dibuat, "
                        + "disimpan di Keychain, dan disalin. "
                        + "Pasang token yang sama di relay "
                        + "(MJR_RELAY_TOKEN) dan agent desktop "
                        + "(MJR_AGENT_TOKEN), lalu Tes "
                        + "koneksi. Token lama tidak berlaku "
                        + "lagi."
                } label: {
                    Label("Generate token",
                          systemImage: "wand.and.stars")
                }
                .buttonStyle(.bordered)
                Button {
                    let value = tokenText.isEmpty
                        ? store.token : tokenText
                    UIPasteboard.general.string = value
                    localStatus = value.isEmpty
                        ? "Token masih kosong."
                        : "Token disalin untuk pairing."
                } label: {
                    Label("Salin token",
                          systemImage: "doc.on.doc")
                }
                .buttonStyle(.bordered)
            }
            if let connected = store.connected {
                Label(connected
                      ? "Terhubung ke relay"
                      : "Belum terhubung / putus",
                      systemImage: connected
                        ? "checkmark.circle.fill"
                        : "xmark.circle.fill")
                    .font(.caption.bold())
                    .foregroundStyle(connected
                                     ? Color.green : Color.red)
            }
            if !localStatus.isEmpty {
                Text(localStatus)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if !store.status.isEmpty {
                Text(store.status)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if store.devices.isEmpty {
                Text("Belum ada device. Jalankan relay di "
                     + "VPS dan mjr_agent.py di Mac/Windows "
                     + "dengan token yang sama, lalu Tes "
                     + "koneksi.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(store.devices) { device in
                    HStack(spacing: 10) {
                        agentOnlineDot(device.online)
                        MJRPlainIcon(
                            systemName: agentDeviceIcon(device),
                            accent: MJRAccent.teal, size: 20)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(device.name + " · Agent")
                                .font(.subheadline)
                            Text(deviceStatusLine(device))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
            DisclosureGroup("Cara pairing (perintah salin)") {
                pairingBlock(
                    title: "1. Relay di VPS",
                    commands: relayCommands,
                    note: "Endpoint app adalah alamat HTTPS "
                        + "relay tanpa /agent. Token terpisah "
                        + "lebih aman: MJR_RELAY_APP_TOKEN "
                        + "untuk app dan "
                        + "MJR_RELAY_AGENT_TOKEN untuk agent; "
                        + "MJR_RELAY_TOKEN memakai satu token "
                        + "untuk keduanya.")
                pairingBlock(
                    title: "2. Agent di Mac",
                    commands: macCommands,
                    note: "Ganti relay.example.com dengan "
                        + "host relay kamu. Shell terdeteksi "
                        + "otomatis (zsh/bash/sh).")
                pairingBlock(
                    title: "3. Agent di Windows (PowerShell)",
                    commands: windowsCommands,
                    note: "Shell terdeteksi otomatis "
                        + "(PowerShell/pwsh/cmd/WSL bila ada). "
                        + "Akses penuh level user desktop: "
                        + "perintah dan file bisa ke path "
                        + "mana pun yang bisa diakses user "
                        + "itu, tanpa batas folder dan tanpa "
                        + "elevasi admin otomatis.")
            }
        }
        .onAppear {
            endpointText = store.endpoint
            tokenText = store.token
        }
    }

    private func deviceStatusLine(
        _ device: AgentDevice) -> String {
        var parts: [String] = []
        if !device.detailText.isEmpty {
            parts.append(device.detailText)
        }
        parts.append(device.online
                     ? "online"
                     : "offline · terakhir "
                        + device.lastSeenText)
        if !device.shells.isEmpty {
            parts.append(device.shells
                .map { $0.label }.joined(separator: "/"))
        }
        return parts.joined(separator: " · ")
    }

    @ViewBuilder
    private func pairingBlock(title: String,
                              commands: String,
                              note: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.subheadline.bold())
            Text(commands)
                .font(.system(.caption, design: .monospaced))
                .textSelection(.enabled)
                .frame(maxWidth: .infinity,
                       alignment: .leading)
                .padding(10)
                .background(Color(.secondarySystemBackground),
                            in: RoundedRectangle(
                                cornerRadius: 10))
            Button {
                UIPasteboard.general.string = commands
                localStatus = "Perintah \(title) disalin. "
                    + "Ganti TOKEN_DARI_APP dengan token "
                    + "pairing kamu."
            } label: {
                Label("Salin perintah",
                      systemImage: "doc.on.doc")
            }
            .buttonStyle(.bordered)
            Text(note)
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 4)
    }

    private func save() {
        store.endpoint = endpointText
        store.token = tokenText
        store.saveSettings()
        endpointText = store.endpoint
        tokenText = store.token
    }

    private func testConnection() async {
        busy = true
        await store.refreshDevices()
        busy = false
        localStatus = store.connected == true
            ? "Tes koneksi berhasil."
            : "Tes koneksi gagal — lihat status di bawah."
    }
}

// Destinasi "Agent" (Tab Menu Order): pengaturan + daftar
// device; ketuk device membuka terminal live + file.
struct AgentDesktopView: View {
    @ObservedObject var store = AgentDesktopStore.shared
    @State var refreshing = false

    var body: some View {
        List {
            AgentDesktopSettingsSection()
            Section(header: MJRSectionHeader(
                title: "Perangkat",
                systemName: "desktopcomputer",
                accent: MJRAccent.teal)) {
                if store.devices.isEmpty {
                    MJREmptyState(
                        title: "Belum ada perangkat",
                        systemName: "desktopcomputer",
                        accent: MJRAccent.teal,
                        message: "Konfigurasi relay di atas, "
                            + "jalankan mjr_agent.py di "
                            + "Mac/Windows, lalu refresh. "
                            + "Device yang pernah terdaftar "
                            + "tetap tampil offline di sini.")
                        .listRowSeparator(.hidden)
                }
                ForEach(store.devices) { device in
                    NavigationLink {
                        AgentDeviceView(deviceId: device.id)
                    } label: {
                        HStack(spacing: 12) {
                            MJRMenuRow(
                                systemName:
                                    agentDeviceIcon(device),
                                accent: MJRAccent.teal,
                                title: device.name + " · Agent",
                                subtitle: device.online
                                    ? "Online"
                                        + (device.detailText
                                               .isEmpty
                                           ? ""
                                           : " · "
                                               + device
                                                   .detailText)
                                    : "Offline · terakhir "
                                        + device.lastSeenText)
                            Spacer()
                            agentOnlineDot(device.online)
                        }
                    }
                }
            }
        }
        .navigationTitle("Agent")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    Task { await refresh() }
                } label: {
                    if refreshing {
                        ProgressView().controlSize(.small)
                    } else {
                        Image(systemName: "arrow.clockwise")
                    }
                }
                .accessibilityLabel("Refresh perangkat")
                .disabled(refreshing)
            }
        }
        .task { await refresh() }
        .refreshable { await refresh() }
    }

    private func refresh() async {
        refreshing = true
        await store.refreshDevices()
        refreshing = false
    }
}

// Terminal live + file satu device. Device dibaca segar
// dari store tiap render supaya status online/shell ikut
// refresh; device hilang dari relay = pesan jujur.
struct AgentDeviceView: View {
    let deviceId: String
    @ObservedObject var store = AgentDesktopStore.shared

    @State var shell: String = ""
    @State var command: String = ""
    @State var output: String = ""
    @State var running = false
    @State var terminalStatus: String = ""
    @State var runTask: Task<Void, Never>? = nil

    @State var filePath: String = ""
    @State var entries: [AgentFileEntry] = []
    @State var fileStatus: String = ""
    @State var browsing = false
    @State var openedPath: String = ""
    @State var openedText: String = ""
    @State var savingFile = false

    private var device: AgentDevice? {
        store.device(id: deviceId)
    }

    var body: some View {
        List {
            if let device {
                deviceSection(device)
                terminalSection(device)
                filesSection(device)
            } else {
                MJREmptyState(
                    title: "Perangkat tidak dikenal",
                    systemName: "desktopcomputer",
                    accent: MJRAccent.teal,
                    message: "Device \(deviceId) tidak ada "
                        + "di daftar relay saat ini. Refresh "
                        + "daftar perangkat; perintah tidak "
                        + "dialihkan ke device lain.")
                    .listRowSeparator(.hidden)
            }
        }
        .navigationTitle(device?.name ?? "Agent")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            if shell.isEmpty {
                shell = device?.shells.first?.id ?? ""
            }
            await store.refreshDevices()
            if shell.isEmpty
                || !(device?.shells.contains(
                        where: { $0.id == shell }) ?? false) {
                shell = device?.shells.first?.id ?? ""
            }
            if entries.isEmpty, device?.online == true {
                await browse(path: filePath)
            }
        }
    }

    @ViewBuilder
    private func deviceSection(
        _ device: AgentDevice) -> some View {
        Section(header: MJRSectionHeader(
            title: device.name + " · Agent",
            systemName: agentDeviceIcon(device),
            accent: MJRAccent.teal)) {
            HStack(spacing: 8) {
                agentOnlineDot(device.online)
                Text(device.online
                     ? "Online"
                     : "Offline · terakhir "
                        + device.lastSeenText)
                    .font(.subheadline.bold())
                Spacer()
                if !device.detailText.isEmpty {
                    Text(device.detailText)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            if !device.online {
                Text("Device offline: terminal dan file "
                     + "tidak dijalankan/dialihkan ke device "
                     + "lain. Nyalakan mjr_agent.py di "
                     + "desktop itu, lalu refresh.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                Button {
                    Task { await store.refreshDevices() }
                } label: {
                    Label("Refresh status",
                          systemImage: "arrow.clockwise")
                }
                .buttonStyle(.bordered)
            }
            Text("Akses penuh level user desktop: "
                 + "perintah dan file bisa ke path mana "
                 + "pun yang bisa diakses user itu, tanpa "
                 + "batas folder; tanpa elevasi root/admin "
                 + "otomatis. Aktivitas tercatat di audit "
                 + "log agent desktop.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private func terminalSection(
        _ device: AgentDevice) -> some View {
        Section(header: MJRSectionHeader(
            title: "Terminal",
            systemName: "terminal",
            accent: MJRAccent.darkGreen)) {
            if device.shells.isEmpty {
                Text("Device tidak melaporkan shell apa pun; "
                     + "terminal tidak bisa jalan.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            } else {
                Picker("Shell", selection: $shell) {
                    ForEach(device.shells) { entry in
                        Text(entry.label).tag(entry.id)
                    }
                }
                .disabled(running)
            }
            ScrollViewReader { proxy in
                ScrollView {
                    Text(output.isEmpty
                         ? "Output perintah tampil di sini "
                            + "secara streaming."
                         : output)
                        .font(.system(.caption,
                                      design: .monospaced))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity,
                               alignment: .leading)
                        .padding(10)
                    Color.clear
                        .frame(height: 1)
                        .id("agent-terminal-bottom")
                }
                .frame(height: 240)
                .background(Color(.secondarySystemBackground),
                            in: RoundedRectangle(
                                cornerRadius: 10))
                .onChange(of: output) { _ in
                    proxy.scrollTo("agent-terminal-bottom",
                                   anchor: .bottom)
                }
            }
            HStack(spacing: 8) {
                TextField("Perintah non-interaktif…",
                          text: $command)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .font(.system(.body,
                                  design: .monospaced))
                    .disabled(running || !device.online)
                    .onSubmit { runCommand(device) }
                if running {
                    Button(role: .destructive) {
                        killCommand()
                    } label: {
                        Label("Kill", systemImage: "stop.fill")
                    }
                    .buttonStyle(.borderedProminent)
                } else {
                    Button {
                        runCommand(device)
                    } label: {
                        Label("Jalankan",
                              systemImage: "play.fill")
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(!device.online
                              || device.shells.isEmpty
                              || command.trimmingCharacters(
                                    in: .whitespaces)
                                    .isEmpty)
                }
            }
            if running {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("Menjalankan di \(device.name)… "
                         + "Kill menghentikan job di desktop.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            if !terminalStatus.isEmpty {
                Text(terminalStatus)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if !output.isEmpty && !running {
                Button {
                    output = ""
                    terminalStatus = ""
                } label: {
                    Label("Bersihkan output",
                          systemImage: "trash")
                }
                .buttonStyle(.bordered)
            }
        }
    }

    @ViewBuilder
    private func filesSection(
        _ device: AgentDevice) -> some View {
        Section(header: MJRSectionHeader(
            title: "File di device",
            systemName: "folder",
            accent: MJRAccent.orange)) {
            HStack(spacing: 8) {
                TextField("Path apa pun (kosong = home user)",
                          text: $filePath)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .font(.system(.caption,
                                  design: .monospaced))
                    .disabled(browsing || !device.online)
                Button {
                    Task { await browse(path: filePath) }
                } label: {
                    Label("Buka", systemImage: "folder")
                }
                .buttonStyle(.bordered)
                .disabled(browsing || !device.online)
                if browsing {
                    ProgressView().controlSize(.small)
                }
            }
            Text("Tanpa batas folder: isi path absolut "
                 + "mana pun yang bisa diakses user "
                 + "desktop, mis. /Users/nama/Desktop di "
                 + "Mac atau C:\\Users\\nama\\Desktop "
                 + "di Windows. Path kosong membuka home "
                 + "user desktop.")
                .font(.footnote)
                .foregroundStyle(.secondary)
            if !fileStatus.isEmpty {
                Text(fileStatus)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            ForEach(entries) { entry in
                Button {
                    if entry.isDirectory {
                        filePath = entry.path
                        Task { await browse(path: entry.path) }
                    } else {
                        Task { await openFile(entry) }
                    }
                } label: {
                    HStack(spacing: 10) {
                        MJRPlainIcon(
                            systemName: entry.isDirectory
                                ? "folder" : "doc",
                            accent: entry.isDirectory
                                ? MJRAccent.orange
                                : MJRAccent.gray,
                            size: 18)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(entry.name)
                                .foregroundStyle(Color.primary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                            if !entry.sizeText.isEmpty {
                                Text(entry.sizeText)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        Spacer()
                        if entry.isDirectory {
                            Image(systemName: "chevron.right")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .disabled(browsing || !device.online)
            }
            if !openedPath.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text(openedPath)
                        .font(.caption.bold())
                        .lineLimit(2)
                        .truncationMode(.middle)
                    TextEditor(text: $openedText)
                        .font(.system(.caption,
                                      design: .monospaced))
                        .frame(height: 220)
                        .overlay(RoundedRectangle(
                            cornerRadius: 10)
                            .stroke(Color.primary.opacity(0.12)))
                    HStack(spacing: 8) {
                        Button {
                            Task { await saveOpenedFile() }
                        } label: {
                            Label("Simpan ke device",
                                  systemImage: "square.and.arrow.down")
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(savingFile || !device.online)
                        if savingFile {
                            ProgressView().controlSize(.small)
                        }
                        Button(role: .destructive) {
                            openedPath = ""
                            openedText = ""
                        } label: {
                            Label("Tutup", systemImage: "xmark")
                        }
                        .buttonStyle(.bordered)
                    }
                    Text("Edit teks sederhana: simpan "
                         + "menulis ulang file utuh lewat "
                         + "relay (maks ukuran file agent). "
                         + "File biner tidak dibuka editor.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private func runCommand(_ device: AgentDevice) {
        let text = command.trimmingCharacters(
            in: .whitespacesAndNewlines)
        guard !text.isEmpty, !running, device.online
        else { return }
        let chosenShell = shell.isEmpty
            ? (device.shells.first?.id ?? "") : shell
        guard !chosenShell.isEmpty else {
            terminalStatus = "Device tidak punya shell."
            return
        }
        running = true
        terminalStatus = ""
        output += (output.isEmpty ? "" : "\n")
            + "$ " + text + "\n"
        command = ""
        runTask = Task {
            do {
                let result = try await store.run(
                    deviceId: device.id, shell: chosenShell,
                    command: text, timeout: 300,
                    onChunk: { chunk in
                        output += chunk
                    })
                if result.killed {
                    terminalStatus = "Job dihentikan (kill)."
                } else if result.timedOut {
                    terminalStatus = "Job timeout di device."
                } else if let code = result.exitCode {
                    terminalStatus = "Selesai · exit \(code)."
                } else {
                    terminalStatus = "Selesai."
                }
            } catch {
                if error is CancellationError {
                    terminalStatus = "Dihentikan; kill job "
                        + "remote diminta ke relay."
                } else {
                    terminalStatus = error.localizedDescription
                }
            }
            running = false
            runTask = nil
        }
    }

    private func killCommand() {
        store.killActiveJob()
        runTask?.cancel()
    }

    private func browse(path: String) async {
        guard let device, device.online else {
            fileStatus = "Device offline; file tidak "
                + "dibaca dari device lain."
            return
        }
        browsing = true
        do {
            entries = try await store.listFiles(
                deviceId: device.id, path: path)
            fileStatus = entries.isEmpty
                ? "Folder kosong / tidak ada entri."
                : "\(entries.count) entri di "
                    + (path.isEmpty ? "home user desktop"
                                    : path)
                    + "."
        } catch {
            entries = []
            fileStatus = error.localizedDescription
        }
        browsing = false
    }

    private func openFile(_ entry: AgentFileEntry) async {
        guard let device, device.online else { return }
        browsing = true
        do {
            openedText = try await store.readFile(
                deviceId: device.id, path: entry.path)
            openedPath = entry.path
            fileStatus = "Membuka \(entry.path)."
        } catch {
            openedPath = ""
            openedText = ""
            fileStatus = error.localizedDescription
        }
        browsing = false
    }

    private func saveOpenedFile() async {
        guard let device, device.online,
              !openedPath.isEmpty else { return }
        savingFile = true
        do {
            try await store.writeFile(
                deviceId: device.id, path: openedPath,
                content: openedText)
            fileStatus = "Tersimpan ke \(device.name): "
                + openedPath
        } catch {
            fileStatus = error.localizedDescription
        }
        savingFile = false
    }
}
