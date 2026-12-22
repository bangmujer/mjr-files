import SwiftUI
import UIKit
import Citadel
import NIOSSH
import NIOCore
import SwiftTerm

// MARK: - Diff sebelum simpan

struct DiffHunk: Identifiable {
    let id: Int
    let oldLines: [String]
    let newLines: [String]
    let contextBefore: String?
    let contextAfter: String?
}

enum DiffEngine {
    static func hunks(old: String, new: String) -> [DiffHunk] {
        let a = old.components(separatedBy: "\n")
        let b = new.components(separatedBy: "\n")
        if a.count > 1500 || b.count > 1500 {
            return [DiffHunk(id: 0, oldLines: a, newLines: b,
                             contextBefore: nil, contextAfter: nil)]
        }
        var dp = Array(repeating: Array(repeating: 0, count: b.count + 1),
                       count: a.count + 1)
        if a.count > 0 && b.count > 0 {
            for i in stride(from: a.count - 1, through: 0, by: -1) {
                for j in stride(from: b.count - 1, through: 0, by: -1) {
                    dp[i][j] = a[i] == b[j]
                        ? dp[i + 1][j + 1] + 1
                        : max(dp[i + 1][j], dp[i][j + 1])
                }
            }
        }
        var ops: [(kind: String, line: String)] = []
        var i = 0, j = 0
        while i < a.count && j < b.count {
            if a[i] == b[j] { ops.append((" ", a[i])); i += 1; j += 1 }
            else if dp[i + 1][j] >= dp[i][j + 1] {
                ops.append(("-", a[i])); i += 1
            } else { ops.append(("+", b[j])); j += 1 }
        }
        while i < a.count { ops.append(("-", a[i])); i += 1 }
        while j < b.count { ops.append(("+", b[j])); j += 1 }
        var result: [DiffHunk] = []
        var idx = 0
        while idx < ops.count {
            if ops[idx].kind == " " { idx += 1; continue }
            let before = idx > 0 ? ops[idx - 1].line : nil
            var oldLines: [String] = []
            var newLines: [String] = []
            while idx < ops.count && ops[idx].kind != " " {
                if ops[idx].kind == "-" { oldLines.append(ops[idx].line) }
                else { newLines.append(ops[idx].line) }
                idx += 1
            }
            let after = idx < ops.count ? ops[idx].line : nil
            result.append(DiffHunk(id: result.count, oldLines: oldLines,
                                   newLines: newLines,
                                   contextBefore: before, contextAfter: after))
        }
        return result
    }

    static func apply(old: String, new: String, accepted: Set<Int>) -> String {
        let a = old.components(separatedBy: "\n")
        let b = new.components(separatedBy: "\n")
        if a.count > 1500 || b.count > 1500 {
            return accepted.contains(0) ? new : old
        }
        var dp = Array(repeating: Array(repeating: 0, count: b.count + 1),
                       count: a.count + 1)
        if a.count > 0 && b.count > 0 {
            for i in stride(from: a.count - 1, through: 0, by: -1) {
                for j in stride(from: b.count - 1, through: 0, by: -1) {
                    dp[i][j] = a[i] == b[j]
                        ? dp[i + 1][j + 1] + 1
                        : max(dp[i + 1][j], dp[i][j + 1])
                }
            }
        }
        var out: [String] = []
        var i = 0, j = 0, hunk = -1
        var inHunk = false
        while i < a.count && j < b.count {
            if a[i] == b[j] {
                out.append(a[i]); i += 1; j += 1; inHunk = false
            } else if dp[i + 1][j] >= dp[i][j + 1] {
                if !inHunk { hunk += 1; inHunk = true }
                if !accepted.contains(hunk) { out.append(a[i]) }
                i += 1
            } else {
                if !inHunk { hunk += 1; inHunk = true }
                if accepted.contains(hunk) { out.append(b[j]) }
                j += 1
            }
        }
        while i < a.count {
            if !inHunk { hunk += 1; inHunk = true }
            if !accepted.contains(hunk) { out.append(a[i]) }
            i += 1
        }
        while j < b.count {
            if !inHunk { hunk += 1; inHunk = true }
            if accepted.contains(hunk) { out.append(b[j]) }
            j += 1
        }
        return out.joined(separator: "\n")
    }
}

