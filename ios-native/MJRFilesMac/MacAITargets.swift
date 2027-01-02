import SwiftUI
import Foundation
import Citadel
import NIOCore
import Darwin

// MARK: - Target AI Chat Mac (Lane 1)
//
// Target run_script chat Mac, semantik mengikuti iOS
// (AIChatViews AISession.localTarget + AgentDesktop):
// - server          : profil server terpilih (SSH/API/panel)
// - none            : Tanpa Target (Chat Saja)
// - localMac        : shell Mac ini sendiri (/bin/zsh -lc)
// - agent(deviceId) : MJR Agent Desktop (Relay/Langsung/
//                     Otomatis per device, shell per chat)
// Nilai simpan mengikuti iOS ("none", "agent:<deviceId>",
// server = "server"); lokal Mac memakai "local-mac"
// (BUKAN "native": di iOS "native" = Local Native HP,
// label + mesinnya beda, jangan dicampur).
// Pilihan persisten per chat: chat Mac saat ini tunggal,
// jadi disimpan di UserDefaults mac_ai_target_v1 +
// mac_ai_agent_shell_v1 dan ikut tersimpan di riwayat
// chat (MacAIChat Persisted). Bila multi-chat datang,
// pindahkan kunci ini per id chat — bentuk nilainya
// sudah sama dengan localTarget iOS.
// Ganti target tidak pernah mengalihkan perintah yang
// sudah terlanjur jalan/di-retry: kartu tool + checkpoint
// menyimpan target asalnya sendiri (MacAIChat).

enum MacAITarget: Equatable {
    case server
    case none
    case localMac
    case agent(deviceId: String)

    var storageValue: String {
        switch self {
        case .server: return "server"
        case .none: return "none"
        case .localMac: return "local-mac"
        case .agent(let deviceId): return "agent:\(deviceId)"
        }
    }

    // Nilai tidak dikenal (mis. "native" dari iOS) = nil:
    // pemanggil wajib meminta user memilih lagi, tidak
    // boleh diam-diam dianggap server.
    init?(storageValue: String?) {
        guard let storageValue, !storageValue.isEmpty
        else { self = .server; return }
        switch storageValue {
        case "server": self = .server
        case "none": self = .none
        case "local-mac": self = .localMac
        default:
            guard let deviceId = aiAgentDeviceId(storageValue)
            else { return nil }
            self = .agent(deviceId: deviceId)
        }
    }

    var isNoTarget: Bool { self == .none }
    var agentDeviceId: String? {
        if case .agent(let deviceId) = self { return deviceId }
        return nil
    }
    var systemImage: String {
        switch self {
        case .server: return "server.rack"
        case .none: return "text.bubble"
        case .localMac: return "laptopcomputer"
        case .agent: return "desktopcomputer"
        }
    }
}

enum MacAITargetStore {
    private static let defaults = UserDefaults.standard
    static let targetKey = "mac_ai_target_v1"
    static let agentShellKey = "mac_ai_agent_shell_v1"

    static var target: MacAITarget {
        get {
            MacAITarget(
                storageValue: defaults.string(forKey: targetKey))
                ?? .server
        }
        set {
            defaults.set(newValue.storageValue, forKey: targetKey)
            // Pilihan terakhir untuk chat baru, kunci sama
            // iOS (ai_last_target_choice_v1). "local-mac"
            // tidak dikenal iOS dan di sana diperlakukan
            // sebagai target lama yang wajib dipilih ulang
            // — jujur, tidak dialihkan diam-diam.
            AIStore.lastTargetChoice = newValue.storageValue
        }
    }
    static var agentShell: String? {
        get { defaults.string(forKey: agentShellKey) }
        set {
            if let newValue, !newValue.isEmpty {
                defaults.set(newValue, forKey: agentShellKey)
            } else {
                defaults.removeObject(forKey: agentShellKey)
            }
        }
    }
}

// Hasil satu run_script streaming, apa pun targetnya.
struct MacRunResult {
    var output: String
    var exitCode: Int?
    var environment: String
    var killed: Bool = false
    var timedOut: Bool = false

