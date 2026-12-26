import SwiftUI
import UIKit

// MARK: - Layar MJR Agent Desktop (v0.3.73 + Langsung)
//
// Settings section (dipakai menu Agent + Chat Settings),
// daftar device online/offline, terminal live per device
// (output streaming polling chunk, input perintah,
// pilihan shell, Kill), dan browse file device
// (list/baca/edit teks sederhana). Dua jalur ke device
// yang sama, mode per device Relay | Langsung |
// Otomatis (bawaan Otomatis: Langsung dulu, gagal baru
// Relay). VPS/relay opsional: mode Langsung bicara
// langsung ke server agent di desktop lewat LAN/
// Tailscale dan tetap jalan walau VPS expired. Device
// direct-only bisa ditambah manual (nama + endpoint)
// dan tetap tampil di picker tanpa relay. Token yang
// sama untuk kedua jalur, hanya di Keychain. Akses
// penuh level user desktop: tanpa batas folder, path
// mana pun yang bisa diakses user desktop; tanpa
// elevasi root/admin otomatis. Pengaman: token,
// approval per alat di app, audit log di agent desktop,
// dan verifikasi identitas endpoint langsung sebelum
// perintah dikirim.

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

// Status satu device apa adanya: online lewat jalur
// mana, atau offline + mode yang dipilih.
@MainActor
private func agentDeviceStatusLine(
    _ device: AgentDevice,
    store: AgentDesktopStore) -> String {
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
                 + store.mode(for: device.id).label)
    if device.manualFlag {
        parts.append("manual")
    }
    if !device.shells.isEmpty {
        parts.append(device.shells
            .map { $0.label }.joined(separator: "/"))
    }
    return parts.joined(separator: " · ")
}

// Kontrol koneksi satu device: mode Relay/Langsung/
// Otomatis, endpoint langsung (IP/host:port, port
// bawaan 8794), salin URL langsung, tes per jalur.
// Dipakai baris device di Settings dan layar device.
struct AgentConnectionControls: View {
    let deviceId: String
    @ObservedObject var store = AgentDesktopStore.shared
    @State var directText: String = ""
    @State var busy = false
    @State var result: String = ""

    private var modeBinding: Binding<AgentConnectionMode> {
        Binding(
            get: { store.mode(for: deviceId) },
            set: { newMode in
                store.setMode(newMode, for: deviceId)
                result = "Mode device ini: "
                    + "\(newMode.label). "
                    + modeNote(newMode)
            })
    }

