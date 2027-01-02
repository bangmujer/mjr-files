import SwiftUI
import UIKit
import Darwin
import SwiftTerm

// MARK: - Local Terminal PoC: deteksi mode dari kemampuan runtime
//
// Installer TIDAK ditebak dari nama/bundle. Mode ditentukan probe:
// - Full Jailbreak: bootstrap jailbreak ada (/var/jb/bin/sh atau apt
//   Procursus) DAN spawn shell lewat PTY berhasil.
// - TrollStore Unsandboxed: spawn shell sistem lewat PTY berhasil
//   (entitlement privat no-sandbox tertanam di build dan dipertahankan
//   TrollStore; resign eSign/KSign membuangnya sehingga spawn gagal).
//   Akses luar container ikut diprobe dan dicatat, tapi spawn yang
//   berhasil adalah bukti utama unsandboxed.
// - Local Shell Aman: spawn gagal (sandbox biasa / hasil resign).
//   Interpreter in-process, dikurung di Documents/MJR Files.
// Root tidak pernah otomatis: toggle Root Shell default OFF, tidak
// persisten, wajib konfirmasi keras sekali per sesi, dan hanya
// diklaim aktif sesudah uid 0 terverifikasi (persona-mgmt TrollStore
// atau sudo jailbreak). Safe shell tidak pernah root.
//
// macOS (Catalyst): mode "macOS" — spawn shell asli Mac
// /bin/zsh (fallback /bin/bash, /bin/sh) lewat PTY sebagai
// user Mac sendiri, cwd home user. Probe jailbreak/
// TrollStore/persona TIDAK dijalankan di Mac dan Root Shell
// dimatikan (tidak ada persona, tidak ada sudo otomatis;
// butuh root pakai Terminal.app + sudo sendiri). Spawn
// gagal (mis. sandbox menolak exec) jatuh ke Safe shell
// dengan label jujur, sama seperti iOS.

enum LocalTerminalMode: String {
    case probing = "Mengecek mode…"
    case jailbreak = "Full Jailbreak"
    case trollStore = "TrollStore Unsandboxed"
    case safe = "Local Shell Aman"
    case macOS = "macOS"

    var badgeColor: SwiftUI.Color {
        switch self {
        case .probing: return .gray
        case .jailbreak: return .purple
        case .trollStore: return .green
        case .safe: return .orange
        case .macOS: return .blue
        }
    }
    var detail: String {
        switch self {
        case .probing: return "Probe spawn shell + akses luar container…"
        case .jailbreak:
            return "Bootstrap jailbreak terdeteksi dan shell jalan lewat PTY. "
                + "apt/dpkg Procursus tersedia lewat PATH. Root lewat "
                + "toggle Root Shell di bawah (persona, atau sudo -s "
                + "bila persona gagal); default OFF, konfirmasi keras."
        case .trollStore:
            return "Shell sistem jalan lewat PTY sebagai user mobile "
                + "(entitlement unsandboxed aktif). Root lewat toggle "
                + "Root Shell di bawah (persona-mgmt, uid 0 "
                + "diverifikasi). Bukan jailbreak: tidak ada apt "
                + "Linux, daemon, atau tweak."
        case .safe:
            #if targetEnvironment(macCatalyst)
            return "Spawn shell Mac ditolak (kemungkinan sandbox "
                + "app). Interpreter in-process terbatas di "
                + "Documents/MJR Files."
            #else
            return "Spawn shell ditolak sandbox (mis. hasil resign "
                + "eSign/KSign membuang entitlement privat). Interpreter "
                + "in-process terbatas di Documents/MJR Files."
            #endif
        case .macOS:
            return "Shell asli Mac jalan lewat PTY sebagai user "
                + "kamu sendiri, cwd home. Root Shell tidak "
                + "tersedia di macOS (tidak ada persona/sudo "
                + "otomatis dari app ini)."
        }
    }
}

enum LocalTerminalPaths {
    static var root: URL {
        let docs = FileManager.default.urls(for: .documentDirectory,
                                            in: .userDomainMask)[0]
        let root = docs.appendingPathComponent("MJR Files", isDirectory: true)
        try? FileManager.default.createDirectory(
            at: root, withIntermediateDirectories: true)
        return root
    }

    // Home user untuk terminal Mac. Bila app di-sandbox,
    // ini home container app; bila tidak, home asli user —
    // apa adanya dari sistem, tidak ditebak.
    static var home: URL {
        URL(fileURLWithPath: NSHomeDirectory(), isDirectory: true)
    }
}

// MARK: - Safe shell interpreter (fallback sandbox)

final class SafeShell {
    let root: URL
    private(set) var cwd: URL

    init(root: URL) {
        self.root = root.standardizedFileURL
        self.cwd = root.standardizedFileURL
    }

    var prompt: String {
        let rel = cwd.path == root.path
            ? "~"
            : "~" + String(cwd.path.dropFirst(root.path.count))
        return "mjr-safe:\(rel)$ "
    }

    // Path apa pun dikurung di root: absolut dipetakan ke dalam root
    // (/ = root), ".." yang keluar root ditolak, symlink yang menunjuk
    // keluar root juga ditolak untuk path yang sudah ada.
    func resolve(_ arg: String) -> URL? {
        var candidate: URL
        if arg == "~" || arg == "/" {
            candidate = root
        } else if arg.hasPrefix("~/") {
            candidate = root.appendingPathComponent(String(arg.dropFirst(2)))
        } else if arg.hasPrefix("/") {
            candidate = root.appendingPathComponent(String(arg.dropFirst()))
        } else {
            candidate = cwd.appendingPathComponent(arg)
        }
        candidate = candidate.standardizedFileURL
        guard candidate.path == root.path
                || candidate.path.hasPrefix(root.path + "/") else {
            return nil
        }
        if FileManager.default.fileExists(atPath: candidate.path) {
            let real = candidate.resolvingSymlinksInPath().standardizedFileURL
            let realRoot = root.resolvingSymlinksInPath().standardizedFileURL
            guard real.path == realRoot.path
                    || real.path.hasPrefix(realRoot.path + "/") else {
                return nil
            }
        }
        return candidate
    }

    func displayPath(_ url: URL) -> String {
        if url.path == root.path { return "/" }
        if url.path.hasPrefix(root.path + "/") {
            return String(url.path.dropFirst(root.path.count))
        }
        return url.path
    }

    // Tokenizer: quote tunggal/ganda + backslash sederhana.
    static func tokenize(_ line: String) -> [String] {
        var tokens: [String] = []
        var current = ""
        var hasCurrent = false
        var quote: Character? = nil
        var escaped = false
        for ch in line {
            if escaped {
                current.append(ch)
                hasCurrent = true
                escaped = false
                continue
            }
            if ch == "\\" && quote != "'" {
                escaped = true
                hasCurrent = true
                continue
            }
            if let q = quote {
                if ch == q { quote = nil } else { current.append(ch) }
                hasCurrent = true
                continue
            }
            if ch == "'" || ch == "\"" {
                quote = ch
                hasCurrent = true
                continue
            }
            if ch == " " || ch == "\t" {
                if hasCurrent {
                    tokens.append(current)
                    current = ""
                    hasCurrent = false
                }
                continue
            }
            current.append(ch)
            hasCurrent = true
        }
        if hasCurrent { tokens.append(current) }
        return tokens
    }

    // Pisah pipe + redirect (> >>) di luar quote.
    static func splitPipeline(_ line: String)
        -> (segments: [String], redirect: String?, append: Bool) {
        var segments: [String] = []
        var current = ""
        var quote: Character? = nil
        var redirect: String? = nil
        var append = false
        let chars = Array(line)
        var i = 0
        while i < chars.count {
            let ch = chars[i]
            if let q = quote {
                current.append(ch)
                if ch == q { quote = nil }
                i += 1
                continue
            }
            if ch == "'" || ch == "\"" {
                quote = ch
                current.append(ch)
                i += 1
                continue
            }
            if ch == "|" {
                segments.append(current)
                current = ""
                i += 1
                continue
            }
            if ch == ">" {
                append = i + 1 < chars.count && chars[i + 1] == ">"
                let rest = String(chars[(i + (append ? 2 : 1))...])
                redirect = tokenize(rest).first
                break
            }
            current.append(ch)
            i += 1
        }
        segments.append(current)
        return (segments.map { $0.trimmingCharacters(in: .whitespaces) }
                    .filter { !$0.isEmpty },
                redirect, append)
    }

    struct Result {
        var output: String
        var exitCode: Int
        var clear: Bool = false
    }