    // Teks kartu tool + salinan ke model: output + marker
    // [exit N] persis format iOS/Mac lama.
    var displayText: String {
        var text = output
        if killed {
            text += (text.isEmpty ? "" : "\n")
                + "[dihentikan user]"
        }
        if timedOut {
            text += (text.isEmpty ? "" : "\n") + "[timeout]"
        }
        if let exitCode {
            text += (text.isEmpty ? "" : "\n")
                + "[exit \(exitCode)]"
        } else if !killed && !timedOut {
            text += (text.isEmpty ? "" : "\n")
                + "[exit tidak diketahui]"
        }
        return text
    }
}

// Cap output seperti iOS: tampilan/kartu maks 512.000
// karakter (cap yang sama dengan AgentDesktopStore.run),
// salinan ke model dipotong head+tail sebesar
// AIStore.toolOutputLimit (default 4.000, kunci iOS).
enum MacOutputCap {
    static let liveLimit = 512_000

    static func append(_ chunk: String, to text: inout String,
                       truncated: inout Bool) {
        guard !chunk.isEmpty else { return }
        if text.count >= liveLimit {
            truncated = true
            return
        }
        let room = liveLimit - text.count
        if chunk.count > room {
            text += String(chunk.prefix(room))
            truncated = true
        } else {
            text += chunk
        }
    }

    static func finish(_ text: String, truncated: Bool)
        -> String {
        truncated
            ? text + "\n[output dipotong di \(liveLimit) "
                + "karakter untuk tampilan; pakai "
                + "head/tail/grep untuk bagian lain]"
            : text
    }

    // Sama seperti aiHeadTailTruncate iOS.
    static func headTail(_ text: String, limit: Int) -> String {
        guard limit > 0, text.count > limit else { return text }
        let marker = "\n[output dipotong: \(limit) dari "
            + "\(text.count) karakter, pakai head/tail/grep "
            + "untuk bagian lain]\n"
        let keep = max(0, limit - marker.count)
        let headCount = keep * 2 / 3
        let tailCount = keep - headCount
        return String(text.prefix(headCount)) + marker
            + String(text.suffix(tailCount))
    }
}

// Dekode UTF-8 streaming: chunk SSH/pipe bisa memotong
// karakter multibyte di tengah; sisa byte ditahan sampai
// chunk berikutnya, bukan jadi karakter pengganti.
struct MacUTF8StreamDecoder {
    private var pending: [UInt8] = []

    mutating func decode(_ bytes: [UInt8]) -> String {
        pending += bytes
        var valid = pending.count
        // Mundur maks 3 byte mencari awal sekuens terakhir
        // yang belum lengkap.
        var i = pending.count - 1
        var scanned = 0
        while i >= 0 && scanned < 4 {
            let byte = pending[i]
            if byte < 0x80 { break }
            if byte >= 0xC0 {
                let needed = byte >= 0xF0 ? 4
                    : byte >= 0xE0 ? 3 : 2
                if pending.count - i < needed { valid = i }
                break
            }
            i -= 1
            scanned += 1
        }
        let ready = Array(pending[..<valid])
        pending = Array(pending[valid...])
        return String(decoding: ready, as: UTF8.self)
    }

    mutating func flush() -> String {
        let rest = pending
        pending = []
        return rest.isEmpty
            ? "" : String(decoding: rest, as: UTF8.self)
    }
}

// Kotak flag lintas-task (watchdog timeout + Stop).
final class MacRunControl: @unchecked Sendable {
    private let lock = NSLock()
    private var _cancelled = false
    private var _timedOut = false
    private var _finished = false
    var cancelled: Bool {
        lock.lock(); defer { lock.unlock() }; return _cancelled
    }
    var timedOut: Bool {
        lock.lock(); defer { lock.unlock() }; return _timedOut
    }
    var finished: Bool {
        lock.lock(); defer { lock.unlock() }; return _finished
    }
    func markCancelled() {
        lock.lock(); _cancelled = true; lock.unlock()
    }
    func markTimedOut() {
        lock.lock(); _timedOut = true; lock.unlock()
    }
    func markFinished() {
        lock.lock(); _finished = true; lock.unlock()
    }
}