    private func modeNote(
        _ mode: AgentConnectionMode) -> String {
        switch mode {
        case .relay:
            return "Hanya lewat relay VPS."
        case .direct:
            return "Hanya langsung ke desktop "
                + "(LAN/Tailscale), tanpa VPS."
        case .automatic:
            return "Langsung dicoba dulu bila endpoint "
                + "langsung terisi, gagal baru Relay "
                + "device yang sama."
        }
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
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .keyboardType(.URL)
                .font(.system(.caption,
                              design: .monospaced))
            Text("Tanpa port = 8794, tanpa skema = http://. "
                 + "Hanya LAN/Tailscale — jangan "
                 + "port-forward port agent ke internet "
                 + "publik tanpa TLS.")
                .font(.caption2)
                .foregroundStyle(.secondary)
            HStack(spacing: 8) {
                Button {
                    store.setDirectEndpoint(
                        directText, for: deviceId)
                    directText = store.directEndpoint(
                        for: deviceId)
                    result = directText.isEmpty
                        ? "Endpoint langsung dikosongkan."
                        : "Endpoint langsung tersimpan: "
                            + directText
                } label: {
                    Label("Simpan endpoint",
                          systemImage: "key")
                }
                .buttonStyle(.bordered)
                Button {
                    let value = AgentDesktopStore
                        .normalizedDirectEndpoint(directText)
                    UIPasteboard.general.string = value
                    result = value.isEmpty
                        ? "Endpoint langsung masih kosong."
                        : "URL langsung disalin: " + value
                } label: {
                    Label("Salin URL",
                          systemImage: "doc.on.doc")
                }
                .buttonStyle(.bordered)
                .disabled(directText.isEmpty)
            }
            HStack(spacing: 8) {
                Button {
                    saveDirect()
                    Task { await runTest(direct: true) }
                } label: {
                    Label("Tes Langsung",
                          systemImage: "wifi")
                }
                .buttonStyle(.bordered)
                .disabled(busy)
                Button {
                    Task { await runTest(direct: false) }
                } label: {
                    Label("Tes Relay",
                          systemImage:
                            "antenna.radiowaves.left.and.right")
                }
                .buttonStyle(.bordered)
                .disabled(busy)
                Button {
                    saveDirect()
                    Task { await runBoth() }
                } label: {
                    Label("Tes keduanya",
                          systemImage: "checkmark.circle")
                }
                .buttonStyle(.borderedProminent)
                .disabled(busy)
                if busy {
                    ProgressView().controlSize(.small)
                }
            }
            if !result.isEmpty {
                Text(result)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .onAppear {
            directText = store.directEndpoint(for: deviceId)
        }
    }

    private func saveDirect() {
        store.setDirectEndpoint(directText, for: deviceId)
        directText = store.directEndpoint(for: deviceId)
    }

    private func runTest(direct: Bool) async {
        busy = true
        if direct {
            result = await store.testDirectConnection(
                deviceId: deviceId)
        } else {
            result = await store.testRelayConnection()
        }
        busy = false
    }

    private func runBoth() async {
        busy = true
        result = await store.testBothConnections(
            deviceId: deviceId)
        busy = false
    }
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
    @State var manualName: String = ""
    @State var manualEndpoint: String = ""

    private var relayCommands: String {
        """
        export MJR_RELAY_TOKEN=TOKEN_DARI_APP
        python3 backend/agent_relay.py
        # bind bawaan 127.0.0.1:8793 — taruh TLS/tunnel
        # di depannya, jangan ekspos HTTP polos.
        # Relay/VPS OPSIONAL bila memakai mode Langsung.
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

    private var directNote: String {
        """
        Mode Langsung (tanpa VPS): jalankan server
        langsung agent di desktop (port bawaan 8794,
        token yang sama), lalu isi endpoint langsung
        device itu di atas dengan IP LAN/Tailscale
        desktop, mis. 192.168.1.10 atau 100.x.y.z.
        Device yang tidak ada di relay bisa ditambah
        manual (nama + endpoint) di bawah. Tetap jalan
        walau VPS/relay mati atau expired. Hanya
        LAN/Tailscale: jangan port-forward port agent
        ke internet publik tanpa TLS.
        """
    }

    var body: some View {
        Section(header: MJRSectionHeader(
            title: "MJR Agent Desktop",
            systemName: "desktopcomputer",
            accent: MJRAccent.teal)) {
            Text("AI Chat dan terminal bisa menjalankan "
                 + "perintah di Mac/Windows kamu lewat dua "
                 + "jalur ke device yang sama. Relay: agent "
                 + "di desktop connect keluar (outbound) "
                 + "ke relay di VPS, tidak ada port "
                 + "inbound di desktop. Langsung: app "
                 + "bicara langsung ke server agent di "
                 + "desktop lewat LAN/Tailscale — VPS "
                 + "tidak wajib dan mode ini tetap jalan "
                 + "walau VPS expired. Mode per device "
                 + "Relay/Langsung/Otomatis (bawaan "
                 + "Otomatis: Langsung dulu, gagal baru "
                 + "Relay device yang sama, tidak pernah "
                 + "dialihkan ke device lain). Siapa pun "
                 + "yang memegang token bisa menjalankan "
                 + "perintah shell di device: perlakukan "
                 + "token seperti password. Relay pakai "
                 + "TLS/tunnel/Tailscale, jangan HTTP "
                 + "polos ke internet; Langsung hanya "
                 + "LAN/Tailscale, jangan port-forward "
                 + "publik tanpa TLS. Aksesnya penuh "
                 + "level user desktop — perintah dan file "
                 + "bisa ke path mana pun yang bisa diakses "
                 + "user itu, tanpa batas folder — tapi "
                 + "tanpa elevasi root/admin otomatis. "
                 + "Approval per alat di app tetap berlaku "
                 + "dan agent mencatat audit log di "
                 + "desktop.")
                .font(.footnote)
                .foregroundStyle(.secondary)
            TextField("Endpoint relay VPS (opsional), mis. "
                      + "https://relay.example.com",
                      text: $endpointText)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .keyboardType(.URL)
            SecureField("Token (sama untuk Relay + Langsung)",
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
                    Task { await testRelay() }
                } label: {
                    Label("Tes Relay",
                          systemImage:
                            "antenna.radiowaves.left.and.right")
                }
                .buttonStyle(.bordered)
                .disabled(busy)
                Button {
                    save()
                    Task { await testDirectAll() }
                } label: {
                    Label("Tes Langsung", systemImage: "wifi")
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
                        + "Pasang token yang sama di agent "
                        + "desktop (MJR_AGENT_TOKEN) dan, "
                        + "bila memakai relay, di relay "
                        + "(MJR_RELAY_TOKEN), lalu Tes "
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
            pathStatusLine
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
            deviceRows
            manualAddBlock
            DisclosureGroup("Cara pairing (perintah salin)") {
                pairingBlock(
                    title: "Mode Langsung (tanpa VPS)",
                    commands: directNote,
                    note: "Endpoint langsung diisi per "
                        + "device di atas; URL-nya bisa "
                        + "disalin dari kontrol device. "
                        + "Token yang sama dengan relay.")
                pairingBlock(
                    title: "1. Relay di VPS (opsional)",
                    commands: relayCommands,
                    note: "Endpoint app adalah alamat HTTPS "
                        + "relay tanpa /agent. Token terpisah "
                        + "lebih aman: MJR_RELAY_APP_TOKEN "
                        + "untuk app dan "
                        + "MJR_RELAY_AGENT_TOKEN untuk agent; "
                        + "MJR_RELAY_TOKEN memakai satu token "
                        + "untuk keduanya. Tanpa relay pun "
                        + "mode Langsung tetap jalan.")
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

    // Status jujur per jalur: mana yang terbukti
    // terhubung, mana gagal, mana belum dites.
    @ViewBuilder
    private var pathStatusLine: some View {
        if store.relayConnected != nil
            || store.directConnected != nil {
            VStack(alignment: .leading, spacing: 2) {
                Label("Relay: "
                      + pathStateText(store.relayConnected),
                      systemImage: pathStateIcon(
                        store.relayConnected))
                    .font(.caption.bold())
                    .foregroundStyle(pathStateColor(
                        store.relayConnected))
                Label("Langsung: "
                      + pathStateText(store.directConnected),
                      systemImage: pathStateIcon(
                        store.directConnected))
                    .font(.caption.bold())
                    .foregroundStyle(pathStateColor(
                        store.directConnected))
            }
        }
    }

    private func pathStateText(_ value: Bool?) -> String {
        switch value {
        case .some(true): return "terhubung"
        case .some(false): return "gagal / putus"
        case .none: return "belum dites"
        }
    }

    private func pathStateIcon(_ value: Bool?) -> String {
        switch value {
        case .some(true): return "checkmark.circle.fill"
        case .some(false): return "xmark.circle.fill"
        case .none: return "questionmark.circle"
        }
    }

    private func pathStateColor(_ value: Bool?) -> Color {
        switch value {
        case .some(true): return Color.green
        case .some(false): return Color.red
        case .none: return Color.secondary
        }
    }

    @ViewBuilder
    private var deviceRows: some View {
        if store.devices.isEmpty {
            Text("Belum ada device. Tambah device "
                 + "langsung manual di bawah (tanpa VPS), "
                 + "atau jalankan relay di VPS dan "
                 + "mjr_agent.py di Mac/Windows dengan "
                 + "token yang sama, lalu Tes koneksi.")
                .font(.footnote)
                .foregroundStyle(.secondary)
        } else {
            ForEach(store.devices) { device in
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 10) {
                        agentOnlineDot(device.online)
                        MJRPlainIcon(
                            systemName: agentDeviceIcon(device),
                            accent: MJRAccent.teal, size: 20)
                        VStack(alignment: .leading,
                               spacing: 1) {
                            Text(device.name + " · Agent")
                                .font(.subheadline)
                            Text(agentDeviceStatusLine(
                                device, store: store))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        if device.manualFlag {
                            Button(role: .destructive) {
                                store.removeManualDevice(
                                    device.id)
                                localStatus = "Device manual "
                                    + "\(device.name) dihapus "
                                    + "dari app."
                            } label: {
                                Image(systemName: "trash")
                            }
                            .buttonStyle(.bordered)
                            .accessibilityLabel(
                                "Hapus device manual "
                                + device.name)
                        }
                    }
                    AgentConnectionControls(
                        deviceId: device.id)
                }
                .padding(.vertical, 4)
            }
        }
    }

    // Tambah device direct-only: tampil di picker walau
    // relay tidak ada/expired.
    @ViewBuilder
    private var manualAddBlock: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Tambah device langsung (tanpa relay)")
                .font(.subheadline.bold())
            TextField("Nama device, mis. MacBook",
                      text: $manualName)
                .autocorrectionDisabled()
            TextField("Endpoint langsung, mis. 192.168.1.10 "
                      + "atau 100.x.y.z",
                      text: $manualEndpoint)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .keyboardType(.URL)
                .font(.system(.caption,
                              design: .monospaced))
            Button {
                save()
                let id = store.addManualDevice(
                    name: manualName,
                    directEndpoint: manualEndpoint)
                let addedName = manualName
                manualName = ""
                manualEndpoint = ""
                localStatus = "Device manual ditambah; "
                    + "mengetes Langsung…"
                Task {
                    busy = true
                    localStatus = await store
                        .testDirectConnection(deviceId: id)
                    await store.refreshDevices()
                    busy = false
                    if addedName.isEmpty {
                        localStatus += " Nama bisa diganti "
                            + "dari device-nya sesudah "
                            + "terhubung."
                    }
                }
            } label: {
                Label("Tambah + Tes Langsung",
                      systemImage: "plus.circle")
            }
            .buttonStyle(.borderedProminent)
            .disabled(busy
                      || manualEndpoint.trimmingCharacters(
                            in: .whitespaces).isEmpty)
            Text("Device manual tersimpan di app dan "
                 + "tetap tampil di picker target walau "
                 + "relay/VPS tidak ada atau expired. "
                 + "Mode bawaannya Otomatis; karena tidak "
                 + "terdaftar di relay, jalurnya Langsung "
                 + "saja sampai device itu terlihat di "
                 + "relay.")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 4)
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

    private func testRelay() async {
        busy = true
        localStatus = await store.testRelayConnection()
        await store.refreshDevices()
        busy = false
    }

    // Tes Langsung semua device yang endpoint langsungnya
    // terisi (termasuk manual), hasil per device.
    private func testDirectAll() async {
        busy = true
        let targets = store.devices.filter {
            !store.directEndpoint(for: $0.id).isEmpty
        }
        if targets.isEmpty {
            localStatus = "Belum ada endpoint langsung: "
                + "isi endpoint langsung satu device di "
                + "bawah atau tambah device manual dulu."
            busy = false
            return
        }
        var results: [String] = []
        for device in targets {
            let result = await store.testDirectConnection(
                deviceId: device.id)
            results.append(device.name + " — " + result)
        }
        localStatus = results.joined(separator: "\n")
        busy = false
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
                        message: "Tambah device langsung "
                            + "manual di atas (tanpa VPS), "
                            + "atau konfigurasi relay dan "
                            + "jalankan mjr_agent.py di "
                            + "Mac/Windows, lalu refresh. "
                            + "Device manual/cache tetap "
                            + "tampil offline di sini walau "
                            + "relay expired.")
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
                                subtitle: agentDeviceStatusLine(
                                    device, store: store))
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
                        + "di daftar saat ini (relay maupun "
                        + "manual langsung). Refresh daftar "
                        + "perangkat; perintah tidak "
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

    @MainActor
    private func offlineDeviceText(
        _ device: AgentDevice) -> String {
        let modeLabel = store.mode(for: device.id).label
        var text = "Device offline (mode " + modeLabel + "): "
        text += "terminal dan file tidak "
        text += "dijalankan/dialihkan ke device lain. "
        text += "Nyalakan agent di desktop itu — "
        text += "mode Langsung cukup LAN/Tailscale "
        text += "tanpa VPS — lalu refresh atau "
        text += "Tes koneksi di bawah."
        return text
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
                        + (device.pathLabel.isEmpty
                           ? ""
                           : " · " + device.pathLabel)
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
                Text(offlineDeviceText(device))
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
            AgentConnectionControls(deviceId: device.id)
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
                    Text("Menjalankan di \(device.name)"
                         + (store.activePathLabel.isEmpty
                            ? ""
                            : " via "
                                + store.activePathLabel)
                         + "… Kill menghentikan job di "
                         + "desktop.")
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
                         + "jalur device ini (Langsung/"
                         + "Relay sesuai mode; maks ukuran "
                         + "file agent). File biner tidak "
                         + "dibuka editor.")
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
                let via = result.pathLabel.isEmpty
                    ? "" : " · " + result.pathLabel
                if result.killed {
                    terminalStatus = "Job dihentikan (kill)"
                        + via + "."
                } else if result.timedOut {
                    terminalStatus = "Job timeout di device"
                        + via + "."
                } else if let code = result.exitCode {
                    terminalStatus = "Selesai · exit \(code)"
                        + via + "."
                } else {
                    terminalStatus = "Selesai" + via + "."
                }
            } catch {
                if error is CancellationError {
                    terminalStatus = "Dihentikan; kill job "
                        + "remote diminta lewat jalur "
                        + "pembuat job (Langsung/Relay)."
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
            let via = store.pathLabel(for: device.id)
            fileStatus = (entries.isEmpty
                ? "Folder kosong / tidak ada entri."
                : "\(entries.count) entri di "
                    + (path.isEmpty ? "home user desktop"
                                    : path)
                    + ".")
                + (via.isEmpty ? "" : " Via " + via + ".")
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
            let via = store.pathLabel(for: device.id)
            fileStatus = "Membuka \(entry.path)."
                + (via.isEmpty ? "" : " Via " + via + ".")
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
            let via = store.pathLabel(for: device.id)
            fileStatus = "Tersimpan ke \(device.name): "
                + openedPath
                + (via.isEmpty ? "" : " · via " + via)
        } catch {
            fileStatus = error.localizedDescription
        }
        savingFile = false
    }
}
