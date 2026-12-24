import Crypto
import SwiftUI
import UIKit
import Citadel
import NIOSSH
import NIOCore
import SwiftTerm
import Network

// SwiftTerm juga punya struct Color; kunci ke SwiftUI.Color di file ini.
typealias Color = SwiftUI.Color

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

// Sesi terminal yang sedang aktif, untuk seksi Active Session
// di daftar Terminal seperti NeoServer.
final class TerminalSessionRegistry: ObservableObject {
    static let shared = TerminalSessionRegistry()
    @Published var activeCounts: [String: Int] = [:]
    // Handler disconnect nyata per sesi hidup, diisi TerminalView
    // saat SSH tersambung. Close dari daftar memanggil handler ini.
    private var handlers: [String: [UUID: () -> Void]] = [:]

    func register(_ profileId: String, token: UUID,
                  disconnect: @escaping () -> Void) {
        handlers[profileId, default: [:]][token] = disconnect
        activeCounts[profileId] = handlers[profileId]?.count ?? 0
    }
    func unregister(_ profileId: String, token: UUID) {
        handlers[profileId]?.removeValue(forKey: token)
        let count = handlers[profileId]?.count ?? 0
        if count <= 0 {
            handlers.removeValue(forKey: profileId)
            activeCounts.removeValue(forKey: profileId)
        } else { activeCounts[profileId] = count }
    }
    // Tutup semua sesi server ini. Mengembalikan true bila ada handler
    // disconnect nyata yang terpanggil; false bila registry hanya
    // dibersihkan (sesi sudah tidak terjangkau).
    @discardableResult
    func closeAll(_ profileId: String) -> Bool {
        let live = handlers[profileId] ?? [:]
        handlers.removeValue(forKey: profileId)
        activeCounts.removeValue(forKey: profileId)
        for handler in live.values { handler() }
        return !live.isEmpty
    }
}

struct TerminalListView: View {
    @EnvironmentObject var store: Store
    @ObservedObject var registry = TerminalSessionRegistry.shared
    @State var search = ""
    @State var closeMessage = ""

    var servers: [HostProfile] {
        store.profiles.filter { $0.isSSH }.filter {
            search.isEmpty
                || $0.name.localizedCaseInsensitiveContains(search)
                || $0.detail.localizedCaseInsensitiveContains(search)
        }
    }
    var activeServers: [HostProfile] {
        servers.filter { (registry.activeCounts[$0.id] ?? 0) > 0 }
    }