    func run(_ line: String) -> Result {
        let (segments, redirect, append) = Self.splitPipeline(line)
        guard !segments.isEmpty else { return Result(output: "", exitCode: 0) }
        var stdin = ""
        var code = 0
        var clear = false
        for segment in segments {
            let r = runOne(Self.tokenize(segment), stdin: stdin)
            stdin = r.output
            code = r.exitCode
            clear = clear || r.clear
            if code != 0 && segments.count > 1 {
                // Pipe tetap lanjut seperti shell, exit code segmen
                // terakhir yang menentukan; tapi output error segmen
                // gagal diteruskan apa adanya.
            }
        }
        if let redirect {
            guard let target = resolve(redirect) else {
                return Result(output: "redirect: path di luar folder aman ditolak: \(redirect)\n",
                              exitCode: 1)
            }
            do {
                try FileManager.default.createDirectory(
                    at: target.deletingLastPathComponent(),
                    withIntermediateDirectories: true)
                if append, let old = try? String(contentsOf: target,
                                                  encoding: .utf8) {
                    try (old + stdin).write(to: target, atomically: true,
                                             encoding: .utf8)
                } else {
                    try stdin.write(to: target, atomically: true,
                                    encoding: .utf8)
                }
                return Result(output: "", exitCode: code)
            } catch {
                return Result(output: "redirect: \(error.localizedDescription)\n",
                              exitCode: 1)
            }
        }
        return Result(output: stdin, exitCode: code, clear: clear)
    }

    private func fail(_ message: String, _ code: Int = 1) -> Result {
        Result(output: message.hasSuffix("\n") ? message : message + "\n",
               exitCode: code)
    }

