import Foundation
import Darwin

// MARK: - Runner lokal AI Chat (target Local Native)
//
// Native: one-shot spawn shell Darwin kandidat
// /var/jb/bin/sh, /bin/sh, /bin/zsh dengan pipe capture
// stdout+stderr+exit, cwd Documents/MJR Files, stdin
// /dev/null (non-interaktif). Spawn gagal di semua kandidat
// (sandbox hasil resign) -> SafeShell interpreter in-process
// yang dikurung di Documents/MJR Files, dilabeli Safe.
// AI Root Native: persona-mgmt yang sama polanya dengan
// Local Terminal (posix_spawnattr_set_persona_np 99,
// override uid/gid 0 via dlsym), uid 0 diverifikasi dengan
// probe `id -u` SEBELUM script root jalan. Gagal verifikasi
// = error jujur; script TIDAK dijalankan sebagai mobile
// atau Safe diam-diam. Sudo jailbreak interaktif (password)
// tidak dipakai untuk AI.
//
// macOS (Catalyst): shell asli Mac /bin/zsh (fallback
// /bin/bash, /bin/sh) sebagai user Mac sendiri, cwd tetap
// Documents/MJR Files supaya lampiran/save_file konsisten.
// Root TIDAK ada di Mac: tidak ada persona, tidak ada sudo
// otomatis — runNative(root: true) error jujur, script
// tidak dijalankan diam-diam sebagai user biasa.

struct AILocalRunResult {
    var output: String
    var exitCode: Int
    // Label environment untuk kartu tool, mis.
    // "Local Native · /bin/sh", "Local Native · Safe",
    // "Local Native · ROOT · /bin/sh".
    var environment: String

    // Output + marker [exit N] format yang sama dengan
    // CapturedCommandOutput.displayText server.
    var displayText: String {
        let separator = output.isEmpty || output.hasSuffix("\n")
            ? "" : "\n"
        return output + separator + "[exit \(exitCode)]"
    }
}

enum AILocalRunner {
    #if targetEnvironment(macCatalyst)
    static let shellCandidates = ["/bin/zsh", "/bin/bash",
                                  "/bin/sh"]
    #else
    static let shellCandidates = ["/var/jb/bin/sh", "/bin/sh",
                                  "/bin/zsh"]
    #endif
    // Batas satu run_script lokal; perintah yang lewat batas
    // ini dibunuh.
    static let timeoutSeconds: TimeInterval = 300

    // MARK: Native

    static func runNative(script: String, root: Bool) async throws
        -> AILocalRunResult {
        let cwd = LocalTerminalPaths.root
        if root {
            return try await runNativeRoot(script: script, cwd: cwd)
        }
        var failures: [String] = []
        for shell in shellCandidates {
            guard access(shell, X_OK) == 0 else {
                failures.append("\(shell): tidak ada")
                continue
            }
            switch await spawnCapture(shell: shell, script: script,
                                      cwd: cwd, rootPersona: false) {
            case .ran(let output, let exitCode):
                #if targetEnvironment(macCatalyst)
                let environment = "Local Native · macOS · \(shell)"
                #else
                let environment = "Local Native · \(shell)"
                #endif
                return AILocalRunResult(
                    output: output, exitCode: exitCode,
                    environment: environment)
            case .spawnFailed(let message):
                failures.append("\(shell): \(message)")
            case .cancelled:
                throw CancellationError()
            }
        }
        // Semua spawn gagal (sandbox): Safe interpreter,
        // script per baris, pipe/redirect dasar existing.
        // Baris kosong/komentar dilewati; exit = baris
        // terakhir yang jalan (semantik shell tanpa set -e).
        let safe = SafeShell(root: cwd)
        var output = ""
        var exitCode = 0
        for rawLine in script.components(separatedBy: "\n") {
            if Task.isCancelled { throw CancellationError() }
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.isEmpty || line.hasPrefix("#") { continue }
            let result = safe.run(line)
            output += result.output
            exitCode = result.exitCode
        }
        #if targetEnvironment(macCatalyst)
        let note = "[Local Native · Safe — spawn shell Mac "
            + "gagal (" + failures.joined(separator: "; ")
            + "); interpreter aman dikurung di "
            + "Documents/MJR Files. Kemungkinan sandbox app "
            + "menolak exec shell sistem.]\n"
        #else
        let note = "[Local Native · Safe — spawn shell gagal ("
            + failures.joined(separator: "; ")
            + "); interpreter aman dikurung di "
            + "Documents/MJR Files]\n"
        #endif
        return AILocalRunResult(
            output: note + output, exitCode: exitCode,
            environment: "Local Native · Safe")
    }

