import SwiftUI
import UIKit
import SwiftTerm

// MARK: - Mode Alpine (iSH): Alpine Linux i386 diemulasi
//
// Berdampingan dengan Native di layar Local Terminal yang sama:
// - Native: shell Darwin iOS (TrollStore unsandboxed / jailbreak /
//   Local Shell Aman), root native lewat persona/sudo.
// - Alpine: Alpine Linux i386 di dalam emulator x86 + syscall
//   translation iSH, jalan juga hasil install eSign/KSign karena
//   hidup di sandbox app. uid 0 di sini root EMULASI, bukan root
//   iOS, dan label UI menyebutnya begitu. apk jalan karena paket
//   Alpine i386 beneran; binary ARM/ELF x86_64 tidak jalan.
//
// Rootfs fakefs hasil CI (Alpine minirootfs pin + checksum resmi,
// di-fakefsify di runner) tertanam sebagai resource AlpineRootFS
// dan disalin sekali ke Documents/MJR Files/Alpine/rootfs.
// Upgrade app tidak menimpa rootfs yang sudah ada, jadi paket apk
// dan file user awet. Reset Alpine eksplisit dengan konfirmasi;
// bila kernel sudah boot di proses ini, reset berlaku sesudah app
// ditutup-dibuka lagi (marker pending), tidak menghapus fakefs
// yang sedang ter-mount. Folder Documents/MJR Files dimount
// realfs ke /mnt/mjr di dalam Alpine.

enum AlpinePaths {
    static var alpineDir: URL {
        let dir = LocalTerminalPaths.root
            .appendingPathComponent("Alpine", isDirectory: true)
        try? FileManager.default.createDirectory(
            at: dir, withIntermediateDirectories: true)
        return dir
    }
    static var rootfsDir: URL {
        alpineDir.appendingPathComponent("rootfs", isDirectory: true)
    }
    static var dataDir: URL {
        rootfsDir.appendingPathComponent("data", isDirectory: true)
    }
    static var installedMarker: URL {
        alpineDir.appendingPathComponent(".installed-version")
    }
    static var resetPendingMarker: URL {
        alpineDir.appendingPathComponent(".reset-pending")
    }
    // Versi rootfs yang tertanam di build ini. Naikkan bersama
    // MJR_ALPINE_VERSION di AlpineBridge.h bila rootfs diganti;
    // rootfs lama user tidak ditimpa otomatis.
    static let bundledRootfsVersion = "alpine-3.19.1-x86-r1"
}