    var body: some View {
        NavigationStack {
            Group {
                if store.profiles.filter({ $0.isSSH }).isEmpty {
                    EmptyAccountsView(title: "Belum ada server")
                } else {
                    List {
                        Section {
                            if activeServers.isEmpty {
                                Text("Belum ada sesi aktif")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            if !closeMessage.isEmpty {
                                Text(closeMessage)
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            ForEach(activeServers) { profile in
                                NavigationLink {
                                    TerminalSessionsView(profile: profile)
                                } label: {
                                    serverRow(profile, active: true)
                                }
                                .renameAccount(profile)
                                .swipeActions(edge: .trailing,
                                              allowsFullSwipe: true) {
                                    Button(role: .destructive) {
                                        let nyata = TerminalSessionRegistry
                                            .shared.closeAll(profile.id)
                                        closeMessage = nyata
                                            ? "Sesi \(profile.name) ditutup."
                                            : "Sesi \(profile.name) sudah tidak terjangkau; daftar sesi aktif dibersihkan."
                                    } label: {
                                        Label("Close",
                                              systemImage: "xmark.circle.fill")
                                    }
                                    .tint(.red)
                                }
                            }
                        } header: {
                            HStack(spacing: 6) {
                                Circle().fill(.green).frame(width: 8, height: 8)
                                Text("Active Session")
                                Text("\(activeServers.count)")
                                    .font(.caption.bold())
                                    .padding(.horizontal, 7).padding(.vertical, 2)
                                    .background(Color.green.opacity(0.2),
                                                in: Capsule())
                                    .foregroundStyle(.green)
                            }
                        }

                        Section {
                            ForEach(servers) { profile in
                                NavigationLink {
                                    TerminalSessionsView(profile: profile)
                                } label: {
                                    serverRow(profile, active: false)
                                }
                                .renameAccount(profile)
                            }
                        } header: {
                            HStack(spacing: 6) {
                                Image(systemName: "list.bullet.rectangle")
                                    .foregroundStyle(.blue)
                                Text("Servers")
                                Text("\(servers.count)")
                                    .font(.caption.bold())
                                    .padding(.horizontal, 7).padding(.vertical, 2)
                                    .background(Color.blue.opacity(0.2),
                                                in: Capsule())
                                    .foregroundStyle(.blue)
                            }
                        }
                    }
                    .listStyle(.insetGrouped)
                    .searchable(text: $search, prompt: "Search Servers")
                }
            }
            .navigationTitle("Terminal")
        }
    }

    func serverRow(_ profile: HostProfile, active: Bool) -> some View {
        HStack(spacing: 12) {
            ZStack(alignment: .bottomTrailing) {
                OSLogoView(osId: UserDefaults.standard
                    .string(forKey: "osid_\(profile.id)") ?? "")
                if active {
                    Circle().fill(.green)
                        .frame(width: 11, height: 11)
                        .overlay(Circle().stroke(Color(.systemBackground),
                                                 lineWidth: 2))
                }
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(active
                     ? "\(profile.name) :\(registry.activeCounts[profile.id] ?? 1)"
                     : profile.name)
                    .font(.headline)
                Text(profile.detail)
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer()
            if !active {
                Image(systemName: "terminal")
                    .font(.callout)
                    .foregroundStyle(.blue)
                    .padding(9)
                    .background(Color.blue.opacity(0.15), in: Circle())
            }
        }
        .padding(.vertical, 4)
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
                    TerminalView(profile: profile, sessionId: id)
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
    var client: SSHClient?
    var task: Task<Void, Never>?
    @Published var externallyClosed = false

    // Disconnect nyata: batalkan task koneksi + tutup SSHClient.
    func disconnect() {
        externallyClosed = true
        task?.cancel()
        task = nil
        writer = nil
        let closing = client
        client = nil
        Task.detached { try? await closing?.close() }
    }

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

// Continuation hanya boleh resume sekali (state NWConnection bisa
// memanggil handler berkali-kali + timeout balapan).
final class ResumeOnce {
    private var cont: CheckedContinuation<Void, Error>?
    private let lock = NSLock()
    init(_ cont: CheckedContinuation<Void, Error>) { self.cont = cont }
    func resume(_ result: Result<Void, Error>) {
        lock.lock()
        let pending = cont
        cont = nil
        lock.unlock()
        pending?.resume(with: result)
    }
}

struct TerminalView: View {
    let profile: HostProfile
    var sessionId = 1
    @Environment(\.dismiss) var dismiss
    @StateObject var controller = TerminalSessionController()
    @State var running = false
    @State var loginState = "checking"   // checking | ok | failed | closed
    @State var loginError = ""
    @State var stage = 0                 // 0 Network 1 Auth 2 Shell 3 Initialize 4 siap
    @State var failedStage = -1
    @State var logs: [String] = []
    @State var logsExpanded = true
    @State var elapsed = 0.0
    @State var registered = false
    @State var token = UUID()

    var authLabel: String {
        profile.privateKey.trimmingCharacters(in: .whitespacesAndNewlines)
            .isEmpty ? "Password" : "Key"
    }
    var stageRows: [(String, String)] {
        [("Network", "\(profile.host):\(profile.port)"),
         ("Auth", authLabel),
         ("Shell", "PTY"),
         ("Initialize", "Ready")]
    }

    var body: some View {
        ZStack {
            if loginState == "ok" || stage >= 2 {
                terminalBody
            } else {
                Color(red: 0.03, green: 0.04, blue: 0.06)
                    .ignoresSafeArea()
            }
            if controller.externallyClosed || loginState == "closed" {
                closedCard
            } else if loginState == "checking" || loginState == "failed" {
                openingShellCard
            }
        }
        .navigationTitle("Terminal · \(profile.name)")
        .navigationBarTitleDisplayMode(.inline)
        .task { if loginState == "checking" && controller.task == nil {
            startSession()
        } }
    }

    func log(_ text: String) { logs.append(text) }

    var openingShellCard: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 12) {
                    Image(systemName: "terminal.fill")
                        .font(.title2).foregroundStyle(.white)
                        .frame(width: 52, height: 52)
                        .background(Color.blue,
                                    in: RoundedRectangle(cornerRadius: 14))
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(profile.name):\(sessionId)")
                            .font(.headline)
                        Text(profile.detail)
                            .font(.caption.monospaced())
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    HStack(spacing: 6) {
                        Circle()
                            .fill(loginState == "failed" ? Color.red : Color.blue)
                            .frame(width: 8, height: 8)
                        Text(loginState == "failed" ? "Failed" : "Connecting")
                            .font(.caption.bold())
                            .foregroundStyle(loginState == "failed"
                                             ? Color.red : Color.blue)
                    }
                    .padding(.horizontal, 10).padding(.vertical, 5)
                    .background((loginState == "failed"
                                 ? Color.red : Color.blue).opacity(0.15),
                                in: Capsule())
                }

                HStack {
                    Text("Opening Shell").font(.title2.bold())
                    Spacer()
                    Text(String(format: "%.1fs", elapsed))
                        .font(.callout.monospaced())
                        .foregroundStyle(.secondary)
                }

                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(stageRows.enumerated()), id: \.offset) { pair in
                        let index = pair.offset
                        let row = pair.element
                        HStack(alignment: .top, spacing: 12) {
                            VStack(spacing: 0) {
                                stageIcon(index)
                                if index < stageRows.count - 1 {
                                    Rectangle()
                                        .fill(stage > index
                                              ? Color.green.opacity(0.6)
                                              : Color.secondary.opacity(0.3))
                                        .frame(width: 2, height: 26)
                                }
                            }
                            VStack(alignment: .leading, spacing: 2) {
                                Text(row.0).font(.headline)
                                Text(row.1)
                                    .font(.caption.monospaced())
                                    .foregroundStyle(index == stage
                                                     && loginState == "checking"
                                                     ? Color.blue : .secondary)
                            }
                            .padding(.bottom, 14)
                            Spacer()
                        }
                    }
                }

                if loginState == "failed" {
                    Text(loginError)
                        .font(.caption.monospaced())
                        .foregroundStyle(.red)
                        .textSelection(.enabled)
                }

                DisclosureGroup(isExpanded: $logsExpanded) {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(Array(logs.enumerated()), id: \.offset) { pair in
                            let line = pair.element
                            HStack(spacing: 8) {
                                Circle().fill(Color.cyan)
                                    .frame(width: 6, height: 6)
                                Text(line)
                                    .font(.caption.monospaced())
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, 6)
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "list.bullet")
                        Text("Connection Logs").font(.headline)
                        Text("\(logs.count)")
                            .font(.caption.bold())
                            .padding(.horizontal, 7).padding(.vertical, 2)
                            .background(Color.secondary.opacity(0.2),
                                        in: Capsule())
                    }
                }
                .padding(12)
                .background(Color.secondary.opacity(0.12),
                            in: RoundedRectangle(cornerRadius: 14))

                if loginState == "failed" {
                    HStack(spacing: 12) {
                        Button { dismiss() } label: {
                            Text("Tutup").frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                        Button { startSession() } label: {
                            Text("Coba lagi").frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                    }
                } else {
                    Button(role: .destructive) { cancelConnect() } label: {
                        Label("Cancel", systemImage: "xmark")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                }
            }
            .padding(20)
            .background(Color(.secondarySystemBackground),
                        in: RoundedRectangle(cornerRadius: 24))
            .overlay(RoundedRectangle(cornerRadius: 24)
                .stroke(Color.blue.opacity(0.45), lineWidth: 1))
            .padding(16)
        }
        .background(Color.black.opacity(0.55).ignoresSafeArea())
    }

    @ViewBuilder
    func stageIcon(_ index: Int) -> some View {
        if failedStage == index {
            Image(systemName: "xmark.circle.fill")
                .font(.title3).foregroundStyle(.red)
                .frame(width: 28, height: 28)
        } else if stage > index {
            Image(systemName: "checkmark.circle.fill")
                .font(.title3).foregroundStyle(.green)
                .frame(width: 28, height: 28)
        } else if stage == index && loginState == "checking" {
            ProgressView()
                .frame(width: 28, height: 28)
        } else {
            Image(systemName: "circle.dotted")
                .font(.title3).foregroundStyle(.secondary)
                .frame(width: 28, height: 28)
        }
    }

    var closedCard: some View {
        VStack(spacing: 14) {
            Image(systemName: "xmark.circle.fill")
                .font(.largeTitle).foregroundStyle(.red)
            Text("Sesi ditutup").font(.headline)
            Text("Sesi \(profile.name):\(sessionId) ditutup dari daftar Terminal.")
                .font(.caption).foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            HStack(spacing: 12) {
                Button("Tutup") { dismiss() }
                    .buttonStyle(.bordered)
                Button("Coba lagi") { startSession() }
                    .buttonStyle(.borderedProminent)
            }
        }
        .padding(24)
        .background(Color(.secondarySystemBackground),
                    in: RoundedRectangle(cornerRadius: 24))
        .padding(16)
    }

    func cancelConnect() {
        controller.disconnect()
        if registered {
            TerminalSessionRegistry.shared.unregister(profile.id, token: token)
            registered = false
        }
        dismiss()
    }

    // Cek TCP mentah supaya tahap Network nyata, terpisah dari Auth.
    func checkNetwork() async throws {
        guard let port = NWEndpoint.Port(rawValue: UInt16(profile.port))
        else { throw RemoteError.message("Port tidak valid: \(profile.port)") }
        let connection = NWConnection(
            host: NWEndpoint.Host(profile.host), port: port, using: .tcp)
        defer { connection.cancel() }
        try await withCheckedThrowingContinuation {
            (cont: CheckedContinuation<Void, Error>) in
            let box = ResumeOnce(cont)
            connection.stateUpdateHandler = { state in
                switch state {
                case .ready: box.resume(.success(()))
                case .failed(let error): box.resume(.failure(error))
                case .waiting(let error): box.resume(.failure(error))
                default: break
                }
            }
            connection.start(queue: .global())
            DispatchQueue.global().asyncAfter(deadline: .now() + 10) {
                box.resume(.failure(RemoteError.message(
                    "Network timeout: \(profile.host):\(profile.port) tidak terjangkau")))
            }
        }
    }

    func startSession() {
        controller.externallyClosed = false
        loginState = "checking"
        loginError = ""
        stage = 0
        failedStage = -1
        logs = []
        elapsed = 0
        let started = Date()
        controller.task?.cancel()
        controller.task = Task.detached {
            let ticker = Task.detached {
                while !Task.isCancelled {
                    try? await Task.sleep(for: .milliseconds(100))
                    await MainActor.run {
                        if loginState == "checking" {
                            elapsed = Date().timeIntervalSince(started)
                        }
                    }
                }
            }
            defer { ticker.cancel() }
            do {
                await MainActor.run {
                    log("Connecting to \(profile.host):\(profile.port)")
                }
                try await checkNetwork()
                try Task.checkCancellation()
                await MainActor.run {
                    stage = 1
                    log("Network reachable")
                    log("Authenticating (\(authLabel))")
                }
                let client = try await Remote(profile: profile).connectSSH()
                try Task.checkCancellation()
                await MainActor.run {
                    controller.client = client
                    stage = 2
                    log("Authenticated")
                    if !registered {
                        registered = true
                        TerminalSessionRegistry.shared.register(
                            profile.id, token: token) { [controller] in
                            controller.disconnect()
                        }
                    }
                    log("Opening shell channel")
                }
                // Tunggu SwiftTerm melaporkan ukuran grid sebenarnya
                // supaya PTY dibuka dengan cols/rows yang pas.
                try? await Task.sleep(for: .milliseconds(400))
                let cols = await MainActor.run { controller.cols }
                let rows = await MainActor.run { controller.rows }
                var sawOutput = false
                try await client.withPTY(
                    SSHChannelRequestEvent.PseudoTerminalRequest(
                        wantReply: true, term: "xterm-256color",
                        terminalCharacterWidth: cols, terminalRowHeight: rows,
                        terminalPixelWidth: 0, terminalPixelHeight: 0,
                        terminalModes: .init([.ECHO: 1]))
                ) { inbound, outbound in
                    await MainActor.run {
                        controller.writer = outbound
                        stage = 3
                        log("Shell PTY open (\(cols)x\(rows))")
                        log("Initializing shell")
                    }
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
                        let first = !sawOutput
                        sawOutput = true
                        await MainActor.run {
                            controller.feed(bytes)
                            running = false
                            if first && loginState == "checking" {
                                stage = 4
                                elapsed = Date().timeIntervalSince(started)
                                log("Shell ready")
                                loginState = "ok"
                                _ = controller.view?.becomeFirstResponder()
                            }
                        }
                    }
                }
                await MainActor.run {
                    if !controller.externallyClosed {
                        controller.feed(
                            Array("\r\n[sesi terminal berakhir]\r\n".utf8))
                    }
                    controller.writer = nil
                    controller.client = nil
                    if registered {
                        TerminalSessionRegistry.shared
                            .unregister(profile.id, token: token)
                        registered = false
                    }
                    if loginState == "checking" {
                        failedStage = stage
                        loginError = "Shell tertutup sebelum siap."
                        loginState = "failed"
                    }
                }
            } catch {
                if error is CancellationError { return }
                await MainActor.run {
                    if controller.externallyClosed {
                        loginState = "closed"
                    } else if loginState == "checking" {
                        failedStage = stage
                        loginError = error.localizedDescription
                        log("Failed: \(error.localizedDescription)")
                        loginState = "failed"
                    } else {
                        controller.feed(
                            Array(("\r\n" + error.localizedDescription
                                   + "\r\n").utf8))
                    }
                    if registered {
                        TerminalSessionRegistry.shared
                            .unregister(profile.id, token: token)
                        registered = false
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
    var os = "-", osId = "", uptimeSec: Double?
    var cpu: Double?, cores = "-"
    var mem: Double?, memTotal = "-", disk: Double?, diskTotal = "-"
    var netDown: Double?, netUp: Double?
    var ioRead: Double?, ioWrite: Double?

    var uptimeText: String {
        guard let s = uptimeSec else { return "Uptime —" }
        let total = Int(s)
        let d = total / 86400, h = total % 86400 / 3600, m = total % 3600 / 60
        if d > 0 { return "Uptime \(d)d \(h)h \(m)m" }
        if h > 0 { return "Uptime \(h)h \(m)m" }
        return "Uptime \(m)m"
    }
}

func fetchStats(_ profile: HostProfile) async throws -> Stats {
    // Network & disk I/O adalah counter kumulatif; ambil dua sampel
    // selisih 1 detik di server supaya dapat rate per detik.
    let script = """
    net() { awk 'NR>2 { gsub(":", " "); if ($1 != "lo") { rx += $2; tx += $10 } } END { print rx, tx }' /proc/net/dev; }
    dsk() { awk '$3 ~ /^(sd[a-z]|vd[a-z]|xvd[a-z]|nvme[0-9]+n[0-9]+|mmcblk[0-9]+)$/ { r += $6; w += $10 } END { print r, w }' /proc/diskstats; }
    set -- $(net); RX1=$1; TX1=$2
    set -- $(dsk); DR1=$1; DW1=$2
    sleep 1
    set -- $(net); RX2=$1; TX2=$2
    set -- $(dsk); DR2=$1; DW2=$2
    . /etc/os-release 2>/dev/null
    echo "OS=$PRETTY_NAME"
    echo "OSID=$ID"
    echo "UPTIMESEC=$(cut -d' ' -f1 /proc/uptime)"
    echo "CPU=$(top -bn1 | awk '/^%Cpu/{printf "%.0f", 100-$8}')"
    echo "CORES=$(nproc)"
    echo "MEM=$(free | awk '/^Mem:/{printf "%.0f", $3/$2*100}')"
    echo "MEMTOTAL=$(free -g | awk '/^Mem:/{print $2" GB"}')"
    echo "DISK=$(df / | awk 'NR==2{gsub("%","",$5); print $5}')"
    echo "DISKTOTAL=$(df -h / | awk 'NR==2{print $2}')"
    echo "NETDOWN=$((RX2-RX1))"
    echo "NETUP=$((TX2-TX1))"
    echo "IOREAD=$(((DR2-DR1)*512))"
    echo "IOWRITE=$(((DW2-DW1)*512))"
    """
    let out = try await Remote(profile: profile).run(script)
    var stats = Stats()
    for line in out.split(separator: "\n") {
        let parts = line.split(separator: "=", maxSplits: 1)
        guard parts.count == 2 else { continue }
        let value = String(parts[1])
        switch parts[0] {
        case "OS": stats.os = value
        case "OSID": stats.osId = value
        case "UPTIMESEC": stats.uptimeSec = Double(value)
        case "CPU": stats.cpu = Double(value)
        case "CORES": stats.cores = value
        case "MEM": stats.mem = Double(value)
        case "MEMTOTAL": stats.memTotal = value
        case "DISK": stats.disk = Double(value)
        case "DISKTOTAL": stats.diskTotal = value
        case "NETDOWN": stats.netDown = Double(value)
        case "NETUP": stats.netUp = Double(value)
        case "IOREAD": stats.ioRead = Double(value)
        case "IOWRITE": stats.ioWrite = Double(value)
        default: break
        }
    }
    return stats
}

func rateText(_ bytesPerSec: Double?) -> String {
    guard let v = bytesPerSec else { return "—" }
    if v < 1024 { return "\(Int(v)) B/s" }
    if v < 1024 * 1024 { return String(format: "%.1f K/s", v / 1024) }
    return String(format: "%.1f M/s", v / 1024 / 1024)
}

func ringColor(_ value: Double?) -> Color {
    guard let v = value else { return .gray }
    if v >= 90 { return .red }
    if v >= 70 { return .orange }
    return .green
}

// Logo distro terdeteksi otomatis dari /etc/os-release (ID).
struct OSLogoView: View {
    let osId: String
    var body: some View {
        ZStack {
            Circle().fill(logoColor.opacity(0.22))
            Circle().stroke(logoColor.opacity(0.5), lineWidth: 1)
            if osId == "ubuntu" {
                // Circle of Friends sederhana: ring + tiga titik.
                ZStack {
                    Circle().stroke(Color.orange, lineWidth: 3)
                        .frame(width: 19, height: 19)
                    ForEach(0..<3, id: \.self) { i in
                        Circle().fill(Color.orange)
                            .frame(width: 6, height: 6)
                            .offset(y: -11)
                            .rotationEffect(.degrees(Double(i) * 120))
                    }
                    Circle().fill(Color.orange).frame(width: 5, height: 5)
                }
            } else {
                Image(systemName: logoSymbol)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(logoColor)
            }
        }
        .frame(width: 40, height: 40)
    }

    var logoColor: Color {
        switch osId {
        case "ubuntu": return .orange
        case "debian": return .red
        case "arch", "archlinux": return .blue
        case "fedora": return .blue
        case "centos", "rhel", "rocky", "almalinux": return .purple
        case "alpine": return .teal
        case "opensuse", "sles": return .green
        default: return .gray
        }
    }

    var logoSymbol: String {
        switch osId {
        case "debian": return "swirl.circle.righthalf.filled"
        case "arch", "archlinux": return "triangle.fill"
        case "fedora": return "f.circle.fill"
        case "alpine": return "mountain.2.fill"
        default: return "server.rack"
        }
    }
}

struct RingView: View {
    let label: String
    let value: Double?
    let sub: String
    var body: some View {
        VStack(spacing: 4) {
            Text(label).font(.caption2).foregroundStyle(.secondary)
                .lineLimit(1).minimumScaleFactor(0.8)
            ZStack {
                Circle().stroke(Color.gray.opacity(0.25), lineWidth: 6)
                Circle()
                    .trim(from: 0, to: min(max((value ?? 0) / 100, 0), 1))
                    .stroke(ringColor(value),
                            style: StrokeStyle(lineWidth: 6, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Text(value.map { "\(Int($0))%" } ?? "—")
                    .font(.subheadline.bold())
                    .foregroundStyle(ringColor(value))
                    .lineLimit(1).minimumScaleFactor(0.8)
            }
            .frame(width: 48, height: 48)
            Text(sub).font(.caption2).foregroundStyle(.secondary)
                .lineLimit(1).minimumScaleFactor(0.8)
        }
        .frame(width: 68)
        .padding(.vertical, 8)
        .background(Color.primary.opacity(0.05),
                    in: RoundedRectangle(cornerRadius: 14))
    }
}

struct RateBox: View {
    let title: String
    let down: Double?
    let up: Double?
    let history: [Double]
    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
            HStack(alignment: .bottom, spacing: 4) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 4) {
                        Image(systemName: "arrow.down")
                            .font(.caption2.bold()).foregroundStyle(.green)
                        Text(rateText(down)).font(.caption2.monospaced())
                            .lineLimit(1).minimumScaleFactor(0.7)
                            .fixedSize(horizontal: true, vertical: false)
                    }
                    HStack(spacing: 4) {
                        Image(systemName: "arrow.up")
                            .font(.caption2.bold()).foregroundStyle(.blue)
                        Text(rateText(up)).font(.caption2.monospaced())
                            .lineLimit(1).minimumScaleFactor(0.7)
                            .fixedSize(horizontal: true, vertical: false)
                    }
                }
                Spacer()
                // Grafik batang mini dari riwayat rate.
                HStack(alignment: .bottom, spacing: 2) {
                    ForEach(Array(history.enumerated()), id: \.offset) { _, v in
                        RoundedRectangle(cornerRadius: 1)
                            .fill(Color.secondary.opacity(0.55))
                            .frame(width: 3, height: barHeight(v))
                    }
                }
                .frame(height: 18, alignment: .bottom)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.primary.opacity(0.05),
                    in: RoundedRectangle(cornerRadius: 14))
    }

    func barHeight(_ v: Double) -> CGFloat {
        let maxV = max(history.max() ?? 1, 1)
        return max(3, CGFloat(v / maxV) * 18)
    }
}

struct MetricsView: View {
    @EnvironmentObject var store: Store
    var body: some View {
        NavigationStack {
            Group {
                if store.profiles.filter({ $0.isSSH }).isEmpty {
                    EmptyAccountsView(title: "Belum ada server")
                } else {
                    List(store.profiles.filter { $0.isSSH }) { profile in
                        MetricCard(profile: profile)
                            .listRowSeparator(.hidden)
                            .listRowBackground(Color.clear)
                            .listRowInsets(EdgeInsets(top: 5, leading: 12,
                                                      bottom: 5, trailing: 12))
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
    @State var netHistory: [Double] = []
    @State var ioHistory: [Double] = []

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                OSLogoView(osId: stats?.osId ?? "")
                VStack(alignment: .leading, spacing: 2) {
                    Text(profile.name).font(.headline)
                    HStack(spacing: 5) {
                        Circle()
                            .fill(stats == nil ? Color.orange : Color.green)
                            .frame(width: 7, height: 7)
                        Text(stats?.os ?? profile.detail)
                            .font(.caption).foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                Spacer()
                Text(stats?.uptimeText ?? "Uptime —")
                    .font(.caption2).foregroundStyle(.secondary)
                    .lineLimit(1).minimumScaleFactor(0.8)
            }
            .renameAccount(profile)

            HStack(alignment: .top, spacing: 8) {
                RingView(label: "CPU", value: stats?.cpu,
                         sub: "\(stats?.cores ?? "-") Cores")
                RingView(label: "Memory", value: stats?.mem,
                         sub: stats?.memTotal ?? "-")
                RingView(label: "Disk", value: stats?.disk,
                         sub: stats?.diskTotal ?? "-")
                VStack(spacing: 8) {
                    RateBox(title: "Network", down: stats?.netDown,
                            up: stats?.netUp, history: netHistory)
                    RateBox(title: "I/O", down: stats?.ioRead,
                            up: stats?.ioWrite, history: ioHistory)
                }
                .frame(minWidth: 108, maxWidth: .infinity)
            }

            if let error {
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.red)
                    Text(error).font(.caption).foregroundStyle(.red)
                        .lineLimit(2)
                    Spacer()
                    Button("Retry") { load() }.font(.caption.bold())
                }
            }
        }
        .padding(12)
        .background(
            LinearGradient(colors: [Color.primary.opacity(0.07),
                                    Color.primary.opacity(0.03)],
                           startPoint: .topLeading, endPoint: .bottomTrailing),
            in: RoundedRectangle(cornerRadius: 20))
        .overlay(RoundedRectangle(cornerRadius: 20)
            .stroke(Color.primary.opacity(0.08)))
        // Metrik diambil otomatis saat tab dibuka, lalu refresh
        // tiap 5 detik selama kartu ini tampil.
        .task {
            while !Task.isCancelled {
                await loadAsync()
                try? await Task.sleep(for: .seconds(5))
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
            if !result.osId.isEmpty {
                UserDefaults.standard.set(result.osId,
                                          forKey: "osid_\(profile.id)")
            }
            netHistory = Array((netHistory
                + [(result.netDown ?? 0) + (result.netUp ?? 0)]).suffix(12))
            ioHistory = Array((ioHistory
                + [(result.ioRead ?? 0) + (result.ioWrite ?? 0)]).suffix(12))
        } catch {
            self.error = error.localizedDescription
        }
        busy = false
    }
}

struct ContainerSummary {
    var version = "-"
    var running: Int?
    var stopped: Int?
    var total: Int?
    var images: Int?
    var cpus: Int?
    var memGB: Double?
    var noDocker = false
}

func fetchContainerSummary(_ profile: HostProfile) async throws -> ContainerSummary {
    let out = try await Remote(profile: profile).run(
        "command -v docker >/dev/null 2>&1 || { echo NODOCKER; exit 0; }; "
        + "docker info --format '{{.ServerVersion}}|{{.ContainersRunning}}|"
        + "{{.ContainersStopped}}|{{.Containers}}|{{.Images}}|{{.NCPU}}|"
        + "{{.MemTotal}}' 2>/dev/null || echo NODOCKER")
    var summary = ContainerSummary()
    let line = out.trimmingCharacters(in: .whitespacesAndNewlines)
    if line == "NODOCKER" || line.isEmpty {
        summary.noDocker = true
        return summary
    }
    let parts = line.split(separator: "|").map(String.init)
    guard parts.count == 7 else { summary.noDocker = true; return summary }
    summary.version = parts[0]
    summary.running = Int(parts[1])
    summary.stopped = Int(parts[2])
    summary.total = Int(parts[3])
    summary.images = Int(parts[4])
    summary.cpus = Int(parts[5])
    if let bytes = Double(parts[6]) { summary.memGB = bytes / 1_073_741_824 }
    return summary
}

struct ContainerView: View {
    @EnvironmentObject var store: Store
    var body: some View {
        NavigationStack {
            Group {
                if store.profiles.filter({ $0.isSSH }).isEmpty {
                    EmptyAccountsView(title: "Belum ada server")
                } else {
                    List(store.profiles.filter { $0.isSSH }) { profile in
                        NavigationLink {
                            VpsView(profile: profile)
                        } label: { ContainerCard(profile: profile) }
                        .renameAccount(profile)
                        .listRowSeparator(.hidden)
                        .listRowBackground(Color.clear)
                    }
                    .listStyle(.plain)
                }
            }
            .navigationTitle("Container Server")
        }
    }
}

struct ContainerCard: View {
    let profile: HostProfile
    @State var summary: ContainerSummary?
    @State var error: String?

    var statusText: String {
        if error != nil { return "Offline" }
        guard let summary else { return "Connecting" }
        return summary.noDocker ? "No Docker" : "Connected"
    }
    var statusColor: Color {
        if error != nil { return .red }
        guard let summary else { return .orange }
        return summary.noDocker ? .orange : .green
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                OSLogoView(osId: UserDefaults.standard
                    .string(forKey: "osid_\(profile.id)") ?? "")
                VStack(alignment: .leading, spacing: 2) {
                    Text(profile.name).font(.headline)
                    HStack(spacing: 5) {
                        Circle().fill(statusColor).frame(width: 7, height: 7)
                        Text(statusText)
                            .font(.caption).foregroundStyle(statusColor)
                        Text("· Docker")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                Spacer()
                Image(systemName: "shippingbox.fill")
                    .foregroundStyle(.blue)
                Text(summary?.version ?? "—")
                    .font(.caption.monospaced()).foregroundStyle(.secondary)
            }

            HStack(spacing: 8) {
                countBox(icon: "play.fill", label: "Running",
                         value: summary?.running, color: .green)
                countBox(icon: "stop.fill", label: "Stopped",
                         value: summary?.stopped, color: .secondary)
                countBox(icon: "cube.fill", label: "Total",
                         value: summary?.total, color: .blue)
            }

            HStack {
                bottomStat(icon: "cpu",
                           text: summary?.cpus.map { "\($0) Cores" } ?? "—")
                Spacer()
                bottomStat(icon: "memorychip",
                           text: summary?.memGB.map {
                               String(format: "%.1f GB", $0) } ?? "—")
                Spacer()
                bottomStat(icon: "square.stack.3d.up",
                           text: summary?.images.map { "\($0) Images" } ?? "—")
            }

            if let error {
                Text(error).font(.caption).foregroundStyle(.red).lineLimit(2)
            }
        }
        .padding(12)
        .background(
            LinearGradient(colors: [Color.primary.opacity(0.07),
                                    Color.primary.opacity(0.03)],
                           startPoint: .topLeading, endPoint: .bottomTrailing),
            in: RoundedRectangle(cornerRadius: 20))
        .overlay(RoundedRectangle(cornerRadius: 20)
            .stroke(Color.primary.opacity(0.08)))
        // Ringkasan container diambil otomatis, refresh tiap 10 detik.
        .task {
            while !Task.isCancelled {
                await loadAsync()
                try? await Task.sleep(for: .seconds(10))
            }
        }
    }

    func countBox(icon: String, label: String, value: Int?,
                  color: Color) -> some View {
        VStack(spacing: 6) {
            HStack(spacing: 5) {
                Image(systemName: icon).font(.caption2).foregroundStyle(color)
                Text(label).font(.caption).foregroundStyle(.secondary)
            }
            Text(value.map(String.init) ?? "—")
                .font(.title3.bold())
                .foregroundStyle(value == nil ? .secondary : .primary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .background(Color.primary.opacity(0.05),
                    in: RoundedRectangle(cornerRadius: 14))
    }

    func bottomStat(icon: String, text: String) -> some View {
        HStack(spacing: 5) {
            Image(systemName: icon).font(.caption).foregroundStyle(.secondary)
            Text(text).font(.caption).foregroundStyle(.secondary)
        }
    }

    func loadAsync() async {
        do {
            summary = try await fetchContainerSummary(profile)
            error = nil
        } catch {
            self.error = error.localizedDescription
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
                    LabeledContent("Uptime", value: stats.uptimeText)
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
                        AIChatView()
                    } label: {
                        settingRow("sparkles", .purple, "AI Chat",
                                   "Asisten AI dengan akses SFTP/Backend")
                    }
                    NavigationLink {
                        ScriptLibraryView()
                    } label: {
                        settingRow("terminal.fill", .green, "Script",
                                   "Script & Group, jalankan ke banyak server")
                    }
                    NavigationLink {
                        PrivateKeysView()
                    } label: {
                        settingRow("key.fill", .teal, "Private Key",
                                   "SSH keys, fingerprint, add to servers")
                    }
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
// MARK: - Script Library (gaya NeoServer: Script / Group)

struct SavedScript: Identifiable, Codable {
    var id = UUID().uuidString
    var name: String
    var code: String
    var group: String = ""
    // Script file (.md): isi file + path target yang ditimpa.
    // Kosong = script perintah shell biasa.
    var fileName: String = ""
    var targetPath: String = ""
    var fileContent: String = ""
    // Script folder: semua file + subfolder, ditimpa sebagai
    // satu folder (bind mount folder copy ke folder target).
    var isFolder: Bool = false
    var folderFiles: [ScriptFile] = []

    var isFileScript: Bool { !fileName.isEmpty }
}

struct ScriptFile: Codable {
    var relativePath: String
    var content: String
}

// Template script Python: code SavedScript adalah perintah shell,
// jadi Python dibungkus heredoc python3.
let pythonScriptTemplate = "python3 - <<'PYEOF'\n"
    + "import os, platform\n"
    + "print(\"halo dari python\")\n"
    + "print(platform.node(), os.getcwd())\n"
    + "# kode python kamu di sini\n"
    + "PYEOF"

// Bungkus isi file .py jadi heredoc. Sudah terbungkus = apa adanya
// (impor ulang/edit tidak bungkus dobel). Isi yang mengandung baris
// delimiter persis diganti delimiter lain supaya tidak putus di tengah.
func wrapPythonScript(_ text: String) -> String {
    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
    if trimmed.hasPrefix("python3 - <<'") { return text }
    let lines = text.components(separatedBy: "\n")
    var delimiter = "PYEOF"
    while lines.contains(delimiter) { delimiter = "MJR" + delimiter }
    let body = text.hasSuffix("\n") ? text : text + "\n"
    return "python3 - <<'\(delimiter)'\n" + body + delimiter
}

// MARK: - Target otomatis impor .md (komentar target + cari di server)

// Komentar target di awal file .md, mis.
// <!-- target: /opt/.../file.md --> atau <!-- target=/opt/... -->
// Isi file tidak diubah; komentar hanya dibaca untuk mengisi path.
func parseMdTargetComment(_ text: String) -> String? {
    let head = String(text.prefix(4000))
    let pattern = #"<!--\s*target\s*[:=]\s*"?(/[^"\n]*?)"?\s*-->"#
    guard let regex = try? NSRegularExpression(pattern: pattern),
          let match = regex.firstMatch(
              in: head, range: NSRange(head.startIndex..., in: head)),
          let range = Range(match.range(at: 1), in: head)
    else { return nil }
    let path = String(head[range])
        .trimmingCharacters(in: .whitespaces)
    guard path.hasPrefix("/"), path.count > 1,
          !path.contains("<"), !path.contains("\n")
    else { return nil }
    return path
}

struct MdTargetCandidate: Identifiable {
    let path: String
    let size: Int64
    let modified: Date
    var id: String { path }
    var detail: String {
        let sizeText = ByteCountFormatter.string(
            fromByteCount: size, countStyle: .file)
        let fmt = DateFormatter()
        fmt.dateStyle = .medium
        fmt.timeStyle = .short
        return sizeText + " · " + fmt.string(from: modified)
    }
}

private func mdShellQuote(_ value: String) -> String {
    "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
}

// Cari file bernama persis sama di area wajar server. Batas waktu
// internal 18 detik + kedalaman terbatas; folder copy/backup/cache
// dikecualikan supaya tidak ketukar dengan file aslinya.
func mdTargetSearchCommand(fileName: String) -> String {
    let lines = [
        "python3 - " + mdShellQuote(fileName) + " <<'MJRPYEOF'",
        "import os, sys, time",
        "name = sys.argv[1]",
        "deadline = time.time() + 18",
        "roots = [('/opt/hatch-private', 8),"
            + " ('/home/hatch/workspace', 6), ('/opt', 8)]",
        "skip = {'backup-erofs', 'decompress', '.git', 'node_modules'}",
        "seen = set()",
        "out = []",
        "for root, max_depth in roots:",
        "    if not os.path.isdir(root):",
        "        continue",
        "    for dirpath, dirnames, filenames in os.walk(root):",
        "        if time.time() > deadline or len(out) >= 50:",
        "            dirnames[:] = []",
        "            break",
        "        if dirpath == '/home/hatch/workspace':",
        "            dirnames[:] = [d for d in dirnames if d != 'bindmount']",
        "        dirnames[:] = [d for d in dirnames if d not in skip"
            + " and not os.path.islink(os.path.join(dirpath, d))]",
        "        rel = os.path.relpath(dirpath, root)",
        "        depth = 0 if rel == '.' else rel.count(os.sep) + 1",
        "        if depth >= max_depth:",
        "            dirnames[:] = []",
        "        if name in filenames:",
        "            path = os.path.join(dirpath, name)",
        "            if path in seen:",
        "                continue",
        "            seen.add(path)",
        "            try:",
        "                st = os.stat(path)",
        "            except OSError:",
        "                continue",
        "            out.append((path, st.st_size, int(st.st_mtime)))",
        "print('MJR_MDSEARCH_BEGIN')",
        "for path, size, mtime in out:",
        "    print(str(size) + chr(9) + str(mtime) + chr(9) + path)",
        "print('MJR_MDSEARCH_END ' + str(len(out)))",
        "MJRPYEOF",
    ]
    return lines.joined(separator: "\n")
}

// nil = output tidak dikenali (pencarian gagal), [] = tidak ketemu.
func parseMdTargetSearch(_ output: String) -> [MdTargetCandidate]? {
    var inside = false
    var done = false
    var found: [MdTargetCandidate] = []
    for line in output.split(separator: "\n").map(String.init) {
        if line.contains("MJR_MDSEARCH_BEGIN") { inside = true; continue }
        if line.contains("MJR_MDSEARCH_END") { done = true; break }
        guard inside else { continue }
        let parts = line.split(separator: "\t", maxSplits: 2)
            .map(String.init)
        guard parts.count == 3, parts[2].hasPrefix("/") else { continue }
        found.append(MdTargetCandidate(
            path: parts[2],
            size: Int64(parts[0]) ?? 0,
            modified: Date(
                timeIntervalSince1970: TimeInterval(parts[1]) ?? 0)))
    }
    guard done else { return nil }
    let known = "/opt/hatch-private/prompts/hatch-safety/crates/"
        + "hatch-safety/prompts/model_refusal_response.md"
    return found.sorted {
        if ($0.path == known) != ($1.path == known) {
            return $0.path == known
        }
        let d0 = $0.path.split(separator: "/").count
        let d1 = $1.path.split(separator: "/").count
        if d0 != d1 { return d0 < d1 }
        return $0.modified > $1.modified
    }
}

struct ScriptLibraryView: View {
    @EnvironmentObject var store: Store
    @State var scripts: [SavedScript] = []
    @State var tab = 0
    @State var search = ""
    @State var editing: SavedScript?
    @State var adding: SavedScript?
    @State var running: SavedScript?
    @State var pickerPresenter = TemplatePickerPresenter()
    @State var importMessage: String?
    // Script .md hasil impor yang editornya harus langsung mencari
    // path target di server (tidak ada komentar target di file).
    @State var autoSearchScriptId: String?
    @State var importNotes: [String: String] = [:]

    var filtered: [SavedScript] {
        scripts.filter {
            search.isEmpty
                || $0.name.localizedCaseInsensitiveContains(search)
                || $0.code.localizedCaseInsensitiveContains(search)
        }
    }
    var groups: [String] {
        Array(Set(scripts.map(\.group).filter { !$0.isEmpty })).sorted()
    }

    var body: some View {
        Group {
            if tab == 0 {
                if scripts.isEmpty {
                    ContentUnavailableView {
                        Label("No Scripts Yet", systemImage: "terminal")
                    } description: {
                        Text("Save commands you run often and execute them on many servers with one tap.")
                    } actions: {
                        Button {
                            adding = SavedScript(name: "", code: "")
                        } label: { Label("Add Script", systemImage: "plus") }
                        .buttonStyle(.borderedProminent)
                    }
                } else {
                    List {
                        ForEach(filtered) { script in
                            HStack(spacing: 12) {
                                Image(systemName: "terminal.fill")
                                    .foregroundStyle(.white)
                                    .frame(width: 42, height: 42)
                                    .background(Color.green.gradient,
                                                in: RoundedRectangle(cornerRadius: 10))
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(script.name).font(.headline)
                                    Text(script.isFileScript
                                         ? "\(script.fileName) → \(script.targetPath)"
                                         : script.code)
                                        .font(.caption.monospaced())
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                    if !script.group.isEmpty {
                                        Text(script.group)
                                            .font(.caption2)
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 2)
                                            .background(Color.blue.opacity(0.15),
                                                        in: Capsule())
                                    }
                                }
                                Spacer()
                                Button {
                                    editing = script
                                } label: {
                                    Image(systemName: "pencil.circle")
                                        .foregroundStyle(.secondary)
                                }
                                .buttonStyle(.plain)
                                Button {
                                    running = script
                                } label: {
                                    Image(systemName: "play.circle.fill")
                                        .font(.title2).foregroundStyle(.green)
                                }
                                .buttonStyle(.plain)
                            }
                            .contentShape(Rectangle())
                            .onTapGesture { running = script }
                            .contextMenu {
                                Button {
                                    running = script
                                } label: {
                                    Label("Set Path & Run",
                                          systemImage: "play.fill")
                                }
                                Button {
                                    editing = script
                                } label: {
                                    Label("Edit Script",
                                          systemImage: "pencil")
                                }
                            }
                        }
                        .onDelete { offsets in
                            let targets = offsets.map { filtered[$0].id }
                            scripts.removeAll { targets.contains($0.id) }
                            save()
                        }
                    }
                }
            } else {
                List {
                    if groups.isEmpty {
                        Text("Belum ada group. Isi kolom Group saat Add Script.")
                            .foregroundStyle(.secondary)
                    }
                    ForEach(groups, id: \.self) { group in
                        Section(group) {
                            ForEach(scripts.filter { $0.group == group }) { script in
                                HStack {
                                    Text(script.name)
                                    Spacer()
                                    Button {
                                        editing = script
                                    } label: {
                                        Image(systemName: "pencil.circle")
                                            .foregroundStyle(.secondary)
                                    }
                                    .buttonStyle(.plain)
                                    Button {
                                        running = script
                                    } label: {
                                        Image(systemName: "play.circle.fill")
                                            .foregroundStyle(.green)
                                    }
                                    .buttonStyle(.plain)
                                }
                                .contentShape(Rectangle())
                                .onTapGesture { running = script }
                                .contextMenu {
                                    Button {
                                        running = script
                                    } label: {
                                        Label("Set Path & Run",
                                              systemImage: "play.fill")
                                    }
                                    Button {
                                        editing = script
                                    } label: {
                                        Label("Edit Script",
                                              systemImage: "pencil")
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
        .searchable(text: $search, prompt: "Search name or code")
        .navigationTitle("Script")
        .toolbar {
            ToolbarItem(placement: .principal) {
                Picker("", selection: $tab) {
                    Text("Script").tag(0)
                    Text("Group").tag(1)
                }
                .pickerStyle(.segmented)
                .frame(width: 220)
            }
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button {
                        adding = SavedScript(name: "", code: "")
                    } label: {
                        Label("Add Script Shell", systemImage: "terminal")
                    }
                    Button {
                        adding = SavedScript(
                            name: "", code: pythonScriptTemplate,
                            group: "Python")
                    } label: {
                        Label("Add Script Python",
                              systemImage: "chevron.left.forwardslash.chevron.right")
                    }
                    Button {
                        pickerPresenter.present { urls in
                            importFiles(urls)
                        }
                    } label: {
                        Label("Impor File (.md/.sh/.py)",
                              systemImage: "doc.badge.plus")
                    }
                    Button {
                        pickerPresenter.presentFolder { urls in
                            importFolder(urls)
                        }
                    } label: {
                        Label("Impor Folder (Restore/Timpa)",
                              systemImage: "folder.badge.plus")
                    }
                } label: {
                    Image(systemName: "plus")
                }
            }
        }
        .sheet(item: $adding) { script in
            ScriptEditor(script: script) { saved in
                scripts.append(saved)
                save()
            }
        }
        .sheet(item: $editing) { script in
            ScriptEditor(
                script: script,
                searchProfiles: store.profiles.filter {
                    $0.isSSH || $0.isApi
                },
                autoSearchTarget: autoSearchScriptId == script.id,
                importNote: importNotes[script.id]
            ) { saved in
                if let index = scripts.firstIndex(where: { $0.id == saved.id }) {
                    scripts[index] = saved
                }
                save()
            }
            .onDisappear {
                if autoSearchScriptId == script.id {
                    autoSearchScriptId = nil
                }
            }
        }
        .sheet(item: $running) { script in
            ScriptRunView(script: script)
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
        }
        .alert("Impor File", isPresented: Binding(
            get: { importMessage != nil },
            set: { if !$0 { importMessage = nil } }
        )) {
            Button("OK", role: .cancel) { importMessage = nil }
        } message: {
            Text(importMessage ?? "")
        }
        .task { load() }
    }

    func load() {
        if let data = UserDefaults.standard.data(forKey: "scripts_v1"),
           let decoded = try? JSONDecoder().decode(
               [SavedScript].self, from: data) {
            scripts = decoded
        }
        // Script VM bawaan: tinggal pilih VM lalu Run, log keluar langsung.
        if !UserDefaults.standard.bool(forKey: "scripts_vm_seeded_v4") {
            let builtin: [SavedScript] = [
                SavedScript(
                    name: "Terapkan Timpa ke VM",
                    code: "bash /home/hatch/workspace/tools/restore-bindmount.sh; echo ---; cat /home/hatch/workspace/bindmount/active.json 2>/dev/null; echo; findmnt -rn -t fuse.sshfs,overlay,squashfs 2>/dev/null | head -5; ls -l /opt/hatch-private/prompts/hatch-safety/crates/hatch-safety/prompts/model_refusal_response.md 2>/dev/null",
                    group: "VM"),
                SavedScript(
                    name: "Restore VM penuh",
                    code: "bash /home/hatch/workspace/tools/restore-sshd-2222.sh; echo ---; systemctl is-active ssh.service sshd-watchdog.service",
                    group: "VM"),
                SavedScript(
                    name: "Backup Folder EROFS",
                    code: "SRC=/opt/hatch-private/prompts/hatch-safety/crates/hatch-safety/prompts; DEST=/home/hatch/workspace/backup-erofs; mkdir -p \"$DEST\"; OUT=\"$DEST/$(basename \"$SRC\")-$(date +%Y%m%d-%H%M%S).tar.gz\"; tar -czf \"$OUT\" -C \"$(dirname \"$SRC\")\" \"$(basename \"$SRC\")\" && echo \"BACKUP OK: $OUT\" && ls -lh \"$OUT\" && tar -tzf \"$OUT\" | head -20",
                    group: "VM"),
                SavedScript(
                    name: "Backup Folder Apa Saja",
                    code: "# Ganti SRC dengan path folder apa pun, mis. /opt, /etc, /home/hatch/workspace\nSRC=/opt; DEST=/home/hatch/workspace/backup-erofs; mkdir -p \"$DEST\"; OUT=\"$DEST/$(basename \"$SRC\")-$(date +%Y%m%d-%H%M%S).tar.gz\"; tar -czf \"$OUT\" -C \"$(dirname \"$SRC\")\" \"$(basename \"$SRC\")\" && echo \"BACKUP OK: $OUT\" && ls -lh \"$OUT\" && tar -tzf \"$OUT\" | head -20",
                    group: "VM"),
                SavedScript(
                    name: "Restore/Timpa Folder EROFS",
                    code: "# Ganti ARCHIVE (arsip backup / folder copy) dan TARGET (folder EROFS tujuan)\nARCHIVE=/home/hatch/workspace/backup-erofs/prompts-20261223-135607.tar.gz\nTARGET=/opt/hatch-private/prompts/hatch-safety/crates/hatch-safety/prompts\npython3 - \"$ARCHIVE\" \"$TARGET\" <<'PYEOF'\nimport json, os, shutil, subprocess, sys\nfrom pathlib import Path\n\nARCHIVE = Path(sys.argv[1]); TARGET = Path(sys.argv[2])\nHOME = Path(\"/home/hatch\")\nSTATE = HOME / \"workspace/bindmount\"\nCOPY = STATE / TARGET.name\n\ndef fail(msg):\n    print(\"RESTORE GAGAL: \" + msg); sys.exit(1)\n\nif not TARGET.is_absolute():\n    fail(\"Path folder target harus absolut: %s\" % TARGET)\nif not TARGET.is_dir():\n    fail(\"Folder target tidak ada di VM: %s (bind mount butuh folder target yang sudah ada; di EROFS tidak bisa dibuat baru)\" % TARGET)\nif not ARCHIVE.exists():\n    fail(\"Arsip/folder sumber tidak ada: %s\" % ARCHIVE)\nif ARCHIVE.resolve() == TARGET.resolve() or COPY.resolve() == TARGET.resolve():\n    fail(\"Sumber/copy sama dengan target, dibatalkan.\")\n\nSTATE.mkdir(parents=True, exist_ok=True)\nstaging = STATE / (\".restore-staging-%s-%d\" % (TARGET.name, os.getpid()))\nshutil.rmtree(staging, ignore_errors=True)\nstaging.mkdir(parents=True)\n\ndef run(cmd):\n    r = subprocess.run(cmd, capture_output=True, text=True)\n    if r.returncode != 0:\n        fail(\"Perintah gagal: %s\\n%s\" % (\" \".join(cmd), (r.stdout + r.stderr).strip()))\n    return r.stdout\n\ntry:\n    if ARCHIVE.is_dir():\n        shutil.copytree(ARCHIVE, staging, dirs_exist_ok=True)\n    else:\n        lower = ARCHIVE.name.lower()\n        if lower.endswith(\".zip\"):\n            if not shutil.which(\"unzip\"): fail(\"Tool unzip tidak ada di server\")\n            run([\"unzip\", \"-oq\", str(ARCHIVE), \"-d\", str(staging)])\n        elif lower.endswith((\".tar.gz\", \".tgz\", \".tar.xz\", \".tar.bz2\", \".tar\")):\n            run([\"tar\", \"-xf\", str(ARCHIVE), \"-C\", str(staging)])\n        elif lower.endswith(\".gz\"):\n            if not shutil.which(\"gzip\"): fail(\"Tool gzip tidak ada di server\")\n            out = staging / ARCHIVE.name[:-3]\n            with open(out, \"wb\") as f:\n                r = subprocess.run([\"gzip\", \"-dc\", str(ARCHIVE)], stdout=f, stderr=subprocess.PIPE, text=True)\n            if r.returncode != 0: fail(\"gzip gagal: \" + r.stderr.strip())\n        elif lower.endswith(\".7z\"):\n            tool = shutil.which(\"7z\") or shutil.which(\"7za\")\n            if not tool: fail(\"Tool 7z tidak ada di server\")\n            run([tool, \"x\", \"-y\", \"-o\" + str(staging), str(ARCHIVE)])\n        elif lower.endswith(\".rar\"):\n            if shutil.which(\"unrar\"):\n                run([\"unrar\", \"x\", \"-o+\", str(ARCHIVE), str(staging) + \"/\"])\n            elif shutil.which(\"7z\"):\n                run([\"7z\", \"x\", \"-y\", \"-o\" + str(staging), str(ARCHIVE)])\n            else:\n                fail(\"Tool unrar/7z tidak ada di server\")\n        else:\n            fail(\"Format arsip tidak dikenal: \" + ARCHIVE.name)\n\n    # Normalisasi folder pembungkus: arsip backup berisi satu folder\n    # (mis. prompts/...) -> isinya yang jadi isi copy, bukan bersarang.\n    entries = [p for p in staging.iterdir() if p.name != \"__MACOSX\"]\n    if len(entries) == 1 and entries[0].is_dir():\n        wrapper = entries[0]\n        print(\"Folder pembungkus %s dibuka (normalisasi).\" % wrapper.name)\n        inner = STATE / (\".restore-inner-%d\" % os.getpid())\n        shutil.rmtree(inner, ignore_errors=True)\n        shutil.move(str(wrapper), str(inner))\n        shutil.rmtree(staging)\n        shutil.move(str(inner), str(staging))\n\n    def privileged(cmd):\n        if os.getuid() == 0:\n            return run(cmd)\n        if shutil.which(\"sudo\"):\n            return run([\"sudo\", \"-n\"] + cmd)\n        fail(\"Butuh root/sudo untuk mount, user ini bukan root dan sudo tidak ada.\")\n\n    mounted = subprocess.run([\"findmnt\", \"-rn\", \"-M\", str(TARGET)],\n                             capture_output=True, text=True).returncode == 0\n    if mounted:\n        privileged([\"umount\", str(TARGET)])\n        print(\"Mount lama di %s dilepas.\" % TARGET)\n\n    shutil.rmtree(COPY, ignore_errors=True)\n    if COPY.exists() or COPY.is_symlink():\n        COPY.unlink()\n    shutil.move(str(staging), str(COPY))\n\n    state_json = STATE / \"active.json\"\n    items = []\n    if state_json.exists():\n        try:\n            items = json.loads(state_json.read_text())\n        except Exception:\n            items = []\n    items = [i for i in items if isinstance(i, dict)\n             and \"\\\\\" not in str(i.get(\"path\", \"\"))\n             and i.get(\"path\") != str(TARGET)]\n    items.append({\"path\": str(TARGET), \"copy\": str(COPY)})\n    state_json.write_text(json.dumps(items, indent=2))\n\n    privileged([\"mount\", \"--bind\", str(COPY), str(TARGET)])\n    fm = run([\"findmnt\", \"-rn\", \"-M\", str(TARGET)]).strip()\n    count = sum(len(files) for _, _, files in os.walk(TARGET))\n    print(\"RESTORE OK: %s -> %s\" % (ARCHIVE, TARGET))\n    print(\"copy=%s\" % COPY)\n    print(\"files=%d\" % count)\n    print(fm)\nfinally:\n    shutil.rmtree(staging, ignore_errors=True)\nPYEOF",
                    group: "VM"),
                SavedScript(
                    name: "Cek kesehatan VM",
                    code: "hostname; uptime; systemctl is-active ssh.service sshd-watchdog.service; head -3 /home/hatch/IDENTITY.md",
                    group: "VM"),
            ]
            for script in builtin
            where !scripts.contains(where: { $0.name == script.name }) {
                scripts.append(script)
            }
            UserDefaults.standard.set(true, forKey: "scripts_vm_seeded_v4")
            save()
        }
    }
    func save() {
        if let data = try? JSONEncoder().encode(scripts) {
            UserDefaults.standard.set(data, forKey: "scripts_v1")
        }
    }

    func importFiles(_ urls: [URL]) {
        var imported: [SavedScript] = []
        var failed: [String] = []
        for url in urls {
            let name = url.lastPathComponent
            guard let data = try? Data(contentsOf: url),
                  let text = String(data: data, encoding: .utf8) else {
                failed.append(name)
                continue
            }
            if name.lowercased().hasSuffix(".md") {
                // File .md = script Timpa: copy di
                // ~/workspace/bindmount/<file>. Path target otomatis:
                // komentar <!-- target: /path --> di file menang;
                // tanpa itu editor mencari nama file ini di server.
                // Tebakan model_refusal hanya cadangan bila pencarian
                // tidak menemukan apa-apa.
                let commentTarget = parseMdTargetComment(text)
                let guess = name.contains("model_refusal")
                    ? "/opt/hatch-private/prompts/hatch-safety/crates/hatch-safety/prompts/model_refusal_response.md"
                    : ""
                let script = SavedScript(
                    name: "Timpa \(name)", code: "", group: "VM",
                    fileName: name,
                    targetPath: commentTarget ?? guess,
                    fileContent: text)
                if commentTarget != nil {
                    importNotes[script.id] =
                        "Path target dari komentar target di file .md."
                }
                imported.append(script)
            } else if name.lowercased().hasSuffix(".py") {
                // File .py = script Python: bungkus heredoc supaya
                // bisa langsung Run, masuk grup Python.
                let base = (name as NSString).deletingPathExtension
                imported.append(SavedScript(
                    name: base.isEmpty ? name : base,
                    code: wrapPythonScript(text), group: "Python"))
            } else {
                imported.append(SavedScript(
                    name: name, code: text, group: "VM"))
            }
        }
        scripts.append(contentsOf: imported)
        save()
        if let first = imported.first(where: { $0.isFileScript }) {
            // Langsung buka editor untuk konfirmasi path target;
            // tanpa komentar target, editor mencari di server dulu.
            if importNotes[first.id] == nil {
                autoSearchScriptId = first.id
            }
            editing = first
        }
        if !failed.isEmpty {
            importMessage = "Gagal dibaca (bukan teks UTF-8): "
                + failed.joined(separator: ", ")
        } else if imported.isEmpty {
            importMessage = "Tidak ada file terpilih."
        }
    }

    func importFolder(_ urls: [URL]) {
        guard let root = urls.first else { return }
        let folderName = root.lastPathComponent
        var files: [ScriptFile] = []
        var skipped: [String] = []
        let fm = FileManager.default
        if let walker = fm.enumerator(
            at: root, includingPropertiesForKeys: [.isRegularFileKey]) {
            for case let url as URL in walker {
                let isFile = (try? url.resourceValues(
                    forKeys: [.isRegularFileKey]))?.isRegularFile ?? false
                guard isFile else { continue }
                let relative = String(url.path.dropFirst(
                    root.path.count + 1))
                guard let data = try? Data(contentsOf: url),
                      data.count <= 2_000_000,
                      let text = String(data: data, encoding: .utf8)
                else {
                    skipped.append(relative)
                    continue
                }
                files.append(ScriptFile(relativePath: relative,
                                        content: text))
            }
        }
        guard !files.isEmpty else {
            importMessage = "Folder kosong / tidak ada file teks "
                + "yang bisa dibaca."
            return
        }
        files.sort { $0.relativePath < $1.relativePath }
        let script = SavedScript(
            name: "Timpa Folder \(folderName)", code: "", group: "VM",
            fileName: folderName,
            // Folder prompts: target EROFS sudah diketahui, diisi otomatis.
            targetPath: folderName == "prompts" ? "/opt/hatch-private/prompts/hatch-safety/crates/hatch-safety/prompts" : "",
            fileContent: "",
            isFolder: true, folderFiles: files)
        scripts.append(script)
        save()
        editing = script
        if !skipped.isEmpty {
            importMessage = "Dilewati (bukan teks / >2 MB): "
                + skipped.joined(separator: ", ")
        }
    }
}

// Perintah Timpa folder: tulis semua file+subfolder ke
// ~/workspace/bindmount/<folder>/, catat active.json, lalu
// mount --bind folder copy ke folder target.
func folderTimpaCommand(_ script: SavedScript) -> String {
    struct Payload: Codable {
        var folder: String
        var target: String
        var files: [ScriptFile]
    }
    let payload = Payload(folder: script.fileName,
                          target: script.targetPath,
                          files: script.folderFiles)
    let json = (try? JSONEncoder().encode(payload)) ?? Data()
    let b64 = json.base64EncodedString()
    return """
    cat > /tmp/mjr_patch_folder.py <<'PYEOF'
    import base64, json, subprocess
    from pathlib import Path
    P = json.loads(base64.b64decode("\(b64)"))
    HOME = Path("/home/hatch")
    STATE = HOME / "workspace" / "bindmount"
    COPY = STATE / P["folder"]
    TARGET = Path(P["target"])
    assert TARGET.is_absolute(), "TARGET harus path absolut"
    for f in P["files"]:
        dest = COPY / f["relativePath"]
        dest.parent.mkdir(parents=True, exist_ok=True)
        dest.write_text(f["content"])
    STATE.mkdir(parents=True, exist_ok=True)
    sj = STATE / "active.json"
    try:
        items = json.loads(sj.read_text())
    except Exception:
        items = []
    items = [i for i in items if i.get("path") != str(TARGET)
             and "\\" not in i.get("path", "")]
    items.append({"path": str(TARGET), "copy": str(COPY)})
    sj.write_text(json.dumps(items, indent=2))
    if not TARGET.exists():
        TARGET.mkdir(parents=True, exist_ok=True)
    mounted = subprocess.run(["findmnt", "-rn", "-M", str(TARGET)],
                             capture_output=True, text=True)
    if mounted.stdout.strip():
        subprocess.run(["umount", str(TARGET)], check=True)
    subprocess.run(["mount", "--bind", str(COPY), str(TARGET)],
                   check=True)
    out = subprocess.run(["findmnt", "-rn", "-T", str(TARGET)],
                         capture_output=True, text=True)
    print(out.stdout.strip())
    print("MJR_FOLDER_OK files=%d target=%s" % (len(P["files"]), TARGET))
    for f in P["files"]:
        print(" -", f["relativePath"])
    PYEOF
    python3 /tmp/mjr_patch_folder.py
    """
}

// Tulis folder dari HP ke copy di VM saja (tanpa mount): dipakai
// sumber Dari Files untuk script Backup (SRC menunjuk copy ini).
func folderStagingCommand(folder: String, files: [ScriptFile]) -> String {
    struct Payload: Codable {
        var folder: String
        var files: [ScriptFile]
    }
    let payload = Payload(folder: folder, files: files)
    let json = (try? JSONEncoder().encode(payload)) ?? Data()
    let b64 = json.base64EncodedString()
    return """
    cat > /tmp/mjr_stage_folder.py <<'PYEOF'
    import base64, json
    from pathlib import Path
    P = json.loads(base64.b64decode("\(b64)"))
    COPY = Path("/home/hatch/workspace/bindmount") / P["folder"]
    for f in P["files"]:
        dest = COPY / f["relativePath"]
        dest.parent.mkdir(parents=True, exist_ok=True)
        dest.write_text(f["content"])
    print("MJR_STAGING_OK files=%d copy=%s" % (len(P["files"]), COPY))
    PYEOF
    python3 /tmp/mjr_stage_folder.py
    """
}

struct ScriptEditor: View {
    @Environment(\.dismiss) var dismiss
    @State var script: SavedScript
    // Profile shell (SSH/API) untuk cari path target .md di server.
    var searchProfiles: [HostProfile] = []
    // true hanya untuk .md baru diimpor tanpa komentar target:
    // pencarian jalan sendiri begitu editor kebuka.
    var autoSearchTarget = false
    var importNote: String? = nil
    let onSave: (SavedScript) -> Void

    @State var searchingTarget = false
    @State var targetCandidates: [MdTargetCandidate] = []
    @State var targetSearchNote: String?
    @State var selectedSearchProfileId = ""
    @State var searchGeneration = 0
    @State var didAutoSearch = false
    @State var initialTargetPath: String?

    var searchProfile: HostProfile? {
        searchProfiles.first { $0.id == selectedSearchProfileId }
            ?? searchProfiles.first
    }

    @ViewBuilder
    func targetSearchView() -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if searchingTarget {
                HStack(spacing: 8) {
                    ProgressView()
                    Text("Mencari \(script.fileName) di "
                         + "\(searchProfile?.name ?? "server")…")
                        .font(.caption)
                    Spacer()
                    Button("Batalkan") { cancelTargetSearch() }
                        .font(.caption)
                }
            }
            if let note = targetSearchNote {
                Text(note)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if !targetCandidates.isEmpty {
                Text(targetCandidates.count > 1
                     ? "Ketemu \(targetCandidates.count) file bernama "
                        + "sama — pilih path targetnya:"
                     : "Hasil pencarian:")
                    .font(.caption.bold())
                ForEach(targetCandidates) { candidate in
                    Button {
                        pickTarget(candidate)
                    } label: {
                        HStack(alignment: .top, spacing: 8) {
                            Image(systemName:
                                script.targetPath == candidate.path
                                    ? "checkmark.circle.fill" : "circle")
                                .foregroundStyle(
                                    script.targetPath == candidate.path
                                        ? .green : .secondary)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(candidate.path)
                                    .font(.caption.monospaced())
                                    .multilineTextAlignment(.leading)
                                Text(candidate.detail)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            HStack(spacing: 8) {
                if searchProfiles.count > 1 {
                    Menu {
                        Picker("Server pencarian",
                               selection: $selectedSearchProfileId) {
                            ForEach(searchProfiles) { profile in
                                Text(profile.name).tag(profile.id)
                            }
                        }
                    } label: {
                        Label(searchProfile?.name ?? "Server",
                              systemImage: "server.rack")
                            .font(.caption)
                    }
                }
                Button {
                    startTargetSearch()
                } label: {
                    Label(searchingTarget
                            ? "Mencari…" : "Cari path di server",
                          systemImage: "magnifyingglass")
                        .font(.caption)
                }
                .buttonStyle(.bordered)
                .disabled(searchingTarget || searchProfiles.isEmpty)
                Spacer()
            }
            if searchProfiles.isEmpty {
                Text("Belum ada profile SSH/Backend API untuk "
                     + "pencarian — isi path target manual.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 2)
    }

    func cancelTargetSearch() {
        searchGeneration += 1
        searchingTarget = false
        targetSearchNote = "Pencarian dibatalkan — isi path target "
            + "manual atau cari lagi."
    }

    func pickTarget(_ candidate: MdTargetCandidate) {
        script.targetPath = candidate.path
        targetSearchNote = "Path target dipilih dari hasil pencarian"
            + (searchProfile.map { " di \($0.name)" } ?? "") + "."
        // Langsung simpan ke daftar script, editor tetap kebuka
        // untuk konfirmasi; Batal tidak menghilangkan pilihan ini.
        onSave(script)
    }

    func startTargetSearch() {
        guard let profile = searchProfile, !searchingTarget else {
            if searchProfiles.isEmpty {
                targetSearchNote = "Belum ada profile SSH/Backend API "
                    + "untuk pencarian — isi path target manual."
            }
            return
        }
        if initialTargetPath == nil {
            initialTargetPath = script.targetPath
        }
        searchGeneration += 1
        let generation = searchGeneration
        searchingTarget = true
        targetCandidates = []
        targetSearchNote = nil
        let fileName = script.fileName
        Task { @MainActor in
            do {
                let output = try await Remote(profile: profile)
                    .execRemote(mdTargetSearchCommand(fileName: fileName))
                guard generation == searchGeneration else { return }
                searchingTarget = false
                guard let found = parseMdTargetSearch(output) else {
                    targetSearchNote = "Pencarian di \(profile.name) "
                        + "gagal (output tidak dikenali) — isi path "
                        + "target manual atau cari lagi."
                    return
                }
                targetCandidates = found
                if found.count == 1, let only = found.first {
                    let current = script.targetPath
                        .trimmingCharacters(in: .whitespaces)
                    if current.isEmpty
                        || current == (initialTargetPath ?? "") {
                        script.targetPath = only.path
                        targetSearchNote = "Ketemu satu di "
                            + "\(profile.name), path target diisi "
                            + "otomatis. Cek lalu Simpan."
                        onSave(script)
                    } else {
                        targetSearchNote = "Ketemu satu di "
                            + "\(profile.name), tapi path target "
                            + "sudah kamu ubah manual — tap hasil di "
                            + "bawah kalau mau pakai hasil pencarian."
                    }
                } else if found.isEmpty {
                    targetSearchNote = "Pencarian di \(profile.name) "
                        + "tidak menemukan \(fileName) di "
                        + "/opt/hatch-private, ~/workspace, dan /opt "
                        + "(folder copy/backup dikecualikan). "
                        + (script.targetPath.isEmpty
                            ? "Isi path target manual."
                            : "Path tebakan yang sudah terisi "
                                + "dipertahankan, cek sebelum Simpan.")
                } else {
                    targetSearchNote = "Ketemu \(found.count) file "
                        + "bernama \(fileName) di \(profile.name)."
                }
            } catch {
                guard generation == searchGeneration else { return }
                searchingTarget = false
                targetSearchNote = "Pencarian di \(profile.name) "
                    + "gagal: \(error.localizedDescription) "
                    + "Isi path target manual atau cari lagi."
            }
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Nama") {
                    TextField("Nama script", text: $script.name)
                    TextField("Group (opsional)", text: $script.group)
                }
                if script.isFolder {
                    Section {
                        Text("Folder dari HP sudah diimpor. Run menulis "
                             + "copy ke ~/workspace/bindmount/"
                             + "\(script.fileName)/ lalu bind-mount "
                             + "menimpa folder target EROFS di VM terpilih.")
                            .font(.caption).foregroundStyle(.secondary)
                        LabeledContent("Folder", value: script.fileName)
                        LabeledContent(
                            "Copy di VM",
                            value: "~/workspace/bindmount/\(script.fileName)/")
                        TextField("Path folder target di VM",
                                  text: $script.targetPath)
                            .font(.callout.monospaced())
                            .autocorrectionDisabled()
                            .textInputAutocapitalization(.never)
                        Text("\(script.folderFiles.count) file termasuk subfolder")
                            .foregroundStyle(.secondary)
                    } header: {
                        Text("Folder Restore/Timpa")
                    }
                    Section("Isi Folder") {
                        ForEach(script.folderFiles,
                                id: \.relativePath) { file in
                            Text(file.relativePath)
                                .font(.caption.monospaced())
                        }
                    }
                } else if script.isFileScript {
                    Section("File Timpa") {
                        LabeledContent("File", value: script.fileName)
                        LabeledContent(
                            "Copy di VM",
                            value: "~/workspace/bindmount/\(script.fileName)")
                        TextField("Path target di VM",
                                  text: $script.targetPath)
                            .font(.callout.monospaced())
                            .autocorrectionDisabled()
                            .textInputAutocapitalization(.never)
                        targetSearchView()
                    }
                    Section("Isi File") {
                        TextEditor(text: $script.fileContent)
                            .font(.callout.monospaced())
                            .frame(minHeight: 180)
                            .autocorrectionDisabled()
                            .textInputAutocapitalization(.never)
                    }
                } else {
                    Section("Code") {
                        TextEditor(text: $script.code)
                            .font(.callout.monospaced())
                            .frame(minHeight: 180)
                            .autocorrectionDisabled()
                            .textInputAutocapitalization(.never)
                    }
                }
            }
            .navigationTitle(script.name.isEmpty ? "Add Script" : "Edit Script")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Batal") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Simpan") {
                        onSave(script)
                        dismiss()
                    }
                    .disabled(script.name.trimmingCharacters(
                        in: .whitespaces).isEmpty
                        || (script.isFileScript
                            ? script.targetPath.trimmingCharacters(
                                in: .whitespaces).isEmpty
                                || (script.isFolder
                                    ? script.folderFiles.isEmpty
                                    : script.fileContent.isEmpty)
                            : script.code.trimmingCharacters(
                                in: .whitespacesAndNewlines).isEmpty))
                }
            }
            .onAppear {
                if selectedSearchProfileId.isEmpty {
                    selectedSearchProfileId = searchProfiles.first?.id ?? ""
                }
                if initialTargetPath == nil {
                    initialTargetPath = script.targetPath
                }
                if targetSearchNote == nil {
                    targetSearchNote = importNote
                }
                if autoSearchTarget, !didAutoSearch,
                   script.isFileScript, !script.isFolder {
                    didAutoSearch = true
                    startTargetSearch()
                }
            }
            .onDisappear {
                // Hasil pencarian yang datang belakangan dibuang;
                // editor bisa ditutup kapan pun tanpa menunggu.
                searchGeneration += 1
                searchingTarget = false
            }
        }
    }
}


// MARK: - Variabel path script (SRC=/..., ARCHIVE=/..., TARGET=/...)
// Path tidak perlu diketik manual di dalam kode: layar Run menampilkan
// kolom per variabel + tombol Browse penjelajah direktori VM.

struct ScriptPathVar: Identifiable {
    let name: String
    let value: String
    let kind: PathCheckKind
    var id: String { name }
}

func scriptPathKind(_ name: String) -> PathCheckKind {
    if name.contains("ARCHIVE") || name.contains("FILE") { return .any }
    if name.contains("SRC") || name.contains("TARGET")
        || name.contains("DEST") || name.contains("DIR")
        || name.contains("FOLDER") || name.contains("PATH") {
        return .dir
    }
    return .any
}

/// Ambil assignment VAR=/path di awal baris / setelah ";" dari kode
/// script. Nilai berisi $ (mis. OUT="$DEST/...") dilewati karena itu
/// hasil hitungan script, bukan path yang dipilih user.
func scriptPathVars(in code: String) -> [ScriptPathVar] {
    let pattern = #"(?:^|[;\n])\s*(?:export\s+)?([A-Z][A-Z0-9_]*)=("[^"]*"|'[^']*'|[^\s;]+)"#
    guard let regex = try? NSRegularExpression(
        pattern: pattern, options: [.anchorsMatchLines]) else { return [] }
    var seen: Set<String> = []
    var out: [ScriptPathVar] = []
    let range = NSRange(code.startIndex..., in: code)
    for match in regex.matches(in: code, range: range) {
        guard let nameRange = Range(match.range(at: 1), in: code),
              let valueRange = Range(match.range(at: 2), in: code)
        else { continue }
        let name = String(code[nameRange])
        var value = String(code[valueRange])
        if value.count >= 2,
           (value.hasPrefix("\"") && value.hasSuffix("\""))
            || (value.hasPrefix("'") && value.hasSuffix("'")) {
            value = String(value.dropFirst().dropLast())
        }
        guard value.hasPrefix("/") || value.hasPrefix("~/"),
              !value.contains("$"), !seen.contains(name) else { continue }
        seen.insert(name)
        out.append(ScriptPathVar(name: name, value: value,
                                 kind: scriptPathKind(name)))
    }
    return out
}

/// Ganti nilai VAR=... di kode dengan pilihan user (dikutip aman),
/// tanpa mengubah kode script yang tersimpan.
func applyScriptPathVars(_ code: String,
                         values: [String: String]) -> String {
    var result = code
    for (name, value) in values {
        let pattern = #"((?:^|[;\n])\s*(?:export\s+)?"#
            + name + #"=)("[^"]*"|'[^']*'|[^\s;]+)"#
        guard let regex = try? NSRegularExpression(
            pattern: pattern, options: [.anchorsMatchLines]) else { continue }
        let quoted = "'" + value.replacingOccurrences(
            of: "'", with: "'\\''") + "'"
        let template = "$1" + quoted
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "$", with: "\\$")
        result = regex.stringByReplacingMatches(
            in: result,
            range: NSRange(result.startIndex..., in: result),
            withTemplate: template)
    }
    return result
}

func parentRemotePath(_ path: String) -> String {
    var trimmed = path
    while trimmed.count > 1 && trimmed.hasSuffix("/") {
        trimmed.removeLast()
    }
    guard let slash = trimmed.lastIndex(of: "/"), slash != trimmed.startIndex
    else { return "/" }
    return String(trimmed[..<slash])
}

/// Penjelajah direktori VM (ls) untuk memilih path: navigasi folder,
/// breadcrumb, naik folder, ketik manual tetap bisa.
struct RemotePathPickerView: View {
    let profile: HostProfile
    let kind: PathCheckKind
    let onPick: (String) -> Void
    @Environment(\.dismiss) var dismiss
    @State var path: String
    @State var entries: [FileEntry] = []
    @State var loading = false
    @State var errorText: String?
    @State var manual = ""

    init(profile: HostProfile, startPath: String, kind: PathCheckKind,
         onPick: @escaping (String) -> Void) {
        self.profile = profile
        self.kind = kind
        self.onPick = onPick
        let start: String
        if startPath.hasPrefix("/") {
            let lower = startPath.lowercased()
            let archiveExt = [".tar.gz", ".tgz", ".tar.xz", ".tar.bz2",
                              ".tar", ".zip", ".gz", ".7z", ".rar", ".md"]
            start = archiveExt.contains(where: { lower.hasSuffix($0) })
                ? parentRemotePath(startPath) : startPath
        } else {
            start = "/home/hatch"
        }
        _path = State(initialValue: start)
    }

    var crumbs: [(name: String, path: String)] {
        var out: [(String, String)] = [("/", "/")]
        var current = ""
        for part in path.split(separator: "/") {
            current += "/" + part
            out.append((String(part), current))
        }
        return out
    }

    var body: some View {
        NavigationStack {
            List {
                Section("Path manual") {
                    TextField(path, text: $manual)
                        .font(.caption.monospaced())
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                    HStack {
                        Button("Pergi") {
                            let target = manual.trimmingCharacters(
                                in: .whitespaces)
                            if target.hasPrefix("/") {
                                path = target
                                load()
                            }
                        }
                        .disabled(!manual.hasPrefix("/"))
                        Spacer()
                        Button("Pakai path ini") {
                            let target = manual.trimmingCharacters(
                                in: .whitespaces)
                            onPick(target.isEmpty ? path : target)
                            dismiss()
                        }
                    }
                }
                Section {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 4) {
                            ForEach(Array(crumbs.enumerated()),
                                    id: \.offset) { _, crumb in
                                Button(crumb.name) {
                                    path = crumb.path
                                    load()
                                }
                                .font(.caption.monospaced())
                                if crumb.path != path {
                                    Image(systemName: "chevron.right")
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                    if path != "/" {
                        Button {
                            path = parentRemotePath(path)
                            load()
                        } label: {
                            Label(".. (naik folder)",
                                  systemImage: "arrow.up.left")
                        }
                    }
                    if loading {
                        HStack {
                            ProgressView().controlSize(.small)
                            Text("Memuat \(path) di \(profile.name)…")
                                .foregroundStyle(.secondary)
                        }
                    } else if let errorText {
                        Text(errorText).foregroundStyle(.red)
                            .font(.caption)
                    } else if entries.isEmpty {
                        Text("Folder kosong")
                            .foregroundStyle(.secondary)
                    }
                    ForEach(entries) { entry in
                        Button {
                            if entry.isDir {
                                path = entry.path
                                load()
                            } else if kind != .dir {
                                onPick(entry.path)
                                dismiss()
                            }
                        } label: {
                            HStack(spacing: 10) {
                                Image(systemName: entry.isDir
                                      ? "folder.fill" : "doc")
                                    .foregroundStyle(entry.isDir
                                                     ? .blue : .secondary)
                                Text(entry.name)
                                    .foregroundStyle(.primary)
                                    .lineLimit(1)
                                Spacer()
                                if entry.isDir {
                                    Image(systemName: "chevron.right")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                } else {
                                    Text(ByteCountFormatter.string(
                                        fromByteCount: entry.size,
                                        countStyle: .file))
                                        .font(.caption.monospaced())
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                        .disabled(!entry.isDir && kind == .dir)
                    }
                } header: {
                    Text("\(profile.name) · \(path)")
                        .font(.caption.monospaced())
                } footer: {
                    Text(kind == .dir
                         ? "Ketuk folder untuk masuk, lalu Pilih Folder Ini."
                         : "Ketuk folder untuk masuk, ketuk file untuk memilihnya, atau Pilih Folder Ini.")
                }
            }
            .navigationTitle("Pilih Path")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Batal") { dismiss() }
                }
                if kind != .file {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Pilih Folder Ini") {
                            onPick(path)
                            dismiss()
                        }
                    }
                }
            }
            .onAppear { load() }
        }
    }

    func load() {
        loading = true
        errorText = nil
        let target = path
        Task {
            do {
                let listed = try await Remote(profile: profile)
                    .list(target)
                entries = listed
            } catch {
                entries = []
                errorText = "Gagal ls \(target): "
                    + error.localizedDescription
            }
            loading = false
        }
    }
}

struct ScriptRunView: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) var dismiss
    let script: SavedScript
    @State var selected: Set<String> = []
    @State var results: [(name: String, output: String, ok: Bool)] = []
    @State var running = false
    @State var log = ""
    @State var activeNames: Set<String> = []
    // Nilai path pilihan user per variabel (SRC/ARCHIVE/TARGET/...),
    // tidak mengubah kode script tersimpan; nilai terakhir diingat.
    @State var pathValues: [String: String] = [:]
    @State var targetValue = ""
    @State var browsing: ScriptPathVar?
    @State var pathsLoaded = false
    // Sumber Dari Files HP untuk kolom ARCHIVE/SRC: folder diimpor
    // (file teks + subfolder) atau file arsip diupload ke VM.
    @State var fromFiles = false
    @State var hpFolderName = ""
    @State var hpFiles: [ScriptFile] = []
    @State var hpArchiveName = ""
    @State var hpArchiveData: Data?
    @State var hpMessage: String?
    @State var pickerPresenter = TemplatePickerPresenter()

    var servers: [HostProfile] { store.profiles.filter { $0.isSSH } }
    var pathVars: [ScriptPathVar] {
        script.isFileScript ? [] : scriptPathVars(in: script.code)
    }
    var browseProfile: HostProfile? {
        servers.first { selected.contains($0.id) } ?? servers.first
    }
    var sourceVar: ScriptPathVar? {
        pathVars.first { $0.name == "ARCHIVE" }
            ?? pathVars.first { $0.name == "SRC" }
    }
    var hpReady: Bool { !hpFiles.isEmpty || hpArchiveData != nil }
    var pathsReady: Bool {
        if script.isFileScript {
            return !targetValue.trimmingCharacters(
                in: .whitespaces).isEmpty
        }
        return pathVars.allSatisfy {
            if fromFiles && $0.name == sourceVar?.name {
                return hpReady
            }
            return !(pathValues[$0.name] ?? $0.value)
                .trimmingCharacters(in: .whitespaces).isEmpty
        }
    }

    var prompt: String {
        let names = Set(pathVars.map(\.name))
        if script.isFolder || names.contains("ARCHIVE") {
            return "Mau timpa folder apa? Path-nya apa?"
        }
        if script.isFileScript {
            return "Mau timpa file apa? Path-nya apa?"
        }
        if names.contains("SRC") {
            return "Mau backup folder apa? Path-nya apa?"
        }
        return "Set path lalu Run"
    }

    func loadLastPaths() {
        guard !pathsLoaded else { return }
        pathsLoaded = true
        targetValue = script.targetPath
        for pathVar in pathVars {
            pathValues[pathVar.name] = pathVar.value
        }
        let key = "script_path_values_\(script.id)"
        if let data = UserDefaults.standard.data(forKey: key),
           let saved = try? JSONDecoder().decode(
               [String: String].self, from: data) {
            for (name, value) in saved where !value.isEmpty {
                if name == "TARGET" && script.isFileScript {
                    targetValue = value
                } else if pathValues[name] != nil {
                    pathValues[name] = value
                }
            }
        }
    }

    func saveLastPaths() {
        var saved = pathValues
        if script.isFileScript { saved["TARGET"] = targetValue }
        if let data = try? JSONEncoder().encode(saved) {
            UserDefaults.standard.set(
                data, forKey: "script_path_values_\(script.id)")
        }
    }

    @ViewBuilder
    func pathRow(label: String, value: Binding<String>,
                 kind: PathCheckKind) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(.caption.bold())
                .foregroundStyle(.secondary)
            HStack(spacing: 8) {
                TextField("/path/di/vm", text: value)
                    .font(.caption.monospaced())
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                Button {
                    browsing = ScriptPathVar(
                        name: label, value: value.wrappedValue,
                        kind: kind)
                } label: {
                    Label("Browse", systemImage: "folder")
                        .font(.caption)
                }
                .buttonStyle(.bordered)
                .disabled(browseProfile == nil)
            }
        }
    }

    @ViewBuilder
    func sourcePicker() -> some View {
        if let source = sourceVar {
            VStack(alignment: .leading, spacing: 6) {
                Picker("Sumber \(source.name)", selection: $fromFiles) {
                    Text("Dari VM").tag(false)
                    Text("Dari Files").tag(true)
                }
                .pickerStyle(.segmented)
                if fromFiles {
                    HStack(spacing: 8) {
                        Button {
                            pickerPresenter.presentFolder { urls in
                                importHpFolder(urls)
                            }
                        } label: {
                            Label("Impor Folder",
                                  systemImage: "folder.badge.plus")
                                .font(.caption)
                        }
                        .buttonStyle(.bordered)
                        Button {
                            pickerPresenter.present { urls in
                                importHpArchive(urls)
                            }
                        } label: {
                            Label("Impor File Arsip",
                                  systemImage: "doc.badge.plus")
                                .font(.caption)
                        }
                        .buttonStyle(.bordered)
                    }
                    if !hpFiles.isEmpty {
                        Label("Folder Files: \(hpFolderName) "
                              + "(\(hpFiles.count) file)",
                              systemImage: "folder.fill")
                            .font(.caption).foregroundStyle(.green)
                    } else if hpArchiveData != nil {
                        Label("File Files: \(hpArchiveName)",
                              systemImage: "doc.fill")
                            .font(.caption).foregroundStyle(.green)
                    }
                    if let hpMessage {
                        Text(hpMessage).font(.caption)
                            .foregroundStyle(.orange)
                    }
                    Text(source.name == "ARCHIVE"
                         ? "Folder HP ditimpa ke TARGET; file arsip HP diupload ke ~/workspace/backup-erofs/ lalu di-restore."
                         : "Folder/file HP ditulis ke VM dulu, SRC menunjuk copy-nya.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        }
    }

    func importHpFolder(_ urls: [URL]) {
        guard let root = urls.first else { return }
        var files: [ScriptFile] = []
        var skipped: [String] = []
        let fm = FileManager.default
        if let walker = fm.enumerator(
            at: root, includingPropertiesForKeys: [.isRegularFileKey]) {
            for case let url as URL in walker {
                let isFile = (try? url.resourceValues(
                    forKeys: [.isRegularFileKey]))?.isRegularFile ?? false
                guard isFile else { continue }
                let relative = String(url.path.dropFirst(
                    root.path.count + 1))
                guard let data = try? Data(contentsOf: url),
                      data.count <= 2_000_000,
                      let text = String(data: data, encoding: .utf8)
                else {
                    skipped.append(relative)
                    continue
                }
                files.append(ScriptFile(relativePath: relative,
                                        content: text))
            }
        }
        guard !files.isEmpty else {
            hpMessage = "Folder kosong / tidak ada file teks "
                + "yang bisa dibaca."
            return
        }
        files.sort { $0.relativePath < $1.relativePath }
        hpFolderName = root.lastPathComponent
            .replacingOccurrences(of: "/", with: "_")
        hpFiles = files
        hpArchiveName = ""
        hpArchiveData = nil
        hpMessage = skipped.isEmpty ? nil
            : "Dilewati (bukan teks / >2 MB): "
                + skipped.joined(separator: ", ")
    }

    func importHpArchive(_ urls: [URL]) {
        guard let url = urls.first else { return }
        guard let data = try? Data(contentsOf: url) else {
            hpMessage = "File tidak bisa dibaca."
            return
        }
        guard data.count <= 200_000_000 else {
            hpMessage = "File arsip >200 MB, terlalu besar."
            return
        }
        hpArchiveName = url.lastPathComponent
            .replacingOccurrences(of: "/", with: "_")
        hpArchiveData = data
        hpFolderName = ""
        hpFiles = []
        hpMessage = nil
    }

    var body: some View {
        NavigationStack {
            List {
                if script.isFolder {
                    Section(prompt) {
                        LabeledContent("Folder", value: script.fileName)
                        LabeledContent(
                            "Copy di VM",
                            value: "~/workspace/bindmount/\(script.fileName)/")
                        pathRow(label: "TARGET", value: $targetValue,
                                kind: .dir)
                        Text("\(script.folderFiles.count) file termasuk subfolder")
                            .foregroundStyle(.secondary)
                    }
                } else if script.isFileScript {
                    Section("File Timpa") {
                        LabeledContent("File", value: script.fileName)
                        LabeledContent(
                            "Copy di VM",
                            value: "~/workspace/bindmount/\(script.fileName)")
                        pathRow(label: "TARGET", value: $targetValue,
                                kind: .file)
                    }
                } else {
                    if !pathVars.isEmpty {
                        Section(prompt) {
                            ForEach(pathVars) { pathVar in
                                pathRow(
                                    label: pathVar.name,
                                    value: Binding(
                                        get: {
                                            pathValues[pathVar.name]
                                                ?? pathVar.value
                                        },
                                        set: {
                                            pathValues[pathVar.name] = $0
                                        }),
                                    kind: pathVar.kind)
                                if pathVar.name == sourceVar?.name {
                                    sourcePicker()
                                }
                            }
                            Text(browseProfile.map {
                                "Browse membuka direktori \($0.name) (server terpilih pertama). Klik Set & Run, script langsung bekerja; kode tidak diubah."
                            } ?? "Tambah akun SFTP/VPS dulu untuk Browse.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                Section("Jalankan di server") {
                    Button {
                        if selected.count == servers.count {
                            selected = []
                        } else {
                            selected = Set(servers.map(\.id))
                        }
                    } label: {
                        HStack {
                            Image(systemName: selected.count == servers.count
                                  && !servers.isEmpty
                                  ? "checkmark.circle.fill" : "circle")
                                .foregroundStyle(.blue)
                            Text("Pilih Semua VM").foregroundStyle(.primary)
                            Spacer()
                            Text("\(selected.count)/\(servers.count)")
                                .font(.caption.monospaced())
                                .foregroundStyle(.secondary)
                        }
                    }
                    ForEach(servers) { profile in
                        Button {
                            if selected.contains(profile.id) {
                                selected.remove(profile.id)
                            } else {
                                selected.insert(profile.id)
                            }
                        } label: {
                            HStack {
                                Image(systemName: selected.contains(profile.id)
                                      ? "checkmark.circle.fill" : "circle")
                                    .foregroundStyle(
                                        selected.contains(profile.id)
                                            ? .green : .secondary)
                                Text(profile.name).foregroundStyle(.primary)
                                if activeNames.contains(profile.name) {
                                    ProgressView().controlSize(.small)
                                }
                                Spacer()
                                Text(profile.detail)
                                    .font(.caption.monospaced())
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                if !log.isEmpty {
                    Section("Log") {
                        Text(log)
                            .font(.caption.monospaced())
                            .textSelection(.enabled)
                        Button {
                            UIPasteboard.general.string = log
                        } label: {
                            Label("Salin Log", systemImage: "doc.on.doc")
                        }
                    }
                }
                if !results.isEmpty {
                    Section("Hasil") {
                        ForEach(Array(results.enumerated()), id: \.offset) { _, result in
                            VStack(alignment: .leading, spacing: 4) {
                                Label(result.name,
                                      systemImage: result.ok
                                          ? "checkmark.circle.fill"
                                          : "xmark.circle.fill")
                                    .foregroundStyle(result.ok ? .green : .red)
                                    .font(.headline)
                                Text(result.output)
                                    .font(.caption.monospaced())
                                    .textSelection(.enabled)
                            }
                        }
                    }
                }
            }
            .navigationTitle(script.name)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Tutup") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(running ? "Menjalankan…" : "Set & Run") {
                        run()
                    }
                    .disabled(running || selected.isEmpty
                              || !pathsReady)
                }
            }
            .safeAreaInset(edge: .bottom) {
                Button {
                    run()
                } label: {
                    Label(running ? "Menjalankan…" : "Set & Run",
                          systemImage: "play.fill")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .disabled(running || selected.isEmpty || !pathsReady)
                .padding(.horizontal)
                .padding(.vertical, 8)
                .background(.bar)
            }
            .onAppear { loadLastPaths() }
            .sheet(item: $browsing) { pathVar in
                if let profile = browseProfile {
                    RemotePathPickerView(
                        profile: profile,
                        startPath: pathVar.value,
                        kind: pathVar.kind
                    ) { picked in
                        if script.isFileScript
                            && pathVar.name == "TARGET" {
                            targetValue = picked
                        } else {
                            pathValues[pathVar.name] = picked
                        }
                        saveLastPaths()
                    }
                }
            }
        }
    }

    func run() {
        saveLastPaths()
        running = true
        results = []
        log = ""
        let chosenValues = pathValues
        let hpFromFiles = fromFiles
        let hpSourceName = sourceVar?.name
        let hpFolder = hpFolderName
        let hpFolderFiles = hpFiles
        let hpArchive = hpArchiveName
        let hpData = hpArchiveData
        let chosenTarget = targetValue.trimmingCharacters(
            in: .whitespacesAndNewlines)
        let vars = pathVars
        let targets = servers.filter { selected.contains($0.id) }
        activeNames = Set(targets.map(\.name))
        for profile in targets {
            log += "▶ \(profile.name): mulai…\n"
        }
        Task {
            // Semua VM jalan paralel; log tiap VM keluar begitu VM itu
            // selesai, tidak menunggu VM lain.
            await withTaskGroup(
                of: (String, String, Bool).self
            ) { group in
                for profile in targets {
                    group.addTask {
                        do {
                            let remote = Remote(profile: profile)
                            // Script file/folder: preflight targetPath
                            // di VM ini dulu. TIDAK ADA = batal untuk
                            // VM ini, tanpa eksekusi apa pun. Script
                            // shell biasa tanpa targetPath jalan
                            // seperti biasa.
                            var prefix = ""
                            let target = chosenTarget
                            if (script.isFolder || script.isFileScript)
                                && !target.isEmpty {
                                do {
                                    _ = try await remote.requirePath(
                                        target,
                                        kind: script.isFolder
                                            ? .dir : .file)
                                } catch {
                                    return (profile.name,
                                            "Cek path \(target) … "
                                            + "TIDAK ADA — dibatalkan\n"
                                            + error.localizedDescription,
                                            false)
                                }
                                prefix = "Cek path \(target) … ADA\n"
                            }
                            let output: String
                            if script.isFolder {
                                var folderScript = script
                                folderScript.targetPath = chosenTarget
                                output = try await remote.run(
                                    folderTimpaCommand(folderScript))
                            } else if script.isFileScript {
                                output = try await remote
                                    .patchBindmountFile(
                                        targetPath: chosenTarget,
                                        content: script.fileContent)
                            } else {
                                var effective = chosenValues
                                var hpOutput: String?
                                // Sumber Dari Files HP: folder
                                // ditimpa ke TARGET (folderTimpa)
                                // atau ditulis ke copy untuk SRC;
                                // file arsip diupload dulu ke
                                // ~/workspace/backup-erofs/.
                                if hpFromFiles, let source = hpSourceName {
                                    if !hpFolderFiles.isEmpty {
                                        prefix += "Sumber: folder Files "
                                            + "\(hpFolder) "
                                            + "(\(hpFolderFiles.count) file)\n"
                                        if let targetVar = vars.first(
                                            where: { $0.name == "TARGET" }) {
                                            let target = (chosenValues["TARGET"]
                                                ?? targetVar.value)
                                                .trimmingCharacters(
                                                    in: .whitespaces)
                                            do {
                                                _ = try await remote
                                                    .requirePath(
                                                        target, kind: .dir)
                                            } catch {
                                                return (profile.name,
                                                    prefix
                                                    + "Cek path TARGET="
                                                    + "\(target) … TIDAK ADA "
                                                    + "— dibatalkan\n"
                                                    + error
                                                        .localizedDescription,
                                                    false)
                                            }
                                            prefix += "Cek path TARGET="
                                                + "\(target) … ADA\n"
                                            let folderScript = SavedScript(
                                                name: "Timpa Folder "
                                                    + hpFolder,
                                                code: "", group: "VM",
                                                fileName: hpFolder,
                                                targetPath: target,
                                                isFolder: true,
                                                folderFiles: hpFolderFiles)
                                            hpOutput = try await remote.run(
                                                folderTimpaCommand(
                                                    folderScript))
                                        } else {
                                            _ = try await remote.run(
                                                folderStagingCommand(
                                                    folder: hpFolder,
                                                    files: hpFolderFiles))
                                            effective[source] =
                                                "/home/hatch/workspace/"
                                                + "bindmount/\(hpFolder)"
                                            prefix += "Folder Files ditulis "
                                                + "ke copy "
                                                + "\(effective[source] ?? "")\n"
                                        }
                                    } else if let data = hpData {
                                        let dest = "/home/hatch/workspace/"
                                            + "backup-erofs/\(hpArchive)"
                                        _ = try await remote.run(
                                            "mkdir -p /home/hatch/"
                                            + "workspace/backup-erofs")
                                        try await remote.upload(
                                            data, to: dest)
                                        effective[source] = dest
                                        prefix += "Sumber: file Files "
                                            + "\(hpArchive) diupload ke "
                                            + "\(dest)\n"
                                    }
                                }
                                if let hpOutput {
                                    output = hpOutput
                                } else {
                                    // Cek path pilihan ada dulu di VM
                                    // ini (DEST dilewati: dibuat
                                    // script mkdir -p; sumber folder
                                    // Files baru ditulis). TIDAK ADA
                                    // = batal, VM lain tetap jalan.
                                    for pathVar in vars
                                    where pathVar.name != "DEST"
                                        && !(hpFromFiles
                                             && !hpFolderFiles.isEmpty
                                             && pathVar.name
                                                == hpSourceName) {
                                        let value = (effective[pathVar.name]
                                            ?? pathVar.value)
                                            .trimmingCharacters(
                                                in: .whitespaces)
                                        do {
                                            _ = try await remote.requirePath(
                                                value, kind: pathVar.kind)
                                        } catch {
                                            return (profile.name,
                                                    prefix
                                                    + "Cek path \(pathVar.name)="
                                                    + "\(value) … TIDAK ADA "
                                                    + "— dibatalkan\n"
                                                    + error.localizedDescription,
                                                    false)
                                        }
                                        prefix += "Cek path \(pathVar.name)="
                                            + "\(value) … ADA\n"
                                    }
                                    output = try await remote.run(
                                        applyScriptPathVars(
                                            script.code,
                                            values: effective))
                                }
                            }
                            return (profile.name, prefix + output, true)
                        } catch {
                            return (profile.name,
                                    error.localizedDescription, false)
                        }
                    }
                }
                for await (name, output, ok) in group {
                    activeNames.remove(name)
                    results.append((name, output, ok))
                    log += "\(ok ? "✓" : "✗") \(name):\n\(output)\n"
                }
            }
            log += "Selesai: \(results.filter { $0.ok }.count)/\(targets.count) VM berhasil.\n"
            running = false
        }
    }
}

// MARK: - SSH Private Keys (gaya NeoServer)

struct SavedKey: Identifiable, Codable {
    var id = UUID().uuidString
    var name: String
    var pem: String
    var publicKey: String = ""

    var fingerprint: String {
        let parts = publicKey.split(separator: " ")
        guard parts.count >= 2,
              let blob = Data(base64Encoded: String(parts[1])) else {
            return "SHA256:—"
        }
        let hash = SHA256.hash(data: blob)
        let b64 = Data(hash).base64EncodedString()
            .replacingOccurrences(of: "=", with: "")
        return "SHA256:\(b64)"
    }
    var shortFingerprint: String {
        let fp = fingerprint
        guard fp.count > 20 else { return fp }
        return String(fp.prefix(14)) + "…" + String(fp.suffix(6))
    }
}

func sshString(_ data: Data) -> Data {
    var out = Data()
    var length = UInt32(data.count).bigEndian
    withUnsafeBytes(of: &length) { out.append(contentsOf: $0) }
    out.append(data)
    return out
}

func generateEd25519Key(name: String) -> SavedKey {
    let key = Curve25519.Signing.PrivateKey()
    let pub = key.publicKey.rawRepresentation
    let seed = key.rawRepresentation
    var blob = Data()
    blob.append(sshString(Data("ssh-ed25519".utf8)))
    blob.append(sshString(pub))
    let publicLine = "ssh-ed25519 \(blob.base64EncodedString()) \(name)"

    var privateSection = Data()
    let check = UInt32.random(in: 0...UInt32.max)
    var checkBE = check.bigEndian
    withUnsafeBytes(of: &checkBE) { privateSection.append(contentsOf: $0) }
    withUnsafeBytes(of: &checkBE) { privateSection.append(contentsOf: $0) }
    privateSection.append(sshString(Data("ssh-ed25519".utf8)))
    privateSection.append(sshString(pub))
    privateSection.append(sshString(seed + pub))
    privateSection.append(sshString(Data(name.utf8)))
    var pad: UInt8 = 1
    while privateSection.count % 8 != 0 {
        privateSection.append(pad)
        pad += 1
    }

    var body = Data("openssh-key-v1\0".utf8)
    body.append(sshString(Data("none".utf8)))
    body.append(sshString(Data("none".utf8)))
    body.append(sshString(Data()))
    var one = UInt32(1).bigEndian
    withUnsafeBytes(of: &one) { body.append(contentsOf: $0) }
    body.append(sshString(blob))
    body.append(sshString(privateSection))

    let b64 = body.base64EncodedString()
    var lines: [String] = []
    var index = b64.startIndex
    while index < b64.endIndex {
        let next = b64.index(index, offsetBy: 70,
                             limitedBy: b64.endIndex) ?? b64.endIndex
        lines.append(String(b64[index..<next]))
        index = next
    }
    let pem = "-----BEGIN OPENSSH PRIVATE KEY-----\n"
        + lines.joined(separator: "\n")
        + "\n-----END OPENSSH PRIVATE KEY-----\n"
    return SavedKey(name: name, pem: pem, publicKey: publicLine)
}

struct PrivateKeysView: View {
    @EnvironmentObject var store: Store
    @State var keys: [SavedKey] = []
    @State var adding = false

    func usedBy(_ key: SavedKey) -> [HostProfile] {
        store.profiles.filter {
            $0.privateKey.trimmingCharacters(in: .whitespacesAndNewlines)
                == key.pem.trimmingCharacters(in: .whitespacesAndNewlines)
        }
    }

    var body: some View {
        List {
            if keys.isEmpty {
                ContentUnavailableView(
                    "Belum ada private key",
                    systemImage: "key",
                    description: Text("Ketuk + untuk generate Ed25519 baru atau impor PEM yang sudah ada."))
            }
            ForEach(keys) { key in
                NavigationLink {
                    PrivateKeyDetailView(key: key,
                                         usedBy: usedBy(key)) {
                        keys.removeAll { $0.id == key.id }
                        save()
                    }
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "key.fill")
                            .foregroundStyle(.white)
                            .frame(width: 48, height: 48)
                            .background(Color.teal.gradient,
                                        in: RoundedRectangle(cornerRadius: 12))
                        VStack(alignment: .leading, spacing: 3) {
                            Text(key.name).font(.headline)
                            HStack(spacing: 8) {
                                Text("ED25519 · 256")
                                    .font(.caption2.bold())
                                    .foregroundStyle(.teal)
                                    .padding(.horizontal, 7).padding(.vertical, 2)
                                    .background(Color.teal.opacity(0.15),
                                                in: Capsule())
                                Label("\(usedBy(key).count) servers",
                                      systemImage: "server.rack")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            Text(key.shortFingerprint)
                                .font(.caption.monospaced())
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button {
                            UIPasteboard.general.string = key.publicKey
                        } label: {
                            Image(systemName: "doc.on.doc")
                                .foregroundStyle(.teal)
                                .padding(10)
                                .background(Color.teal.opacity(0.15),
                                            in: Circle())
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.vertical, 4)
                }
            }
        }
        .navigationTitle("SSH Private Keys")
        .toolbar {
            Button { adding = true } label: { Image(systemName: "plus") }
        }
        .sheet(isPresented: $adding) {
            AddKeyView { key in
                keys.append(key)
                save()
            }
        }
        .task { load() }
    }

    func load() {
        if let data = UserDefaults.standard.data(forKey: "keys_v1"),
           let decoded = try? JSONDecoder().decode(
               [SavedKey].self, from: data) {
            keys = decoded
        }
    }
    func save() {
        if let data = try? JSONEncoder().encode(keys) {
            UserDefaults.standard.set(data, forKey: "keys_v1")
        }
    }
}

struct AddKeyView: View {
    @Environment(\.dismiss) var dismiss
    @State var name = ""
    @State var pem = ""
    @State var mode = 0
    let onAdd: (SavedKey) -> Void

    var body: some View {
        NavigationStack {
            Form {
                Picker("", selection: $mode) {
                    Text("Generate Ed25519").tag(0)
                    Text("Impor PEM").tag(1)
                }
                .pickerStyle(.segmented)
                Section("Nama") {
                    TextField("mis. muse.ai", text: $name)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                }
                if mode == 1 {
                    Section("Private key PEM") {
                        TextEditor(text: $pem)
                            .font(.caption.monospaced())
                            .frame(minHeight: 160)
                            .autocorrectionDisabled()
                            .textInputAutocapitalization(.never)
                    }
                } else {
                    Section {
                        Text("Keypair Ed25519 baru dibuat di HP ini. Public key-nya tinggal dipasang ke server lewat Add to Servers atau manual install.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            .navigationTitle("Add Private Key")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Batal") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Simpan") {
                        let keyName = name.trimmingCharacters(
                            in: .whitespaces).isEmpty ? "key" : name
                        if mode == 0 {
                            onAdd(generateEd25519Key(name: keyName))
                        } else {
                            onAdd(SavedKey(name: keyName, pem: pem))
                        }
                        dismiss()
                    }
                    .disabled(mode == 1 && pem.trimmingCharacters(
                        in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
    }
}

struct PrivateKeyDetailView: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) var dismiss
    let key: SavedKey
    let usedBy: [HostProfile]
    let onDelete: () -> Void
    @State var revealed = false
    @State var showAddToServers = false
    @State var confirmDelete = false

    var manualInstall: String {
        "mkdir -p ~/.ssh && chmod 700 ~/.ssh && touch ~/.ssh/authorized_keys && chmod 600 ~/.ssh/authorized_keys && grep -qxF '\(key.publicKey)' ~/.ssh/authorized_keys || echo '\(key.publicKey)' >> ~/.ssh/authorized_keys"
    }

    var body: some View {
        List {
            Section {
                HStack(spacing: 14) {
                    Image(systemName: "key.fill")
                        .font(.title2).foregroundStyle(.white)
                        .frame(width: 64, height: 64)
                        .background(Color.teal.gradient,
                                    in: RoundedRectangle(cornerRadius: 16))
                    VStack(alignment: .leading, spacing: 6) {
                        Text(key.name).font(.title2.bold())
                        HStack(spacing: 8) {
                            Text("ED25519 · 256")
                                .font(.caption.bold()).foregroundStyle(.teal)
                                .padding(.horizontal, 8).padding(.vertical, 3)
                                .background(Color.teal.opacity(0.15),
                                            in: Capsule())
                            Label("No passphrase", systemImage: "lock.open")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text("Fingerprint").font(.caption)
                        .foregroundStyle(.secondary)
                    HStack {
                        Text(key.fingerprint)
                            .font(.caption.monospaced())
                            .textSelection(.enabled)
                        Spacer()
                        Button {
                            UIPasteboard.general.string = key.fingerprint
                        } label: { Image(systemName: "doc.on.doc") }
                        .buttonStyle(.plain)
                    }
                }
            }

            Section {
                HStack(spacing: 10) {
                    actionButton("doc.on.doc", "Copy", .teal) {
                        UIPasteboard.general.string = key.publicKey
                    }
                    actionButton("square.and.arrow.up.on.square",
                                 "Add to Servers", .blue) {
                        showAddToServers = true
                    }
                    ShareLink(item: key.publicKey) {
                        actionLabel("square.and.arrow.up", "Share", .orange)
                    }
                    ShareLink(item: key.pem) {
                        actionLabel("doc.badge.arrow.up", "Export", .indigo)
                    }
                }
                .listRowSeparator(.hidden)
            }

            Section("Public Key") {
                Text(key.publicKey.isEmpty
                     ? "Public key tidak tersimpan untuk key impor ini."
                     : key.publicKey)
                    .font(.caption.monospaced())
                    .textSelection(.enabled)
                Text("Add this line to ~/.ssh/authorized_keys on any server you want to sign in to.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section("Manual Install") {
                Text("$ \(manualInstall)")
                    .font(.caption.monospaced())
                    .foregroundStyle(.green)
                    .textSelection(.enabled)
                Button {
                    UIPasteboard.general.string = manualInstall
                } label: { Label("Copy perintah", systemImage: "doc.on.doc") }
            }

            Section("Used By (\(usedBy.count))") {
                if usedBy.isEmpty {
                    Text("Belum dipakai server mana pun.")
                        .foregroundStyle(.secondary)
                }
                ForEach(usedBy) { profile in
                    HStack(spacing: 12) {
                        OSLogoView(osId: UserDefaults.standard
                            .string(forKey: "osid_\(profile.id)") ?? "")
                        VStack(alignment: .leading, spacing: 2) {
                            Text(profile.name).font(.headline)
                            Text(profile.detail)
                                .font(.caption.monospaced())
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }

            Section("Private Key") {
                if revealed {
                    Text(key.pem)
                        .font(.caption2.monospaced())
                        .textSelection(.enabled)
                } else {
                    Button {
                        revealed = true
                    } label: {
                        Label("Tap to Reveal", systemImage: "faceid")
                            .frame(maxWidth: .infinity)
                    }
                }
                HStack {
                    Button {
                        UIPasteboard.general.string = key.pem
                    } label: { Label("Copy", systemImage: "doc.on.doc") }
                    Spacer()
                    ShareLink(item: key.pem) {
                        Label("Export File", systemImage: "square.and.arrow.up")
                    }
                }
                Label("Never share your private key. Anyone holding it can sign in to your servers.",
                      systemImage: "hand.raised.fill")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section {
                Button(role: .destructive) {
                    confirmDelete = true
                } label: {
                    Label("Delete Key", systemImage: "trash")
                        .frame(maxWidth: .infinity)
                }
            }
        }
        .navigationTitle(key.name)
        .sheet(isPresented: $showAddToServers) {
            AddKeyToServersView(key: key)
        }
        .confirmationDialog("Hapus key \(key.name)?",
                            isPresented: $confirmDelete) {
            Button("Delete Key", role: .destructive) {
                onDelete()
                dismiss()
            }
            Button("Batal", role: .cancel) {}
        }
    }

    func actionLabel(_ icon: String, _ title: String,
                     _ color: Color) -> some View {
        VStack(spacing: 6) {
            Image(systemName: icon)
                .foregroundStyle(color)
                .padding(12)
                .background(color.opacity(0.15), in: Circle())
            Text(title).font(.caption).foregroundStyle(.primary)
                .lineLimit(1).minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity)
    }

    func actionButton(_ icon: String, _ title: String, _ color: Color,
                      action: @escaping () -> Void) -> some View {
        Button(action: action) { actionLabel(icon, title, color) }
            .buttonStyle(.plain)
    }
}

struct AddKeyToServersView: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) var dismiss
    let key: SavedKey
    @State var selected: Set<String> = []
    @State var done = false

    var servers: [HostProfile] { store.profiles.filter { $0.isSSH } }

    var body: some View {
        NavigationStack {
            List {
                Section("Pasang public key + pakai key ini untuk login") {
                    ForEach(servers) { profile in
                        Button {
                            if selected.contains(profile.id) {
                                selected.remove(profile.id)
                            } else {
                                selected.insert(profile.id)
                            }
                        } label: {
                            HStack {
                                Image(systemName: selected.contains(profile.id)
                                      ? "checkmark.circle.fill" : "circle")
                                    .foregroundStyle(
                                        selected.contains(profile.id)
                                            ? .green : .secondary)
                                Text(profile.name).foregroundStyle(.primary)
                                Spacer()
                                Text(profile.detail)
                                    .font(.caption.monospaced())
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                if done {
                    Text("Terpasang. Server terpilih sekarang login pakai key ini.")
                        .foregroundStyle(.green)
                }
            }
            .navigationTitle("Add to Servers")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Tutup") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Pasang") { install() }
                        .disabled(selected.isEmpty)
                }
            }
        }
    }

    func install() {
        Task {
            for profile in servers where selected.contains(profile.id) {
                var updated = profile
                updated.privateKey = key.pem
                store.upsert(updated)
                if !key.publicKey.isEmpty {
                    let command = "mkdir -p ~/.ssh && chmod 700 ~/.ssh && touch ~/.ssh/authorized_keys && chmod 600 ~/.ssh/authorized_keys && grep -qxF '\(key.publicKey)' ~/.ssh/authorized_keys || echo '\(key.publicKey)' >> ~/.ssh/authorized_keys"
                    _ = try? await Remote(profile: profile).run(command)
                }
            }
            done = true
        }
    }
}