struct DiffSheet: View {
    @Environment(\.dismiss) var dismiss
    let old: String
    let new: String
    let onSave: (String) -> Void
    @State var accepted: Set<Int> = []
    var hunks: [DiffHunk] { DiffEngine.hunks(old: old, new: new) }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text("\(hunks.count) blok perubahan. Centang blok yang jadi disimpan, yang tidak dicentang dibatalkan.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    HStack {
                        Button("Pilih semua") {
                            accepted = Set(hunks.map(\.id))
                        }
                        Spacer()
                        Button("Batalkan semua") { accepted = [] }
                    }
                }
                ForEach(hunks) { hunk in
                    Section {
                        Toggle("Simpan blok ini", isOn: Binding(
                            get: { accepted.contains(hunk.id) },
                            set: { on in
                                if on { accepted.insert(hunk.id) }
                                else { accepted.remove(hunk.id) }
                            }))
                        if let before = hunk.contextBefore {
                            diffLine(" ", before, .secondary)
                        }
                        ForEach(Array(hunk.oldLines.enumerated()), id: \.offset) { _, line in
                            diffLine("-", line, .red)
                        }
                        ForEach(Array(hunk.newLines.enumerated()), id: \.offset) { _, line in
                            diffLine("+", line, .green)
                        }
                        if let after = hunk.contextAfter {
                            diffLine(" ", after, .secondary)
                        }
                    }
                }
            }
            .navigationTitle("Diff sebelum simpan")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Batal") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Simpan \(accepted.count)/\(hunks.count)") {
                        onSave(DiffEngine.apply(old: old, new: new,
                                                accepted: accepted))
                        dismiss()
                    }
                    .disabled(accepted.isEmpty)
                }
            }
            .onAppear { accepted = Set(hunks.map(\.id)) }
        }
    }

    func diffLine(_ sign: String, _ line: String, _ color: Color) -> some View {
        Text("\(sign) \(line.isEmpty ? " " : line)")
            .font(.caption.monospaced())
            .foregroundStyle(color)
            .textSelection(.enabled)
            .listRowBackground(color.opacity(0.08))
    }
}

// MARK: - Editor

struct EditorView: View {
    @Environment(\.dismiss) var dismiss
    let profile: HostProfile
    let entry: FileEntry
    @State var text = ""
    @State var loaded = ""
    @State var error: String?
    @State var saving = false
    @State var fontSize: Double = 14
    @State var wrap = true
    @State var find = ""
    @State var replace = ""
    @State var showFind = false
    @State var showDiff = false

    var dirty: Bool { text != loaded }
    var lineCol: (Int, Int) {
        let lines = text.components(separatedBy: "\n")
        return (lines.count, (lines.last?.count ?? 0) + 1)
    }

    var body: some View {
        VStack(spacing: 0) {
            if safetyFor(entry.path) != .green {
                HStack {
                    Circle().fill(safetyColor(safetyFor(entry.path)))
                        .frame(width: 10, height: 10)
                    Text(safetyFor(entry.path) == .red
                        ? "Merah: jangan edit manual."
                        : "Kuning: edit dengan backup dan verifikasi.")
                        .font(.caption)
                    Spacer()
                }
                .padding(8)
                .background(safetyColor(safetyFor(entry.path)).opacity(0.15))
            }
            if showFind {
                HStack {
                    TextField("Cari", text: $find).textFieldStyle(.roundedBorder)
                    TextField("Ganti", text: $replace).textFieldStyle(.roundedBorder)
                    Button("Semua") {
                        if !find.isEmpty {
                            text = text.replacingOccurrences(of: find, with: replace)
                        }
                    }
                }
                .padding(8)
            }
            CodeEditorView(text: $text, fontSize: fontSize, wrap: wrap)
            symbolRow
            HStack {
                Text("Ln \(lineCol.0), Col \(lineCol.1)")
                Spacer()
                Circle().fill(dirty ? .orange : .green).frame(width: 8, height: 8)
                Text(dirty ? "Belum disimpan" : "Tersimpan")
                Spacer()
                Text("UTF-8")
            }
            .font(.caption)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(.bar)
        }
        .navigationTitle(entry.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button("Done") { dismiss() }
            }
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button(saving ? "Menyimpan…" : "Save") { showDiff = true }
                    .disabled(!dirty || saving)
                Menu {
                    Button("Pilih semua") {
                        UIApplication.shared.sendAction(
                            #selector(UIResponder.selectAll(_:)),
                            to: nil, from: nil, for: nil)
                    }
                    Button("Salin semua") {
                        UIPasteboard.general.string = text
                    }
                    Button("Cari & ganti") { showFind.toggle() }
                    Toggle("Wrap baris", isOn: $wrap)
                    Button("Font +") { fontSize = min(22, fontSize + 1) }
                    Button("Font −") { fontSize = max(10, fontSize - 1) }
                } label: { Image(systemName: "ellipsis.circle") }
            }
        }
        .sheet(isPresented: $showDiff) {
            DiffSheet(old: loaded, new: text) { result in
                text = result
                save()
            }
        }
        .task { load() }
        .alert("Gagal", isPresented: Binding(
            get: { error != nil },
            set: { if !$0 { error = nil } })) {
            Button("OK") { error = nil }
        } message: { Text(error ?? "") }
    }

    var symbolRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 4) {
                ForEach(["|", "/", "~", "-", "_", ".", ":", ";", "$", "&", "*",
                         "?", "=", "+", "<", ">", "(", ")", "[", "]", "{", "}",
                         "'", "\"", "\\", "#", "@", "!"], id: \.self) { symbol in
                    Button(symbol) { text += symbol }
                        .font(.body.monospaced())
                        .frame(minWidth: 36, minHeight: 36)
                        .background(Color.secondary.opacity(0.12),
                                    in: RoundedRectangle(cornerRadius: 8))
                }
            }
            .padding(6)
        }
        .background(.bar)
    }

    func load() {
        Task {
            do {
                text = try await Remote(profile: profile).readText(entry)
                loaded = text
            } catch { self.error = error.localizedDescription }
        }
    }

    func save() {
        saving = true
        Task {
            do {
                try await Remote(profile: profile).writeText(entry.path, text)
                loaded = text
            } catch { self.error = error.localizedDescription }
            saving = false
        }
    }
}