// MARK: - Streaming run_script: server SSH/API
//
// Bukti API Citadel (project.yml: from 0.12.1):
// - Di source repo ini yang terbukti dipakai hanya
//   client.executeCommand(_:mergeStreams:) -> ByteBuffer
//   (Remote.runCaptured) dan client.withPTY { inbound,
//   outbound } dengan chunk .stdout/.stderr (Terminal iOS).
// - README upstream Citadel mendokumentasikan
//   client.executeCommandStream("...") ->
//   AsyncThrowingStream dengan event .stdout(ByteBuffer) /
//   .stderr(ByteBuffer); API ini sudah terdokumentasi
//   sejak era 0.11 (sebelum 0.12.1). Yang dipakai di sini
//   HANYA bentuk satu argumen persis contoh README itu —
//   parameter lain (inShell/mergeStreams/maxResponseSize)
//   tidak diasumsikan ada di versi ter-resolve.
// Exit code tetap dari marker "[exit N]" wrapper yang
// sama persis dengan Remote.runCaptured (subshell +
// 2>&1), jadi urutan stdout/stderr dan semantik exit
// identik jalur lama; bedanya chunk tampil live.
// Stop/timeout = tutup koneksi SSH (Remote.close):
// channel exec ikut mati, perintah remote menerima
// putus koneksi (bukan sinyal terjamin — sama seperti
// menutup terminal; proses yang mengabaikan SIGHUP bisa
// tetap hidup di server, itu dinyatakan apa adanya).
// Profil API: /api/exec backend tidak streaming; output
// tampil sekali di akhir dan labelnya bilang begitu.

enum MacSSHStreamRunner {
    static func run(profile: HostProfile, script: String,
                    timeout: TimeInterval = 300,
                    onChunk: @escaping @MainActor (String) -> Void)
        async throws -> MacRunResult {
        let remote = Remote(profile: profile)
        if profile.isApi {
            let captured = try await remote
                .execRemoteCaptured(script, timeout: timeout)
            await remote.close()
            if !captured.output.isEmpty {
                await onChunk(captured.output)
            }
            return MacRunResult(
                output: captured.output,
                exitCode: captured.exitCode,
                environment: profile.name
                    + " · API (output di akhir, tanpa streaming)")
        }
        let wrapped = "( " + script + "\n) 2>&1; ec=$?; "
            + "echo \"[exit $ec]\""
        let control = MacRunControl()
        let watchdog = Task.detached {
            try? await Task.sleep(
                nanoseconds: UInt64(timeout * 1_000_000_000))
            if !control.finished && !control.cancelled {
                control.markTimedOut()
                await remote.close()
            }
        }
        defer {
            control.markFinished()
            watchdog.cancel()
        }
        var output = ""
        var truncated = false
        var decoder = MacUTF8StreamDecoder()
        do {
            try await withTaskCancellationHandler {
                let client = try await remote.connectSSH()
                let stream = try await client
                    .executeCommandStream(wrapped)
                for try await event in stream {
                    let buffer: ByteBuffer
                    switch event {
                    case .stdout(let b), .stderr(let b):
                        buffer = b
                    }
                    let text = decoder.decode(
                        [UInt8](buffer.readableBytesView))
                    if !text.isEmpty {
                        MacOutputCap.append(
                            text, to: &output,
                            truncated: &truncated)
                        await onChunk(text)
                    }
                }
            } onCancel: {
                control.markCancelled()
                Task.detached { await remote.close() }
            }
        } catch {
            await remote.close()
            if control.cancelled || Task.isCancelled {
                throw CancellationError()
            }
            if control.timedOut {
                let parsed = Remote.parseCapturedOutput(output)
                return MacRunResult(
                    output: MacOutputCap.finish(
                        parsed.output, truncated: truncated),
                    exitCode: parsed.exitCode,
                    environment: profile.name,
                    timedOut: true)
            }
            // Stream putus di tengah (mis. shell mati
            // sebelum marker): chunk yang sudah tampil
            // tidak dibuang; exit tidak dikarang.
            if !output.isEmpty {
                let parsed = Remote.parseCapturedOutput(output)
                var text = MacOutputCap.finish(
                    parsed.output, truncated: truncated)
                if parsed.exitCode == nil {
                    text += "\n[stream SSH berakhir: "
                        + remote.friendlyError(error) + "]"
                }
                return MacRunResult(
                    output: text, exitCode: parsed.exitCode,
                    environment: profile.name)
            }
            throw RemoteError.message(
                remote.friendlyError(error))
        }
        await remote.close()
        if control.cancelled || Task.isCancelled {
            throw CancellationError()
        }
        let tail = decoder.flush()
        if !tail.isEmpty {
            MacOutputCap.append(tail, to: &output,
                                truncated: &truncated)
            await onChunk(tail)
        }
        let parsed = Remote.parseCapturedOutput(output)
        return MacRunResult(
            output: MacOutputCap.finish(
                parsed.output, truncated: truncated),
            exitCode: parsed.exitCode,
            environment: profile.name,
            timedOut: control.timedOut)
    }
}

