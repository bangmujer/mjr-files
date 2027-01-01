import SwiftUI
import Security
import UIKit
import Citadel
import NIOSSH
import Crypto
import _CryptoExtras
import NIOCore
import NIOPosix

// MARK: - Keyboard

extension View {
    /// Tap area kosong menurunkan keyboard. Gesture simultan: tap kartu/
    /// link/tombol di dalamnya tetap jalan, scroll drag tidak memicu.
    func dismissKeyboardOnEmptyTap() -> some View {
        simultaneousGesture(TapGesture().onEnded {
            UIApplication.shared.sendAction(
                #selector(UIResponder.resignFirstResponder),
                to: nil, from: nil, for: nil)
        })
    }
}

// MARK: - Model

enum ProfileType: String, Codable {
    case api, sftp, vps, cpanel, directadmin, plesk, ftp, webdav, s3,
         cloudflare
}

struct HostProfile: Identifiable, Codable, Equatable, Hashable {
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
    // Field v0.3.57 (Server/Jump ala NeoServer). Semua OPSIONAL dan
    // ber-default nil supaya JSON profiles_v1 lama tetap ter-decode
    // apa adanya; nilai efektifnya lewat computed property di bawah.
    // Kredensial (password/privateKey) tetap di Keychain profiles_v1.
    var bastionId: String? = nil
    var failoverHost: String? = nil
    var failoverPort: Int? = nil
    var failoverBastionId: String? = nil
    var startupScript: String? = nil
    var wolMAC: String? = nil
    var enableMetrics: Bool? = nil
    var enableContainer: Bool? = nil
    var containerType: String? = nil   // "docker" | "podman"
    var agentForwarding: Bool? = nil
    var privateKeyId: String? = nil
    var privateKeyName: String? = nil
    var groupId: String? = nil
    // Proxy untuk koneksi langsung pertama (hop terluar). Password
    // proxy ikut tersimpan di Keychain profiles_v1 seperti password
    // profile, dan tidak pernah dilog.
    var proxyType: String? = nil   // "none" | "socks5" | "http"
    var proxyHost: String? = nil
    var proxyPort: Int? = nil
    var proxyUser: String? = nil
    var proxyPassword: String? = nil
    // tmux auto-attach saat Terminal dibuka. Ini BUKAN Mosh: tetap
    // SSH/TCP, hanya sesi shell persisten di server.
    var tmuxAttach: Bool? = nil
    // FTP/FTPS: mode "plain" | "explicit" (AUTH TLS) | "implicit";
    // ftpProt "P" (data TLS, default) | "C" (data polos, hanya bila
    // user memilih eksplisit); ftpCertPin = SHA-256 hex sertifikat
    // leaf yang dipercaya user (TOFU) untuk self-signed. Semua
    // opsional: profile lama tanpa field ini tetap ter-decode, mode
    // efektif diturunkan dari apiBase/port lama (lihat di bawah).
    var ftpMode: String? = nil
    var ftpProt: String? = nil
    var ftpCertPin: String? = nil

    var metricsEnabled: Bool { enableMetrics ?? true }
    var containerEnabled: Bool { enableContainer ?? true }
    var resolvedContainerType: String {
        containerType?.lowercased() == "podman" ? "podman" : "docker"
    }
    var containerTypeLabel: String {
        resolvedContainerType == "podman" ? "Podman" : "Docker"
    }
    var hasBastion: Bool {
        !(bastionId ?? "").trimmingCharacters(in: .whitespaces).isEmpty
    }
    // Failover aktif bila ada bastion failover dan/atau host backup.
    // Port backup sendirian tidak berarti apa-apa (lihat Remote).
    var resolvedProxyType: String {
        switch proxyType?.lowercased() {
        case "socks5": return "socks5"
        case "http": return "http"
        default: return "none"
        }
    }
    var hasProxy: Bool {
        resolvedProxyType != "none"
            && !(proxyHost ?? "")
                .trimmingCharacters(in: .whitespaces).isEmpty
    }
    var resolvedProxyPort: Int {
        proxyPort ?? (resolvedProxyType == "socks5" ? 1080 : 8080)
    }
    var tmuxAttachEnabled: Bool { tmuxAttach ?? false }
    // Mode FTP efektif. Profile lama: apiBase "ftps" atau port 990
    // berarti implicit (perilaku lama), selain itu plain. Mode
    // eksplisit TIDAK PERNAH diturunkan diam-diam ke plain.
    var resolvedFtpMode: String {
        switch ftpMode?.lowercased() {
        case "explicit": return "explicit"
        case "implicit": return "implicit"
        case "plain": return "plain"
        default:
            return (apiBase.lowercased() == "ftps" || port == 990)
                ? "implicit" : "plain"
        }
    }
    var ftpModeLabel: String {
        switch resolvedFtpMode {
        case "explicit": return "FTPS eksplisit (AUTH TLS)"
        case "implicit": return "FTPS implisit"
        default: return "FTP biasa"
        }
    }
    // PROT C hanya bila user memilihnya eksplisit di editor.
    var resolvedFtpProt: String {
        ftpProt?.uppercased() == "C" ? "C" : "P"
    }
    var resolvedFtpPort: Int {
        if port == 22 || port <= 0 {
            return resolvedFtpMode == "implicit" ? 990 : 21
        }
        return port
    }
    var hasFailover: Bool {
        !(failoverBastionId ?? "")
            .trimmingCharacters(in: .whitespaces).isEmpty
            || !(failoverHost ?? "")
                .trimmingCharacters(in: .whitespaces).isEmpty
    }

    var isApi: Bool { type == .api }
    var isCpanel: Bool { type == .cpanel }
    var isPanel: Bool {
        [.cpanel, .directadmin, .plesk, .ftp, .webdav, .s3, .cloudflare]
            .contains(type)
    }
    var isSSH: Bool { type == .sftp || type == .vps }
    var detail: String {
        if isApi {
            return apiBase.replacingOccurrences(of: "https://", with: "")
        }
        switch type {
        case .cpanel: return "cPanel · \(user)@\(host)"
        case .directadmin: return "DirectAdmin · \(user)@\(host)"
        case .plesk: return "Plesk · \(host)"
        case .ftp:
            return "\(ftpModeLabel) · \(user)@\(host):\(resolvedFtpPort)"
        case .webdav: return "WebDAV · \(apiBase)"
        case .s3: return "S3 · \(host)"
        case .cloudflare: return "Cloudflare · API Token"
        default: break
        }
        return "\(user)@\(host):\(port)"
    }
}

// Group server ala NeoServer. Keanggotaan kanonis di
// HostProfile.groupId (satu server satu group); urutan array groups
// di Store adalah urutan tampil group.
struct ServerGroup: Identifiable, Codable, Equatable, Hashable {
    var id = UUID().uuidString
    var name: String
}

// Registry profile global: diisi Store setiap load/save supaya
// Remote(profile:) bisa me-resolve bastion/failover bastion dari id
// tanpa mengubah semua call site (SFTP, Terminal, Metrics, Container,
// Script, AI). Kalau Store belum dibuat, baca langsung profiles_v1.
enum ProfileRegistry {
    private static let lock = NSLock()
    private static var byId: [String: HostProfile] = [:]
    private static var loaded = false

    static func update(_ profiles: [HostProfile]) {
        lock.lock()
        byId = Dictionary(profiles.map { ($0.id, $0) },
                          uniquingKeysWith: { _, last in last })
        loaded = true
        lock.unlock()
    }

    static func profile(id: String) -> HostProfile? {
        lock.lock()
        let cached = byId[id]
        let wasLoaded = loaded
        lock.unlock()
        if let cached { return cached }
        if wasLoaded { return nil }
        if let data = Keychain.read("profiles_v1")
            ?? UserDefaults.standard.data(forKey: "profiles_v1"),
           let decoded = try? JSONDecoder()
               .decode([HostProfile].self, from: data) {
            update(decoded)
            return profile(id: id)
        }
        return nil
    }
}

// true bila menjadikan candidateId bastion untuk profileId membentuk
// siklus (rantai bastion candidate kembali ke profileId atau berputar).
func bastionWouldCycle(profileId: String, candidateId: String?,
                       profiles: [HostProfile]) -> Bool {
    guard let candidateId, !candidateId.isEmpty else { return false }
    if candidateId == profileId { return true }
    let byId = Dictionary(profiles.map { ($0.id, $0) },
                          uniquingKeysWith: { _, last in last })
    var seen: Set<String> = [profileId]
    var current: String? = candidateId
    while let id = current, !id.isEmpty {
        if !seen.insert(id).inserted { return true }
        current = byId[id]?.bastionId
    }
    return false
}

struct FileEntry: Identifiable, Equatable {
    var id: String { path }
    let name: String
    let path: String
    let isDir: Bool
    let size: Int64
}

struct Bookmark: Identifiable, Codable, Hashable {
    var id: String { scope + path }
    let scope: String
    let name: String
    let path: String
    let isDir: Bool
}

enum SafetyBindmountPreset: String, CaseIterable, Identifiable {
    case modelRefusalResponse = "model_refusal_response"
    case cyberSystem = "cyber_system"
    case cyberRefute = "cyber_refute"

    var id: String { rawValue }
    var key: String { rawValue }
    var title: String {
        switch self {
        case .modelRefusalResponse: return "model_refusal_response.md"
        case .cyberSystem: return "cyber_system.md"
        case .cyberRefute: return "cyber_refute.md"
        }
    }
}

struct BindmountTemplateStatus: Identifiable {
    var id: String { key }
    let key: String
    let target: String
    let template: String
    let templateExists: Bool
    let copy: String
    let copyExists: Bool
    let inActiveJson: Bool
    let mounted: Bool
}

struct CustomTemplateItem: Identifiable, Codable, Equatable {
    let id: String
    var fileName: String
    var targetPath: String = ""
    var remountAfterPush: Bool = false
}

enum SafetyPathCheckState {
    case unknown
    case ok
    case missingParent
    case invalid
}

struct SafetyPathCheckResult {
    let state: SafetyPathCheckState
    let detail: String
}

func parentDirPath(of rawPath: String) -> String {
    let trimmed = rawPath.trimmingCharacters(in: .whitespacesAndNewlines)
    if trimmed.isEmpty || trimmed == "/" { return "/" }
    var clean = trimmed
    while clean.count > 1 && clean.hasSuffix("/") {
        clean.removeLast()
    }
    let parent = (clean as NSString).deletingLastPathComponent
    return parent.isEmpty ? "/" : parent
}

enum LocalTemplateStore {
    static let allowedNames: [String: SafetyBindmountPreset] = [
        "model_refusal_response.md": .modelRefusalResponse,
        "cyber_system.md": .cyberSystem,
        "cyber_refute.md": .cyberRefute,
    ]

    private static let pathPrefsKey = "safety_template_target_paths_v1"
    private static let customItemsKey = "safety_custom_template_items_v1"

    static func dir() throws -> URL {
        let base = try FileManager.default.url(
            for: .applicationSupportDirectory, in: .userDomainMask,
            appropriateFor: nil, create: true)
        let folder = base.appendingPathComponent("SafetyTemplates", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    static func customCacheDir() throws -> URL {
        let folder = try dir().appendingPathComponent("Custom", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    static func importFiles(_ urls: [URL]) throws -> [SafetyBindmountPreset] {
        let destDir = try dir()
        var imported: [SafetyBindmountPreset] = []
        var failures: [String] = []
        for url in urls {
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            let name = url.lastPathComponent.lowercased()
            let preset: SafetyBindmountPreset? = allowedNames[name]
                ?? (name.contains("model_refusal_response") ? .modelRefusalResponse
                : name.contains("cyber_system") ? .cyberSystem
                : name.contains("cyber_refute") ? .cyberRefute : nil)
            guard let preset else {
                failures.append("\(url.lastPathComponent): nama tidak cocok preset")
                continue
            }
            do {
                let data = try Data(contentsOf: url)
                guard String(data: data, encoding: .utf8) != nil else {
                    failures.append("\(url.lastPathComponent): isi bukan teks UTF-8")
                    continue
                }
                try data.write(to: destDir.appendingPathComponent(preset.title.lowercased()), options: .atomic)
                imported.append(preset)
            } catch {
                failures.append("\(url.lastPathComponent): \(error.localizedDescription)")
            }
        }
        if imported.isEmpty, !failures.isEmpty {
            throw RemoteError.message(failures.joined(separator: "; "))
        }
        return imported
    }

    static func importCustomFiles(_ urls: [URL]) throws -> [CustomTemplateItem] {
        let cacheDir = try customCacheDir()
        var items = savedCustomItems()
        var added: [CustomTemplateItem] = []
        var failures: [String] = []

        for url in urls {
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            let rawName = url.lastPathComponent.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !rawName.isEmpty else { continue }
            do {
                let data = try Data(contentsOf: url)
                let id = UUID().uuidString
                let cachedFile = cacheDir.appendingPathComponent("\(id)_\(rawName)")
                try data.write(to: cachedFile, options: .atomic)

                let item = CustomTemplateItem(id: id, fileName: rawName, targetPath: "", remountAfterPush: false)
                items.append(item)
                added.append(item)
                // Simpan per file: kegagalan file berikutnya tidak boleh
                // membuat file yang sudah masuk jadi orphan tak terdaftar.
                saveCustomItems(items)
            } catch {
                failures.append("\(rawName): \(error.localizedDescription)")
            }
        }
        if added.isEmpty, !failures.isEmpty {
            throw RemoteError.message(failures.joined(separator: "; "))
        }
        return added
    }

    static func hasCustomLocal(_ item: CustomTemplateItem) -> Bool {
        guard let cacheDir = try? customCacheDir() else { return false }
        let file = cacheDir.appendingPathComponent("\(item.id)_\(item.fileName)")
        return FileManager.default.fileExists(atPath: file.path)
    }

    static func loadCustomData(_ item: CustomTemplateItem) -> Data? {
        guard let cacheDir = try? customCacheDir() else { return nil }
        let file = cacheDir.appendingPathComponent("\(item.id)_\(item.fileName)")
        return try? Data(contentsOf: file)
    }

    static func deleteCustomItem(_ item: CustomTemplateItem) {
        if let cacheDir = try? customCacheDir() {
            let file = cacheDir.appendingPathComponent("\(item.id)_\(item.fileName)")
            try? FileManager.default.removeItem(at: file)
        }
        var items = savedCustomItems()
        items.removeAll { $0.id == item.id }
        saveCustomItems(items)
    }

    static func savedCustomItems() -> [CustomTemplateItem] {
        guard let data = UserDefaults.standard.data(forKey: customItemsKey),
              let decoded = try? JSONDecoder().decode([CustomTemplateItem].self, from: data)
        else { return [] }
        return decoded
    }

    static func saveCustomItems(_ items: [CustomTemplateItem]) {
        if let data = try? JSONEncoder().encode(items) {
            UserDefaults.standard.set(data, forKey: customItemsKey)
        }
    }

    static func load(_ preset: SafetyBindmountPreset) -> String? {
        guard let folder = try? dir() else { return nil }
        let file = folder.appendingPathComponent(preset.title.lowercased())
        return try? String(contentsOf: file, encoding: .utf8)
    }

    static func hasLocal(_ preset: SafetyBindmountPreset) -> Bool {
        load(preset) != nil
    }

    static func savedTargetPaths() -> [String: String] {
        UserDefaults.standard.dictionary(forKey: pathPrefsKey) as? [String: String] ?? [:]
    }

    static func saveTargetPath(_ path: String, for preset: SafetyBindmountPreset) {
        var map = savedTargetPaths()
        let trimmed = path.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            map.removeValue(forKey: preset.rawValue)
        } else {
            map[preset.rawValue] = trimmed
        }
        UserDefaults.standard.set(map, forKey: pathPrefsKey)
    }
}

enum Keychain {
    static func write(_ key: String, _ data: Data) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrAccount as String: key]
        SecItemDelete(query as CFDictionary)
        var add = query
        add[kSecValueData as String] = data
        add[kSecAttrAccessible as String] =
            kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(add as CFDictionary, nil)
    }

    static func read(_ key: String) -> Data? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrAccount as String: key,
            kSecReturnData as String: true]
        var result: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &result)
                == errSecSuccess else { return nil }
        return result as? Data
    }
}