// MARK: - Terminal

let quickCommands: [(String, String)] = [
    ("Status service", "systemctl --failed --no-pager; systemctl is-active mjr-files-backend mjr-files-sftp"),
    ("who", "who"), ("w", "w"), ("last", "last -n 20"),
    ("Disk", "df -h"), ("Memori", "free -h"), ("Uptime", "uptime"),
    ("Proses CPU", "ps aux --sort=-%cpu | head -20"),
    ("Proses RAM", "ps aux --sort=-%mem | head -20"),
    ("Port listen", "ss -tlnp"),
    ("IP", "ip -brief address"),
    ("Log error", "journalctl -p err -n 50 --no-pager"),
    ("Isi home", "ls -la ~"),
    ("Cron", "crontab -l; systemctl list-timers --no-pager | head -20"),
    ("Versi OS", "cat /etc/os-release"),
    ("Hostname", "hostname; date"),
    ("Koneksi aktif", "ss -tnp | head -30"),
    ("Route", "ip route"),
    ("clear", "clear"),
]

struct EmptyAccountsView: View {
    let title: String
    var body: some View {
        ContentUnavailableView {
            Label(title, systemImage: "server.rack")
        } description: {
            Text("Belum ada akun SFTP/VPS. Tambah akun di tab SFTP lewat tombol +, lalu tab ini terisi otomatis.")
        }
    }
}

struct TerminalListView: View {
    @EnvironmentObject var store: Store
    var body: some View {
        NavigationStack {
            Group {
                if store.profiles.filter({ !$0.isApi }).isEmpty {
                    EmptyAccountsView(title: "Belum ada server")
                } else {
                    List(store.profiles.filter { !$0.isApi }) { profile in
                        NavigationLink {
                            TerminalSessionsView(profile: profile)
                        } label: { ProfileRow(profile: profile) }
                        .renameAccount(profile)
                    }
                }
            }
            .navigationTitle("Terminal")
        }
    }
}

struct TerminalSessionsView: View {
    let profile: HostProfile
    @State var sessions = [1]
    @State var active = 1
    @State var nextId = 2

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                ForEach(sessions, id: \.self) { id in
                    Button("Sesi \(id)") { active = id }
                        .font(.caption.bold())
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(active == id
                            ? Color.accentColor.opacity(0.2)
                            : Color.secondary.opacity(0.12), in: Capsule())
                }
                Button {
                    sessions.append(nextId)
                    active = nextId
                    nextId += 1
                } label: { Image(systemName: "plus.circle.fill") }
                Spacer()
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            // Semua sesi tetap hidup; yang tidak aktif hanya disembunyikan.
            // Merender sesi aktif saja menghancurkan TerminalView lain,
            // output hilang dan PTY lama tertinggal detached.
            ZStack {
                ForEach(sessions, id: \.self) { id in
                    TerminalView(profile: profile)
                        .opacity(active == id ? 1 : 0)
                        .allowsHitTesting(active == id)
                }
            }
        }
    }
}