// MARK: - Streaming run_script: Local Mac
//
// /bin/zsh -lc <script>, cwd home user, stdin tertutup,
// stdout/stderr pipe terpisah di-stream per chunk.
// Jalan sebagai user yang menjalankan app (tanpa sandbox
// di build ini, lihat project.yml): TIDAK ada elevasi —
// sudo ditolak jujur sebelum jalan (password tidak akan
// pernah diminta/dijawab AI), perintah yang butuh root
// dijalankan user sendiri di Terminal. Approval tool
// tetap berlaku persis target lain; "selalu izinkan"
// run_script ikut berlaku di sini juga, jadi label
// target di sheet approval wajib jelas (MacAIChat).
// Stop/timeout: SIGTERM ke proses zsh, 2 detik kemudian
// SIGKILL bila masih hidup. Anak proses yang sudah
// lepas dari zsh (daemon/nohup) tidak ikut mati —
// dinyatakan apa adanya, tidak diklaim bersih.

enum MacLocalRunner {
    static func run(script: String,
                    timeout: TimeInterval = 300,
                    onChunk: @escaping @MainActor (String) -> Void)
        async throws -> MacRunResult {
        if containsSudo(script) {
            throw RemoteError.message(
                "run_script Local Mac tidak menjalankan "
                + "sudo (tidak ada elevasi root dari AI "
                + "Chat). Jalankan perintah itu sendiri "
                + "di Terminal, atau ubah scriptnya "
                + "tanpa sudo.")
        }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/zsh")
        process.arguments = ["-lc", script]
        process.currentDirectoryURL =
            FileManager.default.homeDirectoryForCurrentUser
        process.standardInput = FileHandle.nullDevice
        let stdoutPipe = Pipe()
        let stderrPipe = Pipe()
        process.standardOutput = stdoutPipe
        process.standardError = stderrPipe

        let control = MacRunControl()
        let collector = MacChunkCollector(onChunk: onChunk)
        stdoutPipe.fileHandleForReading.readabilityHandler = {
            handle in
            let data = handle.availableData
            if !data.isEmpty { collector.add([UInt8](data)) }
        }
        stderrPipe.fileHandleForReading.readabilityHandler = {
            handle in
            let data = handle.availableData
            if !data.isEmpty { collector.add([UInt8](data)) }
        }
        defer {
            stdoutPipe.fileHandleForReading
                .readabilityHandler = nil
            stderrPipe.fileHandleForReading
                .readabilityHandler = nil
        }

        let watchdog = Task.detached {
            try? await Task.sleep(
                nanoseconds: UInt64(timeout * 1_000_000_000))
            if !control.finished && !control.cancelled {
                control.markTimedOut()
                Self.terminate(process)
            }
        }
        defer {
            control.markFinished()
            watchdog.cancel()
        }

        do {
            try process.run()
        } catch {
            throw RemoteError.message(
                "Tidak bisa menjalankan /bin/zsh: "
                + error.localizedDescription)
        }
        await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                // Resume tepat sekali: handler Foundation +
                // fallback polling bisa balapan.
                let once = MacOnceResume(continuation)
                process.terminationHandler = { _ in
                    once.resume()
                }
                if !process.isRunning {
                    DispatchQueue.global().asyncAfter(
                        deadline: .now() + 0.2) {
                        if !process.isRunning { once.resume() }
                    }
                }
            }
        } onCancel: {
            control.markCancelled()
            Self.terminate(process)
        }
        // Beri pipe kesempatan menguras chunk terakhir.
        try? await Task.sleep(nanoseconds: 100_000_000)
        let (output, truncated) = collector.snapshot()
        if control.cancelled || Task.isCancelled {
            throw CancellationError()
        }
        var text = MacOutputCap.finish(output,
                                       truncated: truncated)
        var exitCode: Int? = Int(process.terminationStatus)
        if process.terminationReason == .uncaughtSignal {
            text += (text.isEmpty ? "" : "\n")
                + "[berakhir oleh sinyal "
                + "\(process.terminationStatus)]"
            exitCode = nil
        }
        return MacRunResult(
            output: text, exitCode: exitCode,
            environment: "Local Mac · /bin/zsh -lc · ~",
            timedOut: control.timedOut)
    }

    private static func terminate(_ process: Process) {
        guard process.isRunning else { return }
        process.terminate()  // SIGTERM
        let pid = process.processIdentifier
        DispatchQueue.global().asyncAfter(
            deadline: .now() + 2) {
            if process.isRunning {
                kill(pid, SIGKILL)
            }
        }
    }

    // Deteksi sudo sebagai perintah (awal baris / sesudah
    // ; & | ( ), bukan kata "sudo" di tengah argumen/teks.
    // Heuristik jujur: bisa false-positive di string
    // perintah majemuk; penolakan menyebut alasannya dan
    // user bisa menjalankan manual di Terminal.
    static func containsSudo(_ script: String) -> Bool {
        let pattern = "(^|[;|&\\n(])\\s*(command\\s+|exec\\s+)?"
            + "sudo(\\s|$)"
        return script.range(
            of: pattern, options: .regularExpression) != nil
    }
}