final class Store: ObservableObject {
    // Urutan array profiles = urutan server di mana-mana (Server,
    // Hosts/SFTP, Metrics, Container, Terminal).
    @Published var profiles: [HostProfile] = []
    @Published var groups: [ServerGroup] = []
    @Published var bookmarks: [Bookmark] = []
    @Published var theme: String = UserDefaults.standard.string(forKey: "theme") ?? "system"

    init() { load() }

    func load() {
        if let data = Keychain.read("profiles_v1")
            ?? UserDefaults.standard.data(forKey: "profiles_v1"),
           let decoded = try? JSONDecoder().decode([HostProfile].self, from: data) {
            profiles = decoded
        }
        ProfileRegistry.update(profiles)
        if let data = UserDefaults.standard.data(forKey: "server_groups_v1"),
           let decoded = try? JSONDecoder()
               .decode([ServerGroup].self, from: data) {
            groups = decoded
        }
        if let data = UserDefaults.standard.data(forKey: "bookmarks_v1"),
           let decoded = try? JSONDecoder().decode([Bookmark].self, from: data) {
            // Bookmark global: gabung duplikat path yang sama dari
            // akun berbeda, scope lama dinormalkan.
            var seen = Set<String>()
            bookmarks = decoded.compactMap { b in
                let key = b.path + "|" + String(b.isDir)
                guard seen.insert(key).inserted else { return nil }
                return Bookmark(scope: "global", name: b.name,
                                path: b.path, isDir: b.isDir)
            }
        }
    }

    func saveProfiles() {
        ProfileRegistry.update(profiles)
        if let data = try? JSONEncoder().encode(profiles) {
            Keychain.write("profiles_v1", data)
            UserDefaults.standard.removeObject(forKey: "profiles_v1")
        }
    }