final class TerminalSessionController: NSObject, ObservableObject,
    SwiftTerm.TerminalViewDelegate {
    weak var view: SwiftTerm.TerminalView?
    var writer: TTYStdinWriter?
    var cols = 80
    var rows = 24

    func feed(_ bytes: [UInt8]) {
        view?.feed(byteArray: ArraySlice(bytes))
    }

    func sendBytes(_ bytes: [UInt8]) {
        guard let writer else { return }
        Task.detached {
            var buffer = ByteBufferAllocator().buffer(capacity: bytes.count)
            buffer.writeBytes(bytes)
            try? await writer.write(buffer)
        }
    }

    func sendText(_ text: String) { sendBytes(Array(text.utf8)) }

    // MARK: SwiftTerm.TerminalViewDelegate
    func send(source: SwiftTerm.TerminalView, data: ArraySlice<UInt8>) {
        sendBytes(Array(data))
    }
    func sizeChanged(source: SwiftTerm.TerminalView, newCols: Int, newRows: Int) {
        cols = newCols
        rows = newRows
    }
    func setTerminalTitle(source: SwiftTerm.TerminalView, title: String) {}
    func hostCurrentDirectoryUpdate(source: SwiftTerm.TerminalView, directory: String?) {}
    func scrolled(source: SwiftTerm.TerminalView, position: Double) {}
    func requestOpenLink(source: SwiftTerm.TerminalView, link: String, params: [String: String]) {
        if let url = URL(string: link) { UIApplication.shared.open(url) }
    }
    func rangeChanged(source: SwiftTerm.TerminalView, startY: Int, endY: Int) {}
    func clipboardCopy(source: SwiftTerm.TerminalView, content: Data) {
        UIPasteboard.general.string = String(data: content, encoding: .utf8)
    }
    func iTermContent(source: SwiftTerm.TerminalView, content: ArraySlice<UInt8>) {}
    func bell(source: SwiftTerm.TerminalView) {}
}

struct SwiftTermRepresentable: UIViewRepresentable {
    let controller: TerminalSessionController

    func makeUIView(context: Context) -> SwiftTerm.TerminalView {
        let tv = SwiftTerm.TerminalView(frame: .zero)
        tv.terminalDelegate = controller
        controller.view = tv
        tv.font = UIFont.monospacedSystemFont(ofSize: 13, weight: .regular)
        tv.nativeBackgroundColor = UIColor(red: 0.03, green: 0.04, blue: 0.06, alpha: 1)
        tv.nativeForegroundColor = UIColor(red: 0.85, green: 0.92, blue: 0.88, alpha: 1)
        tv.backgroundColor = tv.nativeBackgroundColor
        DispatchQueue.main.async { _ = tv.becomeFirstResponder() }
        return tv
    }

    func updateUIView(_ uiView: SwiftTerm.TerminalView, context: Context) {}
}

struct TerminalView: View {
    let profile: HostProfile
    @StateObject var controller = TerminalSessionController()
    @State var running = false
    @State var loginState = "checking"
    @State var loginError = ""

    var body: some View {
        Group {
            if loginState == "checking" {
                VStack(spacing: 14) {
                    ProgressView()
                    Text("Memeriksa login…")
                        .font(.headline)
                    Text(profile.detail)
                        .font(.caption.monospaced())
                        .foregroundStyle(.secondary)
                    Text("Menghubungi server dan memeriksa auth public key/password.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .padding(24)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if loginState == "failed" {
                VStack(spacing: 14) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.largeTitle)
                        .foregroundStyle(.red)
                    Text("Login gagal")
                        .font(.headline)
                    Text(profile.detail)
                        .font(.caption.monospaced())
                        .foregroundStyle(.secondary)
                    Text(loginError)
                        .font(.caption.monospaced())
                        .textSelection(.enabled)
                        .multilineTextAlignment(.center)
                    Button("Coba lagi") { startSession() }
                        .buttonStyle(.borderedProminent)
                }
                .padding(24)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                terminalBody
            }
        }
        .navigationTitle("Terminal · \(profile.name)")
        .navigationBarTitleDisplayMode(.inline)
        .task { startSession() }
    }

    func startSession() {
        loginState = "checking"
        loginError = ""
        Task.detached {
            do {
                let client = try await Remote(profile: profile).connectSSH()
                await MainActor.run { loginState = "ok" }
                // Tunggu SwiftTerm melaporkan ukuran grid sebenarnya
                // supaya PTY dibuka dengan cols/rows yang pas.
                try? await Task.sleep(for: .milliseconds(400))
                let cols = await MainActor.run { controller.cols }
                let rows = await MainActor.run { controller.rows }
                try await client.withPTY(
                    SSHChannelRequestEvent.PseudoTerminalRequest(
                        wantReply: true, term: "xterm-256color",
                        terminalCharacterWidth: cols, terminalRowHeight: rows,
                        terminalPixelWidth: 0, terminalPixelHeight: 0,
                        terminalModes: .init([.ECHO: 1]))
                ) { inbound, outbound in
                    await MainActor.run { controller.writer = outbound }
                    var boot = ByteBufferAllocator().buffer(capacity: 64)
                    boot.writeString(
                        "clear; command -v zsh >/dev/null 2>&1 && exec zsh -l\n")
                    try? await outbound.write(boot)
                    for try await chunk in inbound {
                        let buffer: ByteBuffer
                        switch chunk {
                        case .stdout(let b), .stderr(let b): buffer = b
                        }
                        let bytes = [UInt8](buffer.readableBytesView)
                        await MainActor.run {
                            controller.feed(bytes)
                            running = false
                        }
                    }
                }
                await MainActor.run {
                    controller.feed(Array("\r\n[sesi terminal berakhir]\r\n".utf8))
                    controller.writer = nil
                }
            } catch {
                await MainActor.run {
                    if loginState == "checking" {
                        loginError = error.localizedDescription
                        loginState = "failed"
                    } else {
                        controller.feed(
                            Array(("\r\n" + error.localizedDescription + "\r\n").utf8))
                    }
                }
            }
        }
    }