    private func readText(_ url: URL) -> String? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return String(data: data.prefix(512 * 1024), encoding: .utf8)
    }

    func runOne(_ args: [String], stdin: String) -> Result {
        guard let cmd = args.first else { return Result(output: "", exitCode: 0) }
        let rest = Array(args.dropFirst())
        let fm = FileManager.default
        switch cmd {
        case "help":
            #if targetEnvironment(macCatalyst)
            let helpTail = "Perintah lain butuh shell Mac asli "
                + "(spawn ditolak di sesi ini)."
            #else
            let helpTail = "Perintah lain butuh mode "
                + "TrollStore/jailbreak."
            #endif
            return Result(output: """
            Local Shell Aman — perintah yang didukung:
              help pwd cd ls [-la] cat echo [-n] mkdir [-p] touch
              cp [-r] mv rm [-r] grep [-inv] find [-name pola]
              head/tail [-n N] wc [-lwc] date whoami id uname [-a]
              env clear exit
            Pipe | dan redirect > >> didukung dasar. Semua path
            dikurung di Documents/MJR Files (/ = folder itu).
            \(helpTail)\n
            """, exitCode: 0)
        case "pwd":
            return Result(output: displayPath(cwd) + "\n", exitCode: 0)
        case "cd":
            let target = rest.first ?? "~"
            guard let url = resolve(target) else {
                return fail("cd: path di luar folder aman ditolak: \(target)")
            }
            var isDir: ObjCBool = false
            guard fm.fileExists(atPath: url.path, isDirectory: &isDir),
                  isDir.boolValue else {
                return fail("cd: tidak ada folder: \(target)")
            }
            cwd = url
            return Result(output: "", exitCode: 0)
        case "ls":
            let long = rest.contains("-la") || rest.contains("-l")
                || rest.contains("-al")
            let pathArg = rest.first { !$0.hasPrefix("-") } ?? "."
            guard let url = resolve(pathArg) else {
                return fail("ls: path di luar folder aman ditolak: \(pathArg)")
            }
            var isDir: ObjCBool = false
            guard fm.fileExists(atPath: url.path, isDirectory: &isDir) else {
                return fail("ls: tidak ada: \(pathArg)")
            }
            if !isDir.boolValue {
                return Result(output: url.lastPathComponent + "\n", exitCode: 0)
            }
            let names = ((try? fm.contentsOfDirectory(atPath: url.path)) ?? [])
                .sorted()
            if !long {
                let shown = names.map { name -> String in
                    var d: ObjCBool = false
                    _ = fm.fileExists(
                        atPath: url.appendingPathComponent(name).path,
                        isDirectory: &d)
                    return d.boolValue ? name + "/" : name
                }
                return Result(output: shown.isEmpty
                              ? "" : shown.joined(separator: "  ") + "\n",
                              exitCode: 0)
            }
            var lines: [String] = []
            for name in names {
                let item = url.appendingPathComponent(name)
                let attrs = try? fm.attributesOfItem(atPath: item.path)
                let size = (attrs?[.size] as? NSNumber)?.int64Value ?? 0
                let isDirItem = (attrs?[.type] as? FileAttributeType)
                    == .typeDirectory
                lines.append("\(isDirItem ? "d" : "-") \(size)\t\(name)\(isDirItem ? "/" : "")")
            }
            return Result(output: lines.isEmpty
                          ? "" : lines.joined(separator: "\n") + "\n",
                          exitCode: 0)
        case "cat":
            if rest.isEmpty {
                return Result(output: stdin, exitCode: 0)
            }
            var out = ""
            var code = 0
            for arg in rest {
                guard let url = resolve(arg) else {
                    out += "cat: path di luar folder aman ditolak: \(arg)\n"
                    code = 1
                    continue
                }
                if let text = readText(url) {
                    out += text
                    if !text.hasSuffix("\n") { out += "\n" }
                } else {
                    out += "cat: tidak bisa dibaca (tidak ada/binary): \(arg)\n"
                    code = 1
                }
            }
            return Result(output: out, exitCode: code)
        case "echo":
            let noNewline = rest.first == "-n"
            let text = (noNewline ? Array(rest.dropFirst()) : rest)
                .joined(separator: " ")
            return Result(output: text + (noNewline ? "" : "\n"), exitCode: 0)
        case "mkdir":
            let parents = rest.contains("-p")
            let paths = rest.filter { !$0.hasPrefix("-") }
            guard !paths.isEmpty else { return fail("mkdir: butuh nama folder") }
            for arg in paths {
                guard let url = resolve(arg) else {
                    return fail("mkdir: path di luar folder aman ditolak: \(arg)")
                }
                do {
                    try fm.createDirectory(
                        at: url, withIntermediateDirectories: parents)
                } catch {
                    return fail("mkdir: \(arg): \(error.localizedDescription)")
                }
            }
            return Result(output: "", exitCode: 0)
        case "touch":
            guard !rest.isEmpty else { return fail("touch: butuh nama file") }
            for arg in rest {
                guard let url = resolve(arg) else {
                    return fail("touch: path di luar folder aman ditolak: \(arg)")
                }
                if fm.fileExists(atPath: url.path) {
                    try? fm.setAttributes([.modificationDate: Date()],
                                          ofItemAtPath: url.path)
                } else {
                    try? fm.createDirectory(
                        at: url.deletingLastPathComponent(),
                        withIntermediateDirectories: true)
                    guard fm.createFile(atPath: url.path, contents: nil) else {
                        return fail("touch: gagal membuat \(arg)")
                    }
                }
            }
            return Result(output: "", exitCode: 0)
        case "cp", "mv":
            let recursive = rest.contains("-r") || rest.contains("-R")
            let paths = rest.filter { !$0.hasPrefix("-") }
            guard paths.count == 2 else {
                return fail("\(cmd): pakai \(cmd) \(cmd == "cp" ? "[-r] " : "")sumber tujuan")
            }
            guard let src = resolve(paths[0]), let dst0 = resolve(paths[1]) else {
                return fail("\(cmd): path di luar folder aman ditolak")
            }
            guard fm.fileExists(atPath: src.path) else {
                return fail("\(cmd): sumber tidak ada: \(paths[0])")
            }
            var dst = dst0
            var dstIsDir: ObjCBool = false
            if fm.fileExists(atPath: dst.path, isDirectory: &dstIsDir),
               dstIsDir.boolValue {
                dst = dst.appendingPathComponent(src.lastPathComponent)
            }
            var srcIsDir: ObjCBool = false
            _ = fm.fileExists(atPath: src.path, isDirectory: &srcIsDir)
            if cmd == "cp" && srcIsDir.boolValue && !recursive {
                return fail("cp: \(paths[0]) folder, pakai cp -r")
            }
            do {
                if fm.fileExists(atPath: dst.path) {
                    try fm.removeItem(at: dst)
                }
                if cmd == "cp" {
                    try fm.copyItem(at: src, to: dst)
                } else {
                    try fm.moveItem(at: src, to: dst)
                }
                return Result(output: "", exitCode: 0)
            } catch {
                return fail("\(cmd): \(error.localizedDescription)")
            }
        case "rm":
            let recursive = rest.contains { $0.hasPrefix("-") && $0.contains("r") }
            let paths = rest.filter { !$0.hasPrefix("-") }
            guard !paths.isEmpty else { return fail("rm: butuh path") }
            for arg in paths {
                guard let url = resolve(arg) else {
                    return fail("rm: path di luar folder aman ditolak: \(arg)")
                }
                guard url.path != root.path else {
                    return fail("rm: menolak menghapus folder root aman")
                }
                var isDir: ObjCBool = false
                guard fm.fileExists(atPath: url.path, isDirectory: &isDir) else {
                    return fail("rm: tidak ada: \(arg)")
                }
                if isDir.boolValue && !recursive {
                    return fail("rm: \(arg) folder, pakai rm -r")
                }
                do {
                    try fm.removeItem(at: url)
                } catch {
                    return fail("rm: \(arg): \(error.localizedDescription)")
                }
            }
            return Result(output: "", exitCode: 0)
        case "grep":
            let flags = rest.filter { $0.hasPrefix("-") }.joined()
            let positional = rest.filter { !$0.hasPrefix("-") }
            guard let pattern = positional.first else {
                return fail("grep: pakai grep [-inv] pola [file]", 2)
            }
            var text = stdin
            if positional.count > 1 {
                guard let url = resolve(positional[1]),
                      let content = readText(url) else {
                    return fail("grep: tidak bisa dibaca: \(positional[1])", 2)
                }
                text = content
            }
            var matched: [String] = []
            for (idx, line) in text.components(separatedBy: "\n").enumerated() {
                var hit = flags.contains("i")
                    ? line.localizedCaseInsensitiveContains(pattern)
                    : line.contains(pattern)
                if flags.contains("v") { hit = !hit }
                if hit {
                    matched.append(flags.contains("n")
                                   ? "\(idx + 1):\(line)" : line)
                }
            }
            return Result(output: matched.isEmpty
                          ? "" : matched.joined(separator: "\n") + "\n",
                          exitCode: matched.isEmpty ? 1 : 0)
        case "find":
            var namePattern: String? = nil
            var startArg = "."
            var i = 0
            while i < rest.count {
                if rest[i] == "-name", i + 1 < rest.count {
                    namePattern = rest[i + 1]
                    i += 2
                } else if !rest[i].hasPrefix("-") {
                    startArg = rest[i]
                    i += 1
                } else {
                    i += 1
                }
            }
            guard let start = resolve(startArg) else {
                return fail("find: path di luar folder aman ditolak: \(startArg)")
            }
            var results: [String] = []
            if let enumerator = fm.enumerator(atPath: start.path) {
                for case let rel as String in enumerator {
                    if results.count >= 500 { break }
                    if let namePattern {
                        let name = (rel as NSString).lastPathComponent
                        let needle = namePattern.replacingOccurrences(
                            of: "*", with: "")
                        if !needle.isEmpty && !name.contains(needle) { continue }
                    }
                    results.append(displayPath(
                        start.appendingPathComponent(rel)))
                }
            }
            return Result(output: results.isEmpty
                          ? "" : results.joined(separator: "\n") + "\n",
                          exitCode: 0)
        case "head", "tail":
            var count = 10
            var positional: [String] = []
            var i = 0
            while i < rest.count {
                if rest[i] == "-n", i + 1 < rest.count {
                    count = Int(rest[i + 1]) ?? 10
                    i += 2
                } else if rest[i].hasPrefix("-"),
                          let n = Int(rest[i].dropFirst()) {
                    count = n
                    i += 1
                } else {
                    positional.append(rest[i])
                    i += 1
                }
            }
            var text = stdin
            if let file = positional.first {
                guard let url = resolve(file),
                      let content = readText(url) else {
                    return fail("\(cmd): tidak bisa dibaca: \(file)")
                }
                text = content
            }
            var lines = text.components(separatedBy: "\n")
            if lines.last == "" { lines.removeLast() }
            let slice = cmd == "head" ? Array(lines.prefix(count))
                                      : Array(lines.suffix(count))
            return Result(output: slice.isEmpty
                          ? "" : slice.joined(separator: "\n") + "\n",
                          exitCode: 0)
        case "wc":
            let flags = rest.filter { $0.hasPrefix("-") }.joined()
            let positional = rest.filter { !$0.hasPrefix("-") }
            var text = stdin
            if let file = positional.first {
                guard let url = resolve(file),
                      let content = readText(url) else {
                    return fail("wc: tidak bisa dibaca: \(file)")
                }
                text = content
            }
            let lineCount = text.isEmpty ? 0
                : text.components(separatedBy: "\n")
                    .filter { !$0.isEmpty || text.hasSuffix("\n") }.count
                    - (text.hasSuffix("\n") ? 1 : 0)
            let wordCount = text.split(whereSeparator: {
                $0 == " " || $0 == "\n" || $0 == "\t"
            }).count
            let byteCount = text.utf8.count
            var parts: [String] = []
            if flags.isEmpty || flags.contains("l") {
                parts.append("\(max(lineCount, 0))")
            }
            if flags.isEmpty || flags.contains("w") {
                parts.append("\(wordCount)")
            }
            if flags.isEmpty || flags.contains("c") {
                parts.append("\(byteCount)")
            }
            return Result(output: parts.joined(separator: " ") + "\n",
                          exitCode: 0)
        case "date":
            let formatter = DateFormatter()
            formatter.dateFormat = "EEE MMM d HH:mm:ss zzz yyyy"
            formatter.locale = Locale(identifier: "en_US_POSIX")
            return Result(output: formatter.string(from: Date()) + "\n",
                          exitCode: 0)
        case "whoami":
            #if targetEnvironment(macCatalyst)
            return Result(output: NSUserName() + "\n", exitCode: 0)
            #else
            return Result(output: "mobile\n", exitCode: 0)
            #endif
        case "id":
            #if targetEnvironment(macCatalyst)
            let safeUser = NSUserName()
            #else
            let safeUser = "mobile"
            #endif
            return Result(
                output: "uid=\(getuid())(\(safeUser)) "
                    + "gid=\(getgid())(\(safeUser)) "
                    + "mode=Local Shell Aman (sandbox)\n",
                exitCode: 0)
        case "uname":
            let version = ProcessInfo.processInfo.operatingSystemVersion
            if rest.contains("-a") {
                #if targetEnvironment(macCatalyst)
                return Result(
                    output: "Darwin \(ProcessInfo.processInfo.hostName) "
                        + "macOS \(version.majorVersion).\(version.minorVersion)."
                        + "\(version.patchVersion) (Local Shell Aman)\n",
                    exitCode: 0)
                #else
                return Result(
                    output: "Darwin \(ProcessInfo.processInfo.hostName) "
                        + "iOS \(version.majorVersion).\(version.minorVersion)."
                        + "\(version.patchVersion) arm64 (Local Shell Aman)\n",
                    exitCode: 0)
                #endif
            }
            return Result(output: "Darwin\n", exitCode: 0)
        case "env":
            return Result(output: """
            HOME=\(displayPath(root))
            PWD=\(displayPath(cwd))
            SHELL=mjr-safe
            PATH=/usr/bin:/bin (interpreter in-process, bukan binary sistem)
            MODE=Local Shell Aman\n
            """, exitCode: 0)
        case "clear":
            return Result(output: "", exitCode: 0, clear: true)
        case "exit":
            return Result(
                output: "Sesi Local Shell Aman tetap di layar ini; "
                    + "keluar layar untuk menutup.\n",
                exitCode: 0)
        default:
            #if targetEnvironment(macCatalyst)
            return fail("\(cmd): perintah tidak dikenal di Local Shell Aman. "
                        + "Ketik help. Perintah sistem butuh shell "
                        + "Mac asli (spawn ditolak di sesi ini).", 127)
            #else
            return fail("\(cmd): perintah tidak dikenal di Local Shell Aman. "
                        + "Ketik help. Perintah sistem butuh mode "
                        + "TrollStore/jailbreak.", 127)
            #endif
        }
    }
}

// MARK: - Controller PTY + probe mode