    private static func runNativeRoot(script: String, cwd: URL)
        async throws -> AILocalRunResult {
        #if targetEnvironment(macCatalyst)
        // Backstop Mac: UI AI Root dimatikan, tapi kalau
        // state lama/race tetap meminta root, tolak jujur.
        // Persona/sudo tidak pernah dicoba di macOS.
        throw RemoteError.message(
            "AI Root tidak tersedia di macOS: tidak ada "
            + "persona-mgmt dan sudo otomatis tidak dipakai. "
            + "Script TIDAK dijalankan. Matikan AI Root untuk "
            + "jalan sebagai user Mac sendiri.")
        #else
        var failures: [String] = []
        for shell in shellCandidates {
            guard access(shell, X_OK) == 0 else {
                failures.append("\(shell): tidak ada")
                continue
            }
            // Verifikasi uid 0 dulu dengan persona yang sama;
            // script root hanya jalan bila probe membuktikan 0.
            switch await spawnCapture(shell: shell, script: "id -u",
                                      cwd: cwd, rootPersona: true) {
            case .ran(let output, _):
                let firstLine = output
                    .components(separatedBy: .newlines)
                    .map { $0.trimmingCharacters(in: .whitespaces) }
                    .first { !$0.isEmpty } ?? ""
                guard Int(firstLine) == 0 else {
                    failures.append(
                        "\(shell): persona jalan tapi uid "
                        + "\(firstLine.isEmpty ? "?" : firstLine), "
                        + "bukan 0")
                    continue
                }
            case .spawnFailed(let message):
                failures.append("\(shell): \(message)")
                continue
            case .cancelled:
                throw CancellationError()
            }
            switch await spawnCapture(shell: shell, script: script,
                                      cwd: cwd, rootPersona: true) {
            case .ran(let output, let exitCode):
                return AILocalRunResult(
                    output: output, exitCode: exitCode,
                    environment: "Local Native · ROOT · \(shell)")
            case .spawnFailed(let message):
                throw RemoteError.message(
                    "AI Root: uid 0 terverifikasi via \(shell) "
                    + "tapi spawn script root gagal: \(message). "
                    + "Script tidak dijalankan sebagai mobile.")
            case .cancelled:
                throw CancellationError()
            }
        }
        throw RemoteError.message(
            "AI Root gagal: root persona tidak terverifikasi "
            + "(uid 0 tidak terbukti). " + failures
                .joined(separator: "; ")
            + ". Script TIDAK dijalankan sebagai mobile/Safe. "
            + "Root AI hanya lewat persona-mgmt (TrollStore/"
            + "jailbreak); sudo interaktif berpassword tidak "
            + "dipakai untuk AI. Matikan AI Root untuk jalan "
            + "sebagai mobile.")
        #endif
    }

    // MARK: Spawn one-shot + pipe capture

    private enum SpawnOutcome {
        case ran(output: String, exitCode: Int)
        case spawnFailed(String)
        case cancelled
    }

    // Bendera batal lintas thread untuk polling spawn.
    private final class CancelFlag: @unchecked Sendable {
        private let lock = NSLock()
        private var value = false
        func cancel() {
            lock.lock(); value = true; lock.unlock()
        }
        var isCancelled: Bool {
            lock.lock(); defer { lock.unlock() }
            return value
        }
    }