    var terminalBody: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Circle().fill(running ? .orange : .green)
                    .frame(width: 9, height: 9)
                Text(profile.detail)
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer()
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .background(.bar)

            SwiftTermRepresentable(controller: controller)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color(red: 0.03, green: 0.04, blue: 0.06))

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(quickCommands, id: \.0) { item in
                        Button(item.0) { run(item.1) }
                            .font(.caption.monospaced())
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .background(Color.secondary.opacity(0.14),
                                        in: Capsule())
                            .foregroundStyle(.primary)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
            }
            .background(.bar)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach([("Ctrl+C", "\u{03}"), ("Ctrl+D", "\u{04}"),
                             ("Ctrl+Z", "\u{1A}"), ("Ctrl+L", "\u{0C}"),
                             ("Tab", "\t"), ("Esc", "\u{1B}"),
                             ("↑", "\u{1B}[A"), ("↓", "\u{1B}[B"),
                             ("←", "\u{1B}[D"), ("→", "\u{1B}[C"),
                             ("|", "|"), ("~", "~"), ("/", "/")],
                            id: \.0) { item in
                        Button(item.0) { controller.sendText(item.1) }
                            .font(.caption.monospaced())
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .background(Color.secondary.opacity(0.14),
                                        in: Capsule())
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
            }
            .background(.bar)
        }
    }

    func run(_ cmd: String) {
        guard !cmd.isEmpty else { return }
        running = true
        controller.sendText(cmd + "\n")
    }
}

// MARK: - Metrics / VPS / Container

struct Stats {
    var os = "-", uptime = "-", cpu: Double?, cores = "-"
    var mem: Double?, memTotal = "-", disk: Double?, diskTotal = "-"
}

func fetchStats(_ profile: HostProfile) async throws -> Stats {
    let out = try await Remote(profile: profile).run(
        "echo \"OS=$(. /etc/os-release 2>/dev/null; echo $PRETTY_NAME)\"; "
        + "echo \"UPTIME=$(uptime -p)\"; "
        + "echo \"CPU=$(top -bn1 | awk '/^%Cpu/{printf \"%.0f\", 100-$8}')\"; "
        + "echo \"CORES=$(nproc)\"; "
        + "echo \"MEM=$(free | awk '/^Mem:/{printf \"%.0f\", $3/$2*100}')\"; "
        + "echo \"MEMTOTAL=$(free -g | awk '/^Mem:/{print $2\" GB\"}')\"; "
        + "echo \"DISK=$(df / | awk 'NR==2{gsub(\"%\",\"\",$5); print $5}')\"; "
        + "echo \"DISKTOTAL=$(df -h / | awk 'NR==2{print $2}')\"")
    var stats = Stats()
    for line in out.split(separator: "\n") {
        let parts = line.split(separator: "=", maxSplits: 1)
        guard parts.count == 2 else { continue }
        let value = String(parts[1])
        switch parts[0] {
        case "OS": stats.os = value
        case "UPTIME": stats.uptime = value
        case "CPU": stats.cpu = Double(value)
        case "CORES": stats.cores = value
        case "MEM": stats.mem = Double(value)
        case "MEMTOTAL": stats.memTotal = value
        case "DISK": stats.disk = Double(value)
        case "DISKTOTAL": stats.diskTotal = value
        default: break
        }
    }
    return stats
}