final class AlpineTerminalController: NSObject, ObservableObject,
    SwiftTerm.TerminalViewDelegate {
    // Satu kernel/sesi emulasi untuk layar Local Terminal
    // DAN AI Chat target Local Alpine: AI menjalankan
    // perintah di sesi yang sama yang user lihat, bukan
    // kernel kedua (iSH hanya boot sekali per proses).
    static let shared = AlpineTerminalController()
    @Published var status = "Alpine belum dimulai."
    @Published var sessionAlive = false
    @Published var booted = false
    @Published var installing = false

    weak var view: SwiftTerm.TerminalView?
    private var pendingBytes: [UInt8] = []
    private var cols = 80
    private var rows = 24
    private var started = false
    // Semua panggilan bridge yang menyentuh state kernel
    // (boot/start session) lewat antrean serial ini; input dan
    // resize langsung karena tty_input/tty_set_winsize aman dari
    // thread UI seperti pola iSH sendiri.
    private let bridgeQueue = DispatchQueue(
        label: "com.bangmujer.mjrFiles.alpine-bridge")
    private var keepAliveReleaseWork: DispatchWorkItem?
    // Tap output untuk AI Chat: salinan byte mentah yang
    // sama dengan yang di-feed ke terminal, supaya runner
    // AI bisa menangkap hasil + marker selesai tanpa
    // membaca layar SwiftTerm. Satu run AI pada satu waktu.
    private let aiTapLock = NSLock()
    private var aiTap: (([UInt8]) -> Void)?
    private var aiRunActive = false

    var coreAvailable: Bool { mjr_alpine_core_available() }

    func feed(_ text: String) { feedBytes(Array(text.utf8)) }

    func feedBytes(_ bytes: [UInt8]) {
        aiTapLock.lock()
        let tap = aiTap
        aiTapLock.unlock()
        tap?(bytes)
        DispatchQueue.main.async {
            if let view = self.view {
                view.feed(byteArray: ArraySlice(bytes))
            } else {
                self.pendingBytes.append(contentsOf: bytes)
            }
        }
    }

    func attach(view: SwiftTerm.TerminalView) {
        self.view = view
        if !pendingBytes.isEmpty {
            view.feed(byteArray: ArraySlice(pendingBytes))
            pendingBytes = []
        }
    }

    private func setStatus(_ text: String) {
        DispatchQueue.main.async { self.status = text }
    }

    // Pasang rootfs dari bundle bila belum ada (atau reset
    // pending dari sesi app sebelumnya). Return pesan error
    // jujur bila resource tidak tertanam di build ini.
    private func ensureRootfsInstalled() -> String? {
        let fm = FileManager.default
        if fm.fileExists(atPath: AlpinePaths.resetPendingMarker.path) {
            try? fm.removeItem(at: AlpinePaths.rootfsDir)
            try? fm.removeItem(at: AlpinePaths.installedMarker)
            try? fm.removeItem(at: AlpinePaths.resetPendingMarker)
        }
        if fm.fileExists(atPath: AlpinePaths.dataDir.path),
           fm.fileExists(
               atPath: AlpinePaths.installedMarker.path) {
            return nil // rootfs user awet, tidak ditimpa upgrade
        }
        guard let bundled = Bundle.main.url(
            forResource: "AlpineRootFS", withExtension: nil) else {
            return "rootfs Alpine tidak tertanam di build ini "
                + "(resource AlpineRootFS tidak ada). Build CI "
                + "resmi menanamnya; mode Native tetap jalan."
        }
        DispatchQueue.main.async { self.installing = true }
        defer { DispatchQueue.main.async { self.installing = false } }
        let tmp = AlpinePaths.alpineDir
            .appendingPathComponent("rootfs.tmp", isDirectory: true)
        try? fm.removeItem(at: tmp)
        do {
            try fm.copyItem(at: bundled, to: tmp)
            try? fm.removeItem(at: AlpinePaths.rootfsDir)
            try fm.moveItem(at: tmp, to: AlpinePaths.rootfsDir)
            try AlpinePaths.bundledRootfsVersion.write(
                to: AlpinePaths.installedMarker,
                atomically: true, encoding: .utf8)
            return nil
        } catch {
            try? fm.removeItem(at: tmp)
            return "gagal memasang rootfs Alpine: "
                + error.localizedDescription
        }
    }

    func startIfNeeded() {
        guard !started else { return }
        started = true
        guard coreAvailable else {
            setStatus("Core Alpine (iSH) tidak tertanam di build "
                      + "ini. Build CI resmi menanamnya; mode "
                      + "Native tetap jalan.")
            feed("Alpine tidak tersedia di build ini: core iSH "
                 + "tidak tertanam.\r\n")
            return
        }
        setStatus("Memasang rootfs Alpine…")
        bridgeQueue.async {
            if let error = self.ensureRootfsInstalled() {
                self.setStatus(error)
                self.feed(error + "\r\n")
                return
            }
            self.setStatus("Boot Alpine Linux i386 (emulasi iSH)…")
            self.feed("MJR Alpine — Alpine Linux "
                      + "\(AlpinePaths.bundledRootfsVersion) i386 "
                      + "diemulasi iSH.\r\n"
                      + "Root di sini root emulasi, bukan root iOS. "
                      + "Folder bersama: /mnt/mjr = Documents/MJR "
                      + "Files.\r\n")
            var errBuf = [CChar](repeating: 0, count: 512)
            let context = Unmanaged.passUnretained(self).toOpaque()
            let bootResult = mjr_alpine_boot(
                AlpinePaths.dataDir.path,
                LocalTerminalPaths.root.path,
                { ctx, bytes, length in
                    guard let ctx, let bytes, length > 0 else { return }
                    let controller = Unmanaged<
                        AlpineTerminalController>
                        .fromOpaque(ctx).takeUnretainedValue()
                    let buffer = UnsafeBufferPointer(
                        start: UnsafeRawPointer(bytes)
                            .assumingMemoryBound(to: UInt8.self),
                        count: length)
                    controller.feedBytes(Array(buffer))
                    controller.noteActivity()
                },
                { ctx, pid, code, isInit in
                    guard let ctx else { return }
                    let controller = Unmanaged<
                        AlpineTerminalController>
                        .fromOpaque(ctx).takeUnretainedValue()
                    controller.handleExit(pid: Int(pid),
                                          code: Int(code),
                                          isInit: isInit != 0)
                },
                context, &errBuf, errBuf.count)
            guard bootResult == 0 else {
                let message = String(cString: errBuf)
                self.setStatus("Boot Alpine gagal: \(message)")
                self.feed("Boot Alpine gagal: \(message)\r\n")
                return
            }
            DispatchQueue.main.async { self.booted = true }
            self.startSession()
        }
    }

    private func startSession() {
        var errBuf = [CChar](repeating: 0, count: 512)
        let pid = mjr_alpine_start_session(
            Int32(cols), Int32(rows), &errBuf, errBuf.count)
        if pid > 0 {
            DispatchQueue.main.async { self.sessionAlive = true }
            setStatus("Alpine jalan (pid emulasi \(pid), root "
                      + "emulasi uid 0). Tes: uname -a harus "
                      + "Linux i386, apk --version harus keluar.")
        } else {
            let message = String(cString: errBuf)
            DispatchQueue.main.async { self.sessionAlive = false }
            setStatus("Sesi Alpine gagal dimulai: \(message)")
            feed("Sesi Alpine gagal dimulai: \(message)\r\n")
        }
    }

    private func handleExit(pid: Int, code: Int, isInit: Bool) {
        // Dipanggil dari exit_hook core (pids_lock dipegang):
        // hanya dispatch, tidak memanggil bridge dari sini.
        DispatchQueue.main.async {
            if isInit {
                self.sessionAlive = false
                self.status = "Init Alpine keluar (code \(code)). "
                    + "Kernel emulasi tidak bisa di-boot ulang "
                    + "dalam proses yang sama; tutup dan buka lagi "
                    + "app untuk Alpine baru. Rootfs tetap awet."
                self.feed("\r\n[init Alpine keluar — restart app "
                          + "untuk boot lagi]\r\n")
            } else {
                self.sessionAlive = false
                self.status = "Sesi Alpine berakhir (pid \(pid), "
                    + "code \(code)). Tekan Mulai Sesi untuk shell "
                    + "baru, rootfs dan paket tetap awet."
                self.feed("\r\n[sesi Alpine berakhir — Mulai Sesi "
                          + "untuk shell baru]\r\n")
            }
            self.releaseKeepAlive()
        }
    }

    func restartSession() {
        bridgeQueue.async {
            mjr_alpine_hangup()
            // Beri init waktu me-reap sesi lama sebelum sesi baru.
            Thread.sleep(forTimeInterval: 0.3)
            if mjr_alpine_booted() {
                self.startSession()
            } else {
                DispatchQueue.main.async { self.started = false }
                self.startIfNeeded()
            }
        }
    }

    // Reset rootfs: hapus paket + file Alpine, pasang ulang dari
    // bundle. Bila kernel sudah boot di proses ini, fakefs sedang
    // ter-mount jadi reset ditunda lewat marker sampai app
    // dibuka lagi; tidak menghapus filesystem yang sedang jalan.
    func resetAlpine() {
        bridgeQueue.async {
            if mjr_alpine_booted() {
                try? "pending".write(
                    to: AlpinePaths.resetPendingMarker,
                    atomically: true, encoding: .utf8)
                self.setStatus("Reset Alpine dijadwalkan: tutup "
                               + "dan buka lagi app, rootfs dipasang "
                               + "ulang bersih dari bundle. Paket "
                               + "dan file Alpine lama dihapus saat "
                               + "itu.")
                self.feed("\r\n[reset Alpine dijadwalkan — restart "
                          + "app untuk memasang ulang rootfs]\r\n")
                return
            }
            try? FileManager.default.removeItem(
                at: AlpinePaths.rootfsDir)
            try? FileManager.default.removeItem(
                at: AlpinePaths.installedMarker)
            DispatchQueue.main.async { self.started = false }
            self.setStatus("Rootfs Alpine dihapus, memasang ulang…")
            self.startIfNeeded()
        }
    }

    func stopSession() {
        mjr_alpine_hangup()
        DispatchQueue.main.async {
            self.sessionAlive = false
            self.releaseKeepAlive()
        }
    }

    // Keep-alive audio senyap hanya selama perintah Alpine aktif:
    // input perintah mengambil holder "alpine", output terakhir
    // memperpanjang, 15 detik tanpa output holder dilepas supaya
    // shell idle tidak menguras baterai di background.
    private func noteActivity() {
        DispatchQueue.main.async {
            BackgroundKeepAlive.shared.acquire("alpine")
            self.keepAliveReleaseWork?.cancel()
            let work = DispatchWorkItem { [weak self] in
                self?.releaseKeepAlive()
            }
            self.keepAliveReleaseWork = work
            DispatchQueue.main.asyncAfter(
                deadline: .now() + 15, execute: work)
        }
    }

    private func releaseKeepAlive() {
        keepAliveReleaseWork?.cancel()
        keepAliveReleaseWork = nil
        BackgroundKeepAlive.shared.release("alpine")
    }

    // MARK: - AI Chat run_script (target Local Alpine)
    //
    // Script dikirim base64 satu baris:
    //   cd /mnt/mjr; echo <b64> | base64 -d | sh;
    //   echo __MJR_AI_DONE_<uuid>:$?
    // Subshell sh: `exit`/cd/env di script tidak membunuh
    // atau mengubah sesi terminal user, stdin pipe =
    // non-interaktif. Output ditangkap dari tap feedBytes
    // sampai marker akhir; echo perintah (termasuk wrap
    // baris terminal), prompt, dan marker dibuang sebisa
    // mungkin. Core/rootfs belum siap = throw pesan setup
    // jujur, tidak pindah target diam-diam.
    func runAIScript(_ script: String) async throws
        -> (output: String, exitCode: Int) {
        aiTapLock.lock()
        if aiRunActive {
            aiTapLock.unlock()
            throw RemoteError.message(
                "Local Alpine sedang menjalankan perintah AI "
                + "lain; tunggu selesai dulu.")
        }
        aiRunActive = true
        aiTapLock.unlock()
        defer {
            aiTapLock.lock()
            aiRunActive = false
            aiTap = nil
            aiTapLock.unlock()
        }
        guard coreAvailable else {
            throw RemoteError.message(
                "Local Alpine belum siap: core Alpine (iSH) "
                + "tidak tertanam di build ini. Build CI resmi "
                + "menanamnya; target tidak dipindah diam-diam "
                + "— pilih Local Native/server bila mau jalan "
                + "sekarang.")
        }
        try await ensureSessionAliveForAI()
        let token = UUID().uuidString
            .replacingOccurrences(of: "-", with: "")
        let marker = "__MJR_AI_DONE_" + token
        let encoded = Data(script.utf8).base64EncodedString()
        let command = "cd /mnt/mjr 2>/dev/null || cd /root; "
            + "echo " + encoded + " | base64 -d | sh; "
            + "echo " + marker + ":$?"
        let capture = AlpineAICapture()
        aiTapLock.lock()
        aiTap = { bytes in capture.append(bytes) }
        aiTapLock.unlock()
        noteActivity()
        sendInput(Array((command + "\n").utf8))
        let deadline = Date().addingTimeInterval(
            AILocalRunner.timeoutSeconds)
        while true {
            let raw = capture.text
            if let exitCode = Self.parseAIMarker(raw,
                                                 marker: marker) {
                return (Self.cleanAIOutput(raw, command: command,
                                           marker: marker),
                        exitCode)
            }
            if Task.isCancelled {
                sendCtrlC()
                throw CancellationError()
            }
            if Date() >= deadline {
                sendCtrlC()
                let partial = Self.cleanAIOutput(
                    raw, command: command, marker: marker)
                throw RemoteError.message(
                    "Local Alpine timeout "
                    + "\(Int(AILocalRunner.timeoutSeconds)) "
                    + "detik, Ctrl-C dikirim ke sesi Alpine. "
                    + "Output parsial:\n"
                    + String(partial.suffix(2000)))
            }
            if !sessionAlive {
                // Sesi mati di tengah (mis. user Restart Sesi
                // / init keluar): marker tidak akan datang.
                throw RemoteError.message(
                    "Sesi Local Alpine berakhir di tengah "
                    + "perintah AI, hasilnya tidak diketahui. "
                    + status)
            }
            do {
                try await Task.sleep(nanoseconds: 100_000_000)
            } catch {
                sendCtrlC()
                throw CancellationError()
            }
        }
    }

    // Boot bila perlu lalu tunggu sessionAlive. Sesi yang
    // pernah berakhir sesudah boot dimulai ulang; boot yang
    // gagal dilaporkan dari status apa adanya.
    private func ensureSessionAliveForAI() async throws {
        if sessionAlive { return }
        if booted {
            restartSession()
        } else {
            startIfNeeded()
        }
        let deadline = Date().addingTimeInterval(120)
        while Date() < deadline {
            if sessionAlive { return }
            if Task.isCancelled { throw CancellationError() }
            let current = status
            if current.contains("tidak tertanam")
                || current.contains("gagal") {
                throw RemoteError.message(
                    "Local Alpine belum siap: " + current
                    + " Target tidak dipindah diam-diam.")
            }
            try await Task.sleep(nanoseconds: 250_000_000)
        }
        throw RemoteError.message(
            "Local Alpine belum siap: sesi tidak hidup dalam "
            + "120 detik (status terakhir: " + status + "). "
            + "Buka Local Terminal segment Alpine untuk "
            + "melihat/memperbaiki setup-nya; target tidak "
            + "dipindah diam-diam.")
    }

    // Marker akhir persis `__MJR_AI_DONE_<uuid>:<exit>`.
    // Echo perintah hanya berisi `...:$?` (bukan angka),
    // jadi tidak pernah cocok pola ini.
    private static func parseAIMarker(_ raw: String,
                                      marker: String) -> Int? {
        var search = raw.startIndex
        while let range = raw.range(of: marker + ":",
                                    range: search..<raw.endIndex) {
            var digits = ""
            var index = range.upperBound
            if index < raw.endIndex, raw[index] == "-" {
                digits.append("-")
                index = raw.index(after: index)
            }
            while index < raw.endIndex, raw[index].isNumber {
                digits.append(raw[index])
                index = raw.index(after: index)
            }
            if digits.count > (digits.hasPrefix("-") ? 1 : 0),
               let code = Int(digits) {
                return code
            }
            search = range.upperBound
        }
        return nil
    }

    // Bersihkan tangkapan terminal: buang ANSI/CR, echo
    // perintah (baris utuh maupun potongan wrap-nya adalah
    // substring perintah yang dikirim), baris marker, dan
    // prompt Alpine di awal/akhir. Output user yang persis
    // sama dengan potongan perintah bisa ikut terbuang —
    // batas tangkapan terminal bersama, disebut di laporan.
    private static func cleanAIOutput(_ raw: String,
                                      command: String,
                                      marker: String) -> String {
        var text = raw.replacingOccurrences(of: "\r", with: "")
        if let regex = try? NSRegularExpression(
            pattern: "\u{1B}\\[0-9;?]*[ -/]*[@-~]") {
            text = regex.stringByReplacingMatches(
                in: text,
                range: NSRange(text.startIndex..., in: text),
                withTemplate: "")
        }
        var lines: [String] = []
        for rawLine in text.components(separatedBy: "\n") {
            var line = rawLine
            // Prompt menempel di depan echo/output pertama.
            if let hash = line.range(of: "# "),
               line.distance(from: line.startIndex,
                             to: hash.lowerBound) <= 40,
               command.contains(
                   String(line[hash.upperBound...])
                       .trimmingCharacters(in: .whitespaces)) {
                line = String(line[hash.upperBound...])
            }
            let trimmed = line.trimmingCharacters(
                in: .whitespaces)
            if trimmed.isEmpty { continue }
            if trimmed.contains(marker) { continue }
            if trimmed.count >= 6,
               command.contains(trimmed) { continue }
            if Self.isAlpinePromptLine(trimmed) { continue }
            lines.append(line)
        }
        while lines.first?.trimmingCharacters(
            in: .whitespaces).isEmpty == true {
            lines.removeFirst()
        }
        while lines.last?.trimmingCharacters(
            in: .whitespaces).isEmpty == true {
            lines.removeLast()
        }
        return lines.joined(separator: "\n")
            + (lines.isEmpty ? "" : "\n")
    }

    // Prompt busybox Alpine: "~ #", "/mnt/mjr #",
    // "localhost:~#" dan sejenisnya (satu baris pendek
    // berakhir #/$ tanpa spasi isi lain).
    private static func isAlpinePromptLine(_ line: String)
        -> Bool {
        guard line.count <= 48,
              line.hasSuffix("#") || line.hasSuffix("$")
        else { return false }
        let body = line.dropLast()
            .trimmingCharacters(in: .whitespaces)
        return !body.contains(" ")
            || body.hasSuffix("~") || body.hasSuffix("/")
    }

    func sendCommand(_ command: String) {
        let trimmed = command.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return }
        guard sessionAlive else {
            feed("Sesi Alpine belum jalan. \(status)\r\n")
            return
        }
        noteActivity()
        sendInput(Array((trimmed + "\n").utf8))
    }

    func sendCtrlC() {
        sendInput([0x03])
    }

    func clearScreen() {
        feed("\u{1B}[H\u{1B}[2J")
    }

    private func sendInput(_ bytes: [UInt8]) {
        bytes.withUnsafeBufferPointer { buffer in
            guard let base = buffer.baseAddress else { return }
            mjr_alpine_send_input(
                UnsafeRawPointer(base)
                    .assumingMemoryBound(to: CChar.self),
                bytes.count)
        }
    }

    // MARK: SwiftTerm.TerminalViewDelegate
    func send(source: SwiftTerm.TerminalView,
              data: ArraySlice<UInt8>) {
        if data.contains(0x0D) || data.contains(0x0A) {
            noteActivity()
        }
        sendInput(Array(data))
    }

    func sizeChanged(source: SwiftTerm.TerminalView,
                     newCols: Int, newRows: Int) {
        cols = newCols
        rows = newRows
        mjr_alpine_resize(Int32(newCols), Int32(newRows))
    }
    func setTerminalTitle(source: SwiftTerm.TerminalView,
                          title: String) {}
    func hostCurrentDirectoryUpdate(source: SwiftTerm.TerminalView,
                                    directory: String?) {}
    func scrolled(source: SwiftTerm.TerminalView, position: Double) {}
    func requestOpenLink(source: SwiftTerm.TerminalView, link: String,
                         params: [String: String]) {
        if let url = URL(string: link) {
            UIApplication.shared.open(url)
        }
    }
    func rangeChanged(source: SwiftTerm.TerminalView,
                      startY: Int, endY: Int) {}
    func clipboardCopy(source: SwiftTerm.TerminalView, content: Data) {
        UIPasteboard.general.string = String(data: content,
                                             encoding: .utf8)
    }
    func iTermContent(source: SwiftTerm.TerminalView,
                      content: ArraySlice<UInt8>) {}
    func bell(source: SwiftTerm.TerminalView) {}
}

// Buffer tangkapan output AI Alpine, ditulis dari thread
// callback bridge dan dibaca polling runner.
private final class AlpineAICapture: @unchecked Sendable {
    private let lock = NSLock()
    private var buffer = ""
    func append(_ bytes: [UInt8]) {
        lock.lock()
        buffer += String(decoding: bytes, as: UTF8.self)
        // Jaga buffer tetap terbatas untuk output raksasa;
        // marker akhir selalu di ekor.
        if buffer.count > 2_000_000 {
            buffer = String(buffer.suffix(1_500_000))
        }
        lock.unlock()
    }
    var text: String {
        lock.lock(); defer { lock.unlock() }
        return buffer
    }
}