    func saveGroups() {
        if let data = try? JSONEncoder().encode(groups) {
            UserDefaults.standard.set(data, forKey: "server_groups_v1")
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
        // Bersihkan referensi bastion/failover yang menggantung;
        // keanggotaan group ikut hilang bersama profile-nya.
        for i in profiles.indices {
            if profiles[i].bastionId == profile.id {
                profiles[i].bastionId = nil
            }
            if profiles[i].failoverBastionId == profile.id {
                profiles[i].failoverBastionId = nil
            }
        }
        saveProfiles()
    }

    // Reorder subset yang sedang tampil (chip group/search): subset
    // diurut ulang di slot-slot yang memang ditempatinya, profile di
    // luar subset tidak bergeser.
    func moveProfiles(subsetIds: [String], from source: IndexSet,
                      to destination: Int) {
        var subset = subsetIds.compactMap { id in
            profiles.first { $0.id == id }
        }
        guard subset.count == subsetIds.count else { return }
        subset.move(fromOffsets: source, toOffset: destination)
        var iterator = subset.makeIterator()
        let subsetSet = Set(subsetIds)
        profiles = profiles.map { profile in
            subsetSet.contains(profile.id)
                ? (iterator.next() ?? profile) : profile
        }
        saveProfiles()
    }

    func upsertGroup(_ group: ServerGroup) {
        if let i = groups.firstIndex(where: { $0.id == group.id }) {
            groups[i] = group
        } else {
            groups.append(group)
        }
        saveGroups()
    }

    func deleteGroup(_ group: ServerGroup) {
        groups.removeAll { $0.id == group.id }
        for i in profiles.indices where profiles[i].groupId == group.id {
            profiles[i].groupId = nil
        }
        saveGroups()
        saveProfiles()
    }

    func moveGroups(subsetIds: [String], from source: IndexSet,
                    to destination: Int) {
        var subset = subsetIds.compactMap { id in
            groups.first { $0.id == id }
        }
        guard subset.count == subsetIds.count else { return }
        subset.move(fromOffsets: source, toOffset: destination)
        var iterator = subset.makeIterator()
        let subsetSet = Set(subsetIds)
        groups = groups.map { group in
            subsetSet.contains(group.id)
                ? (iterator.next() ?? group) : group
        }
        saveGroups()
    }

    // Checklist anggota group: yang dicentang masuk group ini
    // (pindah dari group lain bila ada), anggota lama yang tidak
    // dicentang keluar group.
    func assignGroupMembers(groupId: String, memberIds: Set<String>) {
        for i in profiles.indices where profiles[i].isSSH {
            if memberIds.contains(profiles[i].id) {
                profiles[i].groupId = groupId
            } else if profiles[i].groupId == groupId {
                profiles[i].groupId = nil
            }
        }
        saveProfiles()
    }

    func groupMembers(_ groupId: String) -> [HostProfile] {
        profiles.filter { $0.groupId == groupId }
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
    // Jenis kegagalan koneksi SSH menentukan failover: hanya
    // network/timeout/channel yang boleh failover; auth, host key,
    // dan private key tidak (jalur cadangan akan gagal sama persis
    // atau menyembunyikan masalah keamanan).
    case authentication(String)
    case hostKey(String)
    case privateKey(String)
    case configuration(String)
    case network(String)

    var errorDescription: String? {
        switch self {
        case .message(let m), .authentication(let m), .hostKey(let m),
             .privateKey(let m), .configuration(let m), .network(let m):
            return m
        }
    }

    var allowsFailover: Bool {
        switch self {
        case .authentication, .hostKey, .privateKey: return false
        case .message, .configuration, .network: return true
        }
    }

    // Bungkus ulang dengan konteks hop/jalur tanpa mengubah jenisnya.
    func prefixed(_ prefix: String) -> RemoteError {
        let text = prefix + (errorDescription ?? "")
        switch self {
        case .message: return .message(text)
        case .authentication: return .authentication(text)
        case .hostKey: return .hostKey(text)
        case .privateKey: return .privateKey(text)
        case .configuration: return .configuration(text)
        case .network: return .network(text)
        }
    }
}

// Hasil perintah shell yang exit code-nya ikut tertangkap dari
// marker "[exit N]" di akhir output. exitCode nil = marker tidak
// kembali (shell mati sebelum wrapper sempat mencetaknya, mis.
// syntax error script) — itu BUKAN sukses.
struct CapturedCommandOutput {
    let output: String
    let exitCode: Int?

    var succeeded: Bool { exitCode == 0 }

    // Output + marker exit, format yang selama ini dikembalikan
    // run()/execRemote() dan di-parse caller lama (metrics,
    // container, AI run_script, extract/listArchive).
    var displayText: String {
        guard let exitCode else { return output }
        let separator = output.isEmpty || output.hasSuffix("\n")
            ? "" : "\n"
        return output + separator + "[exit \(exitCode)]"
    }
}

// Trust-on-first-use host key pinning: koneksi pertama menyimpan
// fingerprint SHA256 host key, koneksi berikutnya ditolak kalau key
// berubah. Pin bisa dihapus dari Settings > Known Hosts (mis. sesudah
// VM ter-replace dan host key memang berganti).
final class HostKeyPinValidator: NIOSSHClientServerAuthenticationDelegate,
    @unchecked Sendable {
    private let storeKey: String
    private let expected: String
    private let endpoint: String

    convenience init(profile: HostProfile) {
        self.init(profile: profile, host: profile.host, port: profile.port)
    }

    // Validator per endpoint: tiap hop bastion dan endpoint failover
    // punya pin sendiri (key menyertakan host:port). Fingerprint
    // manual di profile hanya berlaku untuk endpoint utamanya;
    // endpoint lain (mis. host backup) TOFU ke pin endpoint itu.
    init(profile: HostProfile, host: String, port: Int) {
        storeKey = Self.storeKey(host: host, port: port)
        endpoint = "\(host):\(port)"
        expected = (host == profile.host && port == profile.port)
            ? profile.fingerprint
                .trimmingCharacters(in: .whitespacesAndNewlines)
            : ""
    }

    static func storeKey(host: String, port: Int) -> String {
        "hostkey_pin_\(host)_\(port)"
    }

    static func storeKey(_ profile: HostProfile) -> String {
        storeKey(host: profile.host, port: profile.port)
    }

    static func storedFingerprint(_ profile: HostProfile) -> String {
        let pinned = profile.fingerprint
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if !pinned.isEmpty { return pinned }
        return UserDefaults.standard.string(forKey: storeKey(profile)) ?? ""
    }

    static func clearPin(_ profile: HostProfile) {
        UserDefaults.standard.removeObject(forKey: storeKey(profile))
    }

    static func fingerprint(ofOpenSSHKey presented: String) -> String {
        let parts = presented.split(separator: " ")
        guard parts.count >= 2,
              let blob = Data(base64Encoded: String(parts[1]))
        else { return presented }
        let digest = Data(SHA256.hash(data: blob))
            .base64EncodedString()
            .trimmingCharacters(in: CharacterSet(charactersIn: "="))
        return "SHA256:" + digest
    }

    func validateHostKey(
        hostKey: NIOSSHPublicKey,
        validationCompletePromise: EventLoopPromise<Void>
    ) {
        let presented = String(openSSHPublicKey: hostKey)
        let fingerprint = Self.fingerprint(ofOpenSSHKey: presented)
        let pinned = expected.isEmpty
            ? UserDefaults.standard.string(forKey: storeKey) : expected
        if let pinned, !pinned.isEmpty {
            if pinned == fingerprint || pinned == presented {
                validationCompletePromise.succeed(())
            } else {
                validationCompletePromise.fail(RemoteError.hostKey(
                    "Host key \(endpoint) berubah (sekarang "
                    + "\(fingerprint)). Kalau VM memang baru ter-replace, "
                    + "hapus pin lama di Settings > Known Hosts, lalu "
                    + "sambung lagi."))
            }
        } else {
            UserDefaults.standard.set(fingerprint, forKey: storeKey)
            validationCompletePromise.succeed(())
        }
    }
}

// MARK: - Proxy SOCKS5 / HTTP CONNECT (hop terluar)
//
// Citadel 0.12.1 mengekspos SSHClient.connect(on:settings:) untuk
// channel yang sudah tersambung (mis. lewat proxy). Handler ini
// melakukan handshake proxy di channel NIO mentah, menahan semua
// byte sampai tunnel terbuka, lalu menyerahkan channel ke Citadel.
//
// Byte sisa sesudah reply proxy (banner SSH server bisa tiba dalam
// paket yang sama) TIDAK dibuang: ditahan sebagai leftover dan baru
// diteruskan ke pipeline sesudah handler SSH terbukti terpasang,
// ditandai write outbound pertama dari SSH client (banner client).
// Sesudah leftover terkirim handler melepas dirinya dari pipeline.
struct ProxyConfig {
    let type: String   // "socks5" | "http"
    let host: String
    let port: Int
    let user: String
    let password: String

    var label: String {
        (type == "socks5" ? "Proxy SOCKS5 " : "Proxy HTTP CONNECT ")
            + "\(host):\(port)"
    }

    init?(profile: HostProfile) {
        guard profile.hasProxy else { return nil }
        type = profile.resolvedProxyType
        host = (profile.proxyHost ?? "")
            .trimmingCharacters(in: .whitespaces)
        port = profile.resolvedProxyPort
        user = (profile.proxyUser ?? "")
            .trimmingCharacters(in: .whitespaces)
        password = profile.proxyPassword ?? ""
    }
}

final class ProxyHandshakeHandler: ChannelInboundHandler,
    ChannelOutboundHandler, RemovableChannelHandler,
    @unchecked Sendable {
    typealias InboundIn = ByteBuffer
    typealias InboundOut = ByteBuffer
    typealias OutboundIn = ByteBuffer
    typealias OutboundOut = ByteBuffer

    private enum State {
        case greeting, socksAuth, socksConnect, httpConnect
        case tunnelOpen      // handshake selesai, leftover ditahan
        case passthrough     // leftover terkirim, menunggu dilepas
        case failed
    }

    private let config: ProxyConfig
    private let targetHost: String
    private let targetPort: Int
    private var state: State
    private var buffer = ByteBufferAllocator().buffer(capacity: 4096)
    private var leftover: ByteBuffer?
    private var readyPromise: EventLoopPromise<Void>?
    private var timeoutTask: Scheduled<Void>?
    private weak var handlerContext: ChannelHandlerContext?

    init(config: ProxyConfig, targetHost: String, targetPort: Int) {
        self.config = config
        self.targetHost = targetHost
        self.targetPort = targetPort
        state = config.type == "socks5" ? .greeting : .httpConnect
    }

    func attach(eventLoop: EventLoop) {
        readyPromise = eventLoop.makePromise(of: Void.self)
    }

    var readyFuture: EventLoopFuture<Void>? { readyPromise?.futureResult }

    func handlerAdded(context: ChannelHandlerContext) {
        handlerContext = context
    }

    func channelActive(context: ChannelHandlerContext) {
        handlerContext = context
        timeoutTask = context.eventLoop.scheduleTask(in: .seconds(15)) {
            [weak self] in
            guard let self, self.state != .tunnelOpen,
                  self.state != .passthrough, self.state != .failed
            else { return }
            self.fail(context, RemoteError.network(
                "\(self.config.label): timeout handshake proxy "
                + "(15 detik) ke \(self.targetHost):\(self.targetPort)"))
            context.close(promise: nil)
        }
        switch config.type {
        case "socks5":
            // Greeting: VER=5, metode no-auth (+ user/pass bila ada).
            var greeting: [UInt8] = [0x05, 0x01, 0x00]
            if !config.user.isEmpty {
                greeting = [0x05, 0x02, 0x00, 0x02]
            }
            send(context, greeting)
        default:
            send(context, Array(httpConnectRequest().utf8))
        }
        context.fireChannelActive()
    }

    private func httpConnectRequest() -> String {
        let authority = targetHost.contains(":")
            ? "[\(targetHost)]:\(targetPort)"
            : "\(targetHost):\(targetPort)"
        var request = "CONNECT \(authority) HTTP/1.1\r\n"
            + "Host: \(authority)\r\n"
            + "Proxy-Connection: keep-alive\r\n"
        if !config.user.isEmpty {
            let credential = Data(
                "\(config.user):\(config.password)".utf8)
                .base64EncodedString()
            request += "Proxy-Authorization: Basic \(credential)\r\n"
        }
        request += "\r\n"
        return request
    }

    func channelRead(context: ChannelHandlerContext, data: NIOAny) {
        var incoming = unwrapInboundIn(data)
        switch state {
        case .passthrough:
            context.fireChannelRead(wrapInboundOut(incoming))
        case .tunnelOpen:
            // SSH handler belum tentu terpasang; tahan semua byte
            // sebagai leftover sampai write outbound pertama.
            if leftover == nil {
                leftover = incoming
            } else {
                leftover!.writeBuffer(&incoming)
            }
        case .failed:
            break
        default:
            buffer.writeBuffer(&incoming)
            process(context)
        }
    }

    func channelInactive(context: ChannelHandlerContext) {
        if state != .tunnelOpen, state != .passthrough,
           state != .failed {
            fail(context, RemoteError.network(
                "\(config.label): proxy menutup koneksi sebelum "
                + "tunnel ke \(targetHost):\(targetPort) terbuka"))
        }
        context.fireChannelInactive()
    }

    func errorCaught(context: ChannelHandlerContext, error: Error) {
        if state != .tunnelOpen, state != .passthrough,
           state != .failed {
            fail(context, RemoteError.network(
                "\(config.label): \(error)"))
        } else {
            context.fireErrorCaught(error)
        }
        context.close(promise: nil)
    }

    // Write outbound pertama sesudah tunnel terbuka berasal dari
    // handler SSH Citadel (banner client) — bukti handler SSH sudah
    // terpasang di pipeline sesudah handler ini. Saat itulah leftover
    // (banner server) aman diteruskan ke hilir.
    func write(context: ChannelHandlerContext, data: NIOAny,
               promise: EventLoopPromise<Void>?) {
        context.write(data, promise: promise)
        if state == .tunnelOpen {
            state = .passthrough
            if var pending = leftover, pending.readableBytes > 0 {
                leftover = nil
                context.fireChannelRead(wrapInboundOut(pending))
            }
            // Lepas diri dari pipeline; byte berikutnya mengalir
            // langsung socket <-> handler SSH.
            context.eventLoop.execute {
                context.pipeline.removeHandler(context: context)
                    .whenFailure { _ in }
            }
        }
    }

    func flush(context: ChannelHandlerContext) {
        context.flush()
    }

    private func send(_ context: ChannelHandlerContext,
                      _ bytes: [UInt8]) {
        var out = context.channel.allocator.buffer(capacity: bytes.count)
        out.writeBytes(bytes)
        context.writeAndFlush(wrapOutboundOut(out), promise: nil)
    }

    private func fail(_ context: ChannelHandlerContext,
                      _ error: RemoteError) {
        guard state != .failed else { return }
        state = .failed
        timeoutTask?.cancel()
        readyPromise?.fail(error)
        readyPromise = nil
    }

    private func tunnelOpened(_ context: ChannelHandlerContext) {
        state = .tunnelOpen
        timeoutTask?.cancel()
        if buffer.readableBytes > 0 {
            leftover = buffer
        }
        buffer = context.channel.allocator.buffer(capacity: 0)
        readyPromise?.succeed(())
        readyPromise = nil
    }

    private func peekBytes() -> [UInt8] {
        buffer.getBytes(at: buffer.readerIndex,
                        length: buffer.readableBytes) ?? []
    }

    private func consume(_ count: Int) {
        buffer.moveReaderIndex(forwardBy: count)
    }

    private func process(_ context: ChannelHandlerContext) {
        switch state {
        case .greeting:
            let bytes = peekBytes()
            guard bytes.count >= 2 else { return }
            guard bytes[0] == 0x05 else {
                return failAndClose(context, RemoteError.network(
                    "\(config.label): balasan greeting bukan SOCKS5 "
                    + "(versi \(bytes[0]))"))
            }
            consume(2)
            switch bytes[1] {
            case 0x00:
                state = .socksConnect
                sendSocksConnect(context)
                process(context)
            case 0x02:
                guard !config.user.isEmpty else {
                    return failAndClose(context, RemoteError.authentication(
                        "\(config.label): proxy meminta username/password "
                        + "tetapi kredensial proxy kosong"))
                }
                state = .socksAuth
                sendSocksAuth(context)
                process(context)
            case 0xFF:
                failAndClose(context, RemoteError.authentication(
                    "\(config.label): proxy menolak semua metode auth "
                    + "yang ditawarkan"))
            default:
                failAndClose(context, RemoteError.network(
                    "\(config.label): metode auth SOCKS5 tidak dikenal "
                    + "(\(bytes[1]))"))
            }
        case .socksAuth:
            let bytes = peekBytes()
            guard bytes.count >= 2 else { return }
            consume(2)
            guard bytes[1] == 0 else {
                return failAndClose(context, RemoteError.authentication(
                    "\(config.label): username/password proxy ditolak"))
            }
            state = .socksConnect
            sendSocksConnect(context)
            process(context)
        case .socksConnect:
            let bytes = peekBytes()
            guard bytes.count >= 4 else { return }
            guard bytes[0] == 0x05 else {
                return failAndClose(context, RemoteError.network(
                    "\(config.label): balasan CONNECT bukan SOCKS5"))
            }
            let addressLength: Int
            switch bytes[3] {
            case 0x01: addressLength = 4
            case 0x03:
                guard bytes.count >= 5 else { return }
                addressLength = 1 + Int(bytes[4])
            case 0x04: addressLength = 16
            default:
                return failAndClose(context, RemoteError.network(
                    "\(config.label): tipe alamat balasan SOCKS5 "
                    + "tidak dikenal (\(bytes[3]))"))
            }
            let replyLength = 4 + addressLength + 2
            guard bytes.count >= replyLength else { return }
            let replyCode = bytes[1]
            consume(replyLength)
            guard replyCode == 0 else {
                return failAndClose(context, RemoteError.network(
                    "\(config.label): CONNECT ke "
                    + "\(targetHost):\(targetPort) ditolak proxy "
                    + "(SOCKS5 reply \(replyCode): "
                    + "\(Self.socksReplyMeaning(replyCode)))"))
            }
            tunnelOpened(context)
        case .httpConnect:
            let bytes = peekBytes()
            if bytes.count > 65_536 {
                return failAndClose(context, RemoteError.network(
                    "\(config.label): header balasan CONNECT terlalu "
                    + "besar tanpa akhir header"))
            }
            guard let headerEnd = Self.headerTerminatorIndex(bytes)
            else { return }
            let header = String(
                decoding: bytes[..<headerEnd], as: UTF8.self)
            let statusLine = header.split(separator: "\r\n").first
                .map(String.init) ?? ""
            let fields = statusLine.split(separator: " ")
            let statusCode = fields.count >= 2 ? Int(fields[1]) : nil
            consume(headerEnd + 4)
            switch statusCode {
            case 200:
                tunnelOpened(context)
            case 407:
                failAndClose(context, RemoteError.authentication(
                    "\(config.label): proxy meminta auth / kredensial "
                    + "proxy ditolak (HTTP 407)"))
            default:
                failAndClose(context, RemoteError.network(
                    "\(config.label): CONNECT ke "
                    + "\(targetHost):\(targetPort) gagal: "
                    + (statusLine.isEmpty ? "balasan tidak dikenal"
                                          : statusLine)))
            }
        case .tunnelOpen, .passthrough, .failed:
            break
        }
    }

    private func failAndClose(_ context: ChannelHandlerContext,
                              _ error: RemoteError) {
        fail(context, error)
        context.close(promise: nil)
    }

    private func sendSocksAuth(_ context: ChannelHandlerContext) {
        // RFC 1929: VER=1, ULEN, user, PLEN, password.
        let user = Array(config.user.utf8.prefix(255))
        let password = Array(config.password.utf8.prefix(255))
        var bytes: [UInt8] = [0x01, UInt8(user.count)]
        bytes += user
        bytes.append(UInt8(password.count))
        bytes += password
        send(context, bytes)
    }

    private func sendSocksConnect(_ context: ChannelHandlerContext) {
        var bytes: [UInt8] = [0x05, 0x01, 0x00]
        if let ipv4 = Self.parseIPv4(targetHost) {
            bytes.append(0x01)
            bytes += ipv4
        } else {
            // Nama host (dan literal lain) dikirim sebagai domain;
            // resolusi dilakukan proxy, bukan HP.
            let domain = Array(targetHost.utf8.prefix(255))
            bytes.append(0x03)
            bytes.append(UInt8(domain.count))
            bytes += domain
        }
        bytes.append(UInt8((targetPort >> 8) & 0xFF))
        bytes.append(UInt8(targetPort & 0xFF))
        send(context, bytes)
    }

    private static func parseIPv4(_ host: String) -> [UInt8]? {
        let parts = host.split(separator: ".")
        guard parts.count == 4 else { return nil }
        var bytes: [UInt8] = []
        for part in parts {
            guard let value = UInt8(part) else { return nil }
            bytes.append(value)
        }
        return bytes
    }

    private static func headerTerminatorIndex(
        _ bytes: [UInt8]) -> Int? {
        guard bytes.count >= 4 else { return nil }
        for index in 0...(bytes.count - 4)
        where bytes[index] == 0x0D && bytes[index + 1] == 0x0A
            && bytes[index + 2] == 0x0D && bytes[index + 3] == 0x0A {
            return index
        }
        return nil
    }

    private static func socksReplyMeaning(_ code: UInt8) -> String {
        switch code {
        case 1: return "kegagalan umum proxy"
        case 2: return "koneksi tidak diizinkan aturan proxy"
        case 3: return "jaringan tujuan tidak terjangkau"
        case 4: return "host tujuan tidak terjangkau"
        case 5: return "koneksi ditolak tujuan"
        case 6: return "TTL kedaluwarsa"
        case 7: return "perintah tidak didukung proxy"
        case 8: return "tipe alamat tidak didukung proxy"
        default: return "kode tidak dikenal"
        }
    }
}

// Buka channel TCP ke proxy, selesaikan handshake, kembalikan channel
// siap diserahkan ke SSHClient.connect(on:settings:).
func connectViaProxy(
    _ config: ProxyConfig, targetHost: String, targetPort: Int
) async throws -> Channel {
    guard (1...65535).contains(config.port) else {
        throw RemoteError.configuration(
            "\(config.label): port proxy tidak valid")
    }
    let handler = ProxyHandshakeHandler(
        config: config, targetHost: targetHost, targetPort: targetPort)
    let bootstrap = ClientBootstrap(
        group: MultiThreadedEventLoopGroup.singleton)
        .channelOption(ChannelOptions.connectTimeout,
                       value: .seconds(15))
        .channelInitializer { channel in
            handler.attach(eventLoop: channel.eventLoop)
            return channel.pipeline.addHandler(handler)
        }
    let channel: Channel
    do {
        channel = try await bootstrap
            .connect(host: config.host, port: config.port).get()
    } catch {
        throw RemoteError.network(
            "\(config.label): tidak bisa menyambung ke proxy: \(error)")
    }
    guard let ready = handler.readyFuture else {
        channel.close(promise: nil)
        throw RemoteError.network(
            "\(config.label): handshake proxy tidak terpasang")
    }
    do {
        try await ready.get()
    } catch {
        channel.close(promise: nil)
        throw error
    }
    return channel
}

enum PathCheckKind { case any, file, dir }

// Hasil preflight path di VM. exists sudah disesuaikan kind yang
// diminta (mis. kind .dir pada path file -> exists=false), isDir dan
// mounted adalah keadaan mentah di VM, detail penjelasan manusianya.
struct PathCheck {
    let exists: Bool
    let isDir: Bool
    let mounted: Bool
    let detail: String
}

final class Remote {
    let profile: HostProfile
    private var ssh: SSHClient?
    // Client bastion tiap hop harus tetap hidup selama client target
    // dipakai: channel direct-tcpip target menumpang koneksi bastion.
    // Pemakai connectSSH langsung (Terminal) wajib menahan Remote ini.
    private var hopClients: [SSHClient] = []
    // Jalur yang benar-benar dipakai koneksi terakhir, mis.
    // "Utama: Bastion host:22 → Target 10.0.0.5:22" atau
    // "Failover: ... (utama gagal: ...)". Untuk status/log UI.
    private(set) var lastRouteDescription: String?

    init(profile: HostProfile) { self.profile = profile }

    private var cleanBase: String {
        profile.apiBase.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
    }

    // urlQueryAllowed tidak meng-encode &, =, +, #, ? sehingga nama
    // file/folder yang mengandung karakter itu memotong query path.
    private func queryValue(_ value: String) -> String {
        var allowed = CharacterSet.urlQueryAllowed
        allowed.remove(charactersIn: "&=+#?")
        return value.addingPercentEncoding(withAllowedCharacters: allowed)
            ?? value
    }

    private func api(_ method: String, _ path: String, body: Data? = nil, isJSON: Bool = false, timeout: TimeInterval = 60) async throws -> Data {
        guard let url = URL(string: cleanBase + path) else {
            throw RemoteError.message("URL tidak valid")
        }
        var req = URLRequest(url: url)
        req.httpMethod = method
        req.timeoutInterval = timeout
        req.setValue("Bearer \(profile.apiToken)", forHTTPHeaderField: "Authorization")
        if isJSON {
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        req.httpBody = body
        let (data, response) = try await URLSession.shared.data(for: req)
        if let http = response as? HTTPURLResponse, http.statusCode >= 400 {
            let text = String(data: data, encoding: .utf8) ?? ""
            throw RemoteError.message("HTTP \(http.statusCode) \(text)")
        }
        return data
    }

    static func pair(base: String, code: String) async throws -> String {
        let clean = base.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard let url = URL(string: clean + "/api/pair") else {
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

    // Auth per profile: tiap hop bastion login dengan kredensial
    // profile bastion itu sendiri, target dengan kredensial target.
    private func authMethod(for hop: HostProfile) throws
        -> SSHAuthenticationMethod {
        let key = hop.privateKey
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if !key.isEmpty {
            if let ed = try? Curve25519.Signing.PrivateKey(sshEd25519: key) {
                return .ed25519(username: hop.user, privateKey: ed)
            }
            if let rsa = try? Insecure.RSA.PrivateKey(sshRsa: key) {
                return .rsa(username: hop.user, privateKey: rsa)
            }
            throw RemoteError.privateKey(
                "Private key \(hop.name) tidak terbaca: pakai format "
                + "OpenSSH ed25519/RSA tanpa passphrase")
        }
        return .passwordBased(username: hop.user, password: hop.password)
    }

    func close() async {
        let target = ssh
        ssh = nil
        let hops = hopClients
        hopClients = []
        try? await target?.close()
        for hop in hops.reversed() { try? await hop.close() }
    }

    // Satu jalur koneksi: endpoint target + bastion (boleh berantai
    // lewat bastionId milik bastion itu sendiri).
    private struct SSHRoute {
        let host: String
        let port: Int
        let bastionId: String?
    }

    private var primaryRoute: SSHRoute {
        SSHRoute(host: profile.host, port: profile.port,
                 bastionId: profile.bastionId)
    }

    // Makna failover persis seperti keterangan di ProfileEditor:
    // host backup kosong = host+port utama yang sama tetapi lewat
    // bastion failover; host backup terisi = host itu dengan port
    // backup (kosong = 22), lewat bastion failover bila dipilih.
    private var failoverRoute: SSHRoute {
        let backupHost = (profile.failoverHost ?? "")
            .trimmingCharacters(in: .whitespaces)
        if backupHost.isEmpty {
            return SSHRoute(host: profile.host, port: profile.port,
                            bastionId: profile.failoverBastionId)
        }
        return SSHRoute(host: backupHost,
                        port: profile.failoverPort ?? 22,
                        bastionId: profile.failoverBastionId)
    }

    // Deskripsi jalur untuk error/status, di-resolve dari registry
    // tanpa menyambung. Rantai yang putus/siklus disebut apa adanya.
    private func routeDescription(_ route: SSHRoute) -> String {
        var chain: [String] = []
        var seen: Set<String> = [profile.id]
        var bastionId = route.bastionId
        while let id = bastionId,
              !id.trimmingCharacters(in: .whitespaces).isEmpty {
            if !seen.insert(id).inserted {
                chain.append("(siklus bastion)")
                break
            }
            guard let bastion = ProfileRegistry.profile(id: id) else {
                chain.append("(bastion tidak ditemukan)")
                break
            }
            chain.append("\(bastion.name) \(bastion.host):\(bastion.port)")
            bastionId = bastion.bastionId
        }
        chain.append("\(profile.name) \(route.host):\(route.port)")
        if let proxy = ProxyConfig(profile: profile) {
            chain.insert(proxy.label, at: 0)
        }
        return chain.joined(separator: " → ")
    }

    func connectSSH() async throws -> SSHClient {
        if let ssh, ssh.isConnected { return ssh }
        if ssh != nil || !hopClients.isEmpty { await close() }
        let primary = primaryRoute
        do {
            let result = try await connectRoute(
                target: profile, route: primary,
                visited: [profile.id],
                proxy: ProxyConfig(profile: profile),
                deadline: Date().addingTimeInterval(30))
            ssh = result.client
            hopClients = result.hops
            lastRouteDescription = "Utama: " + routeDescription(primary)
            return result.client
        } catch let primaryError as RemoteError {
            guard profile.hasFailover, primaryError.allowsFailover else {
                throw primaryError.prefixed(
                    "Koneksi utama gagal [\(routeDescription(primary))]: ")
            }
            let backup = failoverRoute
            do {
                let result = try await connectRoute(
                    target: profile, route: backup,
                    visited: [profile.id],
                    proxy: ProxyConfig(profile: profile),
                    deadline: Date().addingTimeInterval(30))
                ssh = result.client
                hopClients = result.hops
                lastRouteDescription = "Failover: "
                    + routeDescription(backup)
                    + " (utama gagal: "
                    + (primaryError.errorDescription ?? "") + ")"
                return result.client
            } catch let backupError as RemoteError {
                throw RemoteError.network(
                    "Koneksi utama gagal [\(routeDescription(primary))]: "
                    + (primaryError.errorDescription ?? "")
                    + "; failover juga gagal "
                    + "[\(routeDescription(backup))]: "
                    + (backupError.errorDescription ?? ""))
            }
        }
    }

    // Sambung satu jalur. Tanpa bastion: SSHClient.connect langsung.
    // Dengan bastion: sambung rantai bastion dulu (rekursif, auth +
    // host key TOFU per hop), lalu bastionClient.jump(to:) membuka
    // channel direct-tcpip ke target dan handshake SSH di atasnya.
    // Semua kegagalan keluar sebagai RemoteError berjenis, kecuali
    // CancellationError yang diteruskan apa adanya.
    // Proxy hanya untuk koneksi langsung pertama (hop terluar):
    // diteruskan turun rekursi bastion dan dipakai di satu-satunya
    // connect langsung; hop jump berikutnya lewat direct-tcpip.
    private func connectRoute(
        target: HostProfile, route: SSHRoute,
        visited: Set<String>, proxy: ProxyConfig?, deadline: Date
    ) async throws -> (client: SSHClient, hops: [SSHClient]) {
        let host = route.host.trimmingCharacters(in: .whitespaces)
        guard !host.isEmpty else {
            throw RemoteError.configuration(
                "Host \(target.name) kosong")
        }
        guard (1...65535).contains(route.port) else {
            throw RemoteError.configuration(
                "Port \(target.name) tidak valid: \(route.port)")
        }
        let bastionId = (route.bastionId ?? "")
            .trimmingCharacters(in: .whitespaces)
        if bastionId.isEmpty {
            let client = try await connectHop(
                target: target, host: host, port: route.port,
                via: nil, proxy: proxy, deadline: deadline)
            return (client, [])
        }
        if visited.contains(bastionId) {
            throw RemoteError.configuration(
                "Rantai bastion \(target.name) membentuk siklus")
        }
        guard let bastion = ProfileRegistry.profile(id: bastionId) else {
            throw RemoteError.configuration(
                "Bastion untuk \(target.name) tidak ditemukan "
                + "(mungkin sudah dihapus); pilih bastion lain di "
                + "editor server")
        }
        guard bastion.isSSH else {
            throw RemoteError.configuration(
                "Bastion \(bastion.name) bukan profile SSH/SFTP")
        }
        let bastionRoute = SSHRoute(host: bastion.host,
                                    port: bastion.port,
                                    bastionId: bastion.bastionId)
        let upstream: (client: SSHClient, hops: [SSHClient])
        do {
            upstream = try await connectRoute(
                target: bastion, route: bastionRoute,
                visited: visited.union([bastionId]),
                proxy: proxy, deadline: deadline)
        } catch let error as RemoteError {
            throw error.prefixed("Bastion \(bastion.name): ")
        }
        do {
            let client = try await connectHop(
                target: target, host: host, port: route.port,
                via: upstream.client, proxy: nil, deadline: deadline)
            return (client, upstream.hops + [upstream.client])
        } catch {
            // Jump gagal: tutup rantai bastion supaya tidak bocor
            // sebelum failover dicoba dari awal.
            try? await upstream.client.close()
            for hop in upstream.hops.reversed() {
                try? await hop.close()
            }
            throw error
        }
    }

    private func connectHop(
        target: HostProfile, host: String, port: Int,
        via bastionClient: SSHClient?, proxy: ProxyConfig?,
        deadline: Date
    ) async throws -> SSHClient {
        let method = try authMethod(for: target)
        let remaining = deadline.timeIntervalSinceNow
        guard remaining > 1 else {
            throw RemoteError.network(
                "Timeout menyambung \(target.name) \(host):\(port) "
                + "(batas jalur 30 detik)")
        }
        var settings = SSHClientSettings(
            host: host,
            port: port,
            authenticationMethod: { method },
            hostKeyValidator: .custom(HostKeyPinValidator(
                profile: target, host: host, port: port)))
        settings.connectTimeout = .seconds(
            Int64(max(1, min(15, remaining))))
        let started = Date()
        do {
            return try await withConnectTimeout(
                seconds: min(15, remaining),
                label: "\(target.name) \(host):\(port)"
            ) {
                if let bastionClient {
                    return try await bastionClient.jump(to: settings)
                }
                if let proxy {
                    let channel = try await connectViaProxy(
                        proxy, targetHost: host, targetPort: port)
                    do {
                        return try await SSHClient.connect(
                            on: channel, settings: settings)
                    } catch {
                        channel.close(promise: nil)
                        throw error
                    }
                }
                return try await SSHClient.connect(to: settings)
            }
        } catch let error as RemoteError {
            throw error
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            throw Self.classifyConnectError(
                error, target: target, host: host, port: port,
                elapsed: Date().timeIntervalSince(started),
                viaBastion: bastionClient != nil)
        }
    }

    // Petakan error Citadel/NIOSSH/NIO ke jenis failover. Auth yang
    // ditolak server datang cepat sebagai allAuthenticationOptionsFailed;
    // marker AuthenticationFailed dari Citadel adalah timer handshake
    // 10 detiknya, jadi yang datang lambat (>= 9 dtk) diperlakukan
    // sebagai timeout network, yang cepat sebagai penolakan auth.
    private static func classifyConnectError(
        _ error: Error, target: HostProfile, host: String, port: Int,
        elapsed: TimeInterval, viaBastion: Bool
    ) -> RemoteError {
        let raw = "\(error)"
        let lower = raw.lowercased()
        let whereText = viaBastion
            ? "jump ke \(target.name) \(host):\(port)"
            : "\(target.name) \(host):\(port)"
        if lower.contains("allauthenticationoptionsfailed")
            || lower.contains("permission denied")
            || lower.contains("authentication failed") {
            return .authentication(
                "Auth \(whereText) ditolak (user/password/key salah): "
                + raw)
        }
        if lower.contains("authenticationfailed") {
            if elapsed >= 9 {
                return .network(
                    "Timeout handshake SSH \(whereText) "
                    + "(\(Int(elapsed)) detik): " + raw)
            }
            return .authentication(
                "Auth \(whereText) ditolak (user/password/key salah): "
                + raw)
        }
        // Sisanya network/timeout/channel: connectTimeout, refused,
        // DNS, channelCreationFailed (direct-tcpip ditolak bastion),
        // Disconnected, dsb. — semuanya boleh failover.
        return .network("Gagal menyambung \(whereText): " + raw)
    }

    // Timeout keras per hop: Citadel connectTimeout hanya menutup
    // TCP connect langsung, bukan handshake/jump. Yang kalah balapan
    // ditutup begitu akhirnya tersambung supaya tidak bocor.
    private func withConnectTimeout(
        seconds: TimeInterval, label: String,
        operation: @escaping () async throws -> SSHClient
    ) async throws -> SSHClient {
        final class Box: @unchecked Sendable {
            let lock = NSLock()
            var continuation: CheckedContinuation<SSHClient, Error>?
            var finished = false
            func resume(_ result: Result<SSHClient, Error>) {
                lock.lock()
                if finished {
                    lock.unlock()
                    if case .success(let late) = result {
                        Task.detached { try? await late.close() }
                    }
                    return
                }
                finished = true
                let pending = continuation
                continuation = nil
                lock.unlock()
                pending?.resume(with: result)
            }
        }
        let box = Box()
        return try await withCheckedThrowingContinuation { continuation in
            box.continuation = continuation
            Task.detached {
                do { box.resume(.success(try await operation())) }
                catch { box.resume(.failure(error)) }
            }
            Task.detached {
                try? await Task.sleep(
                    nanoseconds: UInt64(max(1, seconds) * 1_000_000_000))
                box.resume(.failure(RemoteError.network(
                    "Timeout menyambung \(label) "
                    + "(\(Int(seconds)) detik)")))
            }
        }
    }

    func list(_ path: String) async throws -> [FileEntry] {
        if profile.isApi {
            let encoded = queryValue(path)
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
        let client = try await connectSSH()
        let sftp = try await client.openSFTP()
        let names = try await sftp.listDirectory(atPath: path)
        try? await sftp.close()
        let components = names.flatMap(\.components)
        return components.filter { $0.filename != "." && $0.filename != ".." }.map { file in
            let full = path.hasSuffix("/") ? path + file.filename
                                           : path + "/" + file.filename
            let mode = file.attributes.permissions ?? 0
            let isDir = (mode & 0o170000) == 0o040000 || file.longname.hasPrefix("d")
            return FileEntry(
                name: file.filename, path: full,
                isDir: isDir,
                size: Int64(file.attributes.size ?? 0))
        }.sorted { ($0.isDir ? 0 : 1, $0.name.lowercased()) < ($1.isDir ? 0 : 1, $1.name.lowercased()) }
    }

    func readText(_ entry: FileEntry) async throws -> String {
        if profile.isApi {
            let encoded = queryValue(entry.path)
            let data = try await api("GET", "/api/read?path=\(encoded)")
            let json = try JSONSerialization.jsonObject(with: data) as? [String: Any]
            return json?["content"] as? String ?? ""
        }
        let client = try await connectSSH()
        let sftp = try await client.openSFTP()
        let buffer = try await sftp.withFile(filePath: entry.path, flags: .read) { file in
            try await file.readAll()
        }
        try? await sftp.close()
        return String(decoding: buffer.readableBytesView, as: UTF8.self)
    }

    func writeText(_ path: String, _ content: String) async throws {
        if profile.isApi {
            let body = try JSONSerialization.data(
                withJSONObject: ["path": path, "content": content])
            _ = try await api("PUT", "/api/write", body: body, isJSON: true)
            return
        }
        let client = try await connectSSH()
        let sftp = try await client.openSFTP()
        try await sftp.withFile(
            filePath: path, flags: [.write, .create, .truncate]
        ) { file in
            try await file.write(ByteBuffer(string: content), at: 0)
        }
        try? await sftp.close()
    }

    func mkdir(_ path: String) async throws {
        if profile.isApi {
            let body = try JSONSerialization.data(withJSONObject: ["path": path])
            _ = try await api("POST", "/api/mkdir", body: body, isJSON: true)
            return
        }
        _ = try await run("mkdir -p \(shellQuote(path))")
    }

    func createFile(_ path: String) async throws {
        if profile.isApi {
            let body = try JSONSerialization.data(withJSONObject: ["path": path])
            _ = try await api("POST", "/api/create", body: body, isJSON: true)
            return
        }
        _ = try await run("touch \(shellQuote(path))")
    }

    func rename(_ from: String, _ to: String) async throws {
        if profile.isApi {
            let body = try JSONSerialization.data(
                withJSONObject: ["from": from, "to": to])
            _ = try await api("POST", "/api/rename", body: body, isJSON: true)
            return
        }
        _ = try await run("mv \(shellQuote(from)) \(shellQuote(to))")
    }

    func delete(_ path: String) async throws {
        if profile.isApi {
            let encoded = queryValue(path)
            _ = try await api("DELETE", "/api/delete?path=\(encoded)")
            return
        }
        _ = try await run("rm -rf \(shellQuote(path))")
    }

    func compress(_ path: String, format: String) async throws -> String {
        _ = try await requirePath(path)
        if profile.isApi {
            let body = try JSONSerialization.data(
                withJSONObject: ["path": path, "format": format])
            let data = try await api("POST", "/api/compress", body: body, isJSON: true)
            let json = try JSONSerialization.jsonObject(with: data) as? [String: Any]
            return json?["path"] as? String ?? (path + "." + format)
        }
        let parent = (path as NSString).deletingLastPathComponent
        let name = (path as NSString).lastPathComponent
        // Folder apa pun bisa di-compress (termasuk /opt dan subfolder
        // EROFS); root "/" sendiri tidak.
        guard !name.isEmpty, path != "/" else {
            throw RemoteError.message("Folder root tidak bisa di-compress")
        }
        // Folder EROFS: arsip tidak bisa ditulis di sebelah sumber,
        // jadi fallback ke ~/workspace/backup-erofs yang writable.
        let fallbackDir = "/home/hatch/workspace/backup-erofs"
        let dest = path + "." + format
        let stamp = DateFormatter()
        stamp.dateFormat = "yyyyMMdd-HHmmss"
        let fallbackDest = fallbackDir + "/" + name + "-"
            + stamp.string(from: Date()) + "." + format
        let command: String
        if format == "zip" {
            command = "if [ -w \(shellQuote(parent)) ]; then cd \(shellQuote(parent)) && zip -qr \(shellQuote(name + ".zip")) \(shellQuote(name)) && echo \(shellQuote(dest)); else mkdir -p \(shellQuote(fallbackDir)) && cd \(shellQuote(parent)) && zip -qr \(shellQuote(fallbackDest)) \(shellQuote(name)) && echo \(shellQuote(fallbackDest)); fi"
        } else {
            command = "if [ -w \(shellQuote(parent)) ]; then tar -czf \(shellQuote(dest)) -C \(shellQuote(parent)) \(shellQuote(name)) && echo \(shellQuote(dest)); else mkdir -p \(shellQuote(fallbackDir)) && tar -czf \(shellQuote(fallbackDest)) -C \(shellQuote(parent)) \(shellQuote(name)) && echo \(shellQuote(fallbackDest)); fi"
        }
        let out = try await run(command)
        let written = out.split(separator: "\n").last.map(String.init) ?? dest
        return written.trimmingCharacters(in: .whitespaces)
    }

    static let archiveExtensions = [".tar.gz", ".tar.xz", ".tar.bz2",
        ".tgz", ".zip", ".tar", ".gz", ".7z", ".rar"]

    static func isArchive(_ name: String) -> Bool {
        let lower = name.lowercased()
        return archiveExtensions.contains { lower.hasSuffix($0) }
    }

    static func archiveStem(_ name: String) -> String {
        let lower = name.lowercased()
        for ext in archiveExtensions where lower.hasSuffix(ext) {
            return String(name.dropLast(ext.count))
        }
        return name
    }

    // Decompress semua isi arsip ke folder di sebelahnya (nama arsip
    // tanpa ekstensi) supaya isi tidak berserakan/menimpa file lain.
    // Folder induk EROFS/tidak writable: fallback ~/workspace/decompress.
    @discardableResult
    func extract(_ path: String) async throws -> String {
        _ = try await requirePath(path, kind: .file)
        if profile.isApi {
            let body = try JSONSerialization.data(withJSONObject: ["path": path])
            _ = try await api("POST", "/api/extract", body: body, isJSON: true)
            let parent = (path as NSString).deletingLastPathComponent
            let stem = Self.archiveStem((path as NSString).lastPathComponent)
            return parent == "/" ? "/" + stem : parent + "/" + stem
        }
        let script = """
        SRC=\(shellQuote(path))
        PARENT=$(dirname "$SRC"); BASE=$(basename "$SRC")
        STEM="$BASE"
        for ext in .tar.gz .tar.xz .tar.bz2 .tgz .zip .tar .gz .7z .rar; do
          case "$(printf %s "$BASE" | tr '[:upper:]' '[:lower:]')" in
            *$ext) STEM=$(printf %s "$BASE" | sed "s/$ext\\$//I"); break;;
          esac
        done
        DEST="$PARENT/$STEM"
        if [ ! -w "$PARENT" ]; then DEST="/home/hatch/workspace/decompress/$STEM"; fi
        mkdir -p "$DEST" || exit 1
        LOWER=$(printf %s "$BASE" | tr '[:upper:]' '[:lower:]')
        case "$LOWER" in
          *.zip)
            command -v unzip >/dev/null || { echo "Tool unzip tidak ada di server" >&2; exit 1; }
            unzip -oq "$SRC" -d "$DEST" ;;
          *.tar.gz|*.tgz|*.tar.xz|*.tar.bz2|*.tar)
            tar -xf "$SRC" -C "$DEST" ;;
          *.gz)
            command -v gzip >/dev/null || { echo "Tool gzip tidak ada di server" >&2; exit 1; }
            gzip -dc "$SRC" > "$DEST/$STEM" ;;
          *.7z)
            if command -v 7z >/dev/null; then 7z x -y -o"$DEST" "$SRC" >/dev/null
            elif command -v 7za >/dev/null; then 7za x -y -o"$DEST" "$SRC" >/dev/null
            else echo "Tool 7z tidak ada di server" >&2; exit 1; fi ;;
          *.rar)
            if command -v unrar >/dev/null; then unrar x -o+ "$SRC" "$DEST/" >/dev/null
            elif command -v 7z >/dev/null; then 7z x -y -o"$DEST" "$SRC" >/dev/null
            else echo "Tool unrar/7z tidak ada di server" >&2; exit 1; fi ;;
          *) echo "Format arsip tidak dikenal: $BASE" >&2; exit 1 ;;
        esac || exit 1
        echo "$DEST"
        """
        let out = try await run("echo \(Data(script.utf8).base64EncodedString()) | base64 -d | /bin/sh")
        let lines = out.split(separator: "\n").map(String.init)
        guard lines.last?.contains("[exit 0]") == true else {
            throw RemoteError.message(
                lines.dropLast().joined(separator: "\n")
                    .trimmingCharacters(in: .whitespacesAndNewlines))
        }
        return lines.dropLast().last?
            .trimmingCharacters(in: .whitespaces) ?? path
    }

    // Restore/Timpa Folder EROFS: ekstrak arsip (atau folder copy) ke
    // copy ~/workspace/bindmount/<nama-target>, catat active.json, lalu
    // mount --bind menimpa folder target read-only. Log dikembalikan.
    func restoreArchive(_ path: String, to target: String) async throws -> String {
        _ = try await requirePath(path)
        _ = try await requirePath(target, kind: .dir)
        let b64 = "aW1wb3J0IGpzb24sIG9zLCBzaHV0aWwsIHN1YnByb2Nlc3MsIHN5cwpmcm9tIHBhdGhsaWIgaW1wb3J0IFBhdGgKCkFSQ0hJVkUgPSBQYXRoKHN5cy5hcmd2WzFdKTsgVEFSR0VUID0gUGF0aChzeXMuYXJndlsyXSkKSE9NRSA9IFBhdGgoIi9ob21lL2hhdGNoIikKU1RBVEUgPSBIT01FIC8gIndvcmtzcGFjZS9iaW5kbW91bnQiCkNPUFkgPSBTVEFURSAvIFRBUkdFVC5uYW1lCgpkZWYgZmFpbChtc2cpOgogICAgcHJpbnQoIlJFU1RPUkUgR0FHQUw6ICIgKyBtc2cpOyBzeXMuZXhpdCgxKQoKaWYgbm90IFRBUkdFVC5pc19hYnNvbHV0ZSgpOgogICAgZmFpbCgiUGF0aCBmb2xkZXIgdGFyZ2V0IGhhcnVzIGFic29sdXQ6ICVzIiAlIFRBUkdFVCkKaWYgbm90IFRBUkdFVC5pc19kaXIoKToKICAgIGZhaWwoIkZvbGRlciB0YXJnZXQgdGlkYWsgYWRhIGRpIFZNOiAlcyAoYmluZCBtb3VudCBidXR1aCBmb2xkZXIgdGFyZ2V0IHlhbmcgc3VkYWggYWRhOyBkaSBFUk9GUyB0aWRhayBiaXNhIGRpYnVhdCBiYXJ1KSIgJSBUQVJHRVQpCmlmIG5vdCBBUkNISVZFLmV4aXN0cygpOgogICAgZmFpbCgiQXJzaXAvZm9sZGVyIHN1bWJlciB0aWRhayBhZGE6ICVzIiAlIEFSQ0hJVkUpCmlmIEFSQ0hJVkUucmVzb2x2ZSgpID09IFRBUkdFVC5yZXNvbHZlKCkgb3IgQ09QWS5yZXNvbHZlKCkgPT0gVEFSR0VULnJlc29sdmUoKToKICAgIGZhaWwoIlN1bWJlci9jb3B5IHNhbWEgZGVuZ2FuIHRhcmdldCwgZGliYXRhbGthbi4iKQoKU1RBVEUubWtkaXIocGFyZW50cz1UcnVlLCBleGlzdF9vaz1UcnVlKQpzdGFnaW5nID0gU1RBVEUgLyAoIi5yZXN0b3JlLXN0YWdpbmctJXMtJWQiICUgKFRBUkdFVC5uYW1lLCBvcy5nZXRwaWQoKSkpCnNodXRpbC5ybXRyZWUoc3RhZ2luZywgaWdub3JlX2Vycm9ycz1UcnVlKQpzdGFnaW5nLm1rZGlyKHBhcmVudHM9VHJ1ZSkKCmRlZiBydW4oY21kKToKICAgIHIgPSBzdWJwcm9jZXNzLnJ1bihjbWQsIGNhcHR1cmVfb3V0cHV0PVRydWUsIHRleHQ9VHJ1ZSkKICAgIGlmIHIucmV0dXJuY29kZSAhPSAwOgogICAgICAgIGZhaWwoIlBlcmludGFoIGdhZ2FsOiAlc1xuJXMiICUgKCIgIi5qb2luKGNtZCksIChyLnN0ZG91dCArIHIuc3RkZXJyKS5zdHJpcCgpKSkKICAgIHJldHVybiByLnN0ZG91dAoKdHJ5OgogICAgaWYgQVJDSElWRS5pc19kaXIoKToKICAgICAgICBzaHV0aWwuY29weXRyZWUoQVJDSElWRSwgc3RhZ2luZywgZGlyc19leGlzdF9vaz1UcnVlKQogICAgZWxzZToKICAgICAgICBsb3dlciA9IEFSQ0hJVkUubmFtZS5sb3dlcigpCiAgICAgICAgaWYgbG93ZXIuZW5kc3dpdGgoIi56aXAiKToKICAgICAgICAgICAgaWYgbm90IHNodXRpbC53aGljaCgidW56aXAiKTogZmFpbCgiVG9vbCB1bnppcCB0aWRhayBhZGEgZGkgc2VydmVyIikKICAgICAgICAgICAgcnVuKFsidW56aXAiLCAiLW9xIiwgc3RyKEFSQ0hJVkUpLCAiLWQiLCBzdHIoc3RhZ2luZyldKQogICAgICAgIGVsaWYgbG93ZXIuZW5kc3dpdGgoKCIudGFyLmd6IiwgIi50Z3oiLCAiLnRhci54eiIsICIudGFyLmJ6MiIsICIudGFyIikpOgogICAgICAgICAgICBydW4oWyJ0YXIiLCAiLXhmIiwgc3RyKEFSQ0hJVkUpLCAiLUMiLCBzdHIoc3RhZ2luZyldKQogICAgICAgIGVsaWYgbG93ZXIuZW5kc3dpdGgoIi5neiIpOgogICAgICAgICAgICBpZiBub3Qgc2h1dGlsLndoaWNoKCJnemlwIik6IGZhaWwoIlRvb2wgZ3ppcCB0aWRhayBhZGEgZGkgc2VydmVyIikKICAgICAgICAgICAgb3V0ID0gc3RhZ2luZyAvIEFSQ0hJVkUubmFtZVs6LTNdCiAgICAgICAgICAgIHdpdGggb3BlbihvdXQsICJ3YiIpIGFzIGY6CiAgICAgICAgICAgICAgICByID0gc3VicHJvY2Vzcy5ydW4oWyJnemlwIiwgIi1kYyIsIHN0cihBUkNISVZFKV0sIHN0ZG91dD1mLCBzdGRlcnI9c3VicHJvY2Vzcy5QSVBFLCB0ZXh0PVRydWUpCiAgICAgICAgICAgIGlmIHIucmV0dXJuY29kZSAhPSAwOiBmYWlsKCJnemlwIGdhZ2FsOiAiICsgci5zdGRlcnIuc3RyaXAoKSkKICAgICAgICBlbGlmIGxvd2VyLmVuZHN3aXRoKCIuN3oiKToKICAgICAgICAgICAgdG9vbCA9IHNodXRpbC53aGljaCgiN3oiKSBvciBzaHV0aWwud2hpY2goIjd6YSIpCiAgICAgICAgICAgIGlmIG5vdCB0b29sOiBmYWlsKCJUb29sIDd6IHRpZGFrIGFkYSBkaSBzZXJ2ZXIiKQogICAgICAgICAgICBydW4oW3Rvb2wsICJ4IiwgIi15IiwgIi1vIiArIHN0cihzdGFnaW5nKSwgc3RyKEFSQ0hJVkUpXSkKICAgICAgICBlbGlmIGxvd2VyLmVuZHN3aXRoKCIucmFyIik6CiAgICAgICAgICAgIGlmIHNodXRpbC53aGljaCgidW5yYXIiKToKICAgICAgICAgICAgICAgIHJ1bihbInVucmFyIiwgIngiLCAiLW8rIiwgc3RyKEFSQ0hJVkUpLCBzdHIoc3RhZ2luZykgKyAiLyJdKQogICAgICAgICAgICBlbGlmIHNodXRpbC53aGljaCgiN3oiKToKICAgICAgICAgICAgICAgIHJ1bihbIjd6IiwgIngiLCAiLXkiLCAiLW8iICsgc3RyKHN0YWdpbmcpLCBzdHIoQVJDSElWRSldKQogICAgICAgICAgICBlbHNlOgogICAgICAgICAgICAgICAgZmFpbCgiVG9vbCB1bnJhci83eiB0aWRhayBhZGEgZGkgc2VydmVyIikKICAgICAgICBlbHNlOgogICAgICAgICAgICBmYWlsKCJGb3JtYXQgYXJzaXAgdGlkYWsgZGlrZW5hbDogIiArIEFSQ0hJVkUubmFtZSkKCiAgICAjIE5vcm1hbGlzYXNpIGZvbGRlciBwZW1idW5na3VzOiBhcnNpcCBiYWNrdXAgYmVyaXNpIHNhdHUgZm9sZGVyCiAgICAjIChtaXMuIHByb21wdHMvLi4uKSAtPiBpc2lueWEgeWFuZyBqYWRpIGlzaSBjb3B5LCBidWthbiBiZXJzYXJhbmcuCiAgICBlbnRyaWVzID0gW3AgZm9yIHAgaW4gc3RhZ2luZy5pdGVyZGlyKCkgaWYgcC5uYW1lICE9ICJfX01BQ09TWCJdCiAgICBpZiBsZW4oZW50cmllcykgPT0gMSBhbmQgZW50cmllc1swXS5pc19kaXIoKToKICAgICAgICB3cmFwcGVyID0gZW50cmllc1swXQogICAgICAgIHByaW50KCJGb2xkZXIgcGVtYnVuZ2t1cyAlcyBkaWJ1a2EgKG5vcm1hbGlzYXNpKS4iICUgd3JhcHBlci5uYW1lKQogICAgICAgIGlubmVyID0gU1RBVEUgLyAoIi5yZXN0b3JlLWlubmVyLSVkIiAlIG9zLmdldHBpZCgpKQogICAgICAgIHNodXRpbC5ybXRyZWUoaW5uZXIsIGlnbm9yZV9lcnJvcnM9VHJ1ZSkKICAgICAgICBzaHV0aWwubW92ZShzdHIod3JhcHBlciksIHN0cihpbm5lcikpCiAgICAgICAgc2h1dGlsLnJtdHJlZShzdGFnaW5nKQogICAgICAgIHNodXRpbC5tb3ZlKHN0cihpbm5lciksIHN0cihzdGFnaW5nKSkKCiAgICBkZWYgcHJpdmlsZWdlZChjbWQpOgogICAgICAgIGlmIG9zLmdldHVpZCgpID09IDA6CiAgICAgICAgICAgIHJldHVybiBydW4oY21kKQogICAgICAgIGlmIHNodXRpbC53aGljaCgic3VkbyIpOgogICAgICAgICAgICByZXR1cm4gcnVuKFsic3VkbyIsICItbiJdICsgY21kKQogICAgICAgIGZhaWwoIkJ1dHVoIHJvb3Qvc3VkbyB1bnR1ayBtb3VudCwgdXNlciBpbmkgYnVrYW4gcm9vdCBkYW4gc3VkbyB0aWRhayBhZGEuIikKCiAgICBtb3VudGVkID0gc3VicHJvY2Vzcy5ydW4oWyJmaW5kbW50IiwgIi1ybiIsICItTSIsIHN0cihUQVJHRVQpXSwKICAgICAgICAgICAgICAgICAgICAgICAgICAgICBjYXB0dXJlX291dHB1dD1UcnVlLCB0ZXh0PVRydWUpLnJldHVybmNvZGUgPT0gMAogICAgaWYgbW91bnRlZDoKICAgICAgICBwcml2aWxlZ2VkKFsidW1vdW50Iiwgc3RyKFRBUkdFVCldKQogICAgICAgIHByaW50KCJNb3VudCBsYW1hIGRpICVzIGRpbGVwYXMuIiAlIFRBUkdFVCkKCiAgICBzaHV0aWwucm10cmVlKENPUFksIGlnbm9yZV9lcnJvcnM9VHJ1ZSkKICAgIGlmIENPUFkuZXhpc3RzKCkgb3IgQ09QWS5pc19zeW1saW5rKCk6CiAgICAgICAgQ09QWS51bmxpbmsoKQogICAgc2h1dGlsLm1vdmUoc3RyKHN0YWdpbmcpLCBzdHIoQ09QWSkpCgogICAgc3RhdGVfanNvbiA9IFNUQVRFIC8gImFjdGl2ZS5qc29uIgogICAgaXRlbXMgPSBbXQogICAgaWYgc3RhdGVfanNvbi5leGlzdHMoKToKICAgICAgICB0cnk6CiAgICAgICAgICAgIGl0ZW1zID0ganNvbi5sb2FkcyhzdGF0ZV9qc29uLnJlYWRfdGV4dCgpKQogICAgICAgIGV4Y2VwdCBFeGNlcHRpb246CiAgICAgICAgICAgIGl0ZW1zID0gW10KICAgIGl0ZW1zID0gW2kgZm9yIGkgaW4gaXRlbXMgaWYgaXNpbnN0YW5jZShpLCBkaWN0KQogICAgICAgICAgICAgYW5kICJcXCIgbm90IGluIHN0cihpLmdldCgicGF0aCIsICIiKSkKICAgICAgICAgICAgIGFuZCBpLmdldCgicGF0aCIpICE9IHN0cihUQVJHRVQpXQogICAgaXRlbXMuYXBwZW5kKHsicGF0aCI6IHN0cihUQVJHRVQpLCAiY29weSI6IHN0cihDT1BZKX0pCiAgICBzdGF0ZV9qc29uLndyaXRlX3RleHQoanNvbi5kdW1wcyhpdGVtcywgaW5kZW50PTIpKQoKICAgIHByaXZpbGVnZWQoWyJtb3VudCIsICItLWJpbmQiLCBzdHIoQ09QWSksIHN0cihUQVJHRVQpXSkKICAgIGZtID0gcnVuKFsiZmluZG1udCIsICItcm4iLCAiLU0iLCBzdHIoVEFSR0VUKV0pLnN0cmlwKCkKICAgIGNvdW50ID0gc3VtKGxlbihmaWxlcykgZm9yIF8sIF8sIGZpbGVzIGluIG9zLndhbGsoVEFSR0VUKSkKICAgIHByaW50KCJSRVNUT1JFIE9LOiAlcyAtPiAlcyIgJSAoQVJDSElWRSwgVEFSR0VUKSkKICAgIHByaW50KCJjb3B5PSVzIiAlIENPUFkpCiAgICBwcmludCgiZmlsZXM9JWQiICUgY291bnQpCiAgICBwcmludChmbSkKZmluYWxseToKICAgIHNodXRpbC5ybXRyZWUoc3RhZ2luZywgaWdub3JlX2Vycm9ycz1UcnVlKQo="
        let cmd = "echo \(b64) | base64 -d > /tmp/mjr_restore.py && "
            + "python3 /tmp/mjr_restore.py \(shellQuote(path)) \(shellQuote(target)); "
            + "echo \"[exit $?]\""
        let out = try await execRemote(cmd)
        let lines = out.split(separator: "\n").map(String.init)
            .filter { !$0.contains("[exit ") }
        let log = lines.joined(separator: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard log.contains("RESTORE OK") else {
            throw RemoteError.message(log.isEmpty ? "Restore gagal tanpa log." : log)
        }
        return log
    }

    // Lihat isi arsip TANPA decompress: daftar nama + ukuran bila ada.
    func listArchive(_ path: String) async throws -> String {
        _ = try await requirePath(path, kind: .file)
        if profile.isApi {
            throw RemoteError.message(
                "Lihat isi arsip lewat API belum didukung, pakai profil SFTP/SSH.")
        }
        let script = """
        SRC=\(shellQuote(path))
        LOWER=$(printf %s "$SRC" | tr '[:upper:]' '[:lower:]')
        case "$LOWER" in
          *.zip)
            command -v unzip >/dev/null || { echo "Tool unzip tidak ada di server" >&2; exit 1; }
            unzip -l "$SRC" ;;
          *.tar.gz|*.tgz|*.tar.xz|*.tar.bz2|*.tar)
            tar -tvf "$SRC" ;;
          *.gz)
            command -v gzip >/dev/null || { echo "Tool gzip tidak ada di server" >&2; exit 1; }
            gzip -lv "$SRC" ;;
          *.7z)
            if command -v 7z >/dev/null; then 7z l "$SRC"
            elif command -v 7za >/dev/null; then 7za l "$SRC"
            else echo "Tool 7z tidak ada di server" >&2; exit 1; fi ;;
          *.rar)
            if command -v unrar >/dev/null; then unrar l "$SRC"
            elif command -v 7z >/dev/null; then 7z l "$SRC"
            else echo "Tool unrar/7z tidak ada di server" >&2; exit 1; fi ;;
          *) echo "Format arsip tidak dikenal" >&2; exit 1 ;;
        esac
        """
        let out = try await run(
            "echo \(Data(script.utf8).base64EncodedString()) | base64 -d | /bin/sh")
        let lines = out.split(separator: "\n").map(String.init)
        guard lines.last?.contains("[exit 0]") == true else {
            throw RemoteError.message(
                lines.dropLast().joined(separator: "\n")
                    .trimmingCharacters(in: .whitespacesAndNewlines))
        }
        return lines.dropLast().joined(separator: "\n")
    }

    func moveCopy(_ path: String, to dest: String, move: Bool) async throws {
        if profile.isApi {
            let body = try JSONSerialization.data(
                withJSONObject: ["path": path, "dest": dest])
            _ = try await api("POST", move ? "/api/move" : "/api/copy", body: body, isJSON: true)
            return
        }
        _ = try await run(
            "\(move ? "mv" : "cp -a") \(shellQuote(path)) \(shellQuote(dest))/")
    }

    func duplicate(_ path: String) async throws {
        if profile.isApi {
            throw RemoteError.message("Duplikat lewat API belum didukung, pakai Compress atau Terminal.")
        }
        _ = try await run("cp -a \(shellQuote(path)) \(shellQuote(path + " copy"))")
    }

    func downloadData(_ path: String) async throws -> Data {
        // Unduh file yang user mulai: jaga background audio
        // senyap selama transfer berjalan.
        let holder = "transfer-" + UUID().uuidString
        await BackgroundKeepAlive.shared.acquire(holder)
        defer {
            Task { @MainActor in
                BackgroundKeepAlive.shared.release(holder)
            }
        }
        if profile.isApi {
            let encoded = queryValue(path)
            return try await api("GET", "/api/download?path=\(encoded)")
        }
        let client = try await connectSSH()
        let sftp = try await client.openSFTP()
        let buffer = try await sftp.withFile(filePath: path, flags: .read) { file in
            try await file.readAll()
        }
        try? await sftp.close()
        return Data(buffer.readableBytesView)
    }

    func searchFiles(root: String, query: String) async throws -> [FileEntry] {
        if profile.isApi {
            let q = queryValue(query)
            let r = queryValue(root)
            let data = try await api("GET", "/api/search?path=\(r)&q=\(q)")
            let json = try JSONSerialization.jsonObject(with: data) as? [String: Any]
            let items = json?["results"] as? [[String: Any]] ?? []
            return items.map { item in
                let itemPath = item["path"] as? String ?? ""
                return FileEntry(
                    name: (itemPath as NSString).lastPathComponent,
                    path: itemPath,
                    isDir: item["is_dir"] as? Bool ?? false,
                    size: (item["size"] as? NSNumber)?.int64Value ?? 0)
            }
        }
        let out = try await run(
            "find \(shellQuote(root)) -iname \(shellQuote("*" + query + "*")) -printf '%y %s %p\\n' 2>/dev/null | head -200")
        return parseFind(out)
    }

    func grepFiles(root: String, query: String) async throws -> [(FileEntry, String)] {
        if profile.isApi {
            let q = queryValue(query)
            let r = queryValue(root)
            let data = try await api("GET", "/api/grep?path=\(r)&q=\(q)")
            let json = try JSONSerialization.jsonObject(with: data) as? [String: Any]
            let items = json?["results"] as? [[String: Any]] ?? []
            return items.map { item in
                let itemPath = item["path"] as? String ?? ""
                let line = (item["line"] as? NSNumber)?.intValue ?? 0
                let snippet = item["snippet"] as? String ?? ""
                return (FileEntry(
                    name: (itemPath as NSString).lastPathComponent,
                    path: itemPath, isDir: false, size: 0),
                    "Baris \(line): \(snippet)")
            }
        }
        let out = try await run(
            "grep -rInI -m 3 --exclude-dir=.git --exclude-dir=node_modules "
            + shellQuote(query) + " " + shellQuote(root)
            + " 2>/dev/null | head -200")
        return out.split(separator: "\n").compactMap { raw in
            let line = String(raw)
            guard let first = line.firstIndex(of: ":") else { return nil }
            let rest = line[line.index(after: first)...]
            guard let second = rest.firstIndex(of: ":") else { return nil }
            let itemPath = String(line[..<first])
            let number = String(rest[..<second])
            let snippet = String(rest[rest.index(after: second)...])
                .trimmingCharacters(in: .whitespaces)
            return (FileEntry(
                name: (itemPath as NSString).lastPathComponent,
                path: itemPath, isDir: false, size: 0),
                "Baris \(number): \(snippet)")
        }
    }

    func parseFind(_ out: String) -> [FileEntry] {
        out.split(separator: "\n").compactMap { raw in
            let parts = raw.split(separator: " ", maxSplits: 2).map(String.init)
            guard parts.count == 3 else { return nil }
            return FileEntry(
                name: (parts[2] as NSString).lastPathComponent,
                path: parts[2], isDir: parts[0] == "d",
                size: Int64(parts[1]) ?? 0)
        }
    }

    func info(_ path: String) async throws -> String {
        if profile.isApi {
            let encoded = queryValue(path)
            let data = try await api("GET", "/api/info?path=\(encoded)")
            let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] ?? [:]
            let size = (json["size"] as? NSNumber)?.int64Value ?? 0
            let modified = (json["modified"] as? NSNumber)?.doubleValue ?? 0
            let date = DateFormatter.localizedString(
                from: Date(timeIntervalSince1970: modified),
                dateStyle: .medium, timeStyle: .short)
            return """
            Path: \(json["path"] as? String ?? path)
            Tipe: \((json["is_dir"] as? Bool ?? false) ? "Folder" : "File")
            Ukuran: \(ByteCountFormatter.string(fromByteCount: size, countStyle: .file))
            Permission: \(json["mode"] as? String ?? "-") (\(json["mode_text"] as? String ?? "-"))
            Owner: \(json["owner"] as? String ?? "-"):\(json["group"] as? String ?? "-")
            Diubah: \(date)
            """
        }
        return try await run(
            "stat -c 'Path: %n\\nTipe: %F\\nUkuran: %s byte\\nPermission: %a (%A)\\nOwner: %U:%G\\nDiubah: %y' "
            + shellQuote(path))
    }

    func chmod(_ path: String, mode: String) async throws {
        if profile.isApi {
            let body = try JSONSerialization.data(
                withJSONObject: ["path": path, "mode": mode])
            _ = try await api("POST", "/api/chmod", body: body, isJSON: true)
            return
        }
        _ = try await run("chmod \(mode) \(shellQuote(path))")
    }

    func upload(_ data: Data, to path: String) async throws {
        // Upload besar saja yang menjaga background; simpan
        // editor kecil tidak menyalakan audio senyap.
        let holder = data.count >= 1_000_000
            ? "transfer-" + UUID().uuidString : nil
        if let holder {
            await BackgroundKeepAlive.shared.acquire(holder)
        }
        defer {
            if let holder {
                Task { @MainActor in
                    BackgroundKeepAlive.shared.release(holder)
                }
            }
        }
        if profile.isApi {
            let encoded = queryValue(path)
            _ = try await api("PUT", "/api/upload?path=\(encoded)", body: data)
            return
        }
        let client = try await connectSSH()
        let sftp = try await client.openSFTP()
        try await sftp.withFile(
            filePath: path, flags: [.write, .create, .truncate]
        ) { file in
            try await file.write(
                ByteBuffer(bytes: [UInt8](data)), at: 0)
        }
        try? await sftp.close()
    }

    func bindMounts() async throws -> [String] {
        if profile.isApi {
            let data = try await api("GET", "/api/bindmounts")
            let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] ?? [:]
            let mounts = json["mounts"] as? [[String: Any]] ?? []
            return mounts.compactMap { $0["path"] as? String }
        }
        let out = try await run(
            "awk '$1 ~ /bindmount/ {print $2}' /proc/mounts")
        return out.split(separator: "\n").map(String.init)
            .filter { !$0.hasPrefix("[") }
    }

    func bindMount(_ path: String) async throws -> String {
        if profile.isApi {
            let body = try JSONSerialization.data(withJSONObject: ["path": path])
            let data = try await api("POST", "/api/bindmount", body: body, isJSON: true)
            let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] ?? [:]
            return "Terpasang. Salinan persisten: \(json["copy"] as? String ?? "-")"
        }
        // $HOME harus di-expand shell: jangan masukkan ke shellQuote
        // (single-quote membekukannya jadi folder literal bernama $HOME).
        let relativeCopy = "workspace/bindmount/"
            + path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
                .replacingOccurrences(of: "/", with: "_")
        let copyExpr = "\"$HOME\"/" + shellQuote(relativeCopy)
        return try await run(
            "COPY=\(copyExpr); "
            + "mkdir -p \"$(dirname \"$COPY\")\" && "
            + "{ [ -e \"$COPY\" ] || cp -a \(shellQuote(path)) \"$COPY\"; } && "
            + "if [ \"$(id -u)\" = \"0\" ]; then mount --bind \"$COPY\" \(shellQuote(path)); "
            + "else sudo -n mount --bind \"$COPY\" \(shellQuote(path)); fi "
            + "&& echo \"Terpasang: $COPY\"")
    }

    func unbind(_ path: String) async throws {
        if profile.isApi {
            let body = try JSONSerialization.data(withJSONObject: ["path": path])
            _ = try await api("POST", "/api/unbind", body: body, isJSON: true)
            return
        }
        _ = try await run(
            "if [ \"$(id -u)\" = \"0\" ]; then umount \(shellQuote(path)); "
            + "else sudo -n umount \(shellQuote(path)); fi")
    }

    // Meniru persis script patch_refusal.py: backup .orig sekali,
    // tulis isi baru ke $HOME/workspace/bindmount/<nama file>,
    // update active.json (dedupe per path), umount kalau ter-mount,
    // lalu mount --bind copy ke TARGET dan verifikasi findmnt.
    // Kegagalan mount adalah error beneran, bukan peringatan yang
    // ditelan lalu dilaporkan sukses.
    func patchBindmountFile(
        targetPath: String,
        content: String,
        homeDir: String = "",
        remount: Bool = true
    ) async throws -> String {
        var cleanTarget = targetPath.trimmingCharacters(in: .whitespacesAndNewlines)
        if !cleanTarget.hasPrefix("/") && !cleanTarget.isEmpty {
            cleanTarget = "/" + cleanTarget
        }
        guard cleanTarget.hasPrefix("/") else {
            throw RemoteError.message("Target path harus diawali '/'")
        }
        let cleanHome = homeDir.trimmingCharacters(in: .whitespacesAndNewlines)
        // Kosong = /home/hatch persis seperti script-nya. Bukan $HOME:
        // SSH sebagai root memberi $HOME=/root, dan copy/active.json
        // yang nyangkut di /root/workspace tidak pernah dibaca
        // mekanisme restore yang melihat /home/hatch/workspace.
        let homeArg = cleanHome.isEmpty
            ? shellQuote("/home/hatch")
            : shellQuote(cleanHome)
        let baseName = (cleanTarget as NSString).lastPathComponent
        let stem = (baseName as NSString).deletingPathExtension
        let ext = (baseName as NSString).pathExtension
        let backupName = stem + "ori" + (ext.isEmpty ? "" : "." + ext) + ".orig"
        let b64 = Data(content.utf8).base64EncodedString()

        let script = """
        cat > /tmp/mjr_patch_bindmount.py <<'PYEOF'
        import base64, hashlib, json, os, socket, subprocess, sys
        from pathlib import Path

        TARGET = Path(\(pythonString(cleanTarget)))
        HOME_DIR = Path(sys.argv[1] if len(sys.argv) > 1 else "/home/hatch")
        STATE_DIR = HOME_DIR / "workspace" / "bindmount"
        STATE_JSON = STATE_DIR / "active.json"
        COPY = STATE_DIR / \(pythonString(baseName))
        BACKUP = HOME_DIR / "workspace" / "hatch-patch-backup" / \(pythonString(backupName))

        STATE_DIR.mkdir(parents=True, exist_ok=True)
        BACKUP.parent.mkdir(parents=True, exist_ok=True)
        if not BACKUP.exists() and TARGET.exists():
            BACKUP.write_bytes(TARGET.read_bytes())

        TEXT = base64.b64decode(\(pythonString(b64))).decode("utf-8")
        COPY.write_text(TEXT.lstrip())

        assert TARGET.is_absolute(), "TARGET harus path absolut: " + str(TARGET)
        try:
            raw_items = json.loads(STATE_JSON.read_text())
        except Exception:
            raw_items = []
        items = []
        for i in raw_items:
            if not isinstance(i, dict):
                continue
            old = str(i.get("path", ""))
            if chr(92) in old:
                # Entri rusak dari bug escape slash: mount-nya nyangkut
                # di file ber-backslash relatif cwd. Lepas dan hapus.
                stray = Path(old)
                if not stray.is_absolute():
                    stray = Path.cwd() / stray
                subprocess.run(["umount", str(stray)], capture_output=True)
                try:
                    stray.unlink()
                except Exception:
                    pass
                continue
            if old != str(TARGET):
                items.append(i)
        items.append({"path": str(TARGET), "copy": str(COPY)})
        STATE_JSON.write_text(json.dumps(items, indent=2) + "\\n")

        if \(remount ? "True" : "False"):
            TARGET.parent.mkdir(parents=True, exist_ok=True)
            # Target di filesystem read-only: touch() pada file yang
            # sudah ada tetap gagal EROFS. Mountpoint hanya perlu
            # dibuat kalau target memang belum ada.
            if not TARGET.exists():
                TARGET.touch()
            if subprocess.run(["findmnt", "-rn", "-M", str(TARGET)], capture_output=True).returncode == 0:
                subprocess.run(["umount", str(TARGET)], check=False)
            subprocess.run(["mount", "--bind", str(COPY), str(TARGET)], check=True)
            print(subprocess.check_output(["findmnt", "-rn", "-T", str(TARGET)], text=True).strip())
        else:
            print("Copy tertulis, mount dilewati: " + str(COPY))
        try:
            ns = os.readlink("/proc/self/ns/mnt")
        except Exception:
            ns = "?"
        def sha(path):
            try:
                return hashlib.sha256(path.read_bytes()).hexdigest()[:12]
            except Exception:
                return "-"
        print("MJR_DIAG host=" + socket.gethostname()
              + " uid=" + str(os.getuid())
              + " home=" + str(HOME_DIR)
              + " ns=" + ns
              + " target=" + str(TARGET)
              + " copy=" + str(COPY)
              + " target_size=" + str(TARGET.stat().st_size if TARGET.exists() else -1)
              + " copy_size=" + str(COPY.stat().st_size if COPY.exists() else -1)
              + " target_sha=" + sha(TARGET)
              + " copy_sha=" + sha(COPY))
        print("MJR_PATCH_OK")
        PYEOF
        # mount --bind butuh root. Lewat API backend biasanya sudah
        # root; lewat SSH user biasa harus naik lewat sudo, kalau
        # tidak mount gagal diam-diam seperti sebelumnya.
        if [ "$(id -u)" = "0" ]; then
          python3 /tmp/mjr_patch_bindmount.py \(homeArg)
        else
          sudo -n python3 /tmp/mjr_patch_bindmount.py \(homeArg)
        fi
        """

        let output: String
        if profile.isApi {
            let body = try JSONSerialization.data(withJSONObject: ["command": script])
            let data = try await api("POST", "/api/exec", body: body, isJSON: true)
            output = String(data: data, encoding: .utf8) ?? ""
        } else {
            // Jalur SSH: kirim script sebagai base64 dan jalankan
            // eksplisit dengan /bin/sh, supaya tidak tergantung shell
            // login root (fish/zsh/dll) yang sintaks heredoc-nya beda
            // dari /bin/sh yang dipakai backend API.
            let encoded = Data(script.utf8).base64EncodedString()
            output = try await run("echo \(encoded) | base64 -d | /bin/sh")
        }
        guard output.contains("MJR_PATCH_OK") else {
            let detail = output.trimmingCharacters(in: .whitespacesAndNewlines)
            throw RemoteError.message(
                "Patch bindmount gagal" + (detail.isEmpty ? "." : ": \(detail)"))
        }
        return output
            .replacingOccurrences(of: "MJR_PATCH_OK", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func pythonString(_ value: String) -> String {
        let data = (try? JSONEncoder().encode(value)) ?? Data()
        // JSONEncoder meng-escape "/" menjadi "\/" (valid di JSON,
        // tapi di literal string Python itu escape tidak dikenal dan
        // backslash-nya dipertahankan apa adanya, sehingga TARGET
        // menjadi path ber-backslash yang salah total). Kembalikan
        // slash-nya supaya literal Python-nya bersih.
        return String(decoding: data, as: UTF8.self)
            .replacingOccurrences(of: "\\/", with: "/")
    }

    func fetchBindmountTemplates() async throws -> [BindmountTemplateStatus] {
        guard profile.isApi else {
            throw RemoteError.message("Template bind mount hanya tersedia via API.")
        }
        let data = try await api("GET", "/api/bindmount/templates")
        let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] ?? [:]
        let items = json["templates"] as? [[String: Any]] ?? []
        return items.map { o in
            BindmountTemplateStatus(
                key: o["key"] as? String ?? "",
                target: o["target"] as? String ?? "",
                template: o["template"] as? String ?? "",
                templateExists: o["template_exists"] as? Bool ?? false,
                copy: o["copy"] as? String ?? "",
                copyExists: o["copy_exists"] as? Bool ?? false,
                inActiveJson: o["in_active_json"] as? Bool ?? false,
                mounted: o["mounted"] as? Bool ?? false
            )
        }
    }

    func applyBindmountTemplates(
        presets: [SafetyBindmountPreset] = SafetyBindmountPreset.allCases,
        remount: Bool = true
    ) async throws -> Int {
        guard profile.isApi else {
            throw RemoteError.message("Template bind mount hanya tersedia via API.")
        }
        let body = try JSONSerialization.data(withJSONObject: [
            "presets": presets.map(\.rawValue),
            "remount": remount,
        ])
        let data = try await api("POST", "/api/bindmount/templates", body: body, isJSON: true)
        let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] ?? [:]
        return (json["applied"] as? [Any])?.count ?? 0
    }

    func revertBindmountTemplates(
        presets: [SafetyBindmountPreset] = SafetyBindmountPreset.allCases
    ) async throws -> Int {
        guard profile.isApi else {
            throw RemoteError.message("Template bind mount hanya tersedia via API.")
        }
        let body = try JSONSerialization.data(withJSONObject: [
            "presets": presets.map(\.rawValue),
        ])
        let data = try await api("POST", "/api/bindmount/templates/revert", body: body, isJSON: true)
        let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] ?? [:]
        return (json["reverted"] as? [Any])?.count ?? 0
    }

    // Jalankan perintah shell lewat jalur yang sesuai mode akun:
    // API lewat /api/exec, SFTP/VPS lewat SSH. run() saja selalu SSH,
    // jadi akun API murni akan gagal di sini.
    func execRemote(_ command: String,
                    timeout: TimeInterval = 60) async throws -> String {
        try await execRemoteCaptured(command, timeout: timeout)
            .displayText
    }

    // Sama seperti execRemote, tapi exit code dikembalikan
    // terpisah supaya caller (Script run) bisa menandai gagal
    // dari exit nonzero tanpa menebak dari teks output.
    func execRemoteCaptured(
        _ command: String,
        timeout: TimeInterval = 60
    ) async throws -> CapturedCommandOutput {
        if profile.isApi {
            // /api/exec backend: timeout default 120 dtk, maks 600;
            // minta eksplisit supaya pencarian lama tidak dipotong
            // default backend maupun URLSession. Backend sendiri
            // mengakhiri output dengan "[exit N]", jadi perintah
            // dikirim apa adanya dan marker-nya di-parse di sini.
            let body = try JSONSerialization.data(withJSONObject: [
                "command": command,
                "timeout": Int(timeout) + 10,
            ])
            let data = try await api("POST", "/api/exec", body: body,
                                     isJSON: true, timeout: timeout)
            return Self.parseCapturedOutput(
                String(data: data, encoding: .utf8) ?? "OK")
        }
        return try await runCaptured(command)
    }

    // Preflight path di VM lewat shell (API: /api/exec, SFTP/VPS: SSH).
    // Selalu mencetak marker MJR_PATHCHECK; kalau marker tidak ada
    // (exec gagal / output aneh) dilempar error jelas, bukan dianggap
    // path tidak ada.
    func checkPath(_ path: String, kind: PathCheckKind = .any) async throws -> PathCheck {
        let trimmed = path.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix("/") else {
            return PathCheck(
                exists: false, isDir: false, mounted: false,
                detail: "Path harus absolut diawali '/': \(path)")
        }
        let quoted = shellQuote(trimmed)
        let command = "p=\(quoted); "
            + "if [ -e \"$p\" ]; then e=1; else e=0; fi; "
            + "if [ -d \"$p\" ]; then d=1; else d=0; fi; "
            + "if [ -f \"$p\" ]; then f=1; else f=0; fi; "
            + "m=0; if command -v findmnt >/dev/null 2>&1 "
            + "&& findmnt -rn -M \"$p\" >/dev/null 2>&1; then m=1; fi; "
            + "printf 'MJR_PATHCHECK exists=%s isdir=%s isfile=%s mounted=%s\\n' "
            + "\"$e\" \"$d\" \"$f\" \"$m\""
        let output = try await execRemote(command)
        guard let line = output.split(separator: "\n")
            .map(String.init)
            .first(where: { $0.contains("MJR_PATHCHECK") }) else {
            let detail = output.trimmingCharacters(in: .whitespacesAndNewlines)
            throw RemoteError.message(
                "Cek path \(trimmed) gagal, marker MJR_PATHCHECK tidak ada"
                + (detail.isEmpty ? "." : ": \(detail)"))
        }
        func flag(_ key: String) -> Bool {
            line.contains("\(key)=1")
        }
        let rawExists = flag("exists")
        let isDir = flag("isdir")
        let isFile = flag("isfile")
        let mounted = flag("mounted")
        let exists: Bool
        let detail: String
        if !rawExists {
            exists = false
            detail = "Path tidak ada di VM: \(trimmed)"
        } else {
            switch kind {
            case .any:
                exists = true
                detail = isDir ? "Folder ada: \(trimmed)" : "Path ada: \(trimmed)"
            case .file:
                exists = isFile
                detail = isFile
                    ? "File ada: \(trimmed)"
                    : "Path ada tapi bukan file: \(trimmed)"
            case .dir:
                exists = isDir
                detail = isDir
                    ? "Folder ada: \(trimmed)"
                    : "Path ada tapi bukan folder: \(trimmed)"
            }
        }
        return PathCheck(exists: exists, isDir: isDir,
                         mounted: mounted, detail: detail)
    }

    // Preflight wajib: path tidak ada (atau jenisnya salah) = batal
    // sebelum perintah utama jalan sama sekali.
    @discardableResult
    func requirePath(
        _ path: String, kind: PathCheckKind = .any
    ) async throws -> PathCheck {
        let check = try await checkPath(path, kind: kind)
        guard check.exists else {
            throw RemoteError.message(
                "Path TIDAK ADA di VM: \(path) — dibatalkan")
        }
        return check
    }

    func syncSafetyCacheToPersistentDir(
        remoteDir: String = "/var/lib/mjr-safety-cache",
        customFiles: [CustomTemplateItem]
    ) async throws -> Int {
        var synced = 0
        _ = try await execRemote("mkdir -p \(shellQuote(remoteDir))")

        for preset in SafetyBindmountPreset.allCases {
            if let content = LocalTemplateStore.load(preset),
               let data = content.data(using: .utf8) {
                let dest = remoteDir.hasSuffix("/") ? remoteDir + preset.title : remoteDir + "/" + preset.title
                try await upload(data, to: dest)
                synced += 1
            }
        }

        for item in customFiles {
            if let data = LocalTemplateStore.loadCustomData(item) {
                let dest = remoteDir.hasSuffix("/") ? remoteDir + item.fileName : remoteDir + "/" + item.fileName
                try await upload(data, to: dest)
                synced += 1
            }
        }
        return synced
    }

    func installSystemdRestore(
        serviceName: String = "mjr-safety-restore.service",
        cacheDir: String = "/var/lib/mjr-safety-cache",
        entries: [(source: String, target: String)]
    ) async throws -> String {
        let lines = entries.map { item in
            "mkdir -p \"$(dirname \(shellQuote(item.target)))\" && cp -f \(shellQuote(item.source)) \(shellQuote(item.target))"
        }.joined(separator: "\n")

        let script = """
        #!/usr/bin/env bash
        set -euo pipefail
        \(lines)
        """

        let unit = """
        [Unit]
        Description=Restore MJR Safety Templates
        After=local-fs.target

        [Service]
        Type=oneshot
        ExecStart=/usr/local/bin/mjr-restore-safety.sh

        [Install]
        WantedBy=multi-user.target
        """

        let cmd = """
        mkdir -p \(shellQuote(cacheDir))
        cat <<'EOF' > /usr/local/bin/mjr-restore-safety.sh
        \(script)
        EOF
        chmod +x /usr/local/bin/mjr-restore-safety.sh
        cat <<'EOF' > /etc/systemd/system/\(serviceName)
        \(unit)
        EOF
        systemctl daemon-reload
        systemctl enable \(serviceName)
        systemctl is-enabled \(serviceName)
        """

        if profile.isApi {
            let body = try JSONSerialization.data(withJSONObject: ["command": cmd])
            let data = try await api("POST", "/api/exec", body: body, isJSON: true)
            return String(data: data, encoding: .utf8) ?? "OK"
        }
        return try await run(cmd)
    }

    func systemdRestoreStatus(serviceName: String = "mjr-safety-restore.service") async throws -> String {
        let cmd = "systemctl is-enabled \(serviceName) 2>&1; systemctl status \(serviceName) --no-pager 2>&1 | head -n 12"
        if profile.isApi {
            let body = try JSONSerialization.data(withJSONObject: ["command": cmd])
            let data = try await api("POST", "/api/exec", body: body, isJSON: true)
            return String(data: data, encoding: .utf8) ?? ""
        }
        return try await run(cmd)
    }

    // Semantik lama dipertahankan untuk caller yang sudah ada
    // (metrics/container/AI/extract/dll): output dikembalikan
    // apa adanya termasuk marker "[exit N]" di akhir, exit
    // nonzero TIDAK throw — caller yang peduli membaca marker
    // itu sendiri. Caller yang butuh ok/gagal pakai
    // runCaptured()/execRemoteCaptured().
    func run(_ command: String) async throws -> String {
        try await runCaptured(command).displayText
    }

    func runCaptured(
        _ command: String
    ) async throws -> CapturedCommandOutput {
        // Subshell "( ... )", BUKAN brace group "{ ...; }": exit,
        // set -e yang gagal, atau exec di dalam script hanya
        // mengakhiri subshell, wrapper tetap hidup mencetak
        // marker exit. Dengan brace group shell utama mati
        // sebelum echo, Citadel throw CommandFailed dan seluruh
        // stdout/stderr script hilang (bug Script "Tes" v0.3.58,
        // padahal Terminal interaktif jalan). Heredoc/multiline/
        // function tetap sah di subshell; variabel script memang
        // tidak perlu bocor ke wrapper.
        let wrapped = "( " + command + "\n) 2>&1; ec=$?; "
            + "echo \"[exit $ec]\""
        do {
            let client = try await connectSSH()
            let buffer = try await client.executeCommand(
                wrapped, mergeStreams: true)
            return Self.parseCapturedOutput(
                String(decoding: buffer.readableBytesView,
                       as: UTF8.self))
        } catch {
            throw RemoteError.message(friendlyError(error))
        }
    }

    // Pisahkan marker "[exit N]" di ujung output (boleh nempel
    // di baris terakhir bila output script tidak diakhiri
    // newline). Tanpa marker: exitCode nil, output utuh.
    static func parseCapturedOutput(
        _ raw: String
    ) -> CapturedCommandOutput {
        let trimmed = raw.hasSuffix("\n")
            ? String(raw.dropLast()) : raw
        guard let open = trimmed.range(
                of: "[exit ", options: .backwards),
              trimmed.hasSuffix("]"),
              let code = Int(trimmed[open.upperBound...]
                  .dropLast()) else {
            return CapturedCommandOutput(output: raw, exitCode: nil)
        }
        var output = String(trimmed[..<open.lowerBound])
        if output.hasSuffix("\n") { output.removeLast() }
        return CapturedCommandOutput(output: output, exitCode: code)
    }

    func friendlyError(_ error: Error) -> String {
        let text = String(describing: error)
        // Citadel throw CommandFailed bila channel exec selesai
        // nonzero TANPA marker yang bisa di-parse (shell mati
        // sebelum wrapper mencetaknya, mis. syntax error script
        // yang menggagalkan parse seluruh compound). Output
        // tidak ikut kembali dari Citadel, jadi sebut exit
        // code-nya saja, jangan tampilkan NSError mentah
        // "The operation couldn't be completed (Citadel...
        // error 1)".
        if text.contains("CommandFailed")
            || error.localizedDescription.contains("CommandFailed") {
            let digits = (text + " " + error.localizedDescription)
                .split(whereSeparator: { !$0.isNumber })
                .compactMap { Int($0) }
            if let code = digits.last {
                return "Perintah selesai dengan exit code \(code). "
                    + "Output tidak kembali dari server (kemungkinan "
                    + "syntax error di script); cek script-nya, "
                    + "atau jalankan di Terminal untuk melihat "
                    + "pesan error lengkapnya."
            }
            return "Perintah selesai dengan exit code nonzero. "
                + "Output tidak kembali dari server (kemungkinan "
                + "syntax error di script); cek script-nya, atau "
                + "jalankan di Terminal untuk melihat pesan error "
                + "lengkapnya."
        }
        if text.contains("NIOConnectionError") || text.contains("Connection refused")
            || text.contains("timed out") || text.contains("Timeout") {
            return "Tidak bisa terhubung ke \(profile.host):\(profile.port). "
                + "Cek host dan port akun ini, lalu coba lagi."
        }
        if text.contains("Authentication") || text.contains("auth") {
            return "Login ditolak server. Cek user, password, atau private key akun ini."
        }
        return error.localizedDescription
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
                       "/sbin", "/boot", "/etc", "/var/log", "/var/lib"]
    if redPrefixes.contains(where: { path == $0 || path.hasPrefix($0 + "/") }) { return .red }
    let segments = path.split(separator: "/").map(String.init)
    let redSegments: Set<String> = [".ssh", ".cloudflared", ".gnupg", ".aws", "hostkeys",
                                    ".mjr-files", ".cache", "cache", "logs", "log", "sessions"]
    if segments.contains(where: { redSegments.contains($0) }) { return .red }
    if name.hasPrefix("id_") || name.hasSuffix(".key") || name.hasSuffix(".pem")
        || name.hasPrefix(".env") || name.contains("token") || name.contains("credential")
        || name.contains("secret") || name == "devices.json" || name == "sftp_key"
        || name.hasPrefix("sshd_config") { return .red }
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
            #if targetEnvironment(macCatalyst)
                // Ukuran minimum jendela Mac; iPhone/iPad
                // tidak diubah sama sekali.
                .frame(minWidth: 860, minHeight: 560)
            #endif
        }
        #if targetEnvironment(macCatalyst)
        // Jendela Mac: ukuran awal wajar untuk tab + daftar,
        // bisa di-resize bebas di atas ukuran minimum konten.
        // Menu bar standar sistem (App/Edit/Window/Help)
        // dipakai apa adanya; Cmd-N chat baru TIDAK dipasang
        // di sini karena newChat butuh konteks server +
        // selection milik AIChatView — menu palsu yang
        // membuang target server lebih buruk daripada tidak
        // ada. Shortcut standar sistem tetap jalan.
        .defaultSize(width: 1100, height: 750)
        .windowResizability(.contentMinSize)
        #endif
    }
}