struct RingView: View {
    let label: String
    let value: Double?
    let sub: String
    var body: some View {
        VStack(spacing: 8) {
            Text(label).font(.subheadline).foregroundStyle(.secondary)
            ZStack {
                Circle().stroke(Color.secondary.opacity(0.2), lineWidth: 7)
                Circle()
                    .trim(from: 0, to: min(1, (value ?? 0) / 100))
                    .stroke(.green, style: StrokeStyle(lineWidth: 7, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Text(value.map { "\(Int($0))%" } ?? "—")
                    .font(.headline).foregroundStyle(.green)
            }
            .frame(width: 68, height: 68)
            Text(sub).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12)
        .background(Color.secondary.opacity(0.08),
                    in: RoundedRectangle(cornerRadius: 16))
    }
}

struct MetricsView: View {
    @EnvironmentObject var store: Store
    var body: some View {
        NavigationStack {
            Group {
                if store.profiles.filter({ !$0.isApi }).isEmpty {
                    EmptyAccountsView(title: "Belum ada server")
                } else {
                    List(store.profiles.filter { !$0.isApi }) { profile in
                        MetricCard(profile: profile)
                            .listRowSeparator(.hidden)
                    }
                    .listStyle(.plain)
                }
            }
            .navigationTitle("Metrics")
        }
    }
}

struct MetricCard: View {
    let profile: HostProfile
    @State var stats: Stats?
    @State var error: String?
    @State var busy = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ProfileRow(profile: profile)
                .renameAccount(profile)
            Text(stats?.os ?? profile.detail)
                .font(.caption).foregroundStyle(.secondary)
            if let uptime = stats?.uptime {
                Text(uptime).font(.caption).foregroundStyle(.secondary)
            }
            HStack(spacing: 8) {
                RingView(label: "CPU", value: stats?.cpu,
                         sub: "\(stats?.cores ?? "-") Cores")
                RingView(label: "Memory", value: stats?.mem,
                         sub: stats?.memTotal ?? "-")
                RingView(label: "Disk", value: stats?.disk,
                         sub: stats?.diskTotal ?? "-")
            }
            if let error { Text(error).foregroundStyle(.red).font(.caption) }
            Button(busy ? "Mengambil…" : "Refresh") { load() }
                .buttonStyle(.borderedProminent)
                .disabled(busy)
        }
        .padding(16)
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 20))
        // Metrik diambil otomatis saat tab dibuka, lalu refresh
        // tiap 10 detik selama kartu ini tampil.
        .task {
            while !Task.isCancelled {
                await loadAsync()
                try? await Task.sleep(for: .seconds(10))
            }
        }
    }

    func load() {
        Task { await loadAsync() }
    }

    func loadAsync() async {
        if busy { return }
        busy = true
        do {
            let result = try await fetchStats(profile)
            stats = result; error = nil
        } catch {
            self.error = error.localizedDescription
        }
        busy = false
    }
}

struct ContainerView: View {
    @EnvironmentObject var store: Store
    var body: some View {
        NavigationStack {
            Group {
                if store.profiles.filter({ !$0.isApi }).isEmpty {
                    EmptyAccountsView(title: "Belum ada server")
                } else {
                    List(store.profiles.filter { !$0.isApi }) { profile in
                        NavigationLink {
                            VpsView(profile: profile)
                        } label: { ProfileRow(profile: profile) }
                        .renameAccount(profile)
                    }
                }
            }
            .navigationTitle("Container Server")
        }
    }
}

struct VpsView: View {
    let profile: HostProfile
    @State var stats: Stats?
    @State var services: [String] = []
    @State var containers: [String] = []
    @State var error: String?
    @State var confirm: (String, String)?

    var body: some View {
        List {
            if let stats {
                Section(profile.name) {
                    LabeledContent("OS", value: stats.os)
                    LabeledContent("Uptime", value: stats.uptime)
                    LabeledContent("CPU", value: stats.cpu.map { "\(Int($0))%" } ?? "-")
                    LabeledContent("Memory", value: stats.mem.map { "\(Int($0))%" } ?? "-")
                    LabeledContent("Disk /", value: stats.disk.map { "\(Int($0))%" } ?? "-")
                }
            }
            if let error { Text(error).foregroundStyle(.red) }
            Section("Service systemd") {
                ForEach(services, id: \.self) { service in
                    HStack {
                        Circle().fill(.green).frame(width: 9, height: 9)
                        Text(service)
                        Spacer()
                        Menu {
                            Button("Restart") {
                                confirm = ("Restart \(service)?",
                                           "systemctl restart \(service)")
                            }
                            Button("Stop", role: .destructive) {
                                confirm = ("Stop \(service)?",
                                           "systemctl stop \(service)")
                            }
                            Button("Log") {
                                confirm = ("Log \(service)",
                                           "journalctl -u \(service) -n 40 --no-pager")
                            }
                        } label: { Image(systemName: "ellipsis.circle") }
                    }
                }
            }
            Section("Container Docker") {
                if containers.isEmpty {
                    Text("Tidak ada container atau Docker tidak terpasang.")
                        .foregroundStyle(.secondary)
                }
                ForEach(containers, id: \.self) { line in
                    let name = line.split(separator: "|").first.map(String.init) ?? line
                    HStack {
                        Image(systemName: "shippingbox").foregroundStyle(.blue)
                        Text(line).font(.caption)
                        Spacer()
                        Menu {
                            Button("Restart") {
                                confirm = ("Restart \(name)?", "docker restart \(name)")
                            }
                            Button("Stop", role: .destructive) {
                                confirm = ("Stop \(name)?", "docker stop \(name)")
                            }
                            Button("Start") {
                                confirm = ("Start \(name)?", "docker start \(name)")
                            }
                        } label: { Image(systemName: "ellipsis.circle") }
                    }
                }
            }
        }
        .navigationTitle("Dashboard VPS")
        .refreshable { load() }
        .task { load() }
        .alert(confirm?.0 ?? "", isPresented: Binding(
            get: { confirm != nil },
            set: { if !$0 { confirm = nil } })) {
            Button("Jalankan") {
                if let command = confirm?.1 { run(command) }
                confirm = nil
            }
            Button("Batal", role: .cancel) { confirm = nil }
        } message: { Text(confirm?.1 ?? "") }
    }