final class MacOnceResume: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<Void, Never>?
    init(_ continuation: CheckedContinuation<Void, Never>) {
        self.continuation = continuation
    }
    func resume() {
        lock.lock()
        let pending = continuation
        continuation = nil
        lock.unlock()
        pending?.resume()
    }
}

// Pengumpul chunk pipe: readabilityHandler jalan di
// antrean Foundation, UI + hasil akhir di MainActor.
final class MacChunkCollector: @unchecked Sendable {
    private let lock = NSLock()
    private var output = ""
    private var truncated = false
    private var decoder = MacUTF8StreamDecoder()
    private let onChunk: @escaping @MainActor (String) -> Void

    init(onChunk: @escaping @MainActor (String) -> Void) {
        self.onChunk = onChunk
    }

    func add(_ bytes: [UInt8]) {
        lock.lock()
        let text = decoder.decode(bytes)
        if !text.isEmpty {
            MacOutputCap.append(text, to: &output,
                                truncated: &truncated)
        }
        lock.unlock()
        guard !text.isEmpty else { return }
        let handler = onChunk
        Task { @MainActor in handler(text) }
    }

    func snapshot() -> (String, Bool) {
        lock.lock()
        defer { lock.unlock() }
        let tail = decoder.flush()
        if !tail.isEmpty {
            MacOutputCap.append(tail, to: &output,
                                truncated: &truncated)
        }
        return (output, truncated)
    }
}

// MARK: - Streaming run_script: MJR Agent Desktop
//
// Engine bersama AgentDesktop.swift (target Mac sudah
// memuatnya, lihat project.yml): mode Relay/Langsung/
// Otomatis per device + shell per chat persis iOS.
// Urutan cek meniru runAgentCaptured iOS: konfigurasi ->
// fetch device segar -> device dikenal + online -> shell
// valid -> store.run streaming chunk (polling ±400 ms,
// cap 512.000 di engine). Stop membatalkan task; engine
// kill job remote lewat jalur pembuat job, dan
// MacAIChatModel.stop() juga memanggil killActiveJob().