final class LocalTerminalController: NSObject, ObservableObject,
    SwiftTerm.TerminalViewDelegate {
    @Published var mode: LocalTerminalMode = .probing
    @Published var probeLog = ""
    @Published var shellPath = ""
    @Published var sessionAlive = false
    // Root Shell: default OFF, tidak persisten, reset saat keluar
    // layar. rootActive hanya true sesudah uid 0 terverifikasi.
    @Published var rootActive = false
    @Published var rootVerifying = false
    @Published var rootStatus = ""

    weak var view: SwiftTerm.TerminalView?
    private var pendingBytes: [UInt8] = []
    private var masterFD: Int32 = -1
    private var childPID: pid_t = 0
    private var readSource: DispatchSourceRead?
    private var cols = 80
    private var rows = 24
    private let safeShell = SafeShell(root: LocalTerminalPaths.root)
    private var probed = false
    private var activeShell = ""
    private var activeCwd: URL? = nil
    private var activePathEnv = "/usr/bin:/bin:/usr/sbin:/sbin"
    private var activeJailbreak = false
    private var rootVerifyBuffer = ""
    private var rootVerifyDeadline: Date? = nil

    private func log(_ line: String) {
        DispatchQueue.main.async { self.probeLog += line + "\n" }
    }

    func feed(_ text: String) {
        feedBytes(Array(text.utf8))
    }

    func feedBytes(_ bytes: [UInt8]) {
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

    // Akses luar container: sandbox menolak listing folder data app
    // lain / preferensi mobile; unsandboxed (mobile) umumnya bisa.
    private func outsideContainerProbe() -> Bool {
        let candidates = [
            "/var/mobile/Containers/Data/Application",
            "/private/var/mobile/Containers/Data/Application",
            "/var/mobile/Library/Preferences",
        ]
        for path in candidates {
            if access(path, R_OK | X_OK) == 0 {
                log("akses luar container: OK (\(path))")
                return true
            }
        }
        log("akses luar container: gagal (errno \(errno) "
            + "\(String(cString: strerror(errno))))")
        return false
    }

    private func jailbreakBootstrap() -> String? {
        let shells = ["/var/jb/bin/sh", "/var/jb/usr/bin/sh"]
        for shell in shells where access(shell, X_OK) == 0 {
            log("bootstrap jailbreak: \(shell) ada")
            return shell
        }
        let aptPaths = ["/var/jb/usr/bin/apt", "/var/jb/usr/bin/dpkg",
                        "/usr/bin/apt", "/usr/bin/dpkg"]
        for apt in aptPaths where access(apt, X_OK) == 0 {
            log("bootstrap jailbreak: \(apt) ada")
            return access("/bin/sh", X_OK) == 0 ? "/bin/sh" : nil
        }
        log("bootstrap jailbreak: tidak terdeteksi (/var/jb tidak ada)")
        return nil
    }

    func startProbeIfNeeded() {
        guard !probed else { return }
        probed = true
        probe()
    }

    func recheck() {
        stopSession()
        DispatchQueue.main.async {
            self.probeLog = ""
            self.mode = .probing
            self.shellPath = ""
            self.rootActive = false
            self.rootVerifying = false
            self.rootStatus = ""
        }
        feed("\r\n— Cek ulang mode —\r\n")
        DispatchQueue.global(qos: .userInitiated).asyncAfter(
            deadline: .now() + 0.2) { self.probe() }
    }

    private func probe() {
        #if targetEnvironment(macCatalyst)
        probeMac()
        return
        #else
        let root = LocalTerminalPaths.root
        log("uid=\(getuid()) gid=\(getgid()) cwd=\(root.path)")
        log("entitlement tidak bisa dibaca langsung dari app; "
            + "mode dari hasil probe di bawah")
        let outside = outsideContainerProbe()
        let jbShell = jailbreakBootstrap()

        var candidates: [(shell: String, jailbreak: Bool)] = []
        if let jbShell { candidates.append((jbShell, true)) }
        for shell in ["/bin/sh", "/bin/zsh"] where shell != jbShell {
            candidates.append((shell, false))
        }

        for candidate in candidates {
            guard access(candidate.shell, X_OK) == 0 else {
                log("spawn \(candidate.shell): file tidak ada/tidak executable")
                continue
            }
            let pathEnv = candidate.jailbreak
                ? "/var/jb/usr/bin:/var/jb/bin:/usr/bin:/bin:/usr/sbin:/sbin"
                : "/usr/bin:/bin:/usr/sbin:/sbin"
            let result = spawnPTY(shell: candidate.shell, cwd: root,
                                  pathEnv: pathEnv)
            switch result {
            case .success:
                let detected: LocalTerminalMode = candidate.jailbreak
                    ? .jailbreak : .trollStore
                log("spawn \(candidate.shell) via PTY: OK "
                    + "(pid \(childPID))")
                if !candidate.jailbreak && !outside {
                    log("catatan: spawn berhasil tapi akses luar container "
                        + "terbatas; label TrollStore dari spawn OK")
                }
                self.activeShell = candidate.shell
                self.activeCwd = root
                self.activePathEnv = pathEnv
                self.activeJailbreak = candidate.jailbreak
                DispatchQueue.main.async {
                    self.mode = detected
                    self.shellPath = candidate.shell
                    self.sessionAlive = true
                    self.rootActive = false
                    self.rootVerifying = false
                    self.rootStatus = ""
                }
                feed("MJR Local Terminal — mode \(detected.rawValue)\r\n"
                     + "shell \(candidate.shell), cwd Documents/MJR Files. "
                     + "Ketik id untuk verifikasi user.\r\n")
                return
            case .failure(let message):
                log("spawn \(candidate.shell) via PTY: gagal — \(message)")
            }
        }

        log("semua spawn shell gagal -> Local Shell Aman")
        DispatchQueue.main.async {
            self.mode = .safe
            self.shellPath = "interpreter in-process"
            self.sessionAlive = true
        }
        feed("MJR Local Terminal — Local Shell Aman\r\n"
             + "Interpreter in-process, dikurung di Documents/MJR Files. "
             + "Ketik help.\r\n" + safeShell.prompt)
        #endif
    }

    #if targetEnvironment(macCatalyst)
    // Probe Mac: hanya spawn shell asli Mac. Tidak ada
    // probe jailbreak/TrollStore/akses luar container/
    // persona — semuanya konsep iOS.
    private func probeMac() {
        let home = LocalTerminalPaths.home
        log("uid=\(getuid()) gid=\(getgid()) user=\(NSUserName()) "
            + "cwd=\(home.path)")
        log("mode macOS: spawn shell asli Mac lewat PTY, "
            + "root tidak dicoba")
        let pathEnv = "/opt/homebrew/bin:/usr/local/bin:"
            + "/usr/bin:/bin:/usr/sbin:/sbin"
        for shell in ["/bin/zsh", "/bin/bash", "/bin/sh"] {
            guard access(shell, X_OK) == 0 else {
                log("spawn \(shell): file tidak ada/tidak executable")
                continue
            }
            let result = spawnPTY(shell: shell, cwd: home,
                                  pathEnv: pathEnv,
                                  homeURL: home,
                                  userName: NSUserName())
            switch result {
            case .success:
                log("spawn \(shell) via PTY: OK (pid \(childPID))")
                self.activeShell = shell
                self.activeCwd = home
                self.activePathEnv = pathEnv
                self.activeJailbreak = false
                DispatchQueue.main.async {
                    self.mode = .macOS
                    self.shellPath = shell
                    self.sessionAlive = true
                    self.rootActive = false
                    self.rootVerifying = false
                    self.rootStatus = ""
                }
                feed("MJR Local Terminal — macOS\r\n"
                     + "shell \(shell), cwd \(home.path). "
                     + "Ketik id untuk verifikasi user.\r\n")
                return
            case .failure(let message):
                log("spawn \(shell) via PTY: gagal — \(message)")
            }
        }
        log("semua spawn shell Mac gagal -> Local Shell Aman "
            + "(kemungkinan sandbox app menolak exec)")
        DispatchQueue.main.async {
            self.mode = .safe
            self.shellPath = "interpreter in-process"
            self.sessionAlive = true
        }
        feed("MJR Local Terminal — Local Shell Aman\r\n"
             + "Spawn shell Mac ditolak (kemungkinan sandbox). "
             + "Interpreter in-process, dikurung di "
             + "Documents/MJR Files. Ketik help.\r\n"
             + safeShell.prompt)
    }
    #endif

    private enum SpawnResult {
        case success
        case failure(String)
    }

    private func spawnPTY(shell: String, cwd: URL,
                          pathEnv: String,
                          rootPersona: Bool = false,
                          argvOverride: [String]? = nil,
                          asRoot: Bool = false,
                          homeURL: URL? = nil,
                          userName: String? = nil) -> SpawnResult {
        let master = posix_openpt(O_RDWR | O_NOCTTY)
        guard master >= 0 else {
            return .failure("posix_openpt errno \(errno) "
                            + String(cString: strerror(errno)))
        }
        guard grantpt(master) == 0, unlockpt(master) == 0,
              let slaveName = ptsname(master) else {
            let message = "grantpt/unlockpt errno \(errno) "
                + String(cString: strerror(errno))
            close(master)
            return .failure(message)
        }
        let slave = open(slaveName, O_RDWR | O_NOCTTY)
        guard slave >= 0 else {
            let message = "open slave errno \(errno) "
                + String(cString: strerror(errno))
            close(master)
            return .failure(message)
        }

        var actions: posix_spawn_file_actions_t? = nil
        posix_spawn_file_actions_init(&actions)
        posix_spawn_file_actions_adddup2(&actions, slave, STDIN_FILENO)
        posix_spawn_file_actions_adddup2(&actions, slave, STDOUT_FILENO)
        posix_spawn_file_actions_adddup2(&actions, slave, STDERR_FILENO)
        posix_spawn_file_actions_addclose(&actions, master)
        posix_spawn_file_actions_addclose(&actions, slave)

        var attr: posix_spawnattr_t? = nil
        posix_spawnattr_init(&attr)
        posix_spawnattr_setflags(&attr, Int16(POSIX_SPAWN_SETSID))
        if rootPersona, let personaError = applyPersonaRoot(&attr) {
            posix_spawn_file_actions_destroy(&actions)
            posix_spawnattr_destroy(&attr)
            close(slave)
            close(master)
            return .failure(personaError)
        }

        // cd ke HOME (Documents/MJR Files) lalu exec shell interaktif;
        // menghindari posix_spawn_file_actions_addchdir_np yang
        // ketersediaannya beda-beda antar versi iOS.
        let argvStrings = argvOverride ?? [shell, "-c",
                           "cd \"$HOME\" 2>/dev/null; exec \"$0\" -i", shell]
        // Mac: HOME/cwd home user + USER nama Mac.
        // iOS: HOME=cwd Documents/MJR Files, USER mobile,
        // persis seperti sebelumnya (homeURL/userName nil).
        let homePath = (homeURL ?? cwd).path
        let envUser = asRoot ? "root" : (userName ?? "mobile")
        #if targetEnvironment(macCatalyst)
        let prompt = "PS1=\\u@\\h:\\w\\$ "
        #else
        let prompt = asRoot ? "PS1=\\u@iphone:\\w# "
                            : "PS1=\\u@iphone:\\w\\$ "
        #endif
        let envStrings = [
            "HOME=\(homePath)",
            "PWD=\(cwd.path)",
            "PATH=\(pathEnv)",
            "TERM=xterm-256color",
            "LANG=en_US.UTF-8",
            "USER=\(envUser)",
            "LOGNAME=\(envUser)",
            "SHELL=\(shell)",
            "COLUMNS=\(cols)",
            "LINES=\(rows)",
            prompt,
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
        let rc = posix_spawn(&pid, shell, &actions, &attr, &argv, &envp)
        close(slave)
        guard rc == 0 else {
            close(master)
            return .failure("posix_spawn errno \(rc) "
                            + String(cString: strerror(rc)))
        }
        // Spawn yang langsung mati (sandbox membunuh exec) bukan bukti
        // mode unsandboxed: beri jeda singkat lalu cek masih hidup.
        usleep(150_000)
        var status: Int32 = 0
        let waited = waitpid(pid, &status, WNOHANG)
        if waited == pid {
            close(master)
            return .failure("shell langsung keluar, status \(status)")
        }

        masterFD = master
        childPID = pid
        applyWindowSize()
        let source = DispatchSource.makeReadSource(
            fileDescriptor: master, queue: .global(qos: .userInitiated))
        source.setEventHandler { [weak self] in
            guard let self else { return }
            var buffer = [UInt8](repeating: 0, count: 8192)
            let count = read(master, &buffer, buffer.count)
            if count > 0 {
                let bytes = Array(buffer.prefix(count))
                self.scanRootVerification(bytes)
                self.feedBytes(bytes)
            } else {
                self.handleSessionEnded()
            }
        }
        source.setCancelHandler { close(master) }
        readSource = source
        source.resume()
        return .success
    }

    private func handleSessionEnded() {
        let pid = childPID
        readSource?.cancel()
        readSource = nil
        masterFD = -1
        childPID = 0
        if pid > 0 {
            var status: Int32 = 0
            _ = waitpid(pid, &status, WNOHANG)
        }
        rootVerifyDeadline = nil
        DispatchQueue.main.async {
            self.sessionAlive = false
            self.rootActive = false
            self.rootVerifying = false
            if !self.rootStatus.isEmpty {
                self.rootStatus = "Sesi berakhir, root OFF."
            }
        }
        feed("\r\n[sesi shell berakhir — Cek Ulang Mode untuk mulai lagi]\r\n")
    }

    private func killProcess() {
        readSource?.cancel()
        readSource = nil
        masterFD = -1
        if childPID > 0 {
            kill(childPID, SIGTERM)
            var status: Int32 = 0
            _ = waitpid(childPID, &status, WNOHANG)
            childPID = 0
        }
    }

    // Keluar layar / cek ulang: proses mati dan root reset OFF,
    // tidak persisten.
    func stopSession() {
        killProcess()
        rootVerifyDeadline = nil
        rootVerifyBuffer = ""
        DispatchQueue.main.async {
            self.sessionAlive = false
            self.rootActive = false
            self.rootVerifying = false
            self.rootStatus = ""
        }
    }

    // MARK: - Root Shell (persona-mgmt TrollStore / sudo jailbreak)
    //
    // Root tidak pernah otomatis dan tidak persisten. Jalur utama
    // persona private API via dlsym (simbol tidak ada = error jujur,
    // bukan crash). Root hanya diklaim aktif sesudah uid 0
    // terverifikasi: probe internal `id -u` untuk persona, output
    // `id -u` di PTY untuk sudo. Gagal = kembali shell mobile.

    private func applyPersonaRoot(
        _ attr: UnsafeMutablePointer<posix_spawnattr_t?>,
        logResult: Bool = false) -> String? {
        #if targetEnvironment(macCatalyst)
        // Persona khusus iOS/TrollStore; tidak pernah
        // dicoba di Mac.
        return "persona root tidak tersedia di macOS"
        #else
        typealias SetPersona = @convention(c) (
            UnsafeMutablePointer<posix_spawnattr_t?>, uid_t, UInt32) -> Int32
        typealias SetPersonaID = @convention(c) (
            UnsafeMutablePointer<posix_spawnattr_t?>, uid_t) -> Int32
        let rtldDefault = UnsafeMutableRawPointer(bitPattern: -2)
        guard let personaSymbol = dlsym(
                rtldDefault, "posix_spawnattr_set_persona_np"),
              let uidSymbol = dlsym(
                rtldDefault, "posix_spawnattr_set_persona_uid_np"),
              let gidSymbol = dlsym(
                rtldDefault, "posix_spawnattr_set_persona_gid_np") else {
            if logResult {
                log("persona API: TIDAK ADA "
                    + "(posix_spawnattr_set_persona_np tidak ditemukan)")
            }
            return "persona API tidak ada di iOS ini "
                + "(posix_spawnattr_set_persona_np)"
        }
        if logResult { log("persona API: ada") }
        let setPersona = unsafeBitCast(personaSymbol, to: SetPersona.self)
        let setPersonaUID = unsafeBitCast(uidSymbol, to: SetPersonaID.self)
        let setPersonaGID = unsafeBitCast(gidSymbol, to: SetPersonaID.self)
        // Persona 99 + POSIX_SPAWN_PERSONA_FLAGS_OVERRIDE (1), uid/gid 0.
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

    // Probe internal: spawn `id -u` persona root lewat pipe (bukan
    // PTY), baca uid-nya. Ini bukti root, bukan klaim dari spawn OK.
    private func capturePersonaUID() -> (uid: Int?, error: String) {
        var pipeFDs: [Int32] = [0, 0]
        guard pipe(&pipeFDs) == 0 else {
            return (nil, "pipe errno \(errno) "
                    + String(cString: strerror(errno)))
        }
        var actions: posix_spawn_file_actions_t? = nil
        posix_spawn_file_actions_init(&actions)
        posix_spawn_file_actions_adddup2(&actions, pipeFDs[1], STDOUT_FILENO)
        posix_spawn_file_actions_adddup2(&actions, pipeFDs[1], STDERR_FILENO)
        posix_spawn_file_actions_addclose(&actions, pipeFDs[0])
        posix_spawn_file_actions_addclose(&actions, pipeFDs[1])
        var attr: posix_spawnattr_t? = nil
        posix_spawnattr_init(&attr)
        if let personaError = applyPersonaRoot(&attr, logResult: true) {
            posix_spawn_file_actions_destroy(&actions)
            posix_spawnattr_destroy(&attr)
            close(pipeFDs[0])
            close(pipeFDs[1])
            return (nil, personaError)
        }
        let argvStrings = [activeShell, "-c", "id -u"]
        let envStrings = [
            "HOME=\(LocalTerminalPaths.root.path)",
            "PATH=\(activePathEnv)",
            "USER=root",
            "LOGNAME=root",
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
        let rc = posix_spawn(&pid, activeShell, &actions, &attr,
                             &argv, &envp)
        close(pipeFDs[1])
        guard rc == 0 else {
            close(pipeFDs[0])
            return (nil, "root spawn id errno \(rc) "
                    + String(cString: strerror(rc)))
        }
        _ = fcntl(pipeFDs[0], F_SETFL, O_NONBLOCK)
        var output = ""
        var status: Int32 = 0
        let deadline = Date().addingTimeInterval(3)
        var exited = false
        while Date() < deadline {
            var buffer = [UInt8](repeating: 0, count: 4096)
            let count = read(pipeFDs[0], &buffer, buffer.count)
            if count > 0 {
                output += String(decoding: buffer.prefix(count),
                                 as: UTF8.self)
            }
            if waitpid(pid, &status, WNOHANG) == pid {
                exited = true
                // Baca sisa output sesudah proses keluar.
                while true {
                    let rest = read(pipeFDs[0], &buffer, buffer.count)
                    if rest <= 0 { break }
                    output += String(decoding: buffer.prefix(rest),
                                     as: UTF8.self)
                }
                break
            }
            usleep(50_000)
        }
        if !exited {
            kill(pid, SIGKILL)
            _ = waitpid(pid, &status, 0)
            close(pipeFDs[0])
            return (nil, "probe id -u root timeout 3 detik")
        }
        close(pipeFDs[0])
        let firstLine = output
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .first { !$0.isEmpty } ?? ""
        if let uid = Int(firstLine) {
            return (uid, "")
        }
        return (nil, "output id -u tidak terbaca: "
                + output.trimmingCharacters(in: .whitespacesAndNewlines)
                    .prefix(120))
    }

    private func setRootState(active: Bool, verifying: Bool,
                              status: String) {
        DispatchQueue.main.async {
            self.rootActive = active
            self.rootVerifying = verifying
            self.rootStatus = status
        }
    }

    private func respawnMobile(status: String) {
        rootVerifyDeadline = nil
        rootVerifyBuffer = ""
        #if targetEnvironment(macCatalyst)
        let cwd = activeCwd ?? LocalTerminalPaths.home
        let result = spawnPTY(shell: activeShell,
                              cwd: cwd,
                              pathEnv: activePathEnv,
                              homeURL: cwd,
                              userName: NSUserName())
        #else
        let result = spawnPTY(shell: activeShell,
                              cwd: LocalTerminalPaths.root,
                              pathEnv: activePathEnv)
        #endif
        switch result {
        case .success:
            DispatchQueue.main.async { self.sessionAlive = true }
            setRootState(active: false, verifying: false, status: status)
            #if targetEnvironment(macCatalyst)
            feed("\r\n[shell Mac — ketik id untuk verifikasi "
                 + "user]\r\n")
            #else
            feed("\r\n[shell mobile — ketik id untuk verifikasi "
                 + "uid 501]\r\n")
            #endif
        case .failure(let message):
            DispatchQueue.main.async { self.sessionAlive = false }
            setRootState(active: false, verifying: false,
                         status: status + " Restart shell mobile juga "
                             + "gagal: \(message). Tekan Cek Ulang Mode.")
            log("restart shell mobile: gagal — \(message)")
        }
    }

    func setRoot(_ enabled: Bool) {
        #if targetEnvironment(macCatalyst)
        // Root Shell dimatikan di Mac: tidak ada persona,
        // tidak ada sudo otomatis dari app ini.
        setRootState(
            active: false, verifying: false,
            status: "Root Shell tidak tersedia di macOS. "
                + "Butuh root: pakai Terminal.app + sudo "
                + "sendiri di luar app ini.")
        return
        #else
        guard mode == .trollStore || mode == .jailbreak,
              !activeShell.isEmpty else { return }
        DispatchQueue.global(qos: .userInitiated).async {
            if !enabled {
                self.killProcess()
                self.log("root dimatikan user, restart shell mobile")
                self.respawnMobile(
                    status: "Root OFF, shell mobile lagi.")
                return
            }
            self.setRootState(active: false, verifying: true,
                              status: "Memverifikasi root (probe id -u)…")
            self.killProcess()
            self.log("root diminta user sesudah konfirmasi; "
                     + "persona-mgmt diasumsikan dari hasil spawn "
                     + "(entitlement tidak bisa dibaca langsung)")
            let probe = self.capturePersonaUID()
            if let uid = probe.uid {
                self.log("root probe id -u: uid \(uid)")
                if uid == 0 {
                    let result = self.spawnPTY(
                        shell: self.activeShell,
                        cwd: LocalTerminalPaths.root,
                        pathEnv: self.activePathEnv,
                        rootPersona: true, asRoot: true)
                    switch result {
                    case .success:
                        DispatchQueue.main.async {
                            self.sessionAlive = true
                        }
                        self.setRootState(
                            active: true, verifying: false,
                            status: "ROOT aktif via persona-mgmt, "
                                + "uid 0 terverifikasi.")
                        self.log("root spawn PTY: OK "
                                 + "(persona-mgmt, uid 0 terverifikasi)")
                        self.feed("\r\n⚠ ROOT SHELL AKTIF (uid 0) — "
                                  + "perintah bisa menghapus/merusak "
                                  + "sistem. Matikan toggle Root "
                                  + "Shell untuk kembali mobile.\r\n")
                        return
                    case .failure(let message):
                        self.log("root spawn PTY: gagal — \(message)")
                        self.rootFallback(
                            reason: "Gagal root: uid 0 terbukti tapi "
                                + "spawn PTY root gagal (\(message)).")
                        return
                    }
                }
                self.rootFallback(
                    reason: "Gagal root: spawn persona berhasil tapi "
                        + "uid \(uid), bukan 0. Entitlement "
                        + "persona-mgmt kemungkinan tidak aktif.")
                return
            }
            self.log("root probe id -u: gagal — \(probe.error)")
            self.rootFallback(
                reason: "Gagal root via persona: \(probe.error).")
        }
        #endif
    }

    // Persona gagal: jailbreak boleh coba sudo -s (konfirmasi yang
    // sama sudah lewat), selain itu kembali mobile dengan status
    // gagal yang jujur.
    private func rootFallback(reason: String) {
        let sudo = "/var/jb/usr/bin/sudo"
        if activeJailbreak, access(sudo, X_OK) == 0 {
            log("jalur root cadangan: \(sudo) -s")
            let result = spawnPTY(
                shell: sudo, cwd: LocalTerminalPaths.root,
                pathEnv: activePathEnv,
                argvOverride: [sudo, "-s"], asRoot: true)
            switch result {
            case .success:
                DispatchQueue.main.async { self.sessionAlive = true }
                rootVerifyBuffer = ""
                let deadline = Date().addingTimeInterval(60)
                rootVerifyDeadline = deadline
                setRootState(
                    active: false, verifying: true,
                    status: "Persona gagal, mencoba sudo -s. Ketik "
                        + "password di terminal bila diminta "
                        + "(tidak disimpan); menunggu verifikasi "
                        + "uid 0 dari id -u.")
                feed("\r\n[persona gagal — sudo -s, ketik password "
                     + "bila diminta]\r\n")
                DispatchQueue.global(qos: .userInitiated)
                    .asyncAfter(deadline: .now() + 0.7) {
                        self.writeToPTY(Array("id -u\n".utf8))
                    }
                DispatchQueue.global(qos: .userInitiated)
                    .asyncAfter(deadline: .now() + 60) {
                        guard self.rootVerifyDeadline == deadline else {
                            return
                        }
                        self.log("root sudo: verifikasi uid 0 timeout")
                        self.killProcess()
                        self.respawnMobile(
                            status: "Gagal root via sudo: uid 0 tidak "
                                + "terverifikasi dalam 60 detik "
                                + "(password salah/tidak diisi?). "
                                + "Kembali shell mobile.")
                    }
                return
            case .failure(let message):
                log("root sudo spawn: gagal — \(message)")
                respawnMobile(status: reason
                              + " Sudo juga gagal: \(message). "
                              + "Kembali shell mobile.")
                return
            }
        }
        respawnMobile(status: reason + " Kembali shell mobile.")
    }

    // Jalur sudo: root hanya diklaim sesudah output id -u di PTY
    // menunjukkan baris "0" atau uid=0.
    private func scanRootVerification(_ bytes: [UInt8]) {
        guard rootVerifyDeadline != nil else { return }
        rootVerifyBuffer += String(decoding: bytes, as: UTF8.self)
        if rootVerifyBuffer.count > 8192 {
            rootVerifyBuffer = String(rootVerifyBuffer.suffix(4096))
        }
        let lines = rootVerifyBuffer
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
        guard lines.contains("0")
                || rootVerifyBuffer.contains("uid=0(") else { return }
        rootVerifyDeadline = nil
        rootVerifyBuffer = ""
        log("root sudo: uid 0 terverifikasi dari output id -u")
        setRootState(active: true, verifying: false,
                     status: "ROOT aktif via sudo -s, "
                         + "uid 0 terverifikasi.")
        feed("\r\n⚠ ROOT SHELL AKTIF (uid 0 via sudo) — matikan "
             + "toggle Root Shell untuk kembali mobile.\r\n")
    }

    private func applyWindowSize() {
        guard masterFD >= 0 else { return }
        var ws = winsize(ws_row: UInt16(max(rows, 1)),
                         ws_col: UInt16(max(cols, 1)),
                         ws_xpixel: 0, ws_ypixel: 0)
        // ioctl variadic tidak bisa dipanggil langsung dari Swift;
        // lewat dlsym dengan signature tetap.
        typealias IoctlFn = @convention(c) (
            Int32, UInt, UnsafeMutablePointer<winsize>) -> Int32
        let rtldDefault = UnsafeMutableRawPointer(bitPattern: -2)
        if let symbol = dlsym(rtldDefault, "ioctl") {
            let ioctlFn = unsafeBitCast(symbol, to: IoctlFn.self)
            _ = ioctlFn(masterFD, UInt(TIOCSWINSZ), &ws)
        }
    }

    func writeToPTY(_ bytes: [UInt8]) {
        guard masterFD >= 0 else { return }
        bytes.withUnsafeBufferPointer { buffer in
            guard let base = buffer.baseAddress else { return }
            var written = 0
            while written < bytes.count {
                let n = write(masterFD, base + written,
                              bytes.count - written)
                if n <= 0 { break }
                written += n
            }
        }
    }

    // Perintah dari command bar / chip cepat.
    func sendCommand(_ command: String) {
        let trimmed = command.trimmingCharacters(in: .whitespaces)
        if mode == .safe {
            feed(trimmed + "\r\n")
            let result = safeShell.run(trimmed)
            if result.clear {
                feed("\u{1B}[H\u{1B}[2J")
            }
            if !result.output.isEmpty {
                feed(result.output.replacingOccurrences(of: "\n",
                                                        with: "\r\n"))
            }
            feed("[exit \(result.exitCode)]\r\n" + safeShell.prompt)
        } else if sessionAlive {
            writeToPTY(Array((trimmed + "\n").utf8))
        } else {
            feed("Sesi belum jalan. Tekan Cek Ulang Mode.\r\n")
        }
    }

    func sendCtrlC() {
        if mode == .safe {
            feed("^C\r\n" + safeShell.prompt)
        } else {
            writeToPTY([0x03])
        }
    }

    func clearScreen() {
        feed("\u{1B}[H\u{1B}[2J")
        if mode == .safe { feed(safeShell.prompt) }
    }

    // MARK: SwiftTerm.TerminalViewDelegate
    func send(source: SwiftTerm.TerminalView, data: ArraySlice<UInt8>) {
        if mode == .safe {
            // Ketik langsung di terminal safe: kumpulkan per baris.
            handleSafeKeystrokes(Array(data))
        } else {
            writeToPTY(Array(data))
        }
    }

    private var safeLineBuffer = ""
    private func handleSafeKeystrokes(_ bytes: [UInt8]) {
        for byte in bytes {
            switch byte {
            case 0x0D, 0x0A:
                feed("\r\n")
                let line = safeLineBuffer
                safeLineBuffer = ""
                let result = safeShell.run(
                    line.trimmingCharacters(in: .whitespaces))
                if result.clear { feed("\u{1B}[H\u{1B}[2J") }
                if !result.output.isEmpty {
                    feed(result.output.replacingOccurrences(of: "\n",
                                                            with: "\r\n"))
                }
                feed("[exit \(result.exitCode)]\r\n" + safeShell.prompt)
            case 0x03:
                safeLineBuffer = ""
                feed("^C\r\n" + safeShell.prompt)
            case 0x7F, 0x08:
                if !safeLineBuffer.isEmpty {
                    safeLineBuffer.removeLast()
                    feed("\u{08} \u{08}")
                }
            default:
                if byte >= 0x20 {
                    let scalar = UnicodeScalar(byte)
                    safeLineBuffer.append(Character(scalar))
                    feedBytes([byte])
                }
            }
        }
    }

    func sizeChanged(source: SwiftTerm.TerminalView,
                     newCols: Int, newRows: Int) {
        cols = newCols
        rows = newRows
        applyWindowSize()
    }
    func setTerminalTitle(source: SwiftTerm.TerminalView, title: String) {}
    func hostCurrentDirectoryUpdate(source: SwiftTerm.TerminalView,
                                    directory: String?) {}
    func scrolled(source: SwiftTerm.TerminalView, position: Double) {}
    func requestOpenLink(source: SwiftTerm.TerminalView, link: String,
                         params: [String: String]) {
        if let url = URL(string: link) { UIApplication.shared.open(url) }
    }
    func rangeChanged(source: SwiftTerm.TerminalView,
                      startY: Int, endY: Int) {}
    func clipboardCopy(source: SwiftTerm.TerminalView, content: Data) {
        UIPasteboard.general.string = String(data: content, encoding: .utf8)
    }
    func iTermContent(source: SwiftTerm.TerminalView,
                      content: ArraySlice<UInt8>) {}
    func bell(source: SwiftTerm.TerminalView) {}
}


struct LocalTerminalRepresentable: UIViewRepresentable {
    let controller: LocalTerminalController

    func makeUIView(context: Context) -> SwiftTerm.TerminalView {
        let tv = SwiftTerm.TerminalView(frame: .zero)
        tv.font = UIFont.monospacedSystemFont(ofSize: 13, weight: .regular)
        tv.nativeBackgroundColor = UIColor(red: 0.03, green: 0.04,
                                           blue: 0.06, alpha: 1)
        tv.nativeForegroundColor = UIColor(red: 0.85, green: 0.92,
                                           blue: 0.88, alpha: 1)
        tv.backgroundColor = tv.nativeBackgroundColor
        applyDelegate(tv)
        return tv
    }

    func updateUIView(_ uiView: SwiftTerm.TerminalView, context: Context) {
        applyDelegate(uiView)
    }

    private func applyDelegate(_ tv: SwiftTerm.TerminalView) {
        if tv.terminalDelegate !== controller {
            tv.terminalDelegate = controller
            controller.attach(view: tv)
        }
    }
}

// MARK: - Layar Local Terminal

struct LocalTerminalView: View {
    @StateObject var controller = LocalTerminalController()
    @State var command = ""
    @State var history: [String] = []
    @State var historyIndex: Int? = nil
    @State var showProbeLog = false
    @State var showHelp = false
    @State var copied = false
    @State var showRootConfirm = false
    @State var rootConfirmedThisSession = false

    var body: some View {
        VStack(spacing: 8) {
            modeHeader
            LocalTerminalRepresentable(controller: controller)
                .clipShape(RoundedRectangle(cornerRadius: 10))
            quickChips
            commandBar
        }
        .padding(12)
        .navigationTitle("Local Terminal")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    showHelp = true
                } label: {
                    Image(systemName: "questionmark.circle")
                }
                .accessibilityLabel("Konsep mode Local Terminal")
            }
        }
        .sheet(isPresented: $showHelp) { helpSheet }
        .alert("Aktifkan Root Shell?", isPresented: $showRootConfirm) {
            Button("Batal", role: .cancel) {}
            Button("Aktifkan Root", role: .destructive) {
                rootConfirmedThisSession = true
                controller.setRoot(true)
            }
        } message: {
            Text("Root bisa menghapus dan merusak sistem, dan perintah "
                 + "yang sudah jalan tidak bisa dibatalkan. Shell "
                 + "di-restart sebagai root (uid 0) hanya bila "
                 + "terverifikasi. Lanjut hanya bila kamu paham "
                 + "risikonya.")
        }
        .onAppear {
            controller.startProbeIfNeeded()
        }
        .onDisappear {
            controller.stopSession()
        }
    }

    private var modeHeader: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Text(controller.mode.rawValue)
                    .font(.caption.bold())
                    .padding(.horizontal, 10).padding(.vertical, 4)
                    .background(controller.mode.badgeColor.opacity(0.2),
                                in: Capsule())
                    .foregroundStyle(controller.mode.badgeColor)
                if !controller.shellPath.isEmpty {
                    Text(controller.shellPath)
                        .font(.caption.monospaced())
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer()
                Button("Cek Ulang Mode") { controller.recheck() }
                    .font(.caption.bold())
            }
            Text(controller.mode.detail)
                .font(.caption)
                .foregroundStyle(.secondary)
            rootRow
            DisclosureGroup(isExpanded: $showProbeLog) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(controller.probeLog.isEmpty
                         ? "Probe belum jalan." : controller.probeLog)
                        .font(.caption2.monospaced())
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Button(copied ? "Log tersalin" : "Salin Log Probe") {
                        UIPasteboard.general.string = controller.probeLog
                        copied = true
                    }
                    .font(.caption.bold())
                }
            } label: {
                Text("Log probe").font(.caption.bold())
            }
        }
    }

    private var rootToggleBinding: Binding<Bool> {
        Binding(
            get: { controller.rootActive || controller.rootVerifying },
            set: { on in
                if on {
                    if rootConfirmedThisSession {
                        controller.setRoot(true)
                    } else {
                        showRootConfirm = true
                    }
                } else {
                    controller.setRoot(false)
                }
            })
    }

    private var rootRow: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Toggle("Root Shell", isOn: rootToggleBinding)
                    .font(.subheadline.bold())
                    .tint(.red)
                    .disabled(controller.mode == .safe
                              || controller.mode == .probing
                              || controller.mode == .macOS)
                if controller.rootActive {
                    Text("ROOT")
                        .font(.caption.bold())
                        .padding(.horizontal, 10).padding(.vertical, 4)
                        .background(SwiftUI.Color.red, in: Capsule())
                        .foregroundStyle(.white)
                } else if controller.rootVerifying {
                    Text("ROOT…")
                        .font(.caption.bold())
                        .padding(.horizontal, 10).padding(.vertical, 4)
                        .background(SwiftUI.Color.orange.opacity(0.25),
                                    in: Capsule())
                        .foregroundStyle(.orange)
                }
            }
            if controller.mode == .macOS {
                Text("Root Shell tidak tersedia di macOS: "
                     + "tidak ada persona-mgmt dan sudo otomatis "
                     + "tidak dipakai app ini. Butuh root, pakai "
                     + "Terminal.app + sudo sendiri.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else if controller.mode == .safe {
                Text("Root tidak tersedia di Local Shell Aman: "
                     + "entitlement/root helper tidak ada, hasil "
                     + "resign eSign/KSign membuangnya. Install via "
                     + "TrollStore atau jailbreak untuk root.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else if !controller.rootStatus.isEmpty {
                Text(controller.rootStatus)
                    .font(.caption)
                    .foregroundStyle(controller.rootActive
                                     || controller.rootStatus
                                         .contains("Gagal")
                                     ? SwiftUI.Color.red
                                     : SwiftUI.Color.secondary)
            } else {
                Text("Default OFF, tidak persisten. Menyalakan root "
                     + "wajib konfirmasi keras sekali per sesi; "
                     + "keluar layar root reset OFF.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var quickChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(["id", "pwd", "ls /", "uname -a", "help"],
                        id: \.self) { cmd in
                    Button(cmd) { submit(cmd) }
                        .font(.caption.monospaced().bold())
                        .padding(.horizontal, 12).padding(.vertical, 6)
                        .background(SwiftUI.Color.secondary.opacity(0.15),
                                    in: Capsule())
                }
            }
        }
    }

    private var commandBar: some View {
        HStack(spacing: 6) {
            Button {
                moveHistory(-1)
            } label: { Image(systemName: "chevron.up") }
                .accessibilityLabel("Riwayat perintah sebelumnya")
            Button {
                moveHistory(1)
            } label: { Image(systemName: "chevron.down") }
                .accessibilityLabel("Riwayat perintah berikutnya")
            TextField("Perintah…", text: $command)
                .font(.body.monospaced())
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .onSubmit { submit(command) }
                .padding(.horizontal, 10).padding(.vertical, 8)
                .background(SwiftUI.Color.secondary.opacity(0.12),
                            in: RoundedRectangle(cornerRadius: 8))
            Button("Ctrl-C") {
                controller.sendCtrlC()
            }
                .font(.caption.bold())
            Button("Clear") {
                controller.clearScreen()
            }
                .font(.caption.bold())
            Button {
                submit(command)
            } label: { Image(systemName: "paperplane.fill") }
                .accessibilityLabel("Kirim perintah")
        }
    }

    private func submit(_ raw: String) {
        let trimmed = raw.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return }
        history.append(trimmed)
        historyIndex = nil
        command = ""
        controller.sendCommand(trimmed)
    }

    private func moveHistory(_ delta: Int) {
        guard !history.isEmpty else { return }
        let next: Int
        if let index = historyIndex {
            next = min(max(index + delta, 0), history.count - 1)
        } else {
            next = delta < 0 ? history.count - 1 : history.count - 1
        }
        historyIndex = next
        command = history[next]
    }

    private var helpSheet: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    #if targetEnvironment(macCatalyst)
                    helpBlock(
                        title: "macOS → shell asli Mac",
                        body: "App spawn /bin/zsh (fallback "
                            + "/bin/bash, /bin/sh) lewat PTY "
                            + "sebagai user Mac kamu sendiri, cwd "
                            + "home. Tidak ada probe TrollStore/"
                            + "jailbreak/persona di Mac. Bila "
                            + "spawn ditolak sandbox, app jatuh "
                            + "ke Local Shell Aman in-process "
                            + "dikurung di Documents/MJR Files.")
                    helpBlock(
                        title: "Root Shell: tidak tersedia di macOS",
                        body: "Toggle Root Shell dimatikan di "
                            + "Mac: persona-mgmt khusus iOS dan "
                            + "sudo otomatis tidak dipakai. "
                            + "Butuh root, pakai Terminal.app + "
                            + "sudo sendiri di luar app ini.")
                    #else
                    helpBlock(
                        title: "Install TrollStore → TrollStore Unsandboxed",
                        body: "Build ini menanam entitlement privat "
                            + "no-sandbox + platform-application. TrollStore "
                            + "mempertahankannya, jadi app bisa spawn shell "
                            + "sistem (/bin/sh) lewat PTY sebagai user "
                            + "mobile, cwd Documents/MJR Files. Root lewat toggle "
                            + "Root Shell (persona-mgmt, uid 0 diverifikasi). "
                            + "Tidak ada apt Linux/daemon/tweak.")
                    helpBlock(
                        title: "Install eSign/KSign → Local Shell Aman",
                        body: "Resign dengan sertifikat membuang entitlement "
                            + "privat, spawn shell ditolak sandbox, dan app "
                            + "jatuh otomatis ke interpreter in-process: "
                            + "ls/cat/grep/pipe/redirect dasar, semua path "
                            + "dikurung di Documents/MJR Files.")
                    helpBlock(
                        title: "Jailbreak → Full Jailbreak",
                        body: "Bootstrap jailbreak (/var/jb, apt/dpkg "
                            + "Procursus) terdeteksi dan shell jalan lewat "
                            + "PTY dengan PATH jailbreak. Di mode ini "
                            + "apt/dpkg, root shell, daemon, dan tweak "
                            + "memang mungkin. Root lewat toggle Root Shell: "
                            + "persona dulu, bila gagal sudo -s (password "
                            + "diketik di terminal, tidak disimpan), uid 0 "
                            + "diverifikasi.")
                    helpBlock(
                        title: "Root Shell: default OFF, konfirmasi keras",
                        body: "Toggle Root Shell hanya aktif di mode "
                            + "TrollStore/jailbreak. Menyalakan wajib "
                            + "konfirmasi sekali per sesi karena root "
                            + "bisa menghapus/merusak sistem dan "
                            + "perintah tidak bisa dibatalkan. Badge "
                            + "merah ROOT hanya tampil sesudah uid 0 "
                            + "terverifikasi; gagal root dilabeli apa "
                            + "adanya dan shell kembali mobile. "
                            + "Mematikan toggle me-restart shell "
                            + "mobile, keluar layar root reset OFF. "
                            + "Safe shell tidak pernah root.")
                    helpBlock(
                        title: "Mode tidak ditebak dari installer",
                        body: "App tidak bisa membaca entitlement-nya sendiri "
                            + "dan tidak menebak dari nama/bundle. Badge "
                            + "mode murni hasil probe runtime: spawn shell "
                            + "berhasil/gagal + errno, akses luar container, "
                            + "dan path shell. Lihat Log probe, bisa disalin.")
                    #endif
                }
                .padding(16)
            }
            .navigationTitle("Konsep Mode")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Tutup") { showHelp = false }
                }
            }
        }
    }

    private func helpBlock(title: String, body: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.headline)
            Text(body).font(.subheadline).foregroundStyle(.secondary)
        }
    }
}
