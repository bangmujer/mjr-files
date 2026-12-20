import SwiftUI
import Shout

// MARK: - Model

enum ProfileType: String, Codable { case api, sftp, vps }

struct HostProfile: Identifiable, Codable, Equatable {
    var id = UUID().uuidString
    var name: String
    var type: ProfileType
    var apiBase = "https://files.mjr-dev.my.id"
    var apiToken = ""
    var host = ""
    var port = 22
    var user = "root"
    var password = ""
    var privateKey = ""
    var path = "/"
    var fingerprint = ""

    var isApi: Bool { type == .api }
    var detail: String {
        isApi ? apiBase.replacingOccurrences(of: "https://", with: "")
              : "\(user)@\(host):\(port)"
    }
}

struct FileEntry: Identifiable, Equatable {
    var id: String { path }
    let name: String
    let path: String
    let isDir: Bool
    let size: Int64
}

struct Bookmark: Identifiable, Codable {
    var id: String { scope + path }
    let scope: String
    let name: String
    let path: String
    let isDir: Bool
}

@MainActor
final class Store: ObservableObject {
    @Published var profiles: [HostProfile] = []
    @Published var bookmarks: [Bookmark] = []
    @Published var theme: String = UserDefaults.standard.string(forKey: "theme") ?? "system"

    init() { load() }

    func load() {
        if let data = UserDefaults.standard.data(forKey: "profiles_v1"),
           let decoded = try? JSONDecoder().decode([HostProfile].self, from: data) {
            profiles = decoded
        }
        if let data = UserDefaults.standard.data(forKey: "bookmarks_v1"),
           let decoded = try? JSONDecoder().decode([Bookmark].self, from: data) {
            bookmarks = decoded
        }
    }

    func saveProfiles() {
        if let data = try? JSONEncoder().encode(profiles) {
            UserDefaults.standard.set(data, forKey: "profiles_v1")
        }
    }

    func upsert(_ profile: HostProfile) {
        if let i = profiles.firstIndex(where: { $0.id == profile.id }) {
            profiles[i] = profile
        } else {
            profiles.append(profile)
        }
        saveProfiles()
    }

    func delete(_ profile: HostProfile) {
        profiles.removeAll { $0.id == profile.id }
        saveProfiles()
    }

    func saveBookmarks() {
        if let data = try? JSONEncoder().encode(bookmarks) {
            UserDefaults.standard.set(data, forKey: "bookmarks_v1")
        }
    }

    var colorScheme: ColorScheme? {
        switch theme {
        case "light": return .light
        case "dark": return .dark
        default: return nil
        }
    }
}

// MARK: - Remote

enum RemoteError: LocalizedError {
    case message(String)
    var errorDescription: String? {
        switch self { case .message(let m): return m }
    }
}

final class Remote {
    let profile: HostProfile
    private var ssh: SSH?

    init(profile: HostProfile) { self.profile = profile }

    // API
    private func api(_ method: String, _ path: String, body: Data? = nil) async throws -> Data {
        guard let url = URL(string: profile.apiBase + path) else {
            throw RemoteError.message("URL tidak valid")
        }
        var req = URLRequest(url: url)
        req.httpMethod = method
        req.setValue("Bearer \(profile.apiToken)", forHTTPHeaderField: "Authorization")
        req.httpBody = body
        let (data, response) = try await URLSession.shared.data(for: req)
        if let http = response as? HTTPURLResponse, http.statusCode >= 400 {
            let text = String(data: data, encoding: .utf8) ?? ""
            throw RemoteError.message("HTTP \(http.statusCode) \(text)")
        }
        return data
    }

    static func pair(base: String, code: String) async throws -> String {
        guard let url = URL(string: base + "/api/pair") else {
            throw RemoteError.message("URL tidak valid")
        }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONSerialization.data(withJSONObject: ["code": code])
        let (data, response) = try await URLSession.shared.data(for: req)
        if let http = response as? HTTPURLResponse, http.statusCode >= 400 {
            throw RemoteError.message("Pairing gagal HTTP \(http.statusCode)")
        }
        let json = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        guard let token = json?["token"] as? String else {
            throw RemoteError.message("Token tidak ada di respons")
        }
        return token
    }