@MainActor
enum MacAgentRunner {
    static func run(deviceId: String, shell: String,
                    script: String,
                    onChunk: @escaping @MainActor (String) -> Void)
        async throws -> MacRunResult {
        let store = AgentDesktopStore.shared
        guard store.configured else {
            throw RemoteError.message(
                "MJR Agent Desktop belum dikonfigurasi: "
                + "token kosong, atau belum ada endpoint "
                + "relay (VPS, opsional) maupun endpoint "
                + "langsung/device manual. Isi di "
                + "Pengaturan > MJR Agent Desktop. "
                + "Perintah tidak dialihkan ke server/"
                + "Local Mac.")
        }
        let devices = try await store.fetchDevices()
        guard let device = devices.first(
                where: { $0.id == store.resolveDeviceId(deviceId) }
                    ) ?? devices.first(
                        where: { $0.id == deviceId }) else {
            throw RemoteError.message(
                "Device Agent \(deviceId) tidak dikenal "
                + "(tidak ada di daftar relay maupun "
                + "device manual langsung). Perintah tidak "
                + "dialihkan ke device/target lain.")
        }
        guard device.online else {
            throw RemoteError.message(
                "Device \(device.name) · Agent sedang "
                + "offline (mode "
                + store.mode(for: device.id).label
                + ", terakhir \(device.lastSeenText)). "
                + "Nyalakan agent di desktop itu — mode "
                + "Langsung cukup LAN/Tailscale tanpa VPS; "
                + "perintah tidak dialihkan ke target lain.")
        }
        let chosenShell = shell.isEmpty
            ? (device.shells.first?.id ?? "") : shell
        guard !chosenShell.isEmpty else {
            throw RemoteError.message(
                "Device \(device.name) tidak melaporkan "
                + "shell apa pun; run_script tidak jalan.")
        }
        guard device.shells.isEmpty
                || device.shells.contains(
                    where: { $0.id == chosenShell }) else {
            throw RemoteError.message(
                "Shell \(chosenShell) tidak tersedia di "
                + "\(device.name) (tersedia: "
                + device.shells.map { $0.label }
                    .joined(separator: ", ")
                + "). Pilih shell lain dari picker target; "
                + "perintah tidak dijalankan di shell lain "
                + "diam-diam.")
        }
        let result = try await store.run(
            deviceId: device.id, shell: chosenShell,
            command: script, timeout: 300, onChunk: onChunk)
        let shellLabel = device.shells
            .first { $0.id == chosenShell }?.label
            ?? chosenShell
        return MacRunResult(
            output: result.output,
            exitCode: result.exitCode,
            environment: "\(device.name) · Agent · "
                + shellLabel
                + (result.pathLabel.isEmpty
                   ? "" : " · " + result.pathLabel),
            killed: result.killed,
            timedOut: result.timedOut)
    }

    // Label environment sebelum jalan (approval/header):
    // nama device + shell + jalur terakhir terbukti.
    static func environmentLabel(deviceId: String,
                                 shell: String) -> String {
        let store = AgentDesktopStore.shared
        let device = store.device(id: deviceId)
        let name = device?.name ?? deviceId
        let shellLabel = device?.shells
            .first { $0.id == shell }?.label ?? shell
        let path = store.pathLabel(for: deviceId)
        var base = shellLabel.isEmpty
            ? "\(name) · Agent"
            : "\(name) · Agent · \(shellLabel)"
        if !path.isEmpty { base += " · " + path }
        return base
    }

    // Shell efektif: pilihan tersimpan bila device masih
    // punya, selain itu shell pertama device (iOS sama).
    static func effectiveShell(deviceId: String,
                               chosen: String?) -> String {
        let device = AgentDesktopStore.shared
            .device(id: deviceId)
        if let chosen, !chosen.isEmpty {
            if let device, !device.shells.isEmpty,
               !device.shells.contains(
                    where: { $0.id == chosen }) {
                return device.shells.first?.id ?? chosen
            }
            return chosen
        }
        return device?.shells.first?.id ?? ""
    }
}

// MARK: - Picker target (header chat)
//
// Satu menu: Tanpa Target, Local Mac, device Agent
// (+ shell + mode Relay/Langsung/Otomatis untuk device
// terpilih), lalu server-server. Memilih server juga
// menggeser profil terpilih app lewat onSelectServer
// supaya kolom server + target chat tidak beda cerita.

struct MacAITargetPicker: View {
    @ObservedObject private var agent = AgentDesktopStore.shared
    var target: MacAITarget
    var agentShell: String?
    var profiles: [HostProfile]
    var selectedProfile: HostProfile?
    var disabled: Bool
    var onSelect: (MacAITarget) -> Void
    var onSelectShell: (String) -> Void
    var onSelectServer: (HostProfile) -> Void
    var onOpenAgentSettings: () -> Void