    func load() {
        Task.detached {
            do {
                let remote = Remote(profile: profile)
                let result = try await fetchStats(profile)
                let svc = try await remote.run(
                    "systemctl list-units --type=service --state=running "
                    + "--no-legend --plain | awk '{print $1}' | head -60")
                let docker = (try? await remote.run(
                    "docker ps -a --format '{{.Names}}|{{.Status}}' | head -40")) ?? ""
                await MainActor.run {
                    stats = result
                    services = svc.split(separator: "\n").map(String.init)
                    containers = docker.split(separator: "\n").map(String.init)
                    error = nil
                }
            } catch {
                await MainActor.run { self.error = error.localizedDescription }
            }
        }
    }

    func run(_ command: String) {
        Task.detached {
            _ = try? await Remote(profile: profile).run(command)
            await MainActor.run { load() }
        }
    }
}

// MARK: - Settings

struct SettingsView: View {
    @EnvironmentObject var store: Store
    var body: some View {
        NavigationStack {
            List {
                Section(header: Text("Features")) {
                    NavigationLink {
                        List(quickCommands, id: \.0) { item in
                            VStack(alignment: .leading) {
                                Text(item.0)
                                Text(item.1).font(.caption.monospaced())
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .navigationTitle("Terminal Settings")
                    } label: {
                        settingRow("terminal", .blue, "Terminal Settings",
                                   "\(quickCommands.count) perintah siap pakai")
                    }
                    NavigationLink {
                        List(store.profiles) { ProfileRow(profile: $0).renameAccount($0) }
                            .navigationTitle("SFTP Settings")
                    } label: {
                        settingRow("folder", .orange, "SFTP Settings",
                                   "\(store.profiles.count) akun tersimpan")
                    }
                    NavigationLink {
                        Text("Metrik diambil lewat SSH saat tombol Ambil metrik ditekan: CPU, memory, disk, uptime, OS.")
                            .padding()
                            .navigationTitle("Metrics Settings")
                    } label: {
                        settingRow("chart.bar", .purple, "Metrics Settings",
                                   "CPU, memory, disk per server")
                    }
                    NavigationLink {
                        List {
                            ForEach(store.profiles.filter {
                                !HostKeyPinValidator.storedFingerprint($0).isEmpty
                            }) { profile in
                                VStack(alignment: .leading) {
                                    Text(profile.name)
                                    Text(HostKeyPinValidator
                                        .storedFingerprint(profile))
                                        .font(.caption.monospaced())
                                }
                            }
                            .onDelete { offsets in
                                let pinned = store.profiles.filter {
                                    !HostKeyPinValidator
                                        .storedFingerprint($0).isEmpty
                                }
                                for offset in offsets {
                                    HostKeyPinValidator
                                        .clearPin(pinned[offset])
                                }
                            }
                        }
                        .navigationTitle("Known Hosts")
                    } label: {
                        settingRow("key", .orange, "Known Hosts", "Fingerprint SSH")
                    }
                }
                Section(header: Text("App")) {
                    NavigationLink {
                        Form {
                            Picker("Tema", selection: $store.theme) {
                                Text("Sistem").tag("system")
                                Text("Terang").tag("light")
                                Text("Gelap").tag("dark")
                            }
                            .pickerStyle(.segmented)
                            .onChange(of: store.theme) {
                                UserDefaults.standard.set(store.theme, forKey: "theme")
                            }
                        }
                        .navigationTitle("Tema")
                    } label: {
                        settingRow("circle.lefthalf.filled", .blue, "Tema",
                                   "Sistem iOS, terang, gelap")
                    }
                    NavigationLink {
                        LegendView()
                    } label: {
                        settingRow("shield", .green, "Legenda keamanan edit",
                                   "Hijau, kuning, merah")
                    }
                    NavigationLink {
                        List(store.bookmarks) { bookmark in
                            VStack(alignment: .leading) {
                                Text(bookmark.name)
                                Text(bookmark.path).font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .navigationTitle("Bookmark")
                    } label: {
                        settingRow("bookmark", .cyan, "Bookmark", "Semua akun")
                    }
                    NavigationLink {
                        Text("MJR Files native Swift. File manager, terminal, dashboard VPS. Backend API pairing dan SFTP/SSH key-only.")
                            .padding()
                            .navigationTitle("MJR Files")
                    } label: {
                        settingRow("info.circle", .gray, "MJR Files",
                                   "File manager + terminal + VPS")
                    }
                }
            }
            .navigationTitle("Setting")
        }
    }

    func settingRow(_ icon: String, _ color: Color,
                    _ title: String, _ subtitle: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .foregroundStyle(.white)
                .frame(width: 40, height: 40)
                .background(color.gradient, in: RoundedRectangle(cornerRadius: 10))
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                Text(subtitle).font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}

struct CodeEditorView: UIViewRepresentable {
    @Binding var text: String
    let fontSize: CGFloat
    let wrap: Bool

    private func applyWrap(_ editor: UITextView) {
        if wrap {
            editor.textContainer.widthTracksTextView = true
            editor.textContainer.lineBreakMode = .byWordWrapping
        } else {
            editor.textContainer.widthTracksTextView = false
            editor.textContainer.size = CGSize(
                width: CGFloat.greatestFiniteMagnitude,
                height: CGFloat.greatestFiniteMagnitude)
            editor.textContainer.lineBreakMode = .byClipping
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> UIView {
        let container = UIView()
        let gutter = UILabel()
        gutter.numberOfLines = 0
        gutter.textAlignment = .right
        gutter.textColor = .secondaryLabel
        gutter.backgroundColor = UIColor.secondarySystemBackground
        gutter.font = .monospacedSystemFont(ofSize: fontSize, weight: .regular)
        gutter.translatesAutoresizingMaskIntoConstraints = false
        let editor = UITextView()
        editor.delegate = context.coordinator
        editor.font = .monospacedSystemFont(ofSize: fontSize, weight: .regular)
        editor.autocorrectionType = .no
        editor.autocapitalizationType = .none
        editor.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(gutter)
        container.addSubview(editor)
        NSLayoutConstraint.activate([
            gutter.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            gutter.topAnchor.constraint(equalTo: container.topAnchor),
            gutter.bottomAnchor.constraint(equalTo: container.bottomAnchor),
            gutter.widthAnchor.constraint(equalToConstant: 52),
            editor.leadingAnchor.constraint(equalTo: gutter.trailingAnchor),
            editor.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            editor.topAnchor.constraint(equalTo: container.topAnchor),
            editor.bottomAnchor.constraint(equalTo: container.bottomAnchor)
        ])
        context.coordinator.gutter = gutter
        context.coordinator.editor = editor
        applyWrap(editor)
        editor.text = text
        context.coordinator.refreshGutter()
        return container
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        guard let editor = context.coordinator.editor else { return }
        if editor.text != text { editor.text = text }
        editor.font = .monospacedSystemFont(ofSize: fontSize, weight: .regular)
        applyWrap(editor)
        context.coordinator.gutter?.font =
            .monospacedSystemFont(ofSize: fontSize, weight: .regular)
        context.coordinator.refreshGutter()
    }

    final class Coordinator: NSObject, UITextViewDelegate {
        var parent: CodeEditorView
        weak var gutter: UILabel?
        weak var editor: UITextView?

        init(_ parent: CodeEditorView) { self.parent = parent }

        func textViewDidChange(_ textView: UITextView) {
            parent.text = textView.text
            highlight(textView)
            refreshGutter()
        }

        func highlight(_ textView: UITextView) {
            guard textView.text.count < 200_000 else { return }
            let selected = textView.selectedRange
            let attributed = NSMutableAttributedString(
                string: textView.text,
                attributes: [.font: textView.font as Any,
                             .foregroundColor: UIColor.label])
            let patterns: [(String, UIColor)] = [
                ("\\b(func|class|struct|enum|import|return|if|else|for|while|def|function|const|let|var|public|private|static|async|await|try|catch|throw|throws|guard|switch|case|break|continue|in|of|new|self|nil|true|false|None|True|False)\\b", .systemPurple),
                ("\"[^\"\\n]*\"|'[^'\\n]*'", .systemOrange),
                ("//[^\\n]*|#[^\\n]*", .systemGreen),
                ("\\b[0-9]+(\\.[0-9]+)?\\b", .systemBlue)
            ]
            for (pattern, color) in patterns {
                guard let regex = try? NSRegularExpression(pattern: pattern)
                else { continue }
                let range = NSRange(location: 0, length: attributed.length)
                for match in regex.matches(in: textView.text, range: range) {
                    attributed.addAttribute(
                        .foregroundColor, value: color, range: match.range)
                }
            }
            textView.attributedText = attributed
            textView.selectedRange = selected
        }

        func scrollViewDidScroll(_ scrollView: UIScrollView) {
            refreshGutter()
        }

        func refreshGutter() {
            guard let editor, let gutter else { return }
            let lineHeight = editor.font?.lineHeight ?? 18
            let first = max(1, Int(editor.contentOffset.y / lineHeight) + 1)
            let visible = Int(editor.bounds.height / lineHeight) + 2
            gutter.text = (first..<(first + visible))
                .map(String.init).joined(separator: "\n")
        }
    }
}