    private static func spawnCapture(shell: String, script: String,
                                     cwd: URL, rootPersona: Bool)
        async -> SpawnOutcome {
        let flag = CancelFlag()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                DispatchQueue.global(qos: .userInitiated).async {
                    continuation.resume(returning: spawnCaptureSync(
                        shell: shell, script: script, cwd: cwd,
                        rootPersona: rootPersona, flag: flag))
                }
            }
        } onCancel: {
            flag.cancel()
        }
    }

    private static func spawnCaptureSync(
        shell: String, script: String, cwd: URL,
        rootPersona: Bool, flag: CancelFlag) -> SpawnOutcome {
        var pipeFDs: [Int32] = [0, 0]
        guard pipe(&pipeFDs) == 0 else {
            return .spawnFailed("pipe errno \(errno) "
                + String(cString: strerror(errno)))
        }
        let devNull = open("/dev/null", O_RDONLY)
        var actions: posix_spawn_file_actions_t? = nil
        posix_spawn_file_actions_init(&actions)
        if devNull >= 0 {
            posix_spawn_file_actions_adddup2(
                &actions, devNull, STDIN_FILENO)
        }
        posix_spawn_file_actions_adddup2(
            &actions, pipeFDs[1], STDOUT_FILENO)
        posix_spawn_file_actions_adddup2(
            &actions, pipeFDs[1], STDERR_FILENO)
        posix_spawn_file_actions_addclose(&actions, pipeFDs[0])
        posix_spawn_file_actions_addclose(&actions, pipeFDs[1])
        if devNull >= 0 {
            posix_spawn_file_actions_addclose(&actions, devNull)
        }
        var attr: posix_spawnattr_t? = nil
        posix_spawnattr_init(&attr)
        posix_spawnattr_setflags(&attr, Int16(POSIX_SPAWN_SETSID))
        if rootPersona, let personaError = applyPersonaRoot(&attr) {
            posix_spawn_file_actions_destroy(&actions)
            posix_spawnattr_destroy(&attr)
            close(pipeFDs[0]); close(pipeFDs[1])
            if devNull >= 0 { close(devNull) }
            return .spawnFailed(personaError)
        }
        // cd ke HOME (Documents/MJR Files) lalu exec shell
        // -c script; script lewat argv ($1) supaya utuh
        // tanpa quoting ulang. Pola sama Local Terminal
        // (hindari addchdir_np yang beda antar versi iOS).
        let jailbreak = shell.hasPrefix("/var/jb/")
        #if targetEnvironment(macCatalyst)
        // PATH Mac: Homebrew ikut supaya tool user ketemu.
        let pathEnv = "/opt/homebrew/bin:/usr/local/bin:"
            + "/usr/bin:/bin:/usr/sbin:/sbin"
        let user = NSUserName()
        #else
        let pathEnv = jailbreak
            ? "/var/jb/usr/bin:/var/jb/bin:/usr/bin:/bin:/usr/sbin:/sbin"
            : "/usr/bin:/bin:/usr/sbin:/sbin"
        let user = rootPersona ? "root" : "mobile"
        #endif
        _ = jailbreak
        let argvStrings = [shell, "-c",
                           "cd \"$HOME\" 2>/dev/null || exit 126; "
                               + "exec \"$0\" -c \"$1\"",
                           shell, script]
        let envStrings = [
            "HOME=\(cwd.path)",
            "PWD=\(cwd.path)",
            "PATH=\(pathEnv)",
            "TERM=dumb",
            "LANG=en_US.UTF-8",
            "USER=\(user)",
            "LOGNAME=\(user)",
            "SHELL=\(shell)",
        ]
        var argv: [UnsafeMutablePointer<CChar>?] =
            argvStrings.map { strdup($0) } + [nil]
        var envp: [UnsafeMutablePointer<CChar>?] =
            envStrings.map { strdup($0) } + [nil]
        defer {
            argv.forEach { if let p = $0 { free(p) } }
            envp.forEach { if let p = $0 { free(p) } }
            posix_spawn_file_actions_destroy(&actions)
            posix_spawnattr_destroy(&attr)
        }
        var pid: pid_t = 0
        let rc = posix_spawn(&pid, shell, &actions, &attr,
                             &argv, &envp)
        close(pipeFDs[1])
        if devNull >= 0 { close(devNull) }
        guard rc == 0 else {
            close(pipeFDs[0])
            return .spawnFailed("posix_spawn errno \(rc) "
                + String(cString: strerror(rc)))
        }
        _ = fcntl(pipeFDs[0], F_SETFL, O_NONBLOCK)
        let spawnStart = Date()
        // Capture dibatasi 1 MB; sisanya tetap didrain supaya
        // proses tidak macet di pipe penuh, lalu ditandai.
        let captureLimit = 1024 * 1024
        var captured = Data()
        var droppedBytes = 0
        func drain() {
            var buffer = [UInt8](repeating: 0, count: 16384)
            while true {
                let count = read(pipeFDs[0], &buffer, buffer.count)
                if count > 0 {
                    if captured.count < captureLimit {
                        let take = min(count,
                                       captureLimit - captured.count)
                        captured.append(buffer, count: take)
                        droppedBytes += count - take
                    } else {
                        droppedBytes += count
                    }
                } else {
                    break
                }
            }
        }
        var status: Int32 = 0
        var exited = false
        var timedOut = false
        let deadline = Date().addingTimeInterval(timeoutSeconds)
        while true {
            drain()
            if waitpid(pid, &status, WNOHANG) == pid {
                exited = true
                drain()
                break
            }
            if flag.isCancelled || Date() >= deadline {
                timedOut = !flag.isCancelled
                // Bunuh grup proses (SETSID: pgid = pid)
                // supaya anak script ikut mati.
                kill(-pid, SIGTERM)
                kill(pid, SIGTERM)
                let grace = Date().addingTimeInterval(2)
                while Date() < grace {
                    drain()
                    if waitpid(pid, &status, WNOHANG) == pid {
                        exited = true
                        break
                    }
                    usleep(50_000)
                }
                if !exited {
                    kill(-pid, SIGKILL)
                    kill(pid, SIGKILL)
                    _ = waitpid(pid, &status, 0)
                    exited = true
                }
                drain()
                break
            }
            usleep(30_000)
        }
        close(pipeFDs[0])
        if flag.isCancelled { return .cancelled }
        var output = String(decoding: captured, as: UTF8.self)
        if droppedBytes > 0 {
            output += "\n[…output dipotong runner lokal, "
                + "\(droppedBytes) byte berikutnya dibuang]\n"
        }
        if timedOut {
            output += "\n[timeout \(Int(timeoutSeconds)) detik — "
                + "proses dibunuh]\n"
            return .ran(output: output, exitCode: 124)
        }
        // Decode wait status manual (makro WIFEXITED tidak
        // terimpor ke Swift): 7 bit bawah 0 = exit normal.
        let signal = status & 0x7f
        if signal == 0 {
            return .ran(output: output,
                        exitCode: Int((status >> 8) & 0xff))
        }
        if signal != 0x7f {
            // Mati kena sinyal seketika tanpa output =
            // sandbox membunuh exec sebelum script jalan:
            // spawn gagal, coba kandidat berikutnya / Safe.
            // Sinyal sesudah script sempat jalan/beroutput
            // adalah hasil script itu sendiri (exit
            // 128+sinyal), TIDAK dijalankan ulang di Safe.
            let ranBriefly = Date()
                .timeIntervalSince(spawnStart) < 1.0
            if ranBriefly && output.isEmpty
                && (signal == 9 || signal == 31) {
                return .spawnFailed(
                    "shell mati kena sinyal \(signal) "
                    + "sebelum jalan (sandbox?)")
            }
            return .ran(
                output: output + "\n[proses mati kena sinyal "
                    + "\(signal)]\n",
                exitCode: 128 + Int(signal))
        }
        return .spawnFailed("status proses tidak dikenal \(status)")
    }

    // Persona root private API via dlsym, pola yang sama
    // dengan LocalTerminalController.applyPersonaRoot:
    // persona 99 + override (1), uid/gid 0. Simbol tidak
    // ada = error jujur, bukan crash.
    private static func applyPersonaRoot(
        _ attr: UnsafeMutablePointer<posix_spawnattr_t?>) -> String? {
        #if targetEnvironment(macCatalyst)
        // Persona root khusus iOS/TrollStore; di Mac tidak
        // pernah dicoba (lihat runNativeRoot).
        return "persona root tidak tersedia di macOS"
        #else
        typealias SetPersona = @convention(c) (
            UnsafeMutablePointer<posix_spawnattr_t?>, uid_t,
            UInt32) -> Int32
        typealias SetPersonaID = @convention(c) (
            UnsafeMutablePointer<posix_spawnattr_t?>, uid_t) -> Int32
        let rtldDefault = UnsafeMutableRawPointer(bitPattern: -2)
        guard let personaSymbol = dlsym(
                rtldDefault, "posix_spawnattr_set_persona_np"),
              let uidSymbol = dlsym(
                rtldDefault, "posix_spawnattr_set_persona_uid_np"),
              let gidSymbol = dlsym(
                rtldDefault, "posix_spawnattr_set_persona_gid_np")
        else {
            return "persona API tidak ada di iOS ini "
                + "(posix_spawnattr_set_persona_np)"
        }
        let setPersona = unsafeBitCast(personaSymbol,
                                       to: SetPersona.self)
        let setPersonaUID = unsafeBitCast(uidSymbol,
                                          to: SetPersonaID.self)
        let setPersonaGID = unsafeBitCast(gidSymbol,
                                          to: SetPersonaID.self)
        var rc = setPersona(attr, 99, 1)
        if rc != 0 {
            return "set_persona_np gagal errno \(rc) "
                + String(cString: strerror(rc))
        }
        rc = setPersonaUID(attr, 0)
        if rc != 0 {
            return "set_persona_uid_np gagal errno \(rc) "
                + String(cString: strerror(rc))
        }
        rc = setPersonaGID(attr, 0)
        if rc != 0 {
            return "set_persona_gid_np gagal errno \(rc) "
                + String(cString: strerror(rc))
        }
        return nil
        #endif
    }
}
