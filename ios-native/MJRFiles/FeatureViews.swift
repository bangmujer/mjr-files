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
                    HStack(spacing: 8) {
                        MJRPlainIcon(
                            systemName: "arrow.left.arrow.right",
                            accent: MJRAccent.purple, size: 15)
                        Text("\(hunks.count) blok perubahan. Centang blok yang jadi disimpan, yang tidak dicentang dibatalkan.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    HStack {
                        Button {
                            accepted = Set(hunks.map(\.id))
                        } label: {
                            Label("Pilih semua",
                                  systemImage: "checkmark.circle")
                        }
                        Spacer()
                        Button { accepted = [] } label: {
                            Label("Batalkan semua",
                                  systemImage: "xmark.circle")
                        }
                    }
                }
                ForEach(hunks) { hunk in
                    Section {
                        Toggle(isOn: Binding(
                            get: { accepted.contains(hunk.id) },
                            set: { on in
                                if on { accepted.insert(hunk.id) }
                                else { accepted.remove(hunk.id) }
                            })) {
                            Label("Simpan blok ini",
                                  systemImage: "doc.text")
                        }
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
                    Button { dismiss() } label: {
                        Label("Batal", systemImage: "xmark.circle")
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button {

                        onSave(DiffEngine.apply(old: old, new: new,
                                                accepted: accepted))
                        dismiss()
                    } label: {
                        Label("Simpan \(accepted.count)/\(hunks.count)",
                              systemImage: "square.and.arrow.down")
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
                    MJRPlainIcon(
                        systemName: safetyFor(entry.path) == .red
                            ? "hand.raised" : "exclamationmark.shield",
                        accent: safetyColor(safetyFor(entry.path)),
                        size: 15)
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
                    MJRPlainIcon(systemName: "magnifyingglass",
                                 accent: MJRAccent.blue, size: 15)
                    TextField("Cari", text: $find).textFieldStyle(.roundedBorder)
                    MJRPlainIcon(
                        systemName: "arrow.triangle.2.circlepath",
                        accent: MJRAccent.purple, size: 15)
                    TextField("Ganti", text: $replace).textFieldStyle(.roundedBorder)
                    Button {

                        if !find.isEmpty {
                            text = text.replacingOccurrences(of: find, with: replace)
                        }
                    } label: {
                        Label("Semua", systemImage: "checkmark.circle")
                    }
                }
                .padding(8)
            }
            CodeEditorView(text: $text, fontSize: fontSize, wrap: wrap)
            symbolRow
            HStack {
                MJRPlainIcon(systemName: "text.alignleft",
                             accent: MJRAccent.gray, size: 13)
                Text("Ln \(lineCol.0), Col \(lineCol.1)")
                Spacer()
                MJRPlainIcon(
                    systemName: dirty ? "pencil.circle"
                        : "checkmark.circle",
                    accent: dirty ? MJRAccent.amber : MJRAccent.green,
                    size: 13)
                Circle().fill(dirty ? .orange : .green).frame(width: 8, height: 8)
                Text(dirty ? "Belum disimpan" : "Tersimpan")
                Spacer()
                MJRPlainIcon(systemName: "character.cursor.ibeam",
                             accent: MJRAccent.gray, size: 13)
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
                Button { dismiss() } label: {
                    Label("Done", systemImage: "checkmark.circle")
                }
            }
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button { showDiff = true } label: {
                    Label(saving ? "Menyimpan…" : "Save",
                          systemImage: "square.and.arrow.down")
                }
                .disabled(!dirty || saving)
                Menu {
                    Button {

                        UIApplication.shared.sendAction(
                            #selector(UIResponder.selectAll(_:)),
                            to: nil, from: nil, for: nil)
                    } label: {
                        Label("Pilih semua",
                              systemImage: "checkmark.circle")
                    }
                    Button {
                        UIPasteboard.general.string = text
                    } label: {
                        Label("Salin semua", systemImage: "doc.on.doc")
                    }
                    Button { showFind.toggle() } label: {
                        Label("Cari & ganti",
                              systemImage: "magnifyingglass")
                    }
                    Toggle(isOn: $wrap) {
                        Label("Wrap baris", systemImage: "text.alignleft")
                    }
                    Button { fontSize = min(22, fontSize + 1) } label: {
                        Label("Font +", systemImage: "textformat.size.larger")
                    }
                    Button { fontSize = max(10, fontSize - 1) } label: {
                        Label("Font −", systemImage: "textformat.size.smaller")
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                        .accessibilityLabel("Menu editor")
                }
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

// Ikon tile gradien per quick command terminal (chip + daftar
// Terminal Settings memakai peta yang sama).
func quickCommandIcon(_ name: String) -> (String, Color) {
    switch name {
    case "Status service": return ("gearshape", MJRAccent.blue)
    case "who", "w": return ("person.2", MJRAccent.teal)
    case "last": return ("clock", MJRAccent.gray)
    case "Disk": return ("internaldrive", MJRAccent.orange)
    case "Memori": return ("memorychip", MJRAccent.green)
    case "Uptime": return ("clock.arrow.circlepath", MJRAccent.cyan)
    case "Proses CPU": return ("cpu", MJRAccent.indigo)
    case "Proses RAM": return ("chart.bar", MJRAccent.purple)
    case "Port listen": return ("network", MJRAccent.cyan)
    case "IP": return ("globe", MJRAccent.blue)
    case "Log error": return ("list.bullet.rectangle", MJRAccent.red)
    case "Isi home": return ("folder", MJRAccent.orange)
    case "Cron": return ("calendar.badge.clock", MJRAccent.amber)
    case "Versi OS": return ("info.circle", MJRAccent.gray)
    case "Hostname": return ("server.rack", MJRAccent.teal)
    case "Koneksi aktif":
        return ("arrow.left.arrow.right", MJRAccent.pink)
    case "Route": return ("arrow.triangle.branch", MJRAccent.indigo)
    case "clear": return ("xmark.circle", MJRAccent.gray)
    default: return ("terminal", MJRAccent.green)
    }
}

struct EmptyAccountsView: View {
    let title: String
    var body: some View {
        MJREmptyState(
            title: title,
            systemName: "internaldrive",
            accent: MJRAccent.magenta,
            message: "Belum ada akun SFTP/VPS. Tambah akun di tab "
                + "SFTP lewat tombol +, lalu tab ini terisi otomatis.")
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
            List {
                Section {
                    NavigationLink {
                        LocalTerminalView()
                    } label: {
                        HStack(spacing: 12) {
                            ZStack {
                                Circle().fill(MJRAccent.green.opacity(0.12))
                                Image(systemName: "terminal.fill")
                                    .font(.system(size: 17, weight: .medium))
                                    .foregroundStyle(MJRAccent.green)
                            }
                            .frame(width: 38, height: 38)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Local Terminal")
                                    .font(.headline)
                                Text("TrollStore / jailbreak / Local Shell Aman — mode terdeteksi otomatis")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(2)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                } header: {
                    HStack(spacing: 6) {
                        MJRPlainIcon(systemName: "iphone",
                                     accent: MJRAccent.green, size: 16)
                        Text("Local")
                    }
                }
                if store.profiles.filter({ $0.isSSH }).isEmpty {
                    Section {
                        Label("Belum ada server SSH",
                              systemImage: "server.rack")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                } else {
                        Section {
                            if activeServers.isEmpty {
                                Label("Belum ada sesi aktif",
                                      systemImage: "terminal")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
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
                                MJRPlainIcon(systemName: "terminal",
                                             accent: MJRAccent.green,
                                             size: 16)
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
                                MJRPlainIcon(
                                    systemName: "list.bullet.rectangle",
                                    accent: MJRAccent.blue, size: 16)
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
            }
            .listStyle(.insetGrouped)
            .searchable(text: $search, prompt: "Search Servers")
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
                HStack(spacing: 6) {
                    Text(active
                         ? "\(profile.name) :\(registry.activeCounts[profile.id] ?? 1)"
                         : profile.name)
                        .font(.headline)
                    if profile.hasBastion { JumpBadge() }
                }
                Text(profile.detail)
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer()
            if !active {
                // Tombol terminal kanan ala NeoServer: lingkaran
                // biru sangat muda + glyph terminal biru.
                ZStack {
                    Circle().fill(MJRAccent.blue.opacity(0.12))
                    Image(systemName: "terminal")
                        .symbolVariant(.none)
                        .font(.system(size: 17, weight: .medium))
                        .foregroundStyle(MJRAccent.blue)
                }
                .frame(width: 38, height: 38)
                .accessibilityHidden(true)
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
                } label: { Image(systemName: "plus.circle") }
                .accessibilityLabel("Sesi terminal baru")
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
    // Remote ditahan selama sesi: client bastion tiap hop jump hidup
    // di dalamnya, melepasnya memutus channel target.
    var remote: Remote?
    var task: Task<Void, Never>?
    @Published var externallyClosed = false

    // Disconnect nyata: batalkan task koneksi + tutup SSHClient
    // target dan rantai bastionnya.
    func disconnect() {
        externallyClosed = true
        task?.cancel()
        task = nil
        writer = nil
        let closingRemote = remote
        remote = nil
        let closing = client
        client = nil
        Task.detached {
            if let closingRemote {
                await closingRemote.close()
            } else {
                try? await closing?.close()
            }
        }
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
        [("Network", profile.hasBastion
            ? "Jump → \(profile.host):\(profile.port)"
            : "\(profile.host):\(profile.port)"),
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
                    MJRIconTile(systemName: "terminal",
                                accent: MJRAccent.darkGreen, size: 52)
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
                if profile.hasBastion {
                    // Target di belakang bastion sering IP privat yang
                    // memang tidak terjangkau langsung; cek TCP mentah
                    // ke target akan selalu gagal palsu. Jalur jump
                    // dibuktikan connectSSH itu sendiri.
                    await MainActor.run {
                        log("Jump lewat bastion: cek TCP langsung "
                            + "dilewati")
                    }
                } else {
                    do {
                        try await checkNetwork()
                    } catch {
                        // Ada failover: jangan berhenti di cek mentah,
                        // connectSSH mencoba utama lalu failover.
                        if !profile.hasFailover { throw error }
                        await MainActor.run {
                            log("Network utama tidak terjangkau, "
                                + "mencoba jalur failover")
                        }
                    }
                }
                try Task.checkCancellation()
                await MainActor.run {
                    stage = 1
                    log("Network reachable")
                    log("Authenticating (\(authLabel))")
                }
                let remote = Remote(profile: profile)
                await MainActor.run { controller.remote = remote }
                let client = try await remote.connectSSH()
                if let route = remote.lastRouteDescription {
                    await MainActor.run { log(route) }
                }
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
                    var boot = ByteBufferAllocator().buffer(capacity: 256)
                    if profile.tmuxAttachEnabled {
                        // tmux auto-attach (bukan Mosh): sesi persisten
                        // bernama mjr, dibuat bila belum ada. Tanpa
                        // exec supaya keluar tmux kembali ke shell;
                        // startup script sesudah ini berjalan di dalam
                        // tmux. tmux tidak ada -> shell login biasa.
                        boot.writeString(
                            "clear; if command -v tmux >/dev/null 2>&1; "
                            + "then tmux new-session -A -s mjr; "
                            + "else command -v zsh >/dev/null 2>&1 "
                            + "&& exec zsh -l; fi\n")
                        await MainActor.run {
                            log("tmux auto-attach sesi mjr "
                                + "(bukan Mosh)")
                        }
                    } else {
                        boot.writeString(
                            "clear; command -v zsh >/dev/null 2>&1 "
                            + "&& exec zsh -l\n")
                    }
                    try? await outbound.write(boot)
                    // Startup script sekali per sesi, begitu PTY siap.
                    // Byte-nya antre di PTY dan dijalankan shell login
                    // yang baru exec; newline penutup memastikan baris
                    // terakhir ikut dieksekusi.
                    if let script = profile.startupScript,
                       !script.trimmingCharacters(
                           in: .whitespacesAndNewlines).isEmpty {
                        var startup = ByteBufferAllocator()
                            .buffer(capacity: script.utf8.count + 1)
                        startup.writeString(script)
                        if !script.hasSuffix("\n") {
                            startup.writeString("\n")
                        }
                        try? await outbound.write(startup)
                        await MainActor.run {
                            log("Startup script dijalankan")
                        }
                    }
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
                await controller.remote?.close()
                await MainActor.run {
                    if !controller.externallyClosed {
                        controller.feed(
                            Array("\r\n[sesi terminal berakhir]\r\n".utf8))
                    }
                    controller.writer = nil
                    controller.client = nil
                    controller.remote = nil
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
                if error is CancellationError {
                    await controller.remote?.close()
                    await MainActor.run { controller.remote = nil }
                    return
                }
                // Gagal sesudah tersambung (mis. PTY): tutup target +
                // rantai bastion supaya retry tidak membocorkan hop.
                await controller.remote?.close()
                await MainActor.run {
                    controller.remote = nil
                    controller.client = nil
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
                        Button { run(item.1) } label: {
                            HStack(spacing: 5) {
                                MJRPlainIcon(
                                    systemName:
                                        quickCommandIcon(item.0).0,
                                    accent: quickCommandIcon(item.0).1,
                                    size: 14)
                                Text(item.0)
                            }
                        }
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

// Breakdown CPU persen dari delta dua snapshot /proc/stat.
// guest/guestnice tidak dihitung terpisah: kernel sudah memasukkannya
// ke user/nice, jadi total = 8 field pertama (user..steal).
struct CPUBreakdown {
    var user: Double?
    var nice: Double?
    var system: Double?
    var idle: Double?
    var iowait: Double?
    var irq: Double?
    var softirq: Double?
    var steal: Double?

    // Terpakai = semua selain idle (iowait ikut terhitung, seperti top).
    var totalUsed: Double? {
        guard let idle else { return nil }
        return min(max(100 - idle, 0), 100)
    }
}

struct CoreCPU: Identifiable {
    let name: String
    let breakdown: CPUBreakdown
    var id: String { name }
    var total: Double? { breakdown.totalUsed }
}

struct MountInfo: Identifiable {
    let path: String
    let device: String
    let fstype: String
    let totalBytes: Double
    let usedBytes: Double
    let availBytes: Double
    var id: String { path }
    // Seperti Use% df: used/(used+avail), bukan used/total
    // (reserved blocks root tidak ikut penyebut).
    var percent: Double? {
        let denom = usedBytes + availBytes
        guard denom > 0 else { return nil }
        return min(max(usedBytes / denom * 100, 0), 100)
    }
}

struct DiskIOInfo: Identifiable {
    let name: String
    var readIOPS: Double?
    var writeIOPS: Double?
    var readWaitMs: Double?
    var writeWaitMs: Double?
    var readSpeed: Double?
    var writeSpeed: Double?
    var readTotalBytes: Double?
    var writeTotalBytes: Double?
    var id: String { name }
}

struct NetInterfaceInfo: Identifiable {
    let name: String
    var downRate: Double?
    var upRate: Double?
    var rxTotalBytes: Double?
    var txTotalBytes: Double?
    var isDefault = false
    var mac: String?
    var mtu: Int?
    var state: String?
    var ipv4: [String] = []
    var ipv6: [String] = []
    var id: String { name }
}

// Satu sampel riwayat collector (maks 60/server) untuk grafik detail
// dan sparkline kartu. Persen memori relatif total.
struct MetricsSample {
    var cpu: CPUBreakdown?
    var memUsedPercent: Double?
    var memBuffCachePercent: Double?
    var memFreePercent: Double?
    var netDown: Double?
    var netUp: Double?
    var ioRead: Double?
    var ioWrite: Double?
}

struct Stats {
    var os = "-", osId = "", uptimeSec: Double?
    var cpu: Double?, cores = "-"
    var mem: Double?, memTotal = "-", disk: Double?, diskTotal = "-"
    var memTotalBytes: Double?, diskTotalBytes: Double?
    var tempC: Double?
    var netDown: Double?, netUp: Double?
    var ioRead: Double?, ioWrite: Double?

    // Perluasan detail ala NeoServer. Nilai yang tidak terdeteksi
    // nil (tampil "-"), bukan nol palsu.
    var hostname: String?
    var load1: Double?, load5: Double?, load15: Double?
    var cpuModel: String?
    var coresCount: Int?
    var cpuBreakdown: CPUBreakdown?
    var perCore: [CoreCPU] = []
    var memUsedBytes: Double?, memBuffCacheBytes: Double?
    var memFreeBytes: Double?, memAvailableBytes: Double?
    var swapUsedBytes: Double?, swapTotalBytes: Double?
    var mounts: [MountInfo] = []
    var diskIO: [DiskIOInfo] = []
    var diskReadIOPS: Double?, diskWriteIOPS: Double?
    var diskReadWaitMs: Double?, diskWriteWaitMs: Double?
    var diskReadTotalBytes: Double?, diskWriteTotalBytes: Double?
    var interfaces: [NetInterfaceInfo] = []
    // Delta counter /proc/net/snmp per interval snapshot nyata
    // (protocolInterval detik, ±1 dtk), plus nilai sekarang untuk
    // gauge seperti Tcp CurrEstab yang delta-nya tidak bermakna.
    var protocolDelta: [String: [String: Double]] = [:]
    var protocolCurrent: [String: [String: Double]] = [:]
    var protocolInterval: Double?
    var egressIP: String?
    var defaultInterface: String?
    var isLinux = true
    var uname: String?

    var uptimeDurationText: String {
        guard let s = uptimeSec else { return "—" }
        let total = Int(s)
        let d = total / 86400, h = total % 86400 / 3600, m = total % 3600 / 60
        if d > 0 { return "\(d)d \(h)h \(m)m" }
        if h > 0 { return "\(h)h \(m)m" }
        return "\(m)m"
    }

    var uptimeText: String { "Uptime \(uptimeDurationText)" }

    // Mount ringkasan Disk: total terbesar di luar tmpfs/devtmpfs
    // (overlay / container yang kecil menyesatkan), fallback "/",
    // lalu mount terbesar apa pun yang tersisa.
    var summaryMount: MountInfo? {
        let real = mounts.filter {
            $0.fstype != "tmpfs" && $0.fstype != "devtmpfs"
        }
        // Seri total (bind mount device sama): yang pertama di
        // urutan mounts menang, deterministik.
        var biggest: MountInfo?
        for mount in real
        where biggest == nil || mount.totalBytes > biggest!.totalBytes {
            biggest = mount
        }
        if let biggest { return biggest }
        if let root = mounts.first(where: { $0.path == "/" }) {
            return root
        }
        return mounts.first
    }

    var memBuffCachePercent: Double? {
        guard let buff = memBuffCacheBytes, let total = memTotalBytes,
              total > 0 else { return nil }
        return buff / total * 100
    }
    var memFreePercent: Double? {
        guard let free = memFreeBytes, let total = memTotalBytes,
              total > 0 else { return nil }
        return free / total * 100
    }
    var swapPercent: Double? {
        guard let used = swapUsedBytes, let total = swapTotalBytes,
              total > 0 else { return nil }
        return used / total * 100
    }
    // Load 1m relatif jumlah core, untuk ring (100% = load == cores).
    var loadPercent: Double? {
        guard let load1, let coresCount, coresCount > 0 else { return nil }
        return load1 / Double(coresCount) * 100
    }
}

// Device disk fisik saja (bukan partisi/loop/ram/dm): sd/vd/xvd
// huruf saja, nvmeXnY tanpa pZ, mmcblkN tanpa pZ.
func isPhysicalDiskName(_ name: String) -> Bool {
    func allDigits(_ s: Substring) -> Bool {
        !s.isEmpty && s.allSatisfy { $0.isNumber }
    }
    func allLetters(_ s: Substring) -> Bool {
        !s.isEmpty && s.allSatisfy { $0.isLetter }
    }
    for prefix in ["sd", "vd", "xvd"] where name.hasPrefix(prefix) {
        return allLetters(name.dropFirst(prefix.count))
    }
    if name.hasPrefix("nvme") {
        let rest = name.dropFirst(4)
        guard let nIndex = rest.firstIndex(of: "n") else { return false }
        return allDigits(rest[..<nIndex])
            && allDigits(rest[rest.index(after: nIndex)...])
    }
    if name.hasPrefix("mmcblk") {
        return allDigits(name.dropFirst(6))
    }
    return false
}

func fetchStats(_ profile: HostProfile) async throws -> Stats {
    // Satu exec, POSIX sh. Dua snapshot counter kumulatif
    // (/proc/stat, net/dev, diskstats, net/snmp) selang sleep 1
    // supaya dapat rate + breakdown dari delta; T1/T2 epoch nyata
    // jadi penyebut intervalnya. Sisanya statis sekali baca.
    // Raw string: backslash awk/printf apa adanya, tanpa interpolasi.
    let script = #"""
    if [ ! -r /proc/stat ]; then
      echo "NOLINUX=1"
      echo "UNAME=$(uname -a 2>/dev/null)"
      echo "HOSTNAME=$(hostname 2>/dev/null)"
      exit 0
    fi
    snap() {
      _t=$(date +%s.%N 2>/dev/null)
      case "$_t" in *[!0-9.]*) _t=$(date +%s 2>/dev/null);; esac
      echo "T$1=$_t"
      awk -v p="CPU$1" '/^cpu[0-9]* /{printf "%s|%s|%s|%s|%s|%s|%s|%s|%s|%s|%s|%s\n",p,$1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11}' /proc/stat
      awk -v p="NET$1" 'NR>2{gsub(":"," "); printf "%s|%s|%s|%s\n",p,$1,$2,$10}' /proc/net/dev
      awk -v p="DSK$1" '{printf "%s|%s|%s|%s|%s|%s|%s|%s\n",p,$3,$4,$6,$7,$8,$10,$11}' /proc/diskstats
      awk -v p="SNMP$1" '/^(Tcp|Ip|Udp|Icmp):/{proto=$1; sub(":","",proto); if($2 ~ /^[0-9]+$/){for(i=2;i<=NF;i++) printf "%s|%s|%s|%s\n",p,proto,keys[i],$i} else {for(i=2;i<=NF;i++) keys[i]=$i}}' /proc/net/snmp
    }
    snap 1
    sleep 1
    snap 2
    . /etc/os-release 2>/dev/null
    echo "OS=${PRETTY_NAME:-$NAME}"
    echo "OSID=$ID"
    echo "UNAME=$(uname -srm 2>/dev/null)"
    echo "HOSTNAME=$(hostname 2>/dev/null || cat /proc/sys/kernel/hostname 2>/dev/null)"
    echo "UPTIMESEC=$(cut -d' ' -f1 /proc/uptime 2>/dev/null)"
    set -- $(cat /proc/loadavg 2>/dev/null)
    echo "LOAD1=$1"
    echo "LOAD5=$2"
    echo "LOAD15=$3"
    echo "CORES=$(nproc 2>/dev/null || grep -c '^processor' /proc/cpuinfo 2>/dev/null)"
    echo "CPUMODEL=$(awk '/^model name/{sub(/^[^:]*: */,""); m=$0} /^Model/{sub(/^[^:]*: */,""); m=$0} /^Hardware/{sub(/^[^:]*: */,""); h=$0} END{print (m!=""?m:h)}' /proc/cpuinfo 2>/dev/null)"
    awk '/^MemTotal:/{t=$2} /^MemFree:/{f=$2} /^MemAvailable:/{a=$2} /^Buffers:/{b=$2} /^Cached:/{c=$2} /^SwapTotal:/{st=$2} /^SwapFree:/{sf=$2} END{printf "MEM|%s|%s|%s|%s|%s|%s|%s\n",t,f,a,b,c,st,sf}' /proc/meminfo
    DFOUT=$(df -B1 -P -T 2>/dev/null)
    if [ -n "$DFOUT" ]; then
      echo "$DFOUT" | awk 'NR>1{t=$2; if(t=="proc"||t=="sysfs"||t=="cgroup2"||t=="devpts"||t=="mqueue"||t=="securityfs"||t=="debugfs"||t=="tracefs"||t=="pstore"||t=="bpf"||t=="configfs"||t=="fusectl") next; m=$7; for(i=8;i<=NF;i++) m=m" "$i; printf "DF|%s|%s|%s|%s|%s|%s\n",$1,$2,$3,$4,$5,m}'
    else
      df -P -k 2>/dev/null | awk 'NR>1{m=$6; for(i=7;i<=NF;i++) m=m" "$i; printf "DF|%s|-|%.0f|%.0f|%.0f|%s\n",$1,$2*1024,$3*1024,$4*1024,m}'
    fi
    echo "TEMPRAW=$(for f in /sys/class/thermal/thermal_zone*/temp /sys/class/hwmon/hwmon*/temp*_input; do [ -r "$f" ] && cat "$f" 2>/dev/null; done | sort -nr | head -1)"
    for d in /sys/class/net/*; do
      [ -e "$d" ] || continue
      echo "IFACE|${d##*/}|$(cat "$d/address" 2>/dev/null)|$(cat "$d/mtu" 2>/dev/null)|$(cat "$d/operstate" 2>/dev/null)"
    done
    DEF=""
    if command -v ip >/dev/null 2>&1; then
      ip -o -4 addr show 2>/dev/null | awk '{printf "IP4|%s|%s\n",$2,$4}'
      ip -o -6 addr show 2>/dev/null | awk '{printf "IP6|%s|%s\n",$2,$4}'
      DEF=$(ip route show default 2>/dev/null | awk 'NR==1{for(i=1;i<NF;i++) if($i=="dev"){print $(i+1); exit}}')
      echo "EGRESSIP=$(ip route get 1.1.1.1 2>/dev/null | awk '{for(i=1;i<NF;i++) if($i=="src"){print $(i+1); exit}}')"
    fi
    if [ -z "$DEF" ]; then
      DEF=$(awk '$2=="00000000"{print $1; exit}' /proc/net/route 2>/dev/null)
    fi
    echo "DEFAULTIFACE=$DEF"
    """#
    // execRemote: Backend API lewat /api/exec, SSH lewat
    // bastion/failover/proxy seperti biasa.
    let out = try await Remote(profile: profile).execRemote(script)
    return try parseStatsOutput(out)
}

func parseStatsOutput(_ out: String) throws -> Stats {
    var stats = Stats()
    var cpu1: [String: [Double]] = [:]
    var cpu2: [String: [Double]] = [:]
    var net1: [String: (rx: Double, tx: Double)] = [:]
    var net2: [String: (rx: Double, tx: Double)] = [:]
    var dsk1: [String: [Double]] = [:]
    var dsk2: [String: [Double]] = [:]
    var snmp1: [String: [String: Double]] = [:]
    var snmp2: [String: [String: Double]] = [:]
    var ifaceMeta: [String: (mac: String?, mtu: Int?, state: String?)] = [:]
    var ip4: [String: [String]] = [:]
    var ip6: [String: [String]] = [:]
    var rawMounts: [MountInfo] = []
    var memKB: [Double?] = []
    var t1: Double?, t2: Double?
    var recognized = false

    for rawLine in out.split(separator: "\n", omittingEmptySubsequences: true) {
        let line = String(rawLine).trimmingCharacters(
            in: CharacterSet(charactersIn: "\r"))
        if line.hasPrefix("CPU1|") || line.hasPrefix("CPU2|")
            || line.hasPrefix("NET1|") || line.hasPrefix("NET2|")
            || line.hasPrefix("DSK1|") || line.hasPrefix("DSK2|")
            || line.hasPrefix("SNMP1|") || line.hasPrefix("SNMP2|")
            || line.hasPrefix("MEM|") || line.hasPrefix("DF|")
            || line.hasPrefix("IFACE|") || line.hasPrefix("IP4|")
            || line.hasPrefix("IP6|") {
            let p = line.split(separator: "|",
                               omittingEmptySubsequences: false)
                .map(String.init)
            switch p[0] {
            case "CPU1", "CPU2":
                guard p.count >= 12 else { continue }
                let values = p[2..<12].map { Double($0) ?? 0 }
                if p[0] == "CPU1" { cpu1[p[1]] = values }
                else { cpu2[p[1]] = values }
                recognized = true
            case "NET1", "NET2":
                guard p.count >= 4, let rx = Double(p[2]),
                      let tx = Double(p[3]) else { continue }
                if p[0] == "NET1" { net1[p[1]] = (rx, tx) }
                else { net2[p[1]] = (rx, tx) }
            case "DSK1", "DSK2":
                guard p.count >= 8 else { continue }
                let values = p[2..<8].map { Double($0) ?? 0 }
                if p[0] == "DSK1" { dsk1[p[1]] = values }
                else { dsk2[p[1]] = values }
            case "SNMP1", "SNMP2":
                guard p.count >= 4, !p[2].isEmpty,
                      let value = Double(p[3]) else { continue }
                if p[0] == "SNMP1" { snmp1[p[1], default: [:]][p[2]] = value }
                else { snmp2[p[1], default: [:]][p[2]] = value }
            case "MEM":
                guard p.count >= 8 else { continue }
                memKB = p[1..<8].map { Double($0) }
                recognized = true
            case "DF":
                guard p.count >= 7, let total = Double(p[3]), total > 0,
                      let used = Double(p[4]),
                      let avail = Double(p[5]) else { continue }
                // Mount boleh mengandung spasi (sudah digabung script)
                // dan "|" (digabung ulang di sini).
                let mount = p[6...].joined(separator: "|")
                guard !mount.isEmpty else { continue }
                rawMounts.append(MountInfo(
                    path: mount, device: p[1], fstype: p[2],
                    totalBytes: total, usedBytes: used,
                    availBytes: avail))
            case "IFACE":
                guard p.count >= 5 else { continue }
                ifaceMeta[p[1]] = (
                    mac: p[2].isEmpty ? nil : p[2],
                    mtu: Int(p[3]),
                    state: p[4].isEmpty ? nil : p[4])
            case "IP4", "IP6":
                guard p.count >= 3, !p[2].isEmpty else { continue }
                // ip -o menulis vlan sebagai eth0.100@eth0.
                let iface = String(p[1].split(separator: "@").first ?? "")
                guard !iface.isEmpty else { continue }
                if p[0] == "IP4" { ip4[iface, default: []].append(p[2]) }
                else { ip6[iface, default: []].append(p[2]) }
            default:
                break
            }
            continue
        }
        let parts = line.split(separator: "=", maxSplits: 1)
        guard parts.count == 2 else { continue }
        let value = String(parts[1])
            .trimmingCharacters(in: .whitespaces)
        switch parts[0] {
        case "NOLINUX":
            if value == "1" { stats.isLinux = false }
            recognized = true
        case "OS": if !value.isEmpty { stats.os = value; recognized = true }
        case "OSID": stats.osId = value
        case "UNAME": if !value.isEmpty { stats.uname = value }
        case "HOSTNAME":
            if !value.isEmpty { stats.hostname = value }
        case "UPTIMESEC": stats.uptimeSec = Double(value)
        case "LOAD1": stats.load1 = Double(value)
        case "LOAD5": stats.load5 = Double(value)
        case "LOAD15": stats.load15 = Double(value)
        case "CORES":
            if let count = Int(value), count > 0 {
                stats.coresCount = count
                stats.cores = value
            }
        case "CPUMODEL":
            if !value.isEmpty { stats.cpuModel = value }
        case "DEFAULTIFACE":
            if !value.isEmpty { stats.defaultInterface = value }
        case "EGRESSIP":
            if !value.isEmpty { stats.egressIP = value }
        case "T1": t1 = Double(value)
        case "T2": t2 = Double(value)
        case "TEMPRAW":
            if let raw = Double(value), raw > 0 {
                // Sensor kernel umumnya miliderajat; sebagian VM
                // melaporkan derajat langsung.
                stats.tempC = raw > 1000 ? raw / 1000 : raw
            }
        default: break
        }
    }

    guard recognized else {
        let head = out.trimmingCharacters(in: .whitespacesAndNewlines)
            .prefix(200)
        throw RemoteError.message(
            "Output metrics tidak dikenali"
            + (head.isEmpty ? " (kosong)." : ": \(head)"))
    }

    if !stats.isLinux {
        // Bukan Linux (/proc/stat tidak ada): hanya yang jujur ada.
        if stats.os == "-" { stats.os = stats.uname ?? "-" }
        return stats
    }

    // Interval nyata antar-snapshot; di luar akal = rate tidak
    // diketahui (nil), bukan dibagi 1 membabi buta.
    var interval: Double?
    if let t1, let t2 {
        let delta = t2 - t1
        if delta > 0.05 && delta < 30 { interval = delta }
    }
    stats.protocolInterval = interval

    // CPU dari delta /proc/stat (bukan top).
    func breakdown(_ name: String) -> CPUBreakdown? {
        guard let a = cpu1[name], let b = cpu2[name],
              a.count >= 8, b.count >= 8 else { return nil }
        var deltas: [Double] = []
        for i in 0..<8 { deltas.append(max(0, b[i] - a[i])) }
        let total = deltas.reduce(0, +)
        guard total > 0 else { return nil }
        let pct = deltas.map { $0 / total * 100 }
        return CPUBreakdown(user: pct[0], nice: pct[1], system: pct[2],
                            idle: pct[3], iowait: pct[4], irq: pct[5],
                            softirq: pct[6], steal: pct[7])
    }
    stats.cpuBreakdown = breakdown("cpu")
    stats.cpu = stats.cpuBreakdown?.totalUsed
    let coreNames = cpu2.keys.filter { $0 != "cpu" }.sorted {
        (Int($0.dropFirst(3)) ?? 0) < (Int($1.dropFirst(3)) ?? 0)
    }
    stats.perCore = coreNames.compactMap { name in
        breakdown(name).map { CoreCPU(name: name, breakdown: $0) }
    }
    if !stats.perCore.isEmpty {
        stats.coresCount = stats.perCore.count
        stats.cores = "\(stats.perCore.count)"
    }

    // Memory: used = total - free - buffers - cached.
    if memKB.count >= 7, let totalKB = memKB[0], totalKB > 0 {
        let total = totalKB * 1024
        stats.memTotalBytes = total
        stats.memTotal = MetricsFormat.bytes(total)
        if let freeKB = memKB[1] { stats.memFreeBytes = freeKB * 1024 }
        if let availKB = memKB[2] {
            stats.memAvailableBytes = availKB * 1024
        }
        if let buffersKB = memKB[3], let cachedKB = memKB[4] {
            stats.memBuffCacheBytes = (buffersKB + cachedKB) * 1024
        }
        if let free = stats.memFreeBytes,
           let buffCache = stats.memBuffCacheBytes {
            stats.memUsedBytes = max(0, total - free - buffCache)
        } else if let avail = stats.memAvailableBytes {
            stats.memUsedBytes = max(0, total - avail)
        }
        if let used = stats.memUsedBytes {
            stats.mem = used / total * 100
        }
        if let swapTotalKB = memKB[5] {
            stats.swapTotalBytes = swapTotalKB * 1024
            if let swapFreeKB = memKB[6] {
                stats.swapUsedBytes = max(
                    0, (swapTotalKB - swapFreeKB) * 1024)
            }
        }
    }

    // Mount: saring pseudo + tmpfs/devtmpfs/overlay kecuali "/",
    // dedupe mount, urut "/" dulu lalu total terbesar, maks 12.
    let pseudo: Set<String> = [
        "proc", "sysfs", "cgroup2", "devpts", "mqueue", "securityfs",
        "debugfs", "tracefs", "pstore", "bpf", "configfs", "fusectl",
    ]
    var seenMounts = Set<String>()
    var mounts: [MountInfo] = []
    for mount in rawMounts {
        if pseudo.contains(mount.fstype) { continue }
        if mount.path != "/"
            && ["tmpfs", "devtmpfs", "overlay"].contains(mount.fstype) {
            continue
        }
        guard seenMounts.insert(mount.path).inserted else { continue }
        mounts.append(mount)
    }
    mounts.sort {
        if ($0.path == "/") != ($1.path == "/") { return $0.path == "/" }
        return $0.totalBytes > $1.totalBytes
    }
    stats.mounts = Array(mounts.prefix(12))
    if let summary = stats.summaryMount {
        stats.disk = summary.percent
        stats.diskTotalBytes = summary.totalBytes
        stats.diskTotal = MetricsFormat.bytes(summary.totalBytes)
    }

    // Disk I/O per device fisik + agregat.
    var ioList: [DiskIOInfo] = []
    var sumReadSpeed: Double?, sumWriteSpeed: Double?
    var sumReadOps: Double = 0, sumWriteOps: Double = 0
    var sumReadMs: Double = 0, sumWriteMs: Double = 0
    var sumReadTotal: Double = 0, sumWriteTotal: Double = 0
    var anyDisk = false
    for name in dsk2.keys.sorted() where isPhysicalDiskName(name) {
        guard let b = dsk2[name], b.count >= 6 else { continue }
        anyDisk = true
        var info = DiskIOInfo(name: name)
        info.readTotalBytes = b[1] * 512
        info.writeTotalBytes = b[4] * 512
        sumReadTotal += b[1] * 512
        sumWriteTotal += b[4] * 512
        if let a = dsk1[name], a.count >= 6, let interval {
            let readOps = b[0] - a[0]
            let writeOps = b[3] - a[3]
            let readMs = b[2] - a[2]
            let writeMs = b[5] - a[5]
            if readOps >= 0 {
                info.readIOPS = readOps / interval
                sumReadOps += readOps
                if readOps > 0 && readMs >= 0 {
                    info.readWaitMs = readMs / readOps
                    sumReadMs += readMs
                }
            }
            if writeOps >= 0 {
                info.writeIOPS = writeOps / interval
                sumWriteOps += writeOps
                if writeOps > 0 && writeMs >= 0 {
                    info.writeWaitMs = writeMs / writeOps
                    sumWriteMs += writeMs
                }
            }
            if b[1] >= a[1] {
                info.readSpeed = (b[1] - a[1]) * 512 / interval
                sumReadSpeed = (sumReadSpeed ?? 0) + (info.readSpeed ?? 0)
            }
            if b[4] >= a[4] {
                info.writeSpeed = (b[4] - a[4]) * 512 / interval
                sumWriteSpeed = (sumWriteSpeed ?? 0)
                    + (info.writeSpeed ?? 0)
            }
        }
        ioList.append(info)
    }
    stats.diskIO = ioList
    if anyDisk {
        stats.ioRead = sumReadSpeed
        stats.ioWrite = sumWriteSpeed
        stats.diskReadTotalBytes = sumReadTotal
        stats.diskWriteTotalBytes = sumWriteTotal
        if let interval {
            stats.diskReadIOPS = sumReadOps / interval
            stats.diskWriteIOPS = sumWriteOps / interval
        }
        if sumReadOps > 0 { stats.diskReadWaitMs = sumReadMs / sumReadOps }
        if sumWriteOps > 0 {
            stats.diskWriteWaitMs = sumWriteMs / sumWriteOps
        }
    }

    // Interface: gabungan counter, metadata /sys, dan alamat ip.
    var ifaceNames = Set<String>()
    ifaceNames.formUnion(net2.keys)
    ifaceNames.formUnion(ifaceMeta.keys)
    ifaceNames.formUnion(ip4.keys)
    ifaceNames.formUnion(ip6.keys)
    var interfaces: [NetInterfaceInfo] = []
    var totalDown: Double?, totalUp: Double?
    for name in ifaceNames {
        var info = NetInterfaceInfo(name: name)
        info.isDefault = name == stats.defaultInterface
        if let meta = ifaceMeta[name] {
            info.mac = meta.mac
            info.mtu = meta.mtu
            info.state = meta.state
        }
        info.ipv4 = ip4[name] ?? []
        info.ipv6 = ip6[name] ?? []
        if let b = net2[name] {
            info.rxTotalBytes = b.rx
            info.txTotalBytes = b.tx
            if let a = net1[name], let interval {
                if b.rx >= a.rx {
                    info.downRate = (b.rx - a.rx) / interval
                }
                if b.tx >= a.tx {
                    info.upRate = (b.tx - a.tx) / interval
                }
            }
        }
        if name != "lo" {
            if let down = info.downRate {
                totalDown = (totalDown ?? 0) + down
            }
            if let up = info.upRate { totalUp = (totalUp ?? 0) + up }
        }
        interfaces.append(info)
    }
    interfaces.sort {
        if $0.isDefault != $1.isDefault { return $0.isDefault }
        if ($0.name == "lo") != ($1.name == "lo") { return $1.name == "lo" }
        return $0.name < $1.name
    }
    stats.interfaces = interfaces
    stats.netDown = totalDown
    stats.netUp = totalUp

    // Protokol: delta SNMP2-SNMP1 (negatif/reset = tidak diketahui),
    // nilai sekarang disimpan untuk gauge.
    stats.protocolCurrent = snmp2
    var delta: [String: [String: Double]] = [:]
    for (proto, values) in snmp2 {
        var protoDelta: [String: Double] = [:]
        for (key, value2) in values {
            if let value1 = snmp1[proto]?[key], value2 >= value1 {
                protoDelta[key] = value2 - value1
            }
        }
        if !protoDelta.isEmpty { delta[proto] = protoDelta }
    }
    stats.protocolDelta = delta

    return stats
}

func rateText(_ bytesPerSec: Double?) -> String {
    guard let v = bytesPerSec else { return "—" }
    return MetricsFormat.bytes(v) + "/s"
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
        // Tile squircle tint lembut warna distro (Ubuntu oranye
        // di peach seperti screenshot NeoServer) + glyph distro
        // berwarna jenuhnya. Titik status ditambah barisnya.
        ZStack {
            RoundedRectangle(cornerRadius: 40 * 0.28,
                             style: .continuous)
                .fill(logoColor.opacity(0.16))
            if osId == "ubuntu" {
                // Circle of Friends: ring + tiga titik oranye.
                ZStack {
                    Circle().stroke(logoColor, lineWidth: 2.5)
                        .frame(width: 18, height: 18)
                    ForEach(0..<3, id: \.self) { i in
                        Circle().fill(logoColor)
                            .frame(width: 6, height: 6)
                            .offset(y: -11)
                            .rotationEffect(
                                .degrees(Double(i) * 120))
                    }
                }
            } else {
                Image(systemName: logoSymbol)
                    .symbolVariant(.none)
                    .font(.system(size: 19, weight: .medium))
                    .foregroundStyle(logoColor)
            }
        }
        .frame(width: 40, height: 40)
        .accessibilityHidden(true)
    }

    var logoColor: Color {
        switch osId {
        case "ubuntu": return Color(red: 0.914, green: 0.329,
                                    blue: 0.125)
        case "debian": return Color(red: 0.843, green: 0.039,
                                    blue: 0.325)
        case "arch", "archlinux": return Color(red: 0.090,
                                               green: 0.576,
                                               blue: 0.820)
        case "fedora": return Color(red: 0.318, green: 0.635,
                                    blue: 0.851)
        case "centos", "rhel", "rocky", "almalinux":
            return Color(red: 0.573, green: 0.133, blue: 0.475)
        case "alpine": return Color(red: 0.051, green: 0.349,
                                    blue: 0.498)
        case "opensuse", "sles": return Color(red: 0.451,
                                              green: 0.729,
                                              blue: 0.145)
        default: return MJRAccent.gray
        }
    }

    var logoSymbol: String {
        switch osId {
        case "debian": return "swirl.circle.righthalf.filled"
        case "arch", "archlinux": return "triangle"
        case "fedora": return "f.circle"
        case "alpine": return "mountain.2"
        default: return "internaldrive"
        }
    }
}


// MARK: - Metrics Settings + collector

@MainActor
final class MetricsSettingsStore: ObservableObject {
    static let shared = MetricsSettingsStore()
    private let defaults = UserDefaults.standard

    @Published var temperatureUnit: String {
        didSet { defaults.set(temperatureUnit, forKey: "metrics_temp_unit") }
    }
    @Published var storageUnit: String {
        didSet { defaults.set(storageUnit, forKey: "metrics_storage_unit") }
    }
    // 0 = auto refresh mati.
    @Published var refreshSeconds: Int {
        didSet {
            defaults.set(refreshSeconds, forKey: "metrics_refresh_seconds")
            MetricsCollector.shared.settingsChanged()
        }
    }
    @Published var showLatency: Bool {
        didSet {
            defaults.set(showLatency, forKey: "metrics_show_latency")
            if showLatency { MetricsCollector.shared.refreshLatencies() }
        }
    }
    @Published var moveOfflineToBottom: Bool {
        didSet { defaults.set(moveOfflineToBottom,
                               forKey: "metrics_offline_bottom") }
    }
    @Published var showSummaryCard: Bool {
        didSet { defaults.set(showSummaryCard,
                               forKey: "metrics_summary_card") }
    }
    @Published var startOnLaunch: Bool {
        didSet { defaults.set(startOnLaunch,
                               forKey: "metrics_start_on_launch") }
    }
    @Published var openSingleServerFullView: Bool {
        didSet { defaults.set(openSingleServerFullView,
                               forKey: "metrics_single_full_view") }
    }

    private init() {
        temperatureUnit = defaults.string(forKey: "metrics_temp_unit") ?? "C"
        storageUnit = defaults.string(forKey: "metrics_storage_unit")
            ?? "decimal"
        refreshSeconds = defaults.object(forKey: "metrics_refresh_seconds")
            as? Int ?? 5
        showLatency = defaults.bool(forKey: "metrics_show_latency")
        moveOfflineToBottom = defaults.object(
            forKey: "metrics_offline_bottom") as? Bool ?? true
        showSummaryCard = defaults.bool(forKey: "metrics_summary_card")
        startOnLaunch = defaults.bool(forKey: "metrics_start_on_launch")
        openSingleServerFullView = defaults.bool(
            forKey: "metrics_single_full_view")
    }
}

enum MetricsFormat {
    static func bytes(_ value: Double?) -> String {
        guard let value, value.isFinite else { return "—" }
        let binary = UserDefaults.standard.string(
            forKey: "metrics_storage_unit") == "binary"
        let base = binary ? 1024.0 : 1000.0
        let units = binary
            ? ["B", "KiB", "MiB", "GiB", "TiB"]
            : ["B", "KB", "MB", "GB", "TB"]
        var amount = max(value, 0)
        var index = 0
        while amount >= base && index < units.count - 1 {
            amount /= base
            index += 1
        }
        if index == 0 { return "\(Int(amount)) B" }
        return String(format: "%.1f %@", amount, units[index])
    }

    static func temperature(_ celsius: Double?) -> String? {
        guard let celsius else { return nil }
        if UserDefaults.standard.string(forKey: "metrics_temp_unit") == "F" {
            return String(format: "%.0f°F", celsius * 9 / 5 + 32)
        }
        return String(format: "%.0f°C", celsius)
    }
}

// Koleksi metrics terpusat: dipakai kartu, summary, urutan offline,
// Start Metrics on Launch, dan detail server. Pause saat app tidak
// aktif, lanjut lagi saat aktif bila koleksi sudah dimulai.
@MainActor
final class MetricsCollector: ObservableObject {
    static let shared = MetricsCollector()

    @Published private(set) var statsById: [String: Stats] = [:]
    @Published private(set) var errorsById: [String: String] = [:]
    @Published private(set) var latencyById: [String: Double] = [:]
    @Published private(set) var historyById: [String: [MetricsSample]] = [:]

    private var profiles: [HostProfile] = []
    private var started = false
    private var appActive = true
    private var loopTask: Task<Void, Never>?
    private var busyIds = Set<String>()

    private init() {}

    func configure(profiles: [HostProfile]) {
        // Enable Metrics per server; SSH + Backend API (.api lewat
        // /api/exec). Urutan mengikuti urutan server apa adanya.
        let eligible = profiles.filter {
            ($0.isSSH || $0.isApi) && $0.metricsEnabled
        }
        let changed = eligible.map(\.id) != self.profiles.map(\.id)
        self.profiles = eligible
        let ids = Set(eligible.map(\.id))
        statsById = statsById.filter { ids.contains($0.key) }
        errorsById = errorsById.filter { ids.contains($0.key) }
        latencyById = latencyById.filter { ids.contains($0.key) }
        historyById = historyById.filter { ids.contains($0.key) }
        if started && changed && appActive {
            Task { await refreshAll() }
            scheduleLoop()
        }
    }

    func start(profiles: [HostProfile]) {
        configure(profiles: profiles)
        guard !started else { return }
        started = true
        guard appActive else { return }
        Task { await refreshAll() }
        scheduleLoop()
    }

    func setAppActive(_ active: Bool) {
        appActive = active
        if active {
            if started {
                Task { await refreshAll() }
                scheduleLoop()
            }
        } else {
            loopTask?.cancel()
            loopTask = nil
        }
    }

    func settingsChanged() {
        if started && appActive { scheduleLoop() }
    }

    func refreshLatencies() {
        guard started else { return }
        for profile in profiles {
            Task { await measureLatency(profile) }
        }
    }

    func refreshAll() async {
        await withTaskGroup(of: Void.self) { group in
            for profile in profiles {
                group.addTask { @MainActor in
                    await self.refresh(profile)
                }
            }
        }
    }

    func refresh(_ profile: HostProfile) async {
        guard !busyIds.contains(profile.id) else { return }
        busyIds.insert(profile.id)
        defer { busyIds.remove(profile.id) }
        if MetricsSettingsStore.shared.showLatency {
            Task { await measureLatency(profile) }
        }
        do {
            let result = try await fetchStats(profile)
            let previousUptime = statsById[profile.id]?.uptimeSec
            statsById[profile.id] = result
            errorsById[profile.id] = nil
            if !result.osId.isEmpty {
                UserDefaults.standard.set(
                    result.osId, forKey: "osid_\(profile.id)")
            }
            // Uptime mundur = server restart: riwayat lama tidak
            // sebanding, mulai dari nol.
            var history = historyById[profile.id] ?? []
            if let previous = previousUptime,
               let current = result.uptimeSec, current < previous {
                history = []
            }
            history.append(MetricsSample(
                cpu: result.cpuBreakdown,
                memUsedPercent: result.mem,
                memBuffCachePercent: result.memBuffCachePercent,
                memFreePercent: result.memFreePercent,
                netDown: result.netDown, netUp: result.netUp,
                ioRead: result.ioRead, ioWrite: result.ioWrite))
            historyById[profile.id] = Array(history.suffix(60))
        } catch {
            errorsById[profile.id] = error.localizedDescription
        }
    }

    private func scheduleLoop() {
        loopTask?.cancel()
        let seconds = MetricsSettingsStore.shared.refreshSeconds
        guard started, appActive, seconds > 0 else { return }
        loopTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(seconds))
                guard !Task.isCancelled, let self, self.appActive else {
                    return
                }
                await self.refreshAll()
            }
        }
    }

    // Latency TCP nyata ke host:port SSH profile (bukan durasi fetch
    // yang mengandung sleep 1 detik untuk rate).
    private func measureLatency(_ profile: HostProfile) async {
        // Backend API tidak punya endpoint SSH untuk diukur.
        // Target jump sering IP privat di belakang bastion: latency
        // TCP langsung ke sana salah/kosong, jadi tidak diukur.
        if !profile.isSSH || profile.hasBastion {
            latencyById[profile.id] = nil
            return
        }
        let host = profile.host.trimmingCharacters(in: .whitespaces)
        guard !host.isEmpty, (1...65535).contains(profile.port),
              let port = NWEndpoint.Port(rawValue: UInt16(profile.port))
        else { return }
        let startedAt = Date()
        let ms: Double? = await withCheckedContinuation { continuation in
            let connection = NWConnection(
                host: NWEndpoint.Host(host), port: port, using: .tcp)
            var finished = false
            let finish: (Double?) -> Void = { value in
                guard !finished else { return }
                finished = true
                connection.cancel()
                continuation.resume(returning: value)
            }
            connection.stateUpdateHandler = { state in
                switch state {
                case .ready:
                    finish(Date().timeIntervalSince(startedAt) * 1000)
                case .failed, .cancelled:
                    finish(nil)
                default:
                    break
                }
            }
            connection.start(queue: .global(qos: .utility))
            DispatchQueue.global(qos: .utility)
                .asyncAfter(deadline: .now() + 3) { finish(nil) }
        }
        if let ms {
            latencyById[profile.id] = ms
        } else {
            latencyById[profile.id] = nil
        }
    }
}

struct MetricsSettingsView: View {
    @ObservedObject var settings = MetricsSettingsStore.shared

    var body: some View {
        Form {
            Section {
                Picker(selection: $settings.temperatureUnit) {
                    Text("°C").tag("C")
                    Text("°F").tag("F")
                } label: {
                    metricsSettingLabel("thermometer.medium", .orange,
                                        "Temperature Unit")
                }
                Picker(selection: $settings.storageUnit) {
                    Text("Decimal (1000)").tag("decimal")
                    Text("Binary (1024)").tag("binary")
                } label: {
                    metricsSettingLabel("internaldrive", .gray,
                                        "Storage Unit")
                }
                Picker(selection: $settings.refreshSeconds) {
                    Text("2s").tag(2)
                    Text("5s").tag(5)
                    Text("10s").tag(10)
                    Text("30s").tag(30)
                    Text("Mati").tag(0)
                } label: {
                    metricsSettingLabel("clock", .purple,
                                        "Auto Refresh Duration")
                }
                Toggle(isOn: $settings.showLatency) {
                    metricsSettingLabel("speedometer", MJRAccent.blue,
                                        "Show Latency")
                }
                Toggle(isOn: $settings.moveOfflineToBottom) {
                    metricsSettingLabel("arrow.down.to.line", .blue,
                                        "Move Offline Servers to Bottom")
                }
                Toggle(isOn: $settings.showSummaryCard) {
                    metricsSettingLabel("square.stack.3d.up", .gray,
                                        "Show Summary Card")
                }
            }
            Section {
                Toggle(isOn: $settings.startOnLaunch) {
                    metricsSettingLabel("power.circle", MJRAccent.green,
                                        "Start Metrics on Launch")
                }
            } footer: {
                Text("Collect metrics as soon as MJR Files opens, even "
                     + "before visiting the Metrics tab. Collection "
                     + "pauses while the app is in the background.")
            }
            Section {
                Toggle(isOn: $settings.openSingleServerFullView) {
                    metricsSettingLabel(
                        "arrow.up.left.and.arrow.down.right", .blue,
                        "Open Single Server in Full View")
                }
            } footer: {
                Text("When only one server is saved and its metrics are "
                     + "enabled, open its full metrics view automatically.")
            }
        }
        .navigationTitle("Metrics Settings")
    }

    private func metricsSettingLabel(_ icon: String, _ color: Color,
                                     _ title: String) -> some View {
        HStack(spacing: 12) {
            MJRIconTile(systemName: icon, accent: color, size: 36)
            Text(title)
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

// Sparkline dua seri garis (down/read hijau, up/write biru) dari
// riwayat collector; skala bersama supaya keduanya sebanding.
struct MetricsSparkline: View {
    let downHistory: [Double]
    let upHistory: [Double]

    var body: some View {
        GeometryReader { geo in
            ZStack {
                linePath(downHistory, size: geo.size)
                    .stroke(Color.green,
                            style: StrokeStyle(lineWidth: 1.5,
                                               lineCap: .round,
                                               lineJoin: .round))
                linePath(upHistory, size: geo.size)
                    .stroke(Color.blue,
                            style: StrokeStyle(lineWidth: 1.5,
                                               lineCap: .round,
                                               lineJoin: .round))
            }
        }
    }

    private var scaleMax: Double {
        max(downHistory.max() ?? 0, upHistory.max() ?? 0, 1)
    }

    private func linePath(_ values: [Double], size: CGSize) -> Path {
        var path = Path()
        guard size.width > 0, size.height > 0 else { return path }
        let usable = values.isEmpty ? [0.0] : values
        let points: [CGPoint] = usable.enumerated().map { index, value in
            let x = usable.count > 1
                ? size.width * CGFloat(index) / CGFloat(usable.count - 1)
                : size.width / 2
            let fraction = min(max(value / scaleMax, 0), 1)
            let y = size.height - 1
                - CGFloat(fraction) * max(size.height - 2, 0)
            return CGPoint(x: x, y: y)
        }
        if points.count == 1 {
            path.move(to: CGPoint(x: 0, y: points[0].y))
            path.addLine(to: CGPoint(x: size.width, y: points[0].y))
            return path
        }
        path.move(to: points[0])
        for point in points.dropFirst() { path.addLine(to: point) }
        return path
    }
}

struct RateBox: View {
    let title: String
    let down: Double?
    let up: Double?
    let downHistory: [Double]
    let upHistory: [Double]
    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
            HStack(alignment: .center, spacing: 6) {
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
                MetricsSparkline(downHistory: downHistory,
                                 upHistory: upHistory)
                    .frame(minWidth: 36, maxWidth: .infinity)
                    .frame(height: 26)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.primary.opacity(0.05),
                    in: RoundedRectangle(cornerRadius: 14))
    }
}

struct MetricsView: View {
    @EnvironmentObject var store: Store
    @ObservedObject var collector = MetricsCollector.shared
    @ObservedObject var settings = MetricsSettingsStore.shared
    @State var selected: HostProfile?
    @State var selectedGroupId: String?   // nil = ALL

    // Server yang ikut metrics: SSH + Backend API, Enable Metrics
    // per server; urutan mengikuti urutan server, offline di bawah
    // bila setting-nya nyala.
    var allServers: [HostProfile] {
        let eligible = store.profiles.filter {
            ($0.isSSH || $0.isApi) && $0.metricsEnabled
        }
        guard settings.moveOfflineToBottom else { return eligible }
        return eligible.sorted { a, b in
            let aOffline = collector.errorsById[a.id] != nil
            let bOffline = collector.errorsById[b.id] != nil
            if aOffline != bOffline { return !aOffline }
            return false
        }
    }

    var servers: [HostProfile] {
        guard let selectedGroupId else { return allServers }
        return allServers.filter { $0.groupId == selectedGroupId }
    }

    var body: some View {
        NavigationStack {
            Group {
                if store.profiles.filter({ $0.isSSH || $0.isApi }).isEmpty {
                    EmptyAccountsView(title: "Belum ada server")
                } else if allServers.isEmpty {
                    MJREmptyState(
                        title: "Metrics dimatikan",
                        systemName: "cpu",
                        accent: MJRAccent.blue,
                        message: "Enable Metrics mati untuk "
                            + "semua server. Nyalakan di menu Server "
                            + "→ edit server → Advanced.")
                } else if settings.openSingleServerFullView,
                          allServers.count == 1, let only = allServers.first {
                    MetricDetailView(profile: only)
                } else {
                    VStack(spacing: 0) {
                        groupChips
                        serverList
                    }
                }
            }
            .navigationTitle("Metrics")
            .navigationDestination(item: $selected) { profile in
                MetricDetailView(profile: profile)
            }
        }
        .task { collector.start(profiles: store.profiles) }
        .onChange(of: store.profiles) { _, profiles in
            collector.configure(profiles: profiles)
        }
        .onChange(of: store.groups) { _, groups in
            if let selectedGroupId,
               !groups.contains(where: { $0.id == selectedGroupId }) {
                self.selectedGroupId = nil
            }
        }
    }

    var groupChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                chip(title: "ALL", selected: selectedGroupId == nil) {
                    selectedGroupId = nil
                }
                ForEach(store.groups) { group in
                    chip(title: group.name,
                         selected: selectedGroupId == group.id) {
                        selectedGroupId = group.id
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
        }
    }

    func chip(title: String, selected: Bool,
              action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                MJRPlainIcon(
                    systemName: title == "ALL"
                        ? "square.grid.2x2" : "square.stack.3d.up",
                    accent: title == "ALL" ? MJRAccent.gray
                        : MJRAccent.indigo,
                    size: 13)
                Text(title)
            }
            .font(.subheadline.weight(selected ? .semibold : .regular))
            .padding(.horizontal, 14)
            .padding(.vertical, 7)
            .background(selected ? Color.primary.opacity(0.12)
                                 : Color.primary.opacity(0.07),
                        in: Capsule())
            .overlay(Capsule().stroke(
                Color.primary.opacity(selected ? 0.45 : 0.12),
                lineWidth: 1))
            .foregroundStyle(Color.primary)
        }
        .buttonStyle(.plain)
    }

    var serverList: some View {
        List {
            if settings.showSummaryCard {
                MetricsSummaryCard(servers: servers)
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(
                        top: 5, leading: 12, bottom: 5,
                        trailing: 12))
            }
            if servers.isEmpty {
                MJREmptyState(
                    title: "Tidak ada server",
                    systemName: "cpu",
                    accent: MJRAccent.blue,
                    message: "Tidak ada server metrics di group ini.")
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
            }
            ForEach(servers) { profile in
                MetricCard(profile: profile)
                    .contentShape(Rectangle())
                    .onTapGesture { selected = profile }
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(
                        top: 5, leading: 12, bottom: 5,
                        trailing: 12))
            }
        }
        .listStyle(.plain)
        .refreshable { await collector.refreshAll() }
    }
}

struct MetricsSummaryCard: View {
    let servers: [HostProfile]
    @ObservedObject var collector = MetricsCollector.shared

    var online: Int {
        servers.filter {
            collector.statsById[$0.id] != nil
                && collector.errorsById[$0.id] == nil
        }.count
    }
    var offline: Int {
        servers.filter { collector.errorsById[$0.id] != nil }.count
    }

    func average(_ keyPath: KeyPath<Stats, Double?>) -> Double? {
        let values = servers.compactMap {
            collector.statsById[$0.id]?[keyPath: keyPath]
        }
        guard !values.isEmpty else { return nil }
        return values.reduce(0, +) / Double(values.count)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                MJRPlainIcon(systemName: "chart.bar",
                             accent: MJRAccent.blue, size: 17)
                Text("Summary").font(.headline)
                Spacer()
                MJRPlainIcon(systemName: "server.rack",
                             accent: MJRAccent.green, size: 13)
                Text("\(online) online · \(offline) offline")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            HStack(spacing: 8) {
                summaryItem("CPU", average(\.cpu))
                summaryItem("Memory", average(\.mem))
                summaryItem("Disk", average(\.disk))
            }
        }
        .padding(12)
        .background(Color.primary.opacity(0.05),
                    in: RoundedRectangle(cornerRadius: 20))
        .overlay(RoundedRectangle(cornerRadius: 20)
            .stroke(Color.primary.opacity(0.08)))
    }

    private func summaryItem(_ label: String, _ value: Double?) -> some View {
        VStack(spacing: 3) {
            MJRPlainIcon(
                systemName: label == "CPU" ? "cpu"
                    : label == "Memory" ? "memorychip"
                        : "internaldrive",
                accent: label == "CPU" ? MJRAccent.blue
                    : label == "Memory" ? MJRAccent.green
                        : MJRAccent.orange,
                size: 15)
            Text(label).font(.caption2).foregroundStyle(.secondary)
            Text(value.map { "\(Int($0))%" } ?? "—")
                .font(.headline)
                .foregroundStyle(ringColor(value))
            Text("rata-rata").font(.caption2).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
        .background(Color.primary.opacity(0.04),
                    in: RoundedRectangle(cornerRadius: 14))
    }
}

struct MetricCard: View {
    let profile: HostProfile
    @ObservedObject var collector = MetricsCollector.shared
    @ObservedObject var settings = MetricsSettingsStore.shared

    var stats: Stats? { collector.statsById[profile.id] }
    var error: String? { collector.errorsById[profile.id] }
    var history: [MetricsSample] {
        collector.historyById[profile.id] ?? []
    }
    var osId: String {
        if let osId = stats?.osId, !osId.isEmpty { return osId }
        return UserDefaults.standard.string(forKey: "osid_\(profile.id)")
            ?? ""
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            // Seluruh kartu (termasuk area Uptime) bisa diketuk:
            // onTapGesture di MetricsView menutupi kartu ini.
            HStack(spacing: 10) {
                OSLogoView(osId: osId)
                VStack(alignment: .leading, spacing: 2) {
                    Text(profile.name).font(.headline).lineLimit(1)
                    HStack(spacing: 5) {
                        Circle()
                            .fill(error != nil ? Color.red
                                  : stats == nil ? Color.orange : Color.green)
                            .frame(width: 7, height: 7)
                        Text(stats?.os ?? profile.detail)
                            .font(.caption).foregroundStyle(.secondary)
                            .lineLimit(1)
                        if settings.showLatency, profile.isSSH {
                            MJRPlainIcon(systemName: "speedometer",
                                         accent: MJRAccent.cyan,
                                         size: 11)
                            Text(collector.latencyById[profile.id]
                                 .map { "· \(Int($0.rounded())) ms" }
                                 ?? "· — ms")
                                .font(.caption.monospaced())
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        if let temp = MetricsFormat.temperature(stats?.tempC) {
                            MJRPlainIcon(systemName: "thermometer",
                                         accent: MJRAccent.red,
                                         size: 11)
                            Text("· \(temp)")
                                .font(.caption.monospaced())
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 1) {
                    HStack(spacing: 3) {
                        MJRPlainIcon(systemName: "clock",
                                     accent: MJRAccent.cyan, size: 10)
                        Text("Uptime").font(.caption2)
                    }
                        .foregroundStyle(.secondary)
                    Text(stats?.uptimeDurationText ?? "—")
                        .font(.caption.monospaced())
                        .foregroundStyle(.secondary)
                        .lineLimit(1).minimumScaleFactor(0.8)
                }
                Image(systemName: "chevron.right")
                    .font(.caption.bold())
                    .foregroundStyle(.tertiary)
            }
            .renameAccount(profile)

            HStack(alignment: .top, spacing: 8) {
                RingView(label: "CPU", value: stats?.cpu,
                         sub: "\(stats?.cores ?? "-") Cores")
                RingView(label: "Memory", value: stats?.mem,
                         sub: stats?.memTotalBytes.map {
                             MetricsFormat.bytes($0)
                         } ?? stats?.memTotal ?? "-")
                RingView(label: "Disk", value: stats?.disk,
                         sub: stats?.diskTotalBytes.map {
                             MetricsFormat.bytes($0)
                         } ?? stats?.diskTotal ?? "-")
                VStack(spacing: 8) {
                    RateBox(title: "Network", down: stats?.netDown,
                            up: stats?.netUp,
                            downHistory: history.map { $0.netDown ?? 0 },
                            upHistory: history.map { $0.netUp ?? 0 })
                    RateBox(title: "I/O", down: stats?.ioRead,
                            up: stats?.ioWrite,
                            downHistory: history.map { $0.ioRead ?? 0 },
                            upHistory: history.map { $0.ioWrite ?? 0 })
                }
                .frame(minWidth: 118, maxWidth: .infinity)
            }

            if let error {
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle")
                        .foregroundStyle(.red)
                    Text(error).font(.caption).foregroundStyle(.red)
                        .lineLimit(2)
                    Spacer()
                    Button {
                        Task { await collector.refresh(profile) }
                    } label: {
                        Label("Retry", systemImage: "arrow.clockwise")
                    }
                    .font(.caption.bold())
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
    var noEngine = false
}

// Ringkasan container sesuai Container Type profile. Format
// `podman info` beda dari docker, jadi keduanya memakai perintah
// yang bentuknya sama dan nyata: version --format, ps -q/-aq,
// images -q (dihitung barisnya), nproc, free. Daemon/engine yang
// tidak menjawab `info` dilaporkan noEngine, bukan angka nol palsu.
func fetchContainerSummary(_ profile: HostProfile) async throws -> ContainerSummary {
    let engine = profile.resolvedContainerType
    let versionFormat = engine == "podman"
        ? "{{.Client.Version}}" : "{{.Server.Version}}"
    let script = "command -v \(engine) >/dev/null 2>&1 "
        + "|| { echo NOENGINE; exit 0; }; "
        + "\(engine) info >/dev/null 2>&1 "
        + "|| { echo NOENGINE; exit 0; }; "
        + "echo \"VERSION=$(\(engine) version --format "
        + "'\(versionFormat)' 2>/dev/null "
        + "|| \(engine) --version | awk '{print $3}' | tr -d ,)\"; "
        + "echo \"RUNNING=$(\(engine) ps -q 2>/dev/null | wc -l)\"; "
        + "echo \"TOTAL=$(\(engine) ps -aq 2>/dev/null | wc -l)\"; "
        + "echo \"IMAGES=$(\(engine) images -q 2>/dev/null | wc -l)\"; "
        + "echo \"CPUS=$(nproc 2>/dev/null)\"; "
        + "echo \"MEMBYTES=$(free -b 2>/dev/null "
        + "| awk '/^Mem:/{print $2}')\""
    let out = try await Remote(profile: profile).run(script)
    var summary = ContainerSummary()
    if out.contains("NOENGINE") {
        summary.noEngine = true
        return summary
    }
    for line in out.split(separator: "\n") {
        let parts = line.split(separator: "=", maxSplits: 1)
        guard parts.count == 2 else { continue }
        let value = String(parts[1])
            .trimmingCharacters(in: .whitespaces)
        switch parts[0] {
        case "VERSION": if !value.isEmpty { summary.version = value }
        case "RUNNING": summary.running = Int(value)
        case "TOTAL": summary.total = Int(value)
        case "IMAGES": summary.images = Int(value)
        case "CPUS": summary.cpus = Int(value)
        case "MEMBYTES":
            if let bytes = Double(value) {
                summary.memGB = bytes / 1_073_741_824
            }
        default: break
        }
    }
    if let total = summary.total, let running = summary.running {
        summary.stopped = max(0, total - running)
    }
    return summary
}

struct ContainerView: View {
    @EnvironmentObject var store: Store

    var servers: [HostProfile] {
        // Enable Container per server; urutan = urutan server.
        store.profiles.filter { $0.isSSH && $0.containerEnabled }
    }

    var body: some View {
        NavigationStack {
            Group {
                if store.profiles.filter({ $0.isSSH }).isEmpty {
                    EmptyAccountsView(title: "Belum ada server")
                } else if servers.isEmpty {
                    MJREmptyState(
                        title: "Container dimatikan",
                        systemName: "cube",
                        accent: MJRAccent.indigo,
                        message: "Enable Container mati untuk "
                            + "semua server. Nyalakan di menu Server "
                            + "→ edit server → Advanced.")
                } else {
                    List(servers) { profile in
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
        return summary.noEngine
            ? "No \(profile.containerTypeLabel)" : "Connected"
    }
    var statusColor: Color {
        if error != nil { return .red }
        guard let summary else { return .orange }
        return summary.noEngine ? .orange : .green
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
                        Text("· \(profile.containerTypeLabel)")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                Spacer()
                MJRPlainIcon(systemName: "shippingbox",
                             accent: MJRAccent.indigo, size: 20)
                Text(summary?.version ?? "—")
                    .font(.caption.monospaced()).foregroundStyle(.secondary)
            }

            HStack(spacing: 8) {
                countBox(icon: "play.fill", label: "Running",
                         value: summary?.running, color: .green)
                countBox(icon: "stop.fill", label: "Stopped",
                         value: summary?.stopped, color: .secondary)
                countBox(icon: "cube", label: "Total",
                         value: summary?.total, color: MJRAccent.indigo)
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
                HStack(spacing: 6) {
                    MJRPlainIcon(
                        systemName: "exclamationmark.triangle",
                        accent: MJRAccent.red, size: 13)
                    Text(error).font(.caption)
                        .foregroundStyle(.red).lineLimit(2)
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
                MJRPlainIcon(systemName: icon, accent: color, size: 14)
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
            MJRPlainIcon(
                systemName: icon,
                accent: icon == "cpu" ? MJRAccent.blue
                    : icon == "memorychip" ? MJRAccent.green
                        : MJRAccent.indigo,
                size: 14)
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
                Section {
                    LabeledContent {
                        Text(stats.os)
                    } label: {
                        Label("OS", systemImage: "info.circle")
                    }
                    LabeledContent {
                        Text(stats.uptimeText)
                    } label: {
                        Label("Uptime",
                              systemImage: "clock.arrow.circlepath")
                    }
                    LabeledContent {
                        Text(stats.cpu.map { "\(Int($0))%" } ?? "-")
                    } label: {
                        Label("CPU", systemImage: "cpu")
                    }
                    LabeledContent {
                        Text(stats.mem.map { "\(Int($0))%" } ?? "-")
                    } label: {
                        Label("Memory", systemImage: "memorychip")
                    }
                    LabeledContent {
                        Text(stats.disk.map { "\(Int($0))%" } ?? "-")
                    } label: {
                        Label("Disk /", systemImage: "internaldrive")
                    }
                } header: {
                    MJRSectionHeader(title: profile.name,
                                     systemName: "server.rack",
                                     accent: MJRAccent.green)
                }
            }
            if let error { Text(error).foregroundStyle(.red) }
            Section {
                ForEach(services, id: \.self) { service in
                    serviceRow(service)
                }
            } header: {
                MJRSectionHeader(title: "Service systemd",
                                 systemName: "gearshape",
                                 accent: MJRAccent.green)
            }
            Section {
                if containers.isEmpty {
                    Label("Tidak ada container atau "
                          + profile.containerTypeLabel
                          + " tidak terpasang.",
                          systemImage: "cube")
                        .foregroundStyle(.secondary)
                }
                ForEach(containers, id: \.self) { line in
                    containerRow(line)
                }
            } header: {
                MJRSectionHeader(
                    title: "Container \(profile.containerTypeLabel)",
                    systemName: "cube",
                    accent: MJRAccent.indigo)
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

    @ViewBuilder
    func serviceRow(_ service: String) -> some View {
        HStack(spacing: 10) {
            MJRPlainIcon(systemName: "gearshape",
                         accent: MJRAccent.green, size: 18)
            Text(service)
            Spacer()
            Menu {
                Button {
                    confirm = ("Restart \(service)?",
                               "systemctl restart \(service)")
                } label: {
                    Label("Restart",
                          systemImage: "arrow.clockwise")
                }
                Button(role: .destructive) {
                    confirm = ("Stop \(service)?",
                               "systemctl stop \(service)")
                } label: {
                    Label("Stop",
                          systemImage: "stop.circle")
                }
                Button {
                    confirm = ("Log \(service)",
                               "journalctl -u \(service) -n 40 --no-pager")
                } label: {
                    Label("Log", systemImage: "doc.text")
                }
            } label: {
                Image(systemName: "ellipsis.circle")
            }
            .accessibilityLabel("Menu service \(service)")
        }
    }

    @ViewBuilder
    func containerRow(_ line: String) -> some View {
        let name = line.split(separator: "|").first.map(String.init) ?? line
        HStack(spacing: 10) {
            MJRPlainIcon(systemName: "shippingbox",
                         accent: MJRAccent.indigo,
                         size: 18)
            Text(line).font(.caption)
            Spacer()
            Menu {
                Button {
                    confirm = ("Restart \(name)?", "\(profile.resolvedContainerType) restart \(name)")
                } label: {
                    Label("Restart",
                          systemImage: "arrow.clockwise")
                }
                Button(role: .destructive) {
                    confirm = ("Stop \(name)?", "\(profile.resolvedContainerType) stop \(name)")
                } label: {
                    Label("Stop",
                          systemImage: "stop.circle")
                }
                Button {
                    confirm = ("Start \(name)?", "\(profile.resolvedContainerType) start \(name)")
                } label: {
                    Label("Start",
                          systemImage: "play.circle")
                }
            } label: {
                Image(systemName: "ellipsis.circle")
            }
            .accessibilityLabel("Menu container \(name)")
        }
    }

    func load() {
        Task.detached {
            do {
                let remote = Remote(profile: profile)
                let result = try await fetchStats(profile)
                let svc = try await remote.run(
                    "systemctl list-units --type=service --state=running "
                    + "--no-legend --plain | awk '{print $1}' | head -60")
                let engine = profile.resolvedContainerType
                let listed = (try? await remote.run(
                    "\(engine) ps -a --format '{{.Names}}|{{.Status}}' "
                    + "| head -40")) ?? ""
                await MainActor.run {
                    stats = result
                    services = svc.split(separator: "\n").map(String.init)
                    containers = listed.split(separator: "\n").map(String.init)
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
    @ObservedObject var updates = UpdateManager.shared
    // true bila didorong dari menu More (sudah di dalam
    // NavigationStack More), false bila jadi tab teratas.
    var embedded = false

    var body: some View {
        if embedded {
            content
        } else {
            NavigationStack { content }
        }
    }

    private var content: some View {
        List {
            Section {
                NavigationLink {
                    List(quickCommands, id: \.0) { item in
                        HStack(spacing: 12) {
                            MJRIconTile(
                                systemName: quickCommandIcon(item.0).0,
                                accent: quickCommandIcon(item.0).1,
                                size: 36)
                            VStack(alignment: .leading) {
                                Text(item.0)
                                Text(item.1)
                                    .font(.caption.monospaced())
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                        }
                    }
                    .navigationTitle("Terminal Settings")
                } label: {
                    settingRow("terminal", MJRAccent.darkGreen, "Terminal Settings",
                               "\(quickCommands.count) perintah siap pakai")
                }
                NavigationLink {
                    List(store.profiles) {
                        ProfileRow(profile: $0).renameAccount($0)
                    }
                    .navigationTitle("SFTP Settings")
                } label: {
                    settingRow("folder", MJRAccent.orange, "SFTP Settings",
                               "\(store.profiles.count) akun tersimpan")
                }
                NavigationLink {
                    MetricsSettingsView()
                } label: {
                    settingRow("chart.bar", MJRAccent.blue, "Metrics Settings",
                               "Unit, refresh, latency, summary")
                }
                NavigationLink {
                    TabMenuOrderView()
                } label: {
                    settingRow("list.bullet", MJRAccent.blue,
                               "Tab Menu Order",
                               "4 teratas tampil di tab bar")
                }
                NavigationLink {
                    List {
                        ForEach(store.profiles.filter {
                            !HostKeyPinValidator.storedFingerprint($0).isEmpty
                        }) { profile in
                            HStack(spacing: 12) {
                                MJRIconTile(
                                    systemName: "touchid",
                                    accent: MJRAccent.orange,
                                    size: 36)
                                VStack(alignment: .leading) {
                                    Text(profile.name)
                                    Text(HostKeyPinValidator
                                        .storedFingerprint(profile))
                                        .font(.caption.monospaced())
                                        .lineLimit(1)
                                }
                            }
                        }
                        .onDelete { offsets in
                            let pinned = store.profiles.filter {
                                !HostKeyPinValidator
                                    .storedFingerprint($0).isEmpty
                            }
                            for offset in offsets {
                                HostKeyPinValidator.clearPin(pinned[offset])
                            }
                        }
                    }
                    .navigationTitle("Known Hosts")
                } label: {
                    settingRow("touchid", MJRAccent.orange, "Known Hosts",
                               "Fingerprint SSH")
                }
            }
            Section(header: MJRSectionHeader(title: "Background", systemName: "speaker.wave.2", accent: MJRAccent.blue)) {
                BackgroundKeepAliveToggleView()
            }
            Section(header: MJRSectionHeader(title: "App", systemName: "info.circle", accent: MJRAccent.gray)) {
                NavigationLink {
                    Form {
                        Picker("Color Scheme", selection: $store.theme) {
                            Text("Sistem").tag("system")
                            Text("Terang").tag("light")
                            Text("Gelap").tag("dark")
                        }
                        .pickerStyle(.segmented)
                        .onChange(of: store.theme) {
                            UserDefaults.standard.set(store.theme,
                                                      forKey: "theme")
                        }
                    }
                    .navigationTitle("Color Scheme")
                } label: {
                    settingRow("paintpalette", MJRAccent.blue,
                               "Color Scheme", "Sistem iOS, terang, gelap")
                }
                NavigationLink {
                    LegendView()
                } label: {
                    settingRow("checkmark.shield", MJRAccent.purple, "Legenda keamanan edit",
                               "Hijau, kuning, merah")
                }
                NavigationLink {
                    List(store.bookmarks) { bookmark in
                        HStack(spacing: 12) {
                            MJRFileIconView(
                                name: bookmark.name,
                                isDir: bookmark.isDir, size: 36)
                            VStack(alignment: .leading) {
                                Text(bookmark.name)
                                Text(bookmark.path).font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                        }
                    }
                    .navigationTitle("Bookmark")
                } label: {
                    settingRow("bookmark", MJRAccent.yellow, "Bookmark", "Semua akun")
                }
                NavigationLink {
                    UpdateView()
                } label: {
                    HStack(spacing: 12) {
                        settingRow(
                            "arrow.down.circle", MJRAccent.blue, "Pembaruan",
                            updates.hasUpdate
                                ? "Versi baru \(updates.release?.tag ?? "") tersedia"
                                : "Cek rilis terbaru dari GitHub")
                        Spacer()
                        if updates.hasUpdate {
                            Circle().fill(.red)
                                .frame(width: 10, height: 10)
                        }
                    }
                }
                NavigationLink {
                    VStack(spacing: 14) {
                        Image("MJRLogo")
                            .resizable()
                            .frame(width: 96, height: 96)
                            .clipShape(RoundedRectangle(
                                cornerRadius: 22))
                            .accessibilityHidden(true)
                        Text("MJR Files").font(.title2.bold())
                        Text("File manager, terminal, dan dashboard "
                             + "VPS native. Backend API pairing, "
                             + "SFTP/SSH, FTP/FTPS, panel hosting, "
                             + "dan AI Chat dalam satu app.")
                            .multilineTextAlignment(.center)
                            .foregroundStyle(.secondary)
                        Text("Versi 0.3.70")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Text("Mode Alpine memakai core emulator "
                             + "iSH (GPLv3, sebagian kontribusi "
                             + "juga GPLv2, + LICENSE.IOS) commit "
                             + "35bf43d dan Alpine Linux 3.19.1 "
                             + "i386. Source: "
                             + "github.com/ish-app/ish/tree/"
                             + "35bf43d137364ebbbc155be7d1d7aa980b"
                             + "49333d — atribusi lengkap di "
                             + "THIRD_PARTY_NOTICES.md repo MJR "
                             + "Files.")
                            .font(.caption2)
                            .multilineTextAlignment(.center)
                            .foregroundStyle(.secondary)
                        Spacer()
                    }
                    .padding()
                    .navigationTitle("MJR Files")
                } label: {
                    HStack(spacing: 12) {
                        MJRIconTile(systemName: "info.circle",
                                    accent: MJRAccent.gray,
                                    size: 36)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("MJR Files")
                            Text("File manager + terminal + VPS")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
        .navigationTitle("Setting")
    }

    func settingRow(_ icon: String, _ color: Color,
                    _ title: String, _ subtitle: String) -> some View {
        // Tile squircle gradien NeoServer (color = warna tile).
        MJRMenuRow(systemName: icon, accent: color,
                   title: title, subtitle: subtitle)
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

// MARK: - save_script AI ke menu Script
//
// Menyimpan langsung ke daftar Script (UserDefaults scripts_v1,
// sumber yang sama dengan ScriptLibraryView), TIDAK auto-run.
// Nama duplikat default diberi suffix (2) — script lama hanya
// ditimpa bila updateExisting eksplisit true (approval tool
// menampilkan "timpa script lama"). Python mengikuti konvensi
// grup Python + heredoc (tidak dobel), Timpa menyimpan .md
// sebagai file script dengan target dari komentar target bila
// ada, shell apa adanya termasuk shebang.
func loadSavedScripts() -> [SavedScript] {
    guard let data = UserDefaults.standard.data(
            forKey: "scripts_v1"),
          let decoded = try? JSONDecoder().decode(
            [SavedScript].self, from: data)
    else { return [] }
    return decoded
}

func persistSavedScripts(_ scripts: [SavedScript]) {
    if let data = try? JSONEncoder().encode(scripts) {
        UserDefaults.standard.set(data, forKey: "scripts_v1")
    }
}

func aiSaveScriptToLibrary(name rawName: String, code: String,
                           group rawGroup: String, kind: String,
                           updateExisting: Bool) throws
    -> SavedScript {
    let name = rawName.trimmingCharacters(
        in: .whitespacesAndNewlines)
    guard !name.isEmpty else {
        throw RemoteError.message("Nama script kosong.")
    }
    guard !code.trimmingCharacters(
        in: .whitespacesAndNewlines).isEmpty else {
        throw RemoteError.message("Kode script kosong.")
    }
    guard Data(code.utf8).count <= 2_000_000 else {
        throw RemoteError.message(
            "Kode script melebihi batas 2 MB.")
    }
    var scripts = loadSavedScripts()
    let group = rawGroup.trimmingCharacters(in: .whitespaces)
    var script: SavedScript
    switch kind.lowercased() {
    case "python":
        script = SavedScript(
            name: name, code: wrapPythonScript(code),
            group: group.isEmpty ? "Python" : group)
    case "timpa", "md", "markdown":
        let fileName = name.lowercased().hasSuffix(".md")
            ? name : name + ".md"
        let parsed = parseScriptImport(fileName: fileName,
                                       text: code)
        script = SavedScript(
            name: name, code: "",
            group: group.isEmpty ? "VM" : group,
            fileName: fileName,
            targetPath: parsed.targetPath,
            fileContent: parsed.fileContent)
    default:
        script = SavedScript(
            name: name, code: code,
            group: group.isEmpty ? "VM" : group)
    }
    if updateExisting,
       let index = scripts.firstIndex(
        where: { $0.name == name }) {
        script.id = scripts[index].id
        scripts[index] = script
    } else {
        script.name = uniqueScriptName(
            name, existing: Set(scripts.map(\.name)))
        scripts.append(script)
    }
    persistSavedScripts(scripts)
    return script
}

func wrapPythonScript(_ text: String) -> String {
    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
    if trimmed.hasPrefix("python3 - <<'") { return text }
    let lines = text.components(separatedBy: "\n")
    var delimiter = "PYEOF"
    while lines.contains(delimiter) { delimiter = "MJR" + delimiter }
    let body = text.hasSuffix("\n") ? text : text + "\n"
    return "python3 - <<'\(delimiter)'\n" + body + delimiter
}


// MARK: - Impor script dari Files (daftar + editor, logika sama)

// Batas ukuran per file impor script; di atas ini ditolak per file
// dengan nama + alasannya, file lain dalam batch tetap jalan.
let scriptImportMaxBytes = 2_000_000
let scriptImportExtensions: Set<String> = [
    "sh", "bash", "zsh", "py", "md", "txt"
]

enum ScriptImportKind {
    case shell
    case python
    case markdown
}

struct ParsedScriptImport {
    let fileName: String
    let kind: ScriptImportKind
    let suggestedName: String
    let group: String
    // Code siap Run (shell apa adanya / Python terbungkus heredoc);
    // kosong untuk .md Timpa yang isinya di fileContent.
    let code: String
    let fileContent: String
    // Hanya .md: komentar target menang, tebakan model_refusal
    // cadangan, selain itu kosong (editor mencari di server).
    let targetPath: String
    let hasCommentTarget: Bool
}

enum ScriptImportReadResult {
    case success(ParsedScriptImport)
    // Pesan lengkap "namafile: alasan" untuk laporan per file.
    case failure(String)
}

// ".bashrc" = tanpa ekstensi, bukan ekstensi "bashrc".
func scriptImportExtension(_ name: String) -> String {
    if name.hasPrefix("."),
       !name.dropFirst().contains(".") {
        return ""
    }
    return (name as NSString).pathExtension.lowercased()
}

func scriptImportBaseName(_ name: String) -> String {
    guard !scriptImportExtension(name).isEmpty else { return name }
    let base = (name as NSString).deletingPathExtension
    return base.isEmpty ? name : base
}

// Shebang baris pertama: python -> Python, shell lazim -> shell.
// Selain itu nil (pemanggil memakai shell sebagai bawaan).
func scriptImportShebangKind(_ text: String) -> ScriptImportKind? {
    guard let firstLine = text.split(
        separator: "\n", maxSplits: 1,
        omittingEmptySubsequences: false).first,
        firstLine.hasPrefix("#!")
    else { return nil }
    let line = firstLine.lowercased()
    if line.contains("python") { return .python }
    let shells = ["bash", "zsh", "dash", "ash", "ksh", "fish",
                  "/sh", " sh"]
    if shells.contains(where: { line.contains($0) }) {
        return .shell
    }
    return nil
}

// Klasifikasi satu file teks yang sudah terbaca. Ekstensi menang
// atas shebang (.py/.md/.sh/.bash/.zsh); .txt dan tanpa ekstensi
// mengikuti shebang, selain itu shell. Isi shell/Python dinormalkan
// CRLF -> LF dan BOM dibuang (keduanya merusak shebang di server);
// isi .md Timpa dipertahankan apa adanya selain BOM.
func parseScriptImport(fileName: String,
                       text rawText: String) -> ParsedScriptImport {
    var text = rawText
    if text.hasPrefix("\u{FEFF}") { text.removeFirst() }
    let ext = scriptImportExtension(fileName)
    let kind: ScriptImportKind
    switch ext {
    case "md":
        kind = .markdown
    case "py":
        kind = .python
    case "sh", "bash", "zsh":
        kind = .shell
    default:
        kind = scriptImportShebangKind(text) ?? .shell
    }
    let codeText = text
        .replacingOccurrences(of: "\r\n", with: "\n")
        .replacingOccurrences(of: "\r", with: "\n")
    switch kind {
    case .markdown:
        let commentTarget = parseMdTargetComment(text)
        let guess = fileName.contains("model_refusal")
            ? "/opt/hatch-private/prompts/hatch-safety/crates/hatch-safety/prompts/model_refusal_response.md"
            : ""
        return ParsedScriptImport(
            fileName: fileName, kind: kind,
            suggestedName: "Timpa \(fileName)", group: "VM",
            code: "", fileContent: text,
            targetPath: commentTarget ?? guess,
            hasCommentTarget: commentTarget != nil)
    case .python:
        return ParsedScriptImport(
            fileName: fileName, kind: kind,
            suggestedName: scriptImportBaseName(fileName),
            group: "Python",
            code: wrapPythonScript(codeText), fileContent: "",
            targetPath: "", hasCommentTarget: false)
    case .shell:
        return ParsedScriptImport(
            fileName: fileName, kind: kind,
            suggestedName: scriptImportBaseName(fileName),
            group: "VM", code: codeText, fileContent: "",
            targetPath: "", hasCommentTarget: false)
    }
}

// Nama duplikat (daftar lama maupun sesama batch) diberi " (2)" dst.
func uniqueScriptName(_ base: String,
                      existing: Set<String>) -> String {
    let trimmed = base.trimmingCharacters(in: .whitespaces)
    let name = trimmed.isEmpty ? "Script" : trimmed
    if !existing.contains(name) { return name }
    var suffix = 2
    while existing.contains("\(name) (\(suffix))") {
        suffix += 1
    }
    return "\(name) (\(suffix))"
}

// Baca + validasi satu file pilihan Files. Security-scoped resource
// dibuka/ditutup di sini (picker asCopy memberi salinan, tapi URL
// dari sumber lain tetap aman); ukuran dicek sebelum dibaca penuh,
// binary (byte NUL) dan non-UTF8 ditolak, tidak pernah crash.
func readScriptImport(_ url: URL) -> ScriptImportReadResult {
    let name = url.lastPathComponent
    let ext = scriptImportExtension(name)
    if !ext.isEmpty, !scriptImportExtensions.contains(ext) {
        return .failure(
            "\(name): ekstensi .\(ext) tidak didukung "
            + "(pakai .sh/.bash/.zsh/.py/.md/.txt "
            + "atau file teks tanpa ekstensi)")
    }
    let scoped = url.startAccessingSecurityScopedResource()
    defer {
        if scoped { url.stopAccessingSecurityScopedResource() }
    }
    if let size = (try? url.resourceValues(
        forKeys: [.fileSizeKey]))?.fileSize,
        size > scriptImportMaxBytes {
        return .failure(
            "\(name): \(size) byte melebihi batas 2 MB per file")
    }
    let data: Data
    do {
        data = try Data(contentsOf: url)
    } catch {
        return .failure(
            "\(name): gagal dibaca "
            + "(\(error.localizedDescription))")
    }
    if data.count > scriptImportMaxBytes {
        return .failure(
            "\(name): \(data.count) byte melebihi batas "
            + "2 MB per file")
    }
    if data.contains(0) {
        return .failure(
            "\(name): file binary, bukan teks script")
    }
    guard let text = String(data: data, encoding: .utf8) else {
        return .failure(
            "\(name): bukan teks UTF-8 yang valid")
    }
    return .success(parseScriptImport(fileName: name, text: text))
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

// Cari file bernama persis sama di SELURUH filesystem server
// mulai / tanpa batas kedalaman praktis. Dua tahap: locate/plocate
// (kandidat instan dari database, diverifikasi file-nya ada) lalu
// find/walk penuh dari / dengan prune /proc /sys /dev /run /snap
// dan filesystem jaringan, kecualikan bindmount copy /
// backup-erofs / decompress / .git / node_modules, symlink folder
// tidak diikuti. Timeout internal tahap penuh 100 detik; hasil
// parsial tetap dikembalikan (partial=1), maks 200 hasil.
func mdTargetSearchCommand(fileName: String,
                           mode: String = "full") -> String {
    let lines = [
        "python3 - " + mdShellQuote(fileName) + " "
            + mdShellQuote(mode) + " <<'MJRPYEOF'",
        "import os, sys, time, subprocess, shutil",
        "name = sys.argv[1]",
        "mode = sys.argv[2] if len(sys.argv) > 2 else 'full'",
        "deadline = time.time() + (10 if mode == 'locate' else 100)",
        "out = []",
        "seen = set()",
        "partial = 0",
        "source = mode",
        "skip_names = {'backup-erofs', 'decompress', '.git', 'node_modules'}",
        "prune_abs = {'/proc', '/sys', '/dev', '/run', '/snap'}",
        "def excluded(path):",
        "    parts = path.split('/')",
        "    if any(p in skip_names for p in parts):",
        "        return True",
        "    if '/workspace/bindmount/' in path:",
        "        return True",
        "    if path.endswith('/workspace/bindmount'):",
        "        return True",
        "    return False",
        "def add(path):",
        "    if path in seen or excluded(path):",
        "        return",
        "    if os.path.basename(path) != name:",
        "        return",
        "    try:",
        "        if not os.path.isfile(path):",
        "            return",
        "        st = os.stat(path)",
        "    except OSError:",
        "        return",
        "    seen.add(path)",
        "    out.append((path, st.st_size, int(st.st_mtime)))",
        "if mode == 'locate':",
        "    cmd = shutil.which('plocate') or shutil.which('locate')",
        "    if cmd:",
        "        try:",
        "            r = subprocess.run([cmd, '-b', name],",
        "                capture_output=True, text=True, timeout=8)",
        "            for line in r.stdout.splitlines():",
        "                add(line.strip())",
        "        except Exception:",
        "            partial = 1",
        "    else:",
        "        source = 'nolocate'",
        "else:",
        "    net_mounts = set()",
        "    try:",
        "        for line in open('/proc/mounts'):",
        "            fields = line.split()",
        "            if len(fields) >= 3:",
        "                fstype = fields[2].lower()",
        "                if fstype.startswith(('nfs', 'cifs', 'smb',",
        "                        'sshfs', 'fuse.sshfs', 'gluster',",
        "                        'ceph', '9p')):",
        "                    net_mounts.add(fields[1].replace(",
        "                        chr(92) + '040', ' '))",
        "    except OSError:",
        "        pass",
        "    last_beat = time.time()",
        "    stopped = False",
        "    for dirpath, dirnames, filenames in os.walk(",
        "            '/', topdown=True, followlinks=False):",
        "        if stopped:",
        "            break",
        "        now = time.time()",
        "        if now > deadline or len(out) >= 200:",
        "            partial = 1",
        "            break",
        "        if now - last_beat > 8:",
        "            last_beat = now",
        "            print('MJR_MDSEARCH_PROGRESS', flush=True)",
        "        keep = []",
        "        for d in dirnames:",
        "            full = os.path.join(dirpath, d)",
        "            if full in prune_abs or d in skip_names:",
        "                continue",
        "            if d == 'bindmount' and dirpath.endswith('/workspace'):",
        "                continue",
        "            if full in net_mounts:",
        "                continue",
        "            if os.path.islink(full):",
        "                continue",
        "            keep.append(d)",
        "        dirnames[:] = keep",
        "        dirnames.sort(key=lambda d: (0 if d in",
        "            ('workspace', 'home', 'opt', 'srv', 'data')",
        "            else 1, d))",
        "        if dirpath == '/':",
        "            prio = {'home': 0, 'opt': 1, 'root': 2, 'srv': 3,",
        "                'data': 4, 'mnt': 5, 'media': 6, 'var': 7,",
        "                'etc': 8, 'usr': 9}",
        "            dirnames.sort(key=lambda d: prio.get(d, 5))",
        "        if name in filenames:",
        "            add(os.path.join(dirpath, name))",
        "print('MJR_MDSEARCH_BEGIN')",
        "for path, size, mtime in out:",
        "    print(str(size) + chr(9) + str(mtime) + chr(9) + path)",
        "print('MJR_MDSEARCH_END ' + str(len(out)) + ' ' + str(partial)",
        "    + ' ' + source)",
        "MJRPYEOF",
    ]
    return lines.joined(separator: "\n")
}

struct MdSearchResult {
    let candidates: [MdTargetCandidate]
    let partial: Bool
    let source: String
}

func sortMdCandidates(_ found: [MdTargetCandidate])
    -> [MdTargetCandidate] {
    let known = "/opt/hatch-private/prompts/hatch-safety/crates/"
        + "hatch-safety/prompts/model_refusal_response.md"
    func cachePenalty(_ path: String) -> Int {
        let lower = path.lowercased()
        if lower.contains("/.cache/") || lower.hasPrefix("/tmp/")
            || lower.contains("/var/tmp/")
            || lower.contains("/var/cache/") {
            return 1
        }
        return 0
    }
    return found.sorted {
        if ($0.path == known) != ($1.path == known) {
            return $0.path == known
        }
        let p0 = cachePenalty($0.path)
        let p1 = cachePenalty($1.path)
        if p0 != p1 { return p0 < p1 }
        let d0 = $0.path.split(separator: "/").count
        let d1 = $1.path.split(separator: "/").count
        if d0 != d1 { return d0 < d1 }
        if $0.path.count != $1.path.count {
            return $0.path.count < $1.path.count
        }
        return $0.modified > $1.modified
    }
}

// nil = output tidak dikenali (pencarian gagal).
func parseMdTargetSearch(_ output: String) -> MdSearchResult? {
    var inside = false
    var done = false
    var partial = false
    var source = "full"
    var found: [MdTargetCandidate] = []
    for line in output.split(separator: "\n").map(String.init) {
        if line.contains("MJR_MDSEARCH_BEGIN") { inside = true; continue }
        if line.contains("MJR_MDSEARCH_END") {
            done = true
            let tail = line.split(separator: " ").map(String.init)
            // MJR_MDSEARCH_END <count> <partial> <source>
            if tail.count >= 4 {
                partial = tail[tail.count - 2] == "1"
                source = tail[tail.count - 1]
            }
            break
        }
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
    return MdSearchResult(candidates: sortMdCandidates(found),
                          partial: partial, source: source)
}

/// Pencarian terbatas lewat panel non-shell: cPanel list_files
/// rekursif, FTP/WebDAV/S3 list rekursif. Batas 400 folder +
/// kedalaman 14 + maks 200 hasil; bisa dibatalkan lewat
/// shouldContinue (generasi pencarian UI). Path hasil relatif
/// terhadap root panel (home cPanel / root FTP / bucket S3).
func mdPanelSearch(profile: HostProfile, fileName: String,
                   shouldContinue: @escaping () -> Bool)
    async throws -> [MdTargetCandidate] {
    let skip: Set<String> = ["backup-erofs", "decompress",
                             ".git", "node_modules", "bindmount"]
    var queue: [(dir: String, depth: Int)] = []
    var visited: Set<String> = []
    var found: [MdTargetCandidate] = []
    var folders = 0
    if profile.type == .cpanel {
        queue = [("public_html", 0), ("", 0)]
    } else {
        queue = [("", 0)]
    }
    let backend = profile.type == .cpanel
        ? nil : panelBackend(profile)
    let client = profile.type == .cpanel
        ? CPanelClient(profile: profile) : nil
    while !queue.isEmpty, folders < 400, found.count < 200 {
        if !shouldContinue() { throw CancellationError() }
        let (dir, depth) = queue.removeFirst()
        if visited.contains(dir) { continue }
        visited.insert(dir)
        folders += 1
        var entries: [(name: String, isDir: Bool, size: Int64,
                       modified: Date)] = []
        if let client {
            guard let data = try? await client.call(
                "Fileman", "list_files",
                ["dir": dir, "show_hidden": "1"]) else { continue }
            entries = cpRows(data).compactMap { row in
                guard let name = cpString(row["file"]),
                      name != ".", name != ".." else { return nil }
                return (name,
                        cpString(row["type"]) == "dir",
                        Int64(cpString(row["size"]) ?? "") ?? 0,
                        Date(timeIntervalSince1970:
                            TimeInterval(
                                cpString(row["mtime"]) ?? "") ?? 0))
            }
        } else if let backend {
            guard let listed = try? await backend.list(dir)
            else { continue }
            entries = listed.map {
                ($0.name, $0.isDir, $0.size, Date(timeIntervalSince1970: 0))
            }
        }
        for entry in entries {
            let child = dir.isEmpty ? entry.name
                : dir + "/" + entry.name
            if entry.isDir {
                if depth < 14, !skip.contains(entry.name) {
                    queue.append((child, depth + 1))
                }
            } else if entry.name == fileName {
                found.append(MdTargetCandidate(
                    path: profile.type == .s3
                        ? child : "/" + child,
                    size: entry.size,
                    modified: entry.modified))
            }
        }
    }
    return sortMdCandidates(found)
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

    private func scriptLibraryRow(_ script: SavedScript) -> some View {
        HStack(spacing: 12) {
            MJRIconTile(
                systemName: mjrScriptIconSpec(
                    name: script.name,
                    code: script.code,
                    group: script.group,
                    isFolder: script.isFolder,
                    isFileScript:
                        script.isFileScript,
                    fileName: script.fileName
                ).symbol,
                accent: mjrScriptIconSpec(
                    name: script.name,
                    code: script.code,
                    group: script.group,
                    isFolder: script.isFolder,
                    isFileScript:
                        script.isFileScript,
                    fileName: script.fileName
                ).accent,
                size: 42)
            VStack(alignment: .leading, spacing: 2) {
                Text(script.name).font(.headline)
                Text(script.isFileScript
                     ? "\(script.fileName) → \(script.targetPath)"
                     : script.code)
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                if !script.group.isEmpty {
                    HStack(spacing: 3) {
                        MJRPlainIcon(
                            systemName:
                                "square.stack.3d.up",
                            accent: MJRAccent.indigo,
                            size: 10)
                        Text(script.group)
                            .font(.caption2)
                            .foregroundStyle(
                                .secondary)
                    }
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(
                        Color.primary.opacity(0.06),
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
                Image(systemName: "play.circle")
                    .font(.title2)
                    .foregroundStyle(Color.primary)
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
                      systemImage: "play.circle")
            }
            Button {
                editing = script
            } label: {
                Label("Edit Script",
                      systemImage: "pencil")
            }
        }
    }

    private func groupedScriptLibraryRow(_ script: SavedScript) -> some View {
        HStack(spacing: 10) {
            MJRIconTile(
                systemName: mjrScriptIconSpec(
                    name: script.name,
                    code: script.code,
                    group: script.group,
                    isFolder: script.isFolder,
                    isFileScript:
                        script.isFileScript,
                    fileName: script.fileName
                ).symbol,
                accent: mjrScriptIconSpec(
                    name: script.name,
                    code: script.code,
                    group: script.group,
                    isFolder: script.isFolder,
                    isFileScript:
                        script.isFileScript,
                    fileName: script.fileName
                ).accent,
                size: 36)
            VStack(alignment: .leading,
                   spacing: 2) {
                Text(script.name)
                Text(script.isFileScript
                     ? "\(script.fileName) → \(script.targetPath)"
                     : script.code)
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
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
                Image(systemName: "play.circle")
                    .foregroundStyle(Color.primary)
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
                      systemImage: "play.circle")
            }
            Button {
                editing = script
            } label: {
                Label("Edit Script",
                      systemImage: "pencil")
            }
        }
    }

    var body: some View {
        Group {
            if tab == 0 {
                if scripts.isEmpty {
                    MJREmptyState(
                        title: "No Scripts Yet",
                        systemName: "scroll",
                        accent: MJRAccent.green,
                        message: "Save commands you run often and "
                            + "execute them on many servers with one tap.",
                        actionTitle: "Add Script",
                        actionIcon: "plus.circle",
                        secondaryActionTitle: "Impor dari Files",
                        secondaryActionIcon: "doc.badge.plus",
                        secondaryAction: {
                            pickerPresenter.present { urls in
                                importFiles(urls)
                            }
                        }) {
                            adding = SavedScript(name: "", code: "")
                        }
                } else if filtered.isEmpty {
                    MJREmptyState(
                        title: "Tidak ada hasil",
                        systemName: "magnifyingglass",
                        accent: MJRAccent.gray,
                        message: "Tidak ada script cocok dengan "
                            + "pencarian.")
                } else {
                    List {
                        ForEach(filtered) { script in
                            scriptLibraryRow(script)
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
                        MJREmptyState(
                            title: "Belum ada group",
                            systemName: "square.stack.3d.up",
                            accent: MJRAccent.indigo,
                            message: "Isi kolom Group saat Add Script.")
                    }
                    ForEach(groups, id: \.self) { group in
                        Section(header: MJRSectionHeader(title: group, systemName: "square.stack.3d.up", accent: MJRAccent.indigo)) {
                            ForEach(scripts.filter { $0.group == group }) { script in
                                groupedScriptLibraryRow(script)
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
                    Label("Script", systemImage: "scroll").tag(0)
                    Label("Group",
                          systemImage: "square.stack.3d.up").tag(1)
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
                        Label("Impor dari Files (.sh/.bash/.zsh/.py/.md/.txt)",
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
                    Image(systemName: "plus.circle")
                        .accessibilityLabel("Tambah script")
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
                // Semua profile bisa dipilih: shell/API mencari
                // seluruh filesystem, panel mencari terbatas
                // lewat kemampuannya; shell diurutkan dulu.
                searchProfiles: store.profiles.sorted {
                    ($0.isSSH || $0.isApi) && !($1.isSSH || $1.isApi)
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
        guard !urls.isEmpty else {
            importMessage = "Tidak ada file terpilih."
            return
        }
        var imported: [SavedScript] = []
        var lines: [String] = []
        var existingNames = Set(scripts.map(\.name))
        var firstFile: SavedScript?
        var firstFileHasCommentTarget = false
        for url in urls {
            switch readScriptImport(url) {
            case .failure(let message):
                lines.append("\u{2717} \(message)")
            case .success(let parsed):
                let name = uniqueScriptName(
                    parsed.suggestedName, existing: existingNames)
                existingNames.insert(name)
                let script = SavedScript(
                    name: name, code: parsed.code,
                    group: parsed.group,
                    fileName: parsed.kind == .markdown
                        ? parsed.fileName : "",
                    targetPath: parsed.targetPath,
                    fileContent: parsed.fileContent)
                imported.append(script)
                lines.append(
                    "\u{2713} \(parsed.fileName) -> \(name) "
                    + "(grup \(parsed.group))")
                if parsed.kind == .markdown, firstFile == nil {
                    firstFile = script
                    firstFileHasCommentTarget =
                        parsed.hasCommentTarget
                }
            }
        }
        scripts.append(contentsOf: imported)
        save()
        let failedCount = urls.count - imported.count
        let summary = "Impor selesai: \(imported.count) berhasil, "
            + "\(failedCount) gagal.\n"
            + lines.joined(separator: "\n")
        if let firstFile {
            // Langsung buka editor .md untuk konfirmasi path target;
            // tanpa komentar target, editor mencari di server dulu.
            // Laporan batch ikut sebagai catatan editor (alert di
            // belakang sheet tidak akan kelihatan).
            var note = summary
            if firstFileHasCommentTarget {
                note += "\nPath target dari komentar target "
                    + "di file .md."
            } else {
                autoSearchScriptId = firstFile.id
            }
            importNotes[firstFile.id] = note
            editing = firstFile
        } else {
            importMessage = summary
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
    // Impor dari Files di editor: satu file, mengganti isi editor
    // sesudah konfirmasi bila editor tidak kosong. Belum tersimpan
    // sampai Simpan ditekan, Batal editor membuang hasil impor.
    @State var importPickerPresenter = TemplatePickerPresenter()
    @State var pendingImport: ParsedScriptImport?
    @State var importError: String?

    var editorIsEmpty: Bool {
        script.folderFiles.isEmpty
            && script.fileContent
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .isEmpty
            && (script.code
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                    .isEmpty
                || script.code == pythonScriptTemplate)
    }

    func handleEditorImport(_ urls: [URL]) {
        guard let url = urls.first else { return }
        switch readScriptImport(url) {
        case .failure(let message):
            importError = message
        case .success(let parsed):
            if editorIsEmpty {
                applyEditorImport(parsed)
            } else {
                pendingImport = parsed
            }
        }
    }

    func applyEditorImport(_ parsed: ParsedScriptImport) {
        pendingImport = nil
        let currentName = script.name
            .trimmingCharacters(in: .whitespaces)
        if currentName.isEmpty
            || ["Add Script", "Edit Script", "Script"]
                .contains(currentName) {
            script.name = parsed.suggestedName
        }
        script.isFolder = false
        script.folderFiles = []
        switch parsed.kind {
        case .markdown:
            script.code = ""
            script.fileName = parsed.fileName
            script.fileContent = parsed.fileContent
            // Target lama milik file lain tidak dipertahankan;
            // komentar target/tebakan dari file baru yang berlaku,
            // selain itu kosong untuk dicari manual/di server.
            script.targetPath = parsed.targetPath
            if script.group
                .trimmingCharacters(in: .whitespaces).isEmpty {
                script.group = parsed.group
            }
            targetSearchNote = parsed.hasCommentTarget
                ? "Path target dari komentar target di file .md."
                : "File .md diimpor ke editor. Isi path target "
                    + "manual atau pakai Cari path di server."
        case .python:
            script.code = parsed.code
            script.fileName = ""
            script.fileContent = ""
            script.targetPath = ""
            script.group = parsed.group
        case .shell:
            script.code = parsed.code
            script.fileName = ""
            script.fileContent = ""
            script.targetPath = ""
            if script.group
                .trimmingCharacters(in: .whitespaces).isEmpty {
                script.group = parsed.group
            }
        }
    }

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
                    MJRPlainIcon(systemName: "magnifyingglass",
                                 accent: MJRAccent.blue, size: 13)
                    Text("Mencari \(script.fileName) di "
                         + "\(searchProfile?.name ?? "server")…")
                        .font(.caption)
                    Spacer()
                    Button { cancelTargetSearch() } label: {
                        Label("Batalkan", systemImage: "xmark.circle")
                    }
                    .font(.caption)
                }
            }
            if let note = targetSearchNote {
                HStack(alignment: .top, spacing: 6) {
                    MJRPlainIcon(systemName: "info.circle",
                                 accent: MJRAccent.gray, size: 13)
                    Text(note)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            if !targetCandidates.isEmpty {
                HStack(spacing: 6) {
                    MJRPlainIcon(systemName: "doc.text.magnifyingglass",
                                 accent: MJRAccent.blue, size: 13)
                    Text(targetCandidates.count > 1
                     ? "Ketemu \(targetCandidates.count) file bernama "
                        + "sama — pilih path targetnya:"
                     : "Hasil pencarian:")
                        .font(.caption.bold())
                }
                ForEach(targetCandidates) { candidate in
                    Button {
                        pickTarget(candidate)
                    } label: {
                        HStack(alignment: .top, spacing: 8) {
                            MJRFileIconView(
                                name: candidate.path
                                    .split(separator: "/").last
                                    .map(String.init) ?? script.fileName,
                                isDir: false, size: 34)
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
                                Label(
                                    profile.name,
                                    systemImage: mjrProfileIconSpec(
                                        profile.type).symbol)
                                    .tag(profile.id)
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
                HStack(alignment: .top, spacing: 6) {
                    MJRPlainIcon(
                        systemName: "exclamationmark.triangle",
                        accent: MJRAccent.amber, size: 13)
                    Text("Belum ada profile untuk pencarian — tambah "
                         + "profile SSH/Backend API untuk cari seluruh "
                         + "filesystem server, atau isi path target "
                         + "manual.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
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

    func finishTargetSearch(profile: HostProfile,
                            found: [MdTargetCandidate],
                            notePrefix: String) {
        targetCandidates = found
        if found.count == 1, let only = found.first {
            let current = script.targetPath
                .trimmingCharacters(in: .whitespaces)
            if current.isEmpty
                || current == (initialTargetPath ?? "") {
                script.targetPath = only.path
                targetSearchNote = notePrefix
                    + "Ketemu satu di \(profile.name), path "
                    + "target diisi otomatis. Cek lalu Simpan."
                onSave(script)
            } else {
                targetSearchNote = notePrefix
                    + "Ketemu satu di \(profile.name), tapi path "
                    + "target sudah kamu ubah manual — tap hasil "
                    + "di bawah kalau mau pakai hasil pencarian."
            }
        } else if found.isEmpty {
            targetSearchNote = notePrefix
                + "Pencarian di \(profile.name) tidak menemukan "
                + "\(script.fileName). "
                + (script.targetPath.isEmpty
                    ? "Isi path target manual."
                    : "Path yang sudah terisi dipertahankan, cek "
                        + "sebelum Simpan.")
        } else {
            targetSearchNote = notePrefix
                + "Ketemu \(found.count) file bernama "
                + "\(script.fileName) di \(profile.name) — "
                + "pilih yang benar."
        }
    }

    func startTargetSearch() {
        guard let profile = searchProfile, !searchingTarget else {
            if searchProfiles.isEmpty {
                targetSearchNote = "Belum ada profile untuk "
                    + "pencarian — tambah profile SSH/Backend API "
                    + "untuk cari seluruh filesystem server, atau "
                    + "isi path target manual."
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
        let fileName = script.fileName
        let isShell = profile.isSSH || profile.isApi
        let isPanelSearchable = profile.type == .cpanel
            || profile.type == .ftp || profile.type == .webdav
            || profile.type == .s3
        if !isShell && !isPanelSearchable {
            searchingTarget = false
            targetSearchNote = "Profile \(profile.name) "
                + "(\(profile.type.rawValue)) tidak punya "
                + "pencarian file. Pilih profile shell "
                + "(SSH/Backend API) untuk cari di seluruh "
                + "filesystem server, atau profile "
                + "cPanel/FTP/WebDAV/S3 untuk pencarian terbatas "
                + "di panel itu."
            return
        }
        targetSearchNote = isShell
            ? "Mencari \(fileName) di seluruh filesystem "
                + "\(profile.name) mulai / (locate dulu, lalu "
                + "find penuh; bisa dibatalkan)…"
            : "Mencari \(fileName) terbatas di panel "
                + "\(profile.name) (maks 400 folder; bisa "
                + "dibatalkan)…"
        Task { @MainActor in
            do {
                if isPanelSearchable && !isShell {
                    let found = try await mdPanelSearch(
                        profile: profile, fileName: fileName,
                        shouldContinue: {
                            generation == searchGeneration
                        })
                    guard generation == searchGeneration else {
                        return
                    }
                    searchingTarget = false
                    finishTargetSearch(
                        profile: profile, found: found,
                        notePrefix: "Pencarian panel terbatas "
                            + "(path relatif root panel). ")
                    return
                }
                // Tahap 1: locate/plocate, kandidat instan.
                var merged: [String: MdTargetCandidate] = [:]
                var locateNote = ""
                if let output = try? await Remote(profile: profile)
                    .execRemote(
                        mdTargetSearchCommand(
                            fileName: fileName, mode: "locate"),
                        timeout: 25),
                   let located = parseMdTargetSearch(output) {
                    for candidate in located.candidates {
                        merged[candidate.path] = candidate
                    }
                    if !located.candidates.isEmpty {
                        targetCandidates = sortMdCandidates(
                            Array(merged.values))
                        targetSearchNote = "Kandidat instan dari "
                            + "database locate "
                            + "(\(located.candidates.count)) — "
                            + "melanjutkan pencarian seluruh "
                            + "filesystem…"
                    } else if located.source == "nolocate" {
                        locateNote = "Database locate tidak ada "
                            + "di server; hasil dari find penuh. "
                    }
                }
                guard generation == searchGeneration else { return }
                // Tahap 2: find/walk penuh dari /.
                let output = try await Remote(profile: profile)
                    .execRemote(
                        mdTargetSearchCommand(
                            fileName: fileName, mode: "full"),
                        timeout: 130)
                guard generation == searchGeneration else { return }
                searchingTarget = false
                guard let result = parseMdTargetSearch(output)
                else {
                    if merged.isEmpty {
                        targetSearchNote = "Pencarian di "
                            + "\(profile.name) gagal (output "
                            + "tidak dikenali) — isi path target "
                            + "manual atau cari lagi."
                    } else {
                        finishTargetSearch(
                            profile: profile,
                            found: sortMdCandidates(
                                Array(merged.values)),
                            notePrefix: "Find penuh gagal; "
                                + "kandidat locate ditampilkan. ")
                    }
                    return
                }
                for candidate in result.candidates {
                    merged[candidate.path] = candidate
                }
                finishTargetSearch(
                    profile: profile,
                    found: sortMdCandidates(Array(merged.values)),
                    notePrefix: locateNote + (result.partial
                        ? "Pencarian seluruh filesystem mencapai "
                            + "batas waktu/jumlah — hasil parsial "
                            + "ditampilkan. "
                        : "Pencarian seluruh filesystem selesai. "))
            } catch is CancellationError {
                guard generation == searchGeneration else { return }
                searchingTarget = false
                targetSearchNote = "Pencarian dibatalkan."
            } catch {
                guard generation == searchGeneration else { return }
                searchingTarget = false
                if targetCandidates.isEmpty {
                    targetSearchNote = "Pencarian di "
                        + "\(profile.name) gagal: "
                        + error.localizedDescription
                        + " Isi path target manual atau cari lagi."
                } else {
                    targetSearchNote = "Pencarian penuh gagal "
                        + "(\(error.localizedDescription)); "
                        + "kandidat locate yang sudah ketemu "
                        + "tetap ditampilkan di bawah."
                }
            }
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section(header: MJRSectionHeader(title: "Nama", systemName: "tag", accent: MJRAccent.green)) {
                    HStack(spacing: 10) {
                        MJRPlainIcon(systemName: "scroll",
                                     accent: MJRAccent.green)
                        TextField("Nama script", text: $script.name)
                    }
                    HStack(spacing: 10) {
                        MJRPlainIcon(
                            systemName: "square.stack.3d.up",
                            accent: MJRAccent.indigo)
                        TextField("Group (opsional)", text: $script.group)
                    }
                }
                Section(header: MJRSectionHeader(title: "Impor", systemName: "doc.badge.plus", accent: MJRAccent.blue)) {
                    Button {
                        importPickerPresenter.present(
                            allowsMultipleSelection: false) { urls in
                            handleEditorImport(urls)
                        }
                    } label: {
                        Label("Impor dari Files",
                              systemImage: "doc.badge.plus")
                    }
                    Text("Satu file .sh/.bash/.zsh/.py/.md/.txt atau "
                         + "teks tanpa ekstensi, maks 2 MB. Isi editor "
                         + "diganti isi file (konfirmasi dulu bila "
                         + "editor tidak kosong); .py masuk grup "
                         + "Python terbungkus heredoc, .md jadi "
                         + "script Timpa. Tidak langsung dijalankan.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                if script.isFolder {
                    Section {
                        HStack(alignment: .top, spacing: 8) {
                            MJRPlainIcon(systemName: "folder",
                                         accent: MJRAccent.orange,
                                         size: 15)
                            Text("Folder dari HP sudah diimpor. Run menulis "
                             + "copy ke ~/workspace/bindmount/"
                             + "\(script.fileName)/ lalu bind-mount "
                             + "menimpa folder target EROFS di VM terpilih.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        LabeledContent {
                            Text(script.fileName)
                        } label: {
                            Label("Folder", systemImage: "folder")
                        }
                        LabeledContent {
                            Text("~/workspace/bindmount/\(script.fileName)/")
                        } label: {
                            Label("Copy di VM",
                                  systemImage: "doc.on.doc")
                        }
                        HStack(spacing: 10) {
                            MJRPlainIcon(systemName: "target",
                                         accent: MJRAccent.pink)
                            TextField("Path folder target di VM",
                                      text: $script.targetPath)
                            .font(.callout.monospaced())
                                .autocorrectionDisabled()
                                .textInputAutocapitalization(.never)
                        }
                        HStack(spacing: 6) {
                            MJRPlainIcon(systemName: "doc.on.doc",
                                         accent: MJRAccent.gray,
                                         size: 13)
                            Text("\(script.folderFiles.count) file termasuk subfolder")
                                .foregroundStyle(.secondary)
                        }
                    } header: {
                        MJRSectionHeader(
                            title: "Folder Restore/Timpa",
                            systemName: "folder",
                            accent: MJRAccent.orange)
                    }
                    Section(header: MJRSectionHeader(title: "Isi Folder", systemName: "folder", accent: MJRAccent.orange)) {
                        ForEach(script.folderFiles,
                                id: \.relativePath) { file in
                            HStack(spacing: 10) {
                                MJRFileIconView(
                                    name: file.relativePath
                                        .split(separator: "/").last
                                        .map(String.init)
                                        ?? file.relativePath,
                                    isDir: false, size: 32)
                                Text(file.relativePath)
                                    .font(.caption.monospaced())
                            }
                        }
                    }
                } else if script.isFileScript {
                    Section(header: MJRSectionHeader(title: "File Timpa", systemName: "doc.text", accent: MJRAccent.purple)) {
                        LabeledContent {
                            Text(script.fileName)
                        } label: {
                            Label("File", systemImage: "doc.text")
                        }
                        LabeledContent {
                            Text("~/workspace/bindmount/\(script.fileName)")
                        } label: {
                            Label("Copy di VM",
                                  systemImage: "doc.on.doc")
                        }
                        HStack(spacing: 10) {
                            MJRPlainIcon(systemName: "target",
                                         accent: MJRAccent.pink)
                            TextField("Path target di VM",
                                      text: $script.targetPath)
                                .font(.callout.monospaced())
                                .autocorrectionDisabled()
                                .textInputAutocapitalization(.never)
                        }
                        targetSearchView()
                    }
                    Section(header: MJRSectionHeader(title: "Isi File", systemName: "doc.text", accent: MJRAccent.blue)) {
                        TextEditor(text: $script.fileContent)
                            .font(.callout.monospaced())
                            .frame(minHeight: 180)
                            .autocorrectionDisabled()
                            .textInputAutocapitalization(.never)
                    }
                } else {
                    Section(header: MJRSectionHeader(title: "Code", systemName: "curlybraces", accent: MJRAccent.indigo)) {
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
                    Button { dismiss() } label: {
                        Label("Batal", systemImage: "xmark.circle")
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        onSave(script)
                        dismiss()
                    } label: {
                        Label("Simpan",
                              systemImage: "square.and.arrow.down")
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
            .confirmationDialog(
                "Ganti isi editor?",
                isPresented: Binding(
                    get: { pendingImport != nil },
                    set: { if !$0 { pendingImport = nil } }),
                titleVisibility: .visible
            ) {
                Button(
                    "Ganti dengan "
                        + (pendingImport?.fileName ?? "file"),
                    role: .destructive
                ) {
                    if let pendingImport {
                        applyEditorImport(pendingImport)
                    }
                }
                Button("Batal", role: .cancel) {
                    pendingImport = nil
                }
            } message: {
                Text("Isi editor sekarang akan diganti isi "
                     + (pendingImport?.fileName ?? "file terpilih")
                     + ". Hasil impor belum tersimpan sampai kamu "
                     + "tap Simpan.")
            }
            .alert("Impor dari Files", isPresented: Binding(
                get: { importError != nil },
                set: { if !$0 { importError = nil } }
            )) {
                Button("OK", role: .cancel) { importError = nil }
            } message: {
                Text(importError ?? "")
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
                Section(header: MJRSectionHeader(title: "Path manual", systemName: "folder", accent: MJRAccent.orange)) {
                    HStack(spacing: 10) {
                        MJRPlainIcon(systemName: "folder",
                                     accent: MJRAccent.orange)
                        TextField(path, text: $manual)
                            .font(.caption.monospaced())
                            .autocorrectionDisabled()
                            .textInputAutocapitalization(.never)
                    }
                    HStack {
                        Button {

                            let target = manual.trimmingCharacters(
                                in: .whitespaces)
                            if target.hasPrefix("/") {
                                path = target
                                load()
                            }
                        } label: {
                            Label("Pergi", systemImage: "arrow.right.circle")
                        }
                        .disabled(!manual.hasPrefix("/"))
                        Spacer()
                        Button {
                            let target = manual.trimmingCharacters(
                                in: .whitespaces)
                            onPick(target.isEmpty ? path : target)
                            dismiss()
                        } label: {
                            Label("Pakai path ini",
                                  systemImage: "checkmark.circle")
                        }
                    }
                }
                Section {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 4) {
                            ForEach(Array(crumbs.enumerated()),
                                    id: \.offset) { _, crumb in
                                Button {
                                    path = crumb.path
                                    load()
                                } label: {
                                    HStack(spacing: 3) {
                                        MJRPlainIcon(
                                            systemName: crumb.path == "/"
                                                ? "internaldrive"
                                                : "folder",
                                            accent: MJRAccent.orange,
                                            size: 11)
                                        Text(crumb.name)
                                    }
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
                        HStack(spacing: 6) {
                            MJRPlainIcon(
                                systemName: "exclamationmark.triangle",
                                accent: MJRAccent.red, size: 13)
                            Text(errorText).foregroundStyle(.red)
                                .font(.caption)
                        }
                    } else if entries.isEmpty {
                        HStack(spacing: 6) {
                            MJRPlainIcon(systemName: "folder",
                                         accent: MJRAccent.gray,
                                         size: 13)
                            Text("Folder kosong")
                                .foregroundStyle(.secondary)
                        }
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
                                MJRFileIconView(name: entry.name,
                                                isDir: entry.isDir,
                                                size: 34)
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
                    HStack(spacing: 5) {
                        MJRPlainIcon(systemName: "server.rack",
                                     accent: MJRAccent.green, size: 11)
                        Text("\(profile.name) · \(path)")
                            .font(.caption.monospaced())
                    }
                } footer: {
                    Label(
                        kind == .dir
                            ? "Ketuk folder untuk masuk, lalu Pilih Folder Ini."
                            : "Ketuk folder untuk masuk, ketuk file untuk memilihnya, atau Pilih Folder Ini.",
                        systemImage: "info.circle")
                }
            }
            .navigationTitle("Pilih Path")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button { dismiss() } label: {
                        Label("Batal", systemImage: "xmark.circle")
                    }
                }
                if kind != .file {
                    ToolbarItem(placement: .confirmationAction) {
                        Button {
                            onPick(path)
                            dismiss()
                        } label: {
                            Label("Pilih Folder Ini",
                                  systemImage: "folder")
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
            HStack(spacing: 5) {
                MJRPlainIcon(systemName: "folder",
                             accent: MJRAccent.orange, size: 12)
                Text(label).font(.caption.bold())
                    .foregroundStyle(.secondary)
            }
            HStack(spacing: 8) {
                MJRPlainIcon(systemName: "target",
                             accent: MJRAccent.pink, size: 15)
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
                    Label("Dari VM", systemImage: "server.rack")
                        .tag(false)
                    Label("Dari Files", systemImage: "folder")
                        .tag(true)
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
                              systemImage: "folder")
                            .font(.caption).foregroundStyle(.green)
                    } else if hpArchiveData != nil {
                        Label("File Files: \(hpArchiveName)",
                              systemImage: "doc")
                            .font(.caption).foregroundStyle(.green)
                    }
                    if let hpMessage {
                        HStack(alignment: .top, spacing: 6) {
                            MJRPlainIcon(
                                systemName: "exclamationmark.triangle",
                                accent: MJRAccent.amber, size: 13)
                            Text(hpMessage).font(.caption)
                                .foregroundStyle(.orange)
                        }
                    }
                    Label(
                        source.name == "ARCHIVE"
                         ? "Folder HP ditimpa ke TARGET; file arsip HP diupload ke ~/workspace/backup-erofs/ lalu di-restore."
                            : "Folder/file HP ditulis ke VM dulu, SRC menunjuk copy-nya.",
                        systemImage: "info.circle")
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

    private var scriptRunServerSection: some View {
        Section(header: MJRSectionHeader(title: "Jalankan di server", systemName: "play.circle", accent: MJRAccent.green)) {
            if servers.isEmpty {
                MJREmptyState(
                    title: "Belum ada akun",
                    systemName: "internaldrive",
                    accent: MJRAccent.magenta,
                    message: "Belum ada akun SFTP/VPS. "
                        + "Tambah akun di tab SFTP dulu.")
            }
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
                        .foregroundStyle(
                            selected.count == servers.count
                                && !servers.isEmpty
                                ? .green : .secondary)
                    MJRPlainIcon(
                        systemName: "square.grid.2x2",
                        accent: MJRAccent.gray, size: 15)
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
                        OSLogoView(
                            osId: UserDefaults.standard
                                .string(
                                    forKey: "osid_\(profile.id)")
                                ?? "")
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
    }

    @ViewBuilder
    private var scriptRunOutputSections: some View {
        if !log.isEmpty {
            Section(header: MJRSectionHeader(title: "Log", systemName: "list.bullet.rectangle", accent: MJRAccent.gray)) {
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
            Section(header: MJRSectionHeader(title: "Hasil", systemName: "checkmark.circle", accent: MJRAccent.green)) {
                ForEach(Array(results.enumerated()), id: \.offset) { _, result in
                    VStack(alignment: .leading, spacing: 4) {
                        Label(result.name,
                              systemImage: result.ok
                                  ? "checkmark.circle"
                                  : "xmark.circle")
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

    var body: some View {
        NavigationStack {
            List {
                if script.isFolder {
                    Section(header: MJRSectionHeader(title: prompt, systemName: "terminal", accent: MJRAccent.green)) {
                        LabeledContent {
                            Text(script.fileName)
                        } label: {
                            Label("Folder", systemImage: "folder")
                        }
                        LabeledContent {
                            Text("~/workspace/bindmount/\(script.fileName)/")
                        } label: {
                            Label("Copy di VM",
                                  systemImage: "doc.on.doc")
                        }
                        pathRow(label: "TARGET", value: $targetValue,
                                kind: .dir)
                        Label(
                            "\(script.folderFiles.count) file termasuk subfolder",
                            systemImage: "doc.on.doc")
                            .foregroundStyle(.secondary)
                    }
                } else if script.isFileScript {
                    Section(header: MJRSectionHeader(title: "File Timpa", systemName: "doc.text", accent: MJRAccent.green)) {
                        LabeledContent {
                            Text(script.fileName)
                        } label: {
                            Label("File", systemImage: "doc.text")
                        }
                        LabeledContent {
                            Text("~/workspace/bindmount/\(script.fileName)")
                        } label: {
                            Label("Copy di VM",
                                  systemImage: "doc.on.doc")
                        }
                        pathRow(label: "TARGET", value: $targetValue,
                                kind: .file)
                    }
                } else {
                    if !pathVars.isEmpty {
                        Section(header: MJRSectionHeader(title: prompt, systemName: "terminal", accent: MJRAccent.green)) {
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
                            Label(
                                browseProfile.map {
                                    "Browse membuka direktori \($0.name) (server terpilih pertama). Klik Set & Run, script langsung bekerja; kode tidak diubah."
                                } ?? "Tambah akun SFTP/VPS dulu untuk Browse.",
                                systemImage: "info.circle")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                scriptRunServerSection
                scriptRunOutputSections
            }
            .navigationTitle(script.name)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button { dismiss() } label: {
                        Label("Tutup", systemImage: "xmark.circle")
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        run()
                    } label: {
                        Label(running ? "Menjalankan…" : "Set & Run",
                              systemImage: "play.circle")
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
                          systemImage: "play.circle")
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
                            // ok hanya dari exit code 0 yang
                            // tertangkap; script gagal (exit
                            // nonzero/set -e) menampilkan output
                            // penuh dan ditandai gagal, bukan
                            // sukses palsu dan bukan error generik.
                            var succeeded = true
                            if script.isFolder {
                                var folderScript = script
                                folderScript.targetPath = chosenTarget
                                let captured = try await remote
                                    .execRemoteCaptured(
                                        folderTimpaCommand(folderScript))
                                output = captured.displayText
                                succeeded = captured.succeeded
                            } else if script.isFileScript {
                                output = try await remote
                                    .patchBindmountFile(
                                        targetPath: chosenTarget,
                                        content: script.fileContent)
                            } else {
                                var effective = chosenValues
                                var hpOutput: CapturedCommandOutput?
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
                                            hpOutput = try await remote
                                                .execRemoteCaptured(
                                                    folderTimpaCommand(
                                                        folderScript))
                                        } else {
                                            let staged = try await remote
                                                .execRemoteCaptured(
                                                    folderStagingCommand(
                                                        folder: hpFolder,
                                                        files: hpFolderFiles))
                                            guard staged.succeeded else {
                                                throw RemoteError.message(
                                                    "Menulis folder Files "
                                                    + "ke VM gagal:\n"
                                                    + staged.displayText)
                                            }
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
                                        let made = try await remote
                                            .execRemoteCaptured(
                                                "mkdir -p /home/hatch/"
                                                + "workspace/backup-erofs")
                                        guard made.succeeded else {
                                            throw RemoteError.message(
                                                "Membuat folder "
                                                + "backup-erofs gagal:\n"
                                                + made.displayText)
                                        }
                                        try await remote.upload(
                                            data, to: dest)
                                        effective[source] = dest
                                        prefix += "Sumber: file Files "
                                            + "\(hpArchive) diupload ke "
                                            + "\(dest)\n"
                                    }
                                }
                                if let hpOutput {
                                    output = hpOutput.displayText
                                    succeeded = hpOutput.succeeded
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
                                    let captured = try await remote
                                        .execRemoteCaptured(
                                            applyScriptPathVars(
                                                script.code,
                                                values: effective))
                                    output = captured.displayText
                                    succeeded = captured.succeeded
                                }
                            }
                            return (profile.name, prefix + output,
                                    succeeded)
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
                MJREmptyState(
                    title: "Belum ada private key",
                    systemName: "key",
                    accent: MJRAccent.green,
                    message: "Ketuk + untuk generate Ed25519 baru "
                        + "atau impor PEM yang sudah ada.")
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
                        MJRIconTile(systemName: "key",
                                    accent: MJRAccent.green, size: 48)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(key.name).font(.headline)
                            HStack(spacing: 8) {
                                HStack(spacing: 3) {
                                    MJRPlainIcon(systemName: "key",
                                                 accent: MJRAccent.green,
                                                 size: 10)
                                    Text("ED25519 · 256")
                                        .font(.caption2.bold())
                                        .foregroundStyle(.secondary)
                                }
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2)
                                .background(
                                    Color.primary.opacity(0.06),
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
                            MJRIconTile(systemName: "doc.on.doc",
                                        accent: MJRAccent.green,
                                        size: 38)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(
                            "Salin public key \(key.name)")
                    }
                    .padding(.vertical, 4)
                }
            }
        }
        .navigationTitle("SSH Private Keys")
        .toolbar {
            Button { adding = true } label: {
                Image(systemName: "plus.circle")
                    .accessibilityLabel("Tambah private key")
            }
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
                Section {
                    HStack(spacing: 10) {
                        MJRPlainIcon(systemName: "tag",
                                     accent: MJRAccent.green, size: 20)
                        TextField("mis. muse.ai", text: $name)
                            .autocorrectionDisabled()
                            .textInputAutocapitalization(.never)
                    }
                } header: {
                    MJRSectionHeader(title: "Nama",
                                     systemName: "tag",
                                     accent: MJRAccent.green)
                }
                if mode == 1 {
                    Section {
                        HStack(alignment: .top, spacing: 10) {
                            MJRPlainIcon(systemName: "key",
                                         accent: MJRAccent.green,
                                         size: 20)
                            TextEditor(text: $pem)
                                .font(.caption.monospaced())
                                .frame(minHeight: 160)
                                .autocorrectionDisabled()
                                .textInputAutocapitalization(.never)
                        }
                    } header: {
                        MJRSectionHeader(title: "Private key PEM",
                                         systemName: "key",
                                         accent: MJRAccent.green)
                    }
                } else {
                    Section {
                        Label("Keypair Ed25519 baru dibuat di HP ini. Public key-nya tinggal dipasang ke server lewat Add to Servers atau manual install.",
                              systemImage: "key")
                            .font(.caption).foregroundStyle(.secondary)
                    } header: {
                        MJRSectionHeader(title: "Generate",
                                         systemName: "sparkles",
                                         accent: MJRAccent.green)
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
                    MJRIconTile(systemName: "key",
                                accent: MJRAccent.green, size: 64)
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

            Section {

                Text(key.publicKey.isEmpty
                     ? "Public key tidak tersimpan untuk key impor ini."
                     : key.publicKey)
                    .font(.caption.monospaced())
                    .textSelection(.enabled)
                Text("Add this line to ~/.ssh/authorized_keys on any server you want to sign in to.")
                    .font(.caption).foregroundStyle(.secondary)
            } header: {
                MJRSectionHeader(title: "Public Key",
                                 systemName: "key",
                                 accent: MJRAccent.green)
            }

            Section {

                Text("$ \(manualInstall)")
                    .font(.caption.monospaced())
                    .foregroundStyle(.green)
                    .textSelection(.enabled)
                Button {
                    UIPasteboard.general.string = manualInstall
                } label: { Label("Copy perintah", systemImage: "doc.on.doc") }
            } header: {
                MJRSectionHeader(title: "Manual Install",
                                 systemName: "terminal",
                                 accent: MJRAccent.green)
            }

            Section {

                if usedBy.isEmpty {
                    Label("Belum dipakai server mana pun.",
                          systemImage: "server.rack")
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
            } header: {
                MJRSectionHeader(title: "Used By (\(usedBy.count))",
                                 systemName: "server.rack",
                                 accent: MJRAccent.blue)
            }

            Section {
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
                      systemImage: "hand.raised")
                    .font(.caption).foregroundStyle(.secondary)
            } header: {
                MJRSectionHeader(title: "Private Key",
                                 systemName: "lock.shield",
                                 accent: MJRAccent.red)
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
            MJRIconTile(systemName: icon, accent: color, size: 46)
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
                Section {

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
                                MJRPlainIcon(systemName: "server.rack",
                                             accent: MJRAccent.green,
                                             size: 18)
                                Text(profile.name).foregroundStyle(.primary)
                                Spacer()
                                Text(profile.detail)
                                    .font(.caption.monospaced())
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                } header: {
                    MJRSectionHeader(
                        title: "Pasang public key + pakai key ini "
                            + "untuk login",
                        systemName: "key",
                        accent: MJRAccent.green)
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