    // SSH
    private func connectSSH() throws -> SSH {
        if let ssh { return ssh }
        let client = try SSH(host: profile.host, port: Int32(profile.port))
        if !profile.privateKey.isEmpty {
            let tmp = FileManager.default.temporaryDirectory
                .appendingPathComponent("mjr-key-\(profile.id)")
            try profile.privateKey.write(to: tmp, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes(
                [.posixPermissions: 0o600], ofItemAtPath: tmp.path)
            try client.authenticate(username: profile.user, privateKey: tmp.path)
        } else {
            try client.authenticate(username: profile.user, password: profile.password)
        }
        ssh = client
        return client
    }

    func list(_ path: String) async throws -> [FileEntry] {
        if profile.isApi {
            let encoded = path.addingPercentEncoding(
                withAllowedCharacters: .urlQueryAllowed) ?? path
            let data = try await api("GET", "/api/list?path=\(encoded)")
            let json = try JSONSerialization.jsonObject(with: data) as? [String: Any]
            let items = json?["entries"] as? [[String: Any]] ?? []
            return items.map {
                FileEntry(
                    name: $0["name"] as? String ?? "",
                    path: $0["path"] as? String ?? "",
                    isDir: $0["is_dir"] as? Bool ?? false,
                    size: Int64($0["size"] as? Int ?? 0))
            }
        }
        let client = try connectSSH()
        let sftp = try client.openSftp()
        let files = try sftp.listFiles(in: path)
        return files.filter { $0.path != "." && $0.path != ".." }.map { file in
            let full = path.hasSuffix("/") ? path + file.path : path + "/" + file.path
            return FileEntry(
                name: file.path, path: full,
                isDir: file.permissions.contains("d"),
                size: Int64(file.fileSize))
        }.sorted { ($0.isDir ? 0 : 1, $0.name.lowercased()) < ($1.isDir ? 0 : 1, $1.name.lowercased()) }
    }

    func readText(_ entry: FileEntry) async throws -> String {
        if profile.isApi {
            let encoded = entry.path.addingPercentEncoding(
                withAllowedCharacters: .urlQueryAllowed) ?? entry.path
            let data = try await api("GET", "/api/read?path=\(encoded)")
            let json = try JSONSerialization.jsonObject(with: data) as? [String: Any]
            return json?["content"] as? String ?? ""
        }
        let client = try connectSSH()
        let sftp = try client.openSftp()
        let tmp = FileManager.default.temporaryDirectory
            .appendingPathComponent("mjr-read-\(UUID().uuidString)")
        try sftp.download(remotePath: entry.path, localURL: tmp)
        return try String(contentsOf: tmp, encoding: .utf8)
    }

    func writeText(_ path: String, _ content: String) async throws {
        if profile.isApi {
            let body = try JSONSerialization.data(
                withJSONObject: ["path": path, "content": content])
            _ = try await api("PUT", "/api/write", body: body)
            return
        }
        let client = try connectSSH()
        let sftp = try client.openSftp()
        let tmp = FileManager.default.temporaryDirectory
            .appendingPathComponent("mjr-write-\(UUID().uuidString)")
        try content.write(to: tmp, atomically: true, encoding: .utf8)
        try sftp.upload(localURL: tmp, remotePath: path)
    }

    func mkdir(_ path: String) async throws {
        if profile.isApi {
            let body = try JSONSerialization.data(withJSONObject: ["path": path])
            _ = try await api("POST", "/api/mkdir", body: body)
            return
        }
        _ = try run("mkdir -p \(shellQuote(path))")
    }

    func createFile(_ path: String) async throws {
        if profile.isApi {
            let body = try JSONSerialization.data(withJSONObject: ["path": path])
            _ = try await api("POST", "/api/create", body: body)
            return
        }
        _ = try run("touch \(shellQuote(path))")
    }

    func rename(_ from: String, _ to: String) async throws {
        if profile.isApi {
            let body = try JSONSerialization.data(
                withJSONObject: ["from": from, "to": to])
            _ = try await api("POST", "/api/rename", body: body)
            return
        }
        _ = try run("mv \(shellQuote(from)) \(shellQuote(to))")
    }

    func delete(_ path: String) async throws {
        if profile.isApi {
            let body = try JSONSerialization.data(withJSONObject: ["path": path])
            _ = try await api("POST", "/api/delete", body: body)
            return
        }
        _ = try run("rm -rf \(shellQuote(path))")
    }

    func run(_ command: String) throws -> String {
        let client = try connectSSH()
        let (status, output) = try client.capture(command)
        if status != 0 {
            throw RemoteError.message("Exit \(status): \(output)")
        }
        return output
    }

    func shellQuote(_ value: String) -> String {
        "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }
}

// MARK: - Safety

enum Safety { case green, yellow, red }

func safetyFor(_ path: String) -> Safety {
    let name = (path as NSString).lastPathComponent
    let redPrefixes = ["/proc", "/sys", "/dev", "/run", "/usr/lib", "/lib", "/bin",
                       "/sbin", "/boot", "/etc", "/opt/hatch", "/var/log", "/var/lib"]
    if redPrefixes.contains(where: { path == $0 || path.hasPrefix($0 + "/") }) { return .red }
    let segments = path.split(separator: "/").map(String.init)
    let redSegments: Set<String> = [".ssh", ".cloudflared", ".gnupg", ".aws", "hostkeys",
                                    ".mjr-files", ".cache", "cache", "logs", "log", "sessions"]
    if segments.contains(where: { redSegments.contains($0) }) { return .red }
    if name.hasPrefix("id_") || name.hasSuffix(".key") || name.hasSuffix(".pem")
        || name.hasPrefix(".env") || name.contains("token") || name.contains("credential")
        || name.contains("secret") || name == "devices.json" || name == "sftp_key"
        || name.hasPrefix("sshd_config") { return .red }
    let coreFiles: Set<String> = ["MEMORY.md", "SOUL.md", "AGENTS.md", "USER.md",
                                  "IDENTITY.md", "TOOLS.md"]
    if coreFiles.contains(name) { return .yellow }
    let yellowSegments: Set<String> = ["memory", "goals", "cron.d", "system-cron.d",
                                       "custom-skills", "custom-connectors", ".config", ".github"]
    if segments.contains(where: { yellowSegments.contains($0) }) { return .yellow }
    if name == "pubspec.yaml" || name.hasSuffix(".service") || name.hasSuffix(".socket")
        || name == "restore-vm-ssh.sh" { return .yellow }
    return .green
}

func safetyColor(_ safety: Safety) -> Color {
    switch safety {
    case .green: return Color(red: 0.18, green: 0.62, blue: 0.31)
    case .yellow: return Color(red: 0.88, green: 0.66, blue: 0)
    case .red: return Color(red: 0.84, green: 0.27, blue: 0.27)
    }
}

@main
struct MJRFilesApp: App {
    @StateObject private var store = Store()
    var body: some Scene {
        WindowGroup {
            RootView().environmentObject(store)
                .preferredColorScheme(store.colorScheme)
        }
    }
}