    var body: some View {
        Menu {
            Button {
                onSelect(.none)
            } label: {
                Label("Tanpa Target (Chat Saja)",
                      systemImage: target == .none
                          ? "checkmark" : "text.bubble")
            }
            Button {
                onSelect(.localMac)
            } label: {
                Label("Local Mac (zsh di Mac ini)",
                      systemImage: target == .localMac
                          ? "checkmark" : "laptopcomputer")
            }
            Divider()
            agentItems
            Divider()
            if profiles.isEmpty {
                Text("Belum ada profil server")
            }
            ForEach(profiles) { profile in
                Button {
                    onSelectServer(profile)
                } label: {
                    Label(
                        profile.name,
                        systemImage: target == .server
                            && profile.id == selectedProfile?.id
                            ? "checkmark" : "server.rack")
                }
            }
        } label: {
            Label(targetLabel, systemImage: target.systemImage)
        }
        .disabled(disabled)
        .help("Target run_script chat ini")
        .onAppear {
            Task { await agent.refreshDevices() }
        }
    }

    private var targetLabel: String {
        switch target {
        case .server:
            return selectedProfile?.name ?? "Server"
        case .none:
            return "Tanpa Target"
        case .localMac:
            return "Local Mac"
        case .agent(let deviceId):
            let name = agent.device(id: deviceId)?.name
                ?? deviceId
            return "\(name) · Agent"
        }
    }

    @ViewBuilder
    private var agentItems: some View {
        if agent.devices.isEmpty {
            Button {
                onOpenAgentSettings()
            } label: {
                Label("MJR Agent Desktop…",
                      systemImage: "desktopcomputer")
            }
            Text(agent.configured
                 ? "Belum ada device Agent (relay/manual "
                    + "langsung)"
                 : "Agent belum dikonfigurasi")
        } else {
            ForEach(agent.devices) { device in
                Button {
                    onSelect(.agent(deviceId: device.id))
                } label: {
                    Label(
                        device.name + " · Agent"
                            + (device.online
                               ? (device.pathLabel.isEmpty
                                  ? ""
                                  : " · " + device.pathLabel)
                               : " (offline)"),
                        systemImage:
                            target.agentDeviceId == device.id
                            ? "checkmark"
                            : "desktopcomputer")
                }
            }
            if let deviceId = target.agentDeviceId,
               let device = agent.device(id: deviceId) {
                if !device.shells.isEmpty {
                    Menu {
                        ForEach(device.shells) { shell in
                            Button {
                                onSelectShell(shell.id)
                            } label: {
                                Label(
                                    shell.label,
                                    systemImage:
                                        MacAgentRunner
                                            .effectiveShell(
                                                deviceId: deviceId,
                                                chosen: agentShell)
                                            == shell.id
                                        ? "checkmark" : "terminal")
                            }
                        }
                    } label: {
                        Label("Shell: " + shellLabel(device),
                              systemImage: "terminal")
                    }
                }
                Menu {
                    ForEach(AgentConnectionMode.allCases) { mode in
                        Button {
                            agent.setMode(mode, for: device.id)
                            Task {
                                await agent.refreshDevices()
                            }
                        } label: {
                            Label(
                                mode.label,
                                systemImage:
                                    agent.mode(for: device.id)
                                        == mode
                                    ? "checkmark"
                                    : "arrow.left.arrow.right")
                        }
                    }
                } label: {
                    Label("Koneksi: "
                          + agent.mode(for: device.id).label,
                          systemImage: "arrow.left.arrow.right")
                }
            }
            Button {
                onOpenAgentSettings()
            } label: {
                Label("Pengaturan Agent…",
                      systemImage: "gearshape")
            }
        }
    }

    private func shellLabel(_ device: AgentDevice) -> String {
        let shell = MacAgentRunner.effectiveShell(
            deviceId: device.id, chosen: agentShell)
        return device.shells.first { $0.id == shell }?.label
            ?? (shell.isEmpty ? "bawaan device" : shell)
    }
}
