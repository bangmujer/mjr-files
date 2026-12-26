import Foundation
import Security

// MARK: - MJR Agent Desktop (v0.3.73 + mode Langsung)
//
// AI Chat + terminal + file browse ke Mac/Windows user
// lewat agent desktop, dua jalur ke device YANG SAMA:
//   Relay    — agent connect OUT ke relay di VPS
//              (backend/agent_relay.py); app bicara HTTP
//              ke relay, tidak ada port inbound desktop.
//   Langsung — app bicara HTTP langsung ke server agent
//              di desktop (bawaan http://host:8794) lewat
//              LAN/Tailscale. VPS TIDAK wajib: mode ini
//              tetap jalan walau VPS/relay mati/expired.
//   Otomatis — coba Langsung dulu (bila endpoint langsung
//              device itu terisi), gagal baru Relay.
// Mode dipilih PER DEVICE dan persisten; bawaan Otomatis.
// Fallback Otomatis hanya antar-jalur device yang sama,
// tidak pernah dialihkan ke device/target lain, dan
// jalur yang dipakai ditampilkan di status/kartu tool.
// Device direct-only (tidak ada di daftar relay) bisa
// ditambah manual (nama + endpoint langsung) dan tetap
// tampil di picker walau relay tidak ada/expired.
//
// API langsung (header X-MJR-Token sama dengan relay):
// GET /health, GET /device (satu objek device, bentuk
// sama entri relay), POST /run, GET /jobs/{id}/chunks,
// POST /jobs/{id}/kill, GET /files?path=, GET /file?path=,
// POST /file. Jalur relay memakai /devices/{id}/run|files|
// file dan /jobs/... yang sama. Sebelum perintah/file
// dikirim lewat Langsung, identitas device diverifikasi
// lewat GET /device: endpoint yang ternyata milik device
// lain ditolak, perintah tidak dikirim ke komputer lain.
//
// Token hanya di Keychain, tidak pernah ditampilkan
// ulang penuh atau di-log. Endpoint relay, mode per
// device, endpoint langsung per device, dan device
// manual di UserDefaults. Daftar device relay terakhir
// di-cache supaya picker tetap menampilkan device
// (offline) sebelum fetch pertama / saat relay tidak
// terjangkau — status online cache TIDAK dianggap bukti:
// run_script selalu fetch segar dulu dan error jujur
// bila offline/tidak terkonfigurasi.
//
// Akses PENUH level user desktop (keputusan user
// 2026-12-26): TIDAK ada batas folder/allowed-roots.
// run_script (termasuk cwd perintah), list/read/write
// file bisa mengakses path mana pun yang bisa diakses
// user yang menjalankan agent di desktop. Batasnya hanya
// izin OS user itu: tidak ada elevasi root/admin
// otomatis (sudo/UAC tetap urusan manual user di
// desktop). Pengaman yang tetap berlaku: token,
// approval per alat di app, dan audit log di agent
// desktop. Mode Langsung hanya untuk LAN/Tailscale:
// jangan port-forward port agent ke internet publik
// tanpa TLS — HTTP polos + token = kendali shell bagi
// siapa pun yang bisa menjangkau port itu.

// Mode koneksi per device. Raw value persisten di
// UserDefaults (agent_connection_modes_v1).
enum AgentConnectionMode: String, Codable, CaseIterable,
    Identifiable {
    case relay
    case direct
    case automatic

    var id: String { rawValue }

    var label: String {
        switch self {
        case .relay: return "Relay"
        case .direct: return "Langsung"
        case .automatic: return "Otomatis"
        }
    }
}

// Jalur yang benar-benar dipakai satu operasi.
enum AgentPath: String, Codable {
    case relay
    case direct

    var label: String {
        switch self {
        case .relay: return "Relay"
        case .direct: return "Langsung"
        }
    }
}

// Device direct-only yang ditambah manual di app
// (agent_manual_devices_v1). Id awal "manual-<uuid>";
// sesudah probe Langsung pertama berhasil, id dimigrasi
// ke id asli dari GET /device (alias lama disimpan di
// agent_device_aliases_v1 supaya target chat lama yang
// menunjuk id manual tetap menyelesaikan ke device itu)
// — sesudah itu fallback Relay ke device yang sama juga
// mungkin bila device itu ternyata terdaftar di relay.
struct AgentManualDevice: Identifiable, Codable, Equatable {
    var id: String
    var name: String
    var directEndpoint: String
}

struct AgentShell: Identifiable, Codable, Equatable {
    var id: String
    var label: String
}

struct AgentDevice: Identifiable, Codable, Equatable {
    var id: String
    var name: String
    var os: String = ""
    var arch: String = ""
    var shells: [AgentShell] = []
    var online: Bool = false
    // ISO8601 dari relay ("2026-12-26T15:00:00Z") atau epoch;
    // disimpan mentah, diformat saat ditampilkan.
    var lastSeen: String = ""
    // Diisi store saat dekorasi (bukan dari server):
    // endpoint langsung device ini, device manual atau
    // bukan, dan jalur terakhir yang membuktikan online
    // ("Langsung"/"Relay", kosong = offline/belum tahu).
    // Optional supaya cache versi lama tetap ter-decode.
    var directEndpoint: String? = nil
    var isManual: Bool? = nil
    var viaPath: String? = nil

    var detailText: String {
        [os, arch].filter { !$0.isEmpty }
            .joined(separator: " · ")
    }

    var pathLabel: String { viaPath ?? "" }
    var manualFlag: Bool { isManual ?? false }

    var lastSeenText: String {
        if lastSeen.isEmpty { return "belum pernah terlihat" }
        if let epoch = Double(lastSeen) {
            return Self.formatLastSeen(
                Date(timeIntervalSince1970: epoch))
        }
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime,
                             .withFractionalSeconds]
        if let date = iso.date(from: lastSeen) {
            return Self.formatLastSeen(date)
        }
        iso.formatOptions = [.withInternetDateTime]
        if let date = iso.date(from: lastSeen) {
            return Self.formatLastSeen(date)
        }
        return lastSeen
    }

    private static func formatLastSeen(_ date: Date) -> String {
        let relative = RelativeDateTimeFormatter()
        relative.locale = Locale(identifier: "id_ID")
        relative.unitsStyle = .short
        return relative.localizedString(
            for: date, relativeTo: Date())
    }
}

struct AgentFileEntry: Identifiable, Equatable {
    var name: String
    var path: String
    var isDirectory: Bool = false
    var size: Int64? = nil

    var id: String { path }

    var sizeText: String {
        guard let size else { return "" }
        return ByteCountFormatter.string(
            fromByteCount: size, countStyle: .file)
    }
}

struct AgentRunResult {
    var output: String
    var exitCode: Int?
    var jobId: String
    var killed: Bool = false
    var timedOut: Bool = false
    // Jalur yang menjalankan job ("Langsung"/"Relay")
    // untuk status terminal/kartu tool.
    var pathLabel: String = ""
}

// Target agent di AISession.localTarget: "agent:<deviceId>".
func aiAgentDeviceId(_ localTarget: String?) -> String? {
    guard let localTarget,
          localTarget.hasPrefix("agent:") else { return nil }
    let id = String(localTarget.dropFirst("agent:".count))
    return id.isEmpty ? nil : id
}

// Kegagalan internal satu jalur. mayFallback = aman
// mencoba jalur lain device yang sama: koneksi tidak
// pernah terbentuk, server menjawab error (job belum
// dibuat), atau identitas endpoint langsung tidak cocok
// (belum ada yang dikirim). Timeout/koneksi putus di
// tengah POST /run TIDAK mayFallback: job mungkin sudah
// jalan, mencoba jalur lain bisa menjalankan perintah
// dua kali.
private struct AgentFailure: Error, LocalizedError {
    var message: String
    var mayFallback: Bool = true
    var errorDescription: String? { message }
}

@MainActor
final class AgentDesktopStore: ObservableObject {
    static let shared = AgentDesktopStore()

    // Endpoint relay (VPS, opsional sejak mode Langsung).
    @Published var endpoint: String = ""
    // Token di memori + Keychain saja (pola Remote VPS).
    // Token yang sama dipakai relay dan server langsung.
    @Published var token: String = ""
    @Published var devices: [AgentDevice] = []
    @Published var status: String = ""
    // Ada jalur yang terbukti terhubung (Relay/Langsung).
    @Published var connected: Bool? = nil
    @Published var relayConnected: Bool? = nil
    @Published var directConnected: Bool? = nil
    // Mode + endpoint langsung per device id (persisten).
    @Published var connectionModes:
        [String: AgentConnectionMode] = [:]
    @Published var directEndpoints: [String: String] = [:]
    @Published var manualDevices: [AgentManualDevice] = []
    // Jalur terakhir terbukti per device id.
    @Published var lastPathByDevice: [String: String] = [:]
    // Job run_script/terminal yang sedang jalan, supaya
    // tombol Stop AI Chat bisa kill job remote-nya juga
    // lewat jalur yang membuat job itu, bukan cuma
    // membatalkan polling lokal.
    @Published private(set) var activeJobId: String = ""
    @Published private(set) var activePathLabel: String = ""

    private let defaults = UserDefaults.standard
    private let endpointKey = "agent_relay_endpoint_v1"
    private let tokenKey = "agent_relay_token_v1"
    private let devicesCacheKey = "agent_devices_cache_v1"
    private let modesKey = "agent_connection_modes_v1"
    private let directEndpointsKey =
        "agent_direct_endpoints_v1"
    private let manualDevicesKey = "agent_manual_devices_v1"
    private let aliasesKey = "agent_device_aliases_v1"

    // Device relay terakhir dari cache/fetch; manual dan
    // alias terpisah. relayKnownIds = id yang pernah
    // terlihat di daftar relay (cache/fetch terakhir).
    private var cachedDevices: [AgentDevice] = []
    private var aliases: [String: String] = [:]
    private var relayKnownIds: Set<String> = []
    private var activeRoute: Route? = nil
    private var activeJobDeviceId: String = ""

    private struct Route {
        var path: AgentPath
        var base: URL
    }

    private init() {
        endpoint = defaults.string(forKey: endpointKey) ?? ""
        if let data = Keychain.read(tokenKey) {
            token = String(data: data, encoding: .utf8) ?? ""
        }
        if let data = defaults.data(forKey: devicesCacheKey),
           let cached = try? JSONDecoder().decode(
               [AgentDevice].self, from: data) {
            cachedDevices = cached
        }
        if let data = defaults.data(forKey: modesKey),
           let raw = try? JSONDecoder().decode(
               [String: String].self, from: data) {
            for (id, value) in raw {
                if let mode = AgentConnectionMode(
                        rawValue: value) {
                    connectionModes[id] = mode
                }
            }
        }
        if let data = defaults.data(
                forKey: directEndpointsKey),
           let saved = try? JSONDecoder().decode(
               [String: String].self, from: data) {
            directEndpoints = saved
        }
        if let data = defaults.data(
                forKey: manualDevicesKey),
           let saved = try? JSONDecoder().decode(
               [AgentManualDevice].self, from: data) {
            manualDevices = saved
        }
        if let data = defaults.data(forKey: aliasesKey),
           let saved = try? JSONDecoder().decode(
               [String: String].self, from: data) {
            aliases = saved
        }
        relayKnownIds = Set(cachedDevices.map { $0.id })
            .subtracting(manualDevices.map { $0.id })
        // Cache/manual tidak membuktikan online: tampil
        // offline sampai fetch/probe segar membuktikan.
        devices = placeholderDevices()
    }

    // MARK: Konfigurasi + mode per device

    var hasToken: Bool {
        !token.trimmingCharacters(
            in: .whitespacesAndNewlines).isEmpty
    }

    var relayConfigured: Bool {
        hasToken && !endpoint.trimmingCharacters(
            in: .whitespacesAndNewlines).isEmpty
    }

    // Terkonfigurasi = token + (relay ATAU endpoint
    // langsung/device manual mana pun). VPS tidak wajib.
    var configured: Bool {
        guard hasToken else { return false }
        if relayConfigured { return true }
        if !manualDevices.isEmpty { return true }
        return directEndpoints.values.contains {
            !$0.trimmingCharacters(
                in: .whitespacesAndNewlines).isEmpty
        }
    }

    func resolveDeviceId(_ id: String) -> String {
        var current = id
        for _ in 0..<8 {
            guard let next = aliases[current],
                  next != current else { break }
            current = next
        }
        return current
    }

    func device(id: String) -> AgentDevice? {
        let resolved = resolveDeviceId(id)
        return devices.first { $0.id == resolved }
            ?? devices.first { $0.id == id }
    }

    func mode(for deviceId: String) -> AgentConnectionMode {
        connectionModes[resolveDeviceId(deviceId)]
            ?? .automatic
    }

    func setMode(_ mode: AgentConnectionMode,
                 for deviceId: String) {
        let resolved = resolveDeviceId(deviceId)
        connectionModes[resolved] = mode
        persistModes()
        // Jalur lama tidak lagi membuktikan apa-apa untuk
        // mode baru; status online disegarkan fetch
        // berikutnya.
        lastPathByDevice[resolved] = nil
        decorateDevices()
    }

    func directEndpoint(for deviceId: String) -> String {
        let resolved = resolveDeviceId(deviceId)
        if let saved = directEndpoints[resolved],
           !saved.isEmpty {
            return saved
        }
        return manualDevices.first { $0.id == resolved }?
            .directEndpoint ?? ""
    }

    func directConfigured(for deviceId: String) -> Bool {
        hasToken && !directEndpoint(for: deviceId).isEmpty
    }

    func isManualDevice(_ deviceId: String) -> Bool {
        let resolved = resolveDeviceId(deviceId)
        return manualDevices.contains { $0.id == resolved }
    }

    // Device manual yang belum pernah terlihat di relay:
    // hanya punya jalur Langsung.
    func isManualOnly(_ deviceId: String) -> Bool {
        let resolved = resolveDeviceId(deviceId)
        return isManualDevice(resolved)
            && !relayKnownIds.contains(resolved)
    }

    func pathLabel(for deviceId: String) -> String {
        let resolved = resolveDeviceId(deviceId)
        if let label = lastPathByDevice[resolved],
           !label.isEmpty {
            return label
        }
        return device(id: resolved)?.pathLabel ?? ""
    }

    // Normalisasi endpoint langsung: terima "192.168.1.10",
    // "192.168.1.10:8794", "mac.local", "100.x.y.z" (IP
    // Tailscale), atau URL penuh. Tanpa skema ditambah
    // http://, tanpa port ditambah 8794.
    static func normalizedDirectEndpoint(
        _ raw: String) -> String {
        var text = raw.trimmingCharacters(
            in: .whitespacesAndNewlines)
        while text.hasSuffix("/") { text.removeLast() }
        guard !text.isEmpty else { return "" }
        let withScheme = text.contains("://")
            ? text : "http://" + text
        guard var components = URLComponents(
                string: withScheme),
              components.host != nil else {
            return text
        }
        // Port bawaan hanya untuk http polos; https
        // (mis. Tailscale Serve) memakai port bawaannya.
        if components.port == nil,
           components.scheme?.lowercased() == "http" {
            components.port = 8794
        }
        while (components.path).hasSuffix("/") {
            components.path.removeLast()
        }
        return components.string ?? text
    }

    func setDirectEndpoint(_ raw: String,
                           for deviceId: String) {
        let resolved = resolveDeviceId(deviceId)
        let normalized = Self.normalizedDirectEndpoint(raw)
        if normalized.isEmpty {
            directEndpoints[resolved] = nil
        } else {
            directEndpoints[resolved] = normalized
        }
        persistDirectEndpoints()
        if let index = manualDevices.firstIndex(
                where: { $0.id == resolved }) {
            manualDevices[index].directEndpoint = normalized
            persistManualDevices()
        }
        lastPathByDevice[resolved] = nil
        decorateDevices()
    }

    // Tambah device direct-only manual. Tampil di picker
    // seketika (offline sampai probe membuktikan online),
    // tetap tampil walau relay tidak ada/expired.
    @discardableResult
    func addManualDevice(name: String,
                         directEndpoint raw: String) -> String {
        let trimmedName = name.trimmingCharacters(
            in: .whitespacesAndNewlines)
        let manual = AgentManualDevice(
            id: "manual-" + UUID().uuidString.lowercased(),
            name: trimmedName.isEmpty
                ? "Device langsung" : trimmedName,
            directEndpoint: Self.normalizedDirectEndpoint(raw))
        manualDevices.append(manual)
        persistManualDevices()
        if !manual.directEndpoint.isEmpty {
            directEndpoints[manual.id] = manual.directEndpoint
            persistDirectEndpoints()
        }
        if connectionModes[manual.id] == nil {
            connectionModes[manual.id] = .automatic
            persistModes()
        }
        if device(id: manual.id) == nil {
            devices.append(decorated(AgentDevice(
                id: manual.id, name: manual.name,
                online: false)))
        } else {
            decorateDevices()
        }
        return manual.id
    }

    func removeManualDevice(_ deviceId: String) {
        let resolved = resolveDeviceId(deviceId)
        manualDevices.removeAll { $0.id == resolved }
        persistManualDevices()
        directEndpoints[resolved] = nil
        persistDirectEndpoints()
        connectionModes[resolved] = nil
        persistModes()
        lastPathByDevice[resolved] = nil
        if !relayKnownIds.contains(resolved) {
            devices.removeAll { $0.id == resolved }
        } else {
            decorateDevices()
        }
    }

    func saveSettings() {
        endpoint = endpoint.trimmingCharacters(
            in: .whitespacesAndNewlines)
        token = token.trimmingCharacters(
            in: .whitespacesAndNewlines)
        defaults.set(endpoint, forKey: endpointKey)
        Keychain.write(tokenKey, Data(token.utf8))
    }

    // Token pairing baru (32 byte acak, base64url). Token
    // yang sama dipakai relay dan server langsung, jadi
    // sesudah generate user wajib memasang token ini di
    // relay (MJR_RELAY_TOKEN, bila memakai relay) dan di
    // agent desktop (MJR_AGENT_TOKEN / --init) sebelum
    // tes koneksi bisa hijau lagi. Nilai hanya
    // dikembalikan ke pemanggil UI untuk disalin user;
    // tidak di-log.
    @discardableResult
    func generateToken() -> String {
        var bytes = [UInt8](repeating: 0, count: 32)
        let status = SecRandomCopyBytes(
            kSecRandomDefault, bytes.count, &bytes)
        let generated: String
        if status == errSecSuccess {
            generated = Data(bytes).base64EncodedString()
                .replacingOccurrences(of: "+", with: "-")
                .replacingOccurrences(of: "/", with: "_")
                .replacingOccurrences(of: "=", with: "")
        } else {
            // Fallback jujur: dua UUID tanpa tanda hubung
            // (tetap acak sistem, 244 bit efektif).
            generated = (UUID().uuidString + UUID().uuidString)
                .replacingOccurrences(of: "-", with: "")
                .lowercased()
        }
        token = generated
        saveSettings()
        return generated
    }

    private func persistModes() {
        let raw = connectionModes.mapValues { $0.rawValue }
        if let data = try? JSONEncoder().encode(raw) {
            defaults.set(data, forKey: modesKey)
        }
    }

    private func persistDirectEndpoints() {
        if let data = try? JSONEncoder().encode(
                directEndpoints) {
            defaults.set(data, forKey: directEndpointsKey)
        }
    }

    private func persistManualDevices() {
        if let data = try? JSONEncoder().encode(
                manualDevices) {
            defaults.set(data, forKey: manualDevicesKey)
        }
    }

    private func persistAliases() {
        if let data = try? JSONEncoder().encode(aliases) {
            defaults.set(data, forKey: aliasesKey)
        }
    }

    private func decorated(_ device: AgentDevice)
        -> AgentDevice {
        var copy = device
        copy.directEndpoint = directEndpoint(for: device.id)
        copy.isManual = isManualDevice(device.id)
        if copy.online, (copy.viaPath ?? "").isEmpty,
           let label = lastPathByDevice[device.id] {
            copy.viaPath = label
        }
        if !copy.online { copy.viaPath = "" }
        return copy
    }

    private func decorateDevices() {
        devices = devices.map { decorated($0) }
    }

    // Placeholder offline dari cache relay + device
    // manual, tanpa klaim online.
    private func placeholderDevices() -> [AgentDevice] {
        var result: [AgentDevice] = []
        var seen: Set<String> = []
        for cached in cachedDevices {
            var copy = cached
            copy.online = false
            copy.viaPath = ""
            if seen.insert(copy.id).inserted {
                result.append(decorated(copy))
            }
        }
        for manual in manualDevices {
            if seen.insert(manual.id).inserted {
                result.append(decorated(AgentDevice(
                    id: manual.id, name: manual.name,
                    online: false)))
            }
        }
        return result
    }

    // MARK: Klien HTTP (relay + langsung)

    private func requireToken() throws {
        guard hasToken else {
            throw AgentFailure(message:
                "MJR Agent Desktop belum dikonfigurasi: "
                + "token kosong. Isi/generate token yang "
                + "sama dengan agent desktop di menu Agent "
                + "/ Chat Settings > MJR Agent Desktop. "
                + "Perintah tidak dialihkan ke target lain.")
        }
    }

    private func relayRoute() throws -> Route {
        try requireToken()
        let raw = endpoint.trimmingCharacters(
            in: .whitespacesAndNewlines)
        guard !raw.isEmpty else {
            throw AgentFailure(message:
                "Endpoint relay kosong (VPS belum diisi/"
                + "sudah expired). Pakai mode Langsung "
                + "dengan endpoint langsung device ini, "
                + "atau isi endpoint relay di menu Agent. "
                + "Perintah tidak dialihkan ke device lain.")
        }
        let withScheme = raw.contains("://")
            ? raw : "https://" + raw
        guard let url = URL(string: withScheme),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              url.host != nil else {
            throw AgentFailure(message:
                "Endpoint relay MJR Agent tidak valid: \(raw)")
        }
        return Route(path: .relay, base: url)
    }

    private func directRoute(for deviceId: String) throws
        -> Route {
        try requireToken()
        let raw = directEndpoint(for: deviceId)
        guard !raw.isEmpty else {
            throw AgentFailure(message:
                "Endpoint langsung device ini kosong. Isi "
                + "IP/host desktop di LAN/Tailscale "
                + "(mis. 192.168.1.10 atau 100.x.y.z, "
                + "port bawaan 8794) di menu Agent > "
                + "device ini. Perintah tidak dialihkan "
                + "ke device lain.")
        }
        let normalized = Self.normalizedDirectEndpoint(raw)
        guard let url = URL(string: normalized),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              url.host != nil else {
            throw AgentFailure(message:
                "Endpoint langsung MJR Agent tidak valid: "
                + raw)
        }
        return Route(path: .direct, base: url)
    }

    // Jalur yang boleh dicoba untuk device ini sesuai
    // mode-nya, urut prioritas. Otomatis: Langsung dulu
    // bila terisi, lalu Relay (kecuali device manual-only
    // yang memang tidak punya jalur relay). Endpoint
    // rusak/kosong di satu jalur tidak memblokir jalur
    // lain pada Otomatis; error konfigurasinya disebut
    // bila semua jalur gagal.
    private func routes(for deviceId: String) throws
        -> [Route] {
        let resolved = resolveDeviceId(deviceId)
        try requireToken()
        var result: [Route] = []
        var configErrors: [String] = []
        func addDirect() {
            do {
                result.append(try self.directRoute(for: resolved))
            } catch {
                configErrors.append(
                    "Langsung: "
                    + error.localizedDescription)
            }
        }
        func addRelay() {
            do {
                result.append(try self.relayRoute())
            } catch {
                configErrors.append(
                    "Relay: " + error.localizedDescription)
            }
        }
        switch mode(for: resolved) {
        case .relay:
            if isManualOnly(resolved) {
                throw AgentFailure(message:
                    "Device ini ditambah manual sebagai "
                    + "device langsung dan tidak terdaftar "
                    + "di relay, tapi modenya Relay. Ganti "
                    + "mode ke Langsung/Otomatis di menu "
                    + "Agent. Perintah tidak dialihkan ke "
                    + "device lain.")
            }
            addRelay()
        case .direct:
            addDirect()
        case .automatic:
            if !directEndpoint(for: resolved).isEmpty {
                addDirect()
            }
            if !isManualOnly(resolved),
               !endpoint.trimmingCharacters(
                    in: .whitespacesAndNewlines).isEmpty {
                addRelay()
            }
            if result.isEmpty, configErrors.isEmpty {
                throw AgentFailure(message:
                    "Device ini belum punya jalur: endpoint "
                    + "langsung kosong dan relay (VPS) "
                    + "belum diisi. Isi salah satu di menu "
                    + "Agent — VPS tidak wajib bila mode "
                    + "Langsung dipakai. Perintah tidak "
                    + "dialihkan ke device lain.")
            }
        }
        guard !result.isEmpty else {
            throw AgentFailure(message:
                configErrors.joined(separator: " "))
        }
        return result
    }

    private func notePathResult(_ path: AgentPath,
                                ok: Bool) {
        switch path {
        case .relay: relayConnected = ok
        case .direct: directConnected = ok
        }
        if relayConnected == true
            || directConnected == true {
            connected = true
        } else if relayConnected == false
                    && directConnected == false {
            connected = false
        }
    }

    private func request(
        route: Route, path: String, method: String = "GET",
        query: [URLQueryItem] = [],
        body: [String: Any]? = nil,
        timeout: TimeInterval = 20) async throws -> Data {
        var url = route.base
        for part in path.split(separator: "/") {
            url = url.appendingPathComponent(String(part))
        }
        if !query.isEmpty {
            guard var components = URLComponents(
                    url: url, resolvingAgainstBaseURL: false)
            else {
                throw AgentFailure(message:
                    "URL \(route.path.label) MJR Agent "
                    + "tidak valid.")
            }
            components.queryItems = query
            guard let withQuery = components.url else {
                throw AgentFailure(message:
                    "URL \(route.path.label) MJR Agent "
                    + "tidak valid.")
            }
            url = withQuery
        }
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.timeoutInterval = timeout
        request.setValue(token, forHTTPHeaderField: "X-MJR-Token")
        if let body {
            request.setValue("application/json",
                             forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONSerialization.data(
                withJSONObject: body)
        }
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await URLSession.shared
                .data(for: request)
        } catch {
            if error is CancellationError
                || (error as? URLError)?.code == .cancelled {
                throw CancellationError()
            }
            notePathResult(route.path, ok: false)
            // Koneksi tidak pernah terbentuk = aman coba
            // jalur lain. Timeout/putus di tengah = hasil
            // tidak diketahui, jangan fallback untuk POST
            // yang membuat job.
            let code = (error as? URLError)?.code
            let neverConnectedCodes: [URLError.Code] = [
                .cannotConnectToHost, .cannotFindHost,
                .dnsLookupFailed, .notConnectedToInternet,
                .secureConnectionFailed,
                .cannotLoadFromNetwork,
                .appTransportSecurityRequiresSecureConnection,
            ]
            let neverConnected = code.map {
                neverConnectedCodes.contains($0)
            } ?? false
            let hint = route.path == .direct
                ? " Pastikan server langsung agent jalan "
                    + "di desktop itu, HP dan desktop satu "
                    + "LAN/Tailscale, dan IP/port (bawaan "
                    + "8794) benar."
                : " Pastikan agent_relay.py jalan di VPS "
                    + "dan endpoint/port/TLS benar, atau "
                    + "pakai mode Langsung tanpa VPS."
            throw AgentFailure(
                message: "\(route.path.label) MJR Agent "
                    + "tidak terjangkau di "
                    + "\(route.base.absoluteString): "
                    + error.localizedDescription + hint
                    + " Perintah tidak dialihkan ke "
                    + "device lain.",
                mayFallback: neverConnected)
        }
        let code = (response as? HTTPURLResponse)?
            .statusCode ?? 0
        guard (200..<300).contains(code) else {
            // Server menjawab: jalur hidup, kecuali token
            // ditolak. Job belum dibuat pada error HTTP,
            // jadi fallback antar-jalur aman.
            notePathResult(route.path,
                           ok: code != 401 && code != 403)
            let json = (try? JSONSerialization.jsonObject(
                with: data)) as? [String: Any] ?? [:]
            let detail = (json["error"] as? String)
                ?? (json["message"] as? String)
                ?? String(data: data.prefix(300),
                          encoding: .utf8) ?? ""
            let hint: String
            if code == 401 || code == 403 {
                hint = route.path == .direct
                    ? " Token app tidak cocok dengan token "
                        + "agent desktop (MJR_AGENT_TOKEN)."
                    : " Token app tidak cocok dengan "
                        + "MJR_RELAY_APP_TOKEN/"
                        + "MJR_RELAY_TOKEN di relay."
            } else {
                hint = ""
            }
            throw AgentFailure(message:
                "\(route.path.label) MJR Agent HTTP "
                + "\(code) di \(path)"
                + (detail.isEmpty ? "" : ": " + detail)
                + hint)
        }
        notePathResult(route.path, ok: true)
        return data
    }

    private func requestJSON(
        route: Route, path: String, method: String = "GET",
        query: [URLQueryItem] = [],
        body: [String: Any]? = nil,
        timeout: TimeInterval = 20) async throws -> Any {
        let data = try await request(
            route: route, path: path, method: method,
            query: query, body: body, timeout: timeout)
        if data.isEmpty { return [String: Any]() }
        return (try? JSONSerialization.jsonObject(with: data))
            ?? [String: Any]()
    }

    // Path operasi device per jalur: relay bersarang di
    // /devices/{id}/..., langsung di akar server desktop.
    private func devicePath(route: Route, deviceId: String,
                            suffix: String) -> String {
        route.path == .direct
            ? suffix
            : "/devices/\(deviceId)" + suffix
    }

    // Verifikasi identitas endpoint langsung sebelum ada
    // perintah/file yang dikirim: GET /device harus
    // mengembalikan id device yang sama. Device manual
    // yang id-nya masih lokal dimigrasi ke id asli di
    // sini. Mengembalikan device hasil probe bila ada.
    @discardableResult
    private func verifyDirectIdentity(
        route: Route, deviceId: String)
        async throws -> AgentDevice? {
        let resolved = resolveDeviceId(deviceId)
        let json = try await requestJSON(
            route: route, path: "/device", timeout: 6)
        let row: [String: Any]?
        if let dict = json as? [String: Any] {
            row = (dict["device"] as? [String: Any]) ?? dict
        } else {
            row = nil
        }
        guard let row,
              let parsed = Self.parseDevice(
                  row, onlineDefault: true) else {
            if isManualDevice(resolved) {
                // User eksplisit menunjuk endpoint ini
                // sebagai device manualnya; server tidak
                // memberi id, terima apa adanya.
                return nil
            }
            notePathResult(.direct, ok: false)
            throw AgentFailure(message:
                "Endpoint langsung "
                + "\(route.base.absoluteString) tidak "
                + "mengembalikan identitas device (GET "
                + "/device), jadi tidak bisa dipastikan "
                + "itu device yang dipilih. Perintah "
                + "tidak dikirim ke komputer yang belum "
                + "terverifikasi.")
        }
        if parsed.id == resolved {
            return parsed
        }
        if isManualDevice(resolved),
           resolved.hasPrefix("manual-") {
            migrateManualDevice(from: resolved,
                                to: parsed.id)
            return parsed
        }
        notePathResult(.direct, ok: false)
        throw AgentFailure(message:
            "Endpoint langsung "
            + "\(route.base.absoluteString) ternyata "
            + "milik device \(parsed.name) (\(parsed.id)), "
            + "bukan device yang dipilih (\(resolved)). "
            + "Perintah TIDAK dikirim ke device lain; "
            + "perbaiki endpoint langsung device ini di "
            + "menu Agent.")
    }

    private func migrateManualDevice(from oldId: String,
                                     to newId: String) {
        aliases[oldId] = newId
        persistAliases()
        if let index = manualDevices.firstIndex(
                where: { $0.id == oldId }) {
            manualDevices[index].id = newId
            persistManualDevices()
        }
        if let saved = directEndpoints[oldId] {
            directEndpoints[newId] = saved
            directEndpoints[oldId] = nil
            persistDirectEndpoints()
        }
        if let saved = connectionModes[oldId] {
            connectionModes[newId] = saved
            connectionModes[oldId] = nil
            persistModes()
        }
        if let saved = lastPathByDevice[oldId] {
            lastPathByDevice[newId] = saved
            lastPathByDevice[oldId] = nil
        }
        if let index = devices.firstIndex(
                where: { $0.id == oldId }) {
            devices[index].id = newId
        }
        decorateDevices()
    }

    // Jalankan operasi ke device ini lewat jalur sesuai
    // mode. Otomatis: gagal di Langsung (sebelum ada efek
    // yang tidak diketahui) baru coba Relay device yang
    // sama. allowAmbiguousFallback hanya untuk operasi
    // idempoten (baca file/list, tulis isi yang sama);
    // POST /run tidak boleh, supaya perintah tidak jalan
    // dua kali.
    private func routed<T>(
        deviceId: String, allowAmbiguousFallback: Bool,
        operation: (Route, String) async throws -> T)
        async throws -> (value: T, route: Route,
                         deviceId: String) {
        var resolved = resolveDeviceId(deviceId)
        let candidates: [Route]
        do {
            candidates = try routes(for: resolved)
        } catch {
            throw RemoteError.message(
                error.localizedDescription)
        }
        var failures: [String] = []
        for route in candidates {
            do {
                if route.path == .direct {
                    _ = try await verifyDirectIdentity(
                        route: route, deviceId: resolved)
                    resolved = resolveDeviceId(resolved)
                }
                let value = try await operation(
                    route, resolved)
                lastPathByDevice[resolved] = route.path.label
                decorateDevices()
                return (value: value, route: route,
                        deviceId: resolved)
            } catch {
                if error is CancellationError {
                    throw CancellationError()
                }
                let failure = error as? AgentFailure
                let message = failure?.message
                    ?? error.localizedDescription
                failures.append(
                    "\(route.path.label): \(message)")
                let mayFallback = failure?.mayFallback
                    ?? false
                if candidates.count > 1,
                   !mayFallback, !allowAmbiguousFallback {
                    throw RemoteError.message(
                        message
                        + " Jalur lain device yang sama "
                        + "tidak dicoba supaya perintah "
                        + "tidak jalan dua kali; cek dulu "
                        + "hasilnya di desktop sebelum "
                        + "mengulang.")
                }
                if route.path == candidates.last?.path {
                    break
                }
            }
        }
        if failures.count == 1 {
            throw RemoteError.message(failures[0])
        }
        throw RemoteError.message(
            "Device tidak terjangkau lewat jalur mana pun "
            + "(mode \(mode(for: resolved).label)). "
            + failures.joined(separator: " ")
            + " Perintah tidak dialihkan ke device lain.")
    }

    // MARK: Device

    // GET /devices di relay saja (tanpa probe langsung),
    // untuk Tes Relay yang terisolasi dan sebagai bahan
    // gabungan fetchDevices.
    private func fetchRelayDevicesOnly() async throws
        -> [AgentDevice] {
        let route = try relayRoute()
        let json = try await requestJSON(
            route: route, path: "/devices")
        let rows: [[String: Any]]
        if let array = json as? [[String: Any]] {
            rows = array
        } else if let dict = json as? [String: Any],
                  let array = dict["devices"]
                      as? [[String: Any]] {
            rows = array
        } else {
            rows = []
        }
        let parsed = rows.compactMap {
            Self.parseDevice($0)
        }
        cachedDevices = parsed
        relayKnownIds = Set(parsed.map { $0.id })
        if let data = try? JSONEncoder().encode(parsed) {
            defaults.set(data, forKey: devicesCacheKey)
        }
        return parsed
    }

    // Daftar gabungan: device relay (bila relay
    // terjangkau) + device manual + device cache yang
    // punya endpoint langsung, lalu probe Langsung untuk
    // device bermode Langsung/Otomatis yang endpoint
    // langsungnya terisi. Online/viaPath jujur per mode:
    // mode Relay hanya percaya relay, mode Langsung
    // hanya percaya probe langsung, Otomatis Langsung
    // dulu baru Relay. Relay mati tapi Langsung hidup =
    // sukses (VPS tidak wajib); semua jalur yang dicoba
    // gagal = throw gabungan, daftar placeholder offline
    // tetap tertinggal di picker.
    @discardableResult
    func fetchDevices() async throws -> [AgentDevice] {
        guard configured else {
            connected = nil
            status = "Belum dikonfigurasi: isi token + "
                + "endpoint relay (VPS, opsional) atau "
                + "tambah device langsung manual, lalu "
                + "Tes koneksi."
            throw RemoteError.message(status)
        }
        var relayDevices: [AgentDevice] = []
        var relayError: String? = nil
        var relayAttempted = false
        if relayConfigured {
            relayAttempted = true
            do {
                relayDevices = try await fetchRelayDevicesOnly()
            } catch {
                if error is CancellationError {
                    throw CancellationError()
                }
                relayError = error.localizedDescription
            }
        }
        var byId: [String: AgentDevice] = [:]
        var order: [String] = []
        func add(_ device: AgentDevice) {
            if byId[device.id] == nil {
                order.append(device.id)
            }
            byId[device.id] = device
        }
        for device in relayDevices {
            var copy = device
            copy.viaPath = copy.online
                ? AgentPath.relay.label : ""
            add(copy)
        }
        for manual in manualDevices {
            if byId[manual.id] == nil {
                add(AgentDevice(id: manual.id,
                                name: manual.name,
                                online: false))
            }
        }
        // Device cache yang tidak ada di fetch relay ini:
        // tetap tampil bila relay gagal (VPS expired tapi
        // Langsung mungkin hidup) atau endpoint langsung
        // terisi (probe bisa membuktikan online).
        for cached in cachedDevices
        where byId[cached.id] == nil {
            if relayError != nil
                || !directEndpoint(for: cached.id).isEmpty {
                var copy = cached
                copy.online = false
                copy.viaPath = ""
                add(copy)
            }
        }
        var directSuccess = 0
        var directErrors: [String] = []
        var directAttempted = false
        for id in order {
            let deviceMode = mode(for: id)
            guard deviceMode != .relay,
                  !directEndpoint(for: id).isEmpty,
                  hasToken else {
                if deviceMode == .direct,
                   var device = byId[id] {
                    // Mode Langsung tanpa endpoint/probe:
                    // klaim online relay tidak dipakai.
                    device.online = false
                    device.viaPath = ""
                    byId[id] = device
                }
                continue
            }
            directAttempted = true
            do {
                let route = try directRoute(for: id)
                let probed = try await verifyDirectIdentity(
                    route: route, deviceId: id)
                let resolved = resolveDeviceId(id)
                var device = byId[id]
                    ?? AgentDevice(id: resolved,
                                   name: resolved)
                if let probed {
                    device.name = probed.name
                    device.os = probed.os
                    device.arch = probed.arch
                    if !probed.shells.isEmpty {
                        device.shells = probed.shells
                    }
                    if !probed.lastSeen.isEmpty {
                        device.lastSeen = probed.lastSeen
                    }
                }
                device.id = resolved
                device.online = true
                device.viaPath = AgentPath.direct.label
                if resolved != id {
                    byId[id] = nil
                    if let index = order.firstIndex(
                            of: id) {
                        order[index] = resolved
                    }
                }
                byId[resolved] = device
                lastPathByDevice[resolved] =
                    AgentPath.direct.label
                directSuccess += 1
            } catch {
                if error is CancellationError {
                    throw CancellationError()
                }
                directErrors.append(
                    "\(byId[id]?.name ?? id): "
                    + error.localizedDescription)
                if deviceMode == .direct,
                   var device = byId[id] {
                    device.online = false
                    device.viaPath = ""
                    byId[id] = device
                }
                // Otomatis: status relay apa adanya
                // (online via Relay / offline).
            }
        }
        if directAttempted {
            directConnected = directSuccess > 0
        }
        // Mode Relay: jalur terbukti hanya Relay.
        for id in order where mode(for: id) == .relay {
            if var device = byId[id] {
                device.viaPath = device.online
                    ? AgentPath.relay.label : ""
                byId[id] = device
                if device.online {
                    lastPathByDevice[id] =
                        AgentPath.relay.label
                }
            }
        }
        let merged = order.compactMap { byId[$0] }
            .map { decorated($0) }
        devices = merged
        let online = merged.filter { $0.online }
        let directOnline = online.filter {
            $0.pathLabel == AgentPath.direct.label
        }.count
        let relayOnline = online.filter {
            $0.pathLabel == AgentPath.relay.label
        }.count
        let relaySucceeded = relayAttempted
            && relayError == nil
        if relaySucceeded || directSuccess > 0 {
            connected = true
        } else if relayAttempted || directAttempted {
            connected = false
        }
        let anyPathOk = relaySucceeded || directSuccess > 0
        var summary: String
        if merged.isEmpty {
            summary = (anyPathOk
                ? "Terhubung, belum ada device. "
                : "Tidak terhubung, belum ada device. ")
                + "Jalankan mjr_agent.py di Mac/Windows "
                + "dengan token yang sama, atau tambah "
                + "device langsung manual."
        } else {
            summary = (anyPathOk
                ? "Terhubung: " : "Tidak terhubung: ")
                + "\(merged.count) device, "
                + "\(online.count) online "
                + "(Langsung \(directOnline) · "
                + "Relay \(relayOnline))."
        }
        if let relayError {
            summary += directSuccess > 0
                ? " Relay tidak terjangkau, Langsung "
                    + "tetap jalan — VPS tidak wajib. "
                    + relayError
                : " " + relayError
        }
        if !directErrors.isEmpty {
            if directSuccess == 0, !relaySucceeded {
                summary += " Langsung gagal — "
                    + directErrors.joined(separator: " ")
            } else {
                summary += " Langsung gagal untuk "
                    + "\(directErrors.count) device; "
                    + "detailnya di Tes Langsung per "
                    + "device."
            }
        }
        status = summary
        if !relaySucceeded, directSuccess == 0,
           relayAttempted || directAttempted {
            throw RemoteError.message(summary)
        }
        return merged
    }

    // Refresh non-throwing untuk UI: kegagalan tampil di
    // status apa adanya, daftar cache/manual lama tetap
    // ditandai offline (bukan diklaim online).
    func refreshDevices() async {
        guard configured else {
            connected = nil
            if devices.isEmpty {
                devices = placeholderDevices()
            }
            status = "Belum dikonfigurasi: isi token + "
                + "endpoint relay (VPS, opsional) atau "
                + "tambah device langsung manual, lalu "
                + "Tes koneksi."
            return
        }
        do {
            _ = try await fetchDevices()
        } catch {
            if error is CancellationError { return }
            devices = devices.map { device in
                var copy = device
                copy.online = false
                copy.viaPath = ""
                return decorated(copy)
            }
            if devices.isEmpty {
                devices = placeholderDevices()
            }
            status = error.localizedDescription
        }
    }

    // MARK: Tes koneksi per jalur

    // Tes Relay saja: daftar device relay digabung tanpa
    // membuang status Langsung yang sudah terbukti.
    func testRelayConnection() async -> String {
        guard relayConfigured else {
            relayConnected = nil
            return "Relay: belum dikonfigurasi (endpoint "
                + "relay/token kosong). VPS opsional — "
                + "mode Langsung tidak membutuhkannya."
        }
        do {
            let relayDevices = try await fetchRelayDevicesOnly()
            for relayDevice in relayDevices {
                if let index = devices.firstIndex(
                        where: { $0.id == relayDevice.id }) {
                    if devices[index].online,
                       devices[index].pathLabel
                           == AgentPath.direct.label,
                       mode(for: relayDevice.id) != .relay {
                        continue
                    }
                    var copy = relayDevice
                    copy.viaPath = copy.online
                        ? AgentPath.relay.label : ""
                    devices[index] = decorated(copy)
                } else {
                    var copy = relayDevice
                    copy.viaPath = copy.online
                        ? AgentPath.relay.label : ""
                    devices.append(decorated(copy))
                }
            }
            let onlineCount = relayDevices.filter {
                $0.online
            }.count
            let result = "Relay OK: \(relayDevices.count) "
                + "device terdaftar, \(onlineCount) online "
                + "via Relay."
            status = result
            return result
        } catch {
            if error is CancellationError {
                return "Relay: tes dibatalkan."
            }
            let result = "Relay gagal: "
                + error.localizedDescription
            status = result
            return result
        }
    }

    // Tes Langsung satu device: GET /health + verifikasi
    // identitas GET /device. Sukses = device ditandai
    // online via Langsung di daftar.
    func testDirectConnection(deviceId: String) async
        -> String {
        let resolved = resolveDeviceId(deviceId)
        let route: Route
        do {
            route = try directRoute(for: resolved)
        } catch {
            return "Langsung gagal: "
                + error.localizedDescription
        }
        var healthNote = ""
        do {
            _ = try await requestJSON(
                route: route, path: "/health", timeout: 6)
        } catch {
            if error is CancellationError {
                return "Langsung: tes dibatalkan."
            }
            healthNote = " (GET /health gagal: "
                + error.localizedDescription + ")"
        }
        do {
            let probed = try await verifyDirectIdentity(
                route: route, deviceId: resolved)
            let finalId = resolveDeviceId(resolved)
            lastPathByDevice[finalId] =
                AgentPath.direct.label
            directConnected = true
            connected = true
            if let index = devices.firstIndex(
                    where: { $0.id == finalId }) {
                var device = devices[index]
                if let probed {
                    device.name = probed.name
                    device.os = probed.os
                    device.arch = probed.arch
                    if !probed.shells.isEmpty {
                        device.shells = probed.shells
                    }
                }
                device.online = true
                device.viaPath = AgentPath.direct.label
                devices[index] = decorated(device)
            } else if let probed {
                var device = probed
                device.online = true
                device.viaPath = AgentPath.direct.label
                devices.append(decorated(device))
            }
            let name = device(id: finalId)?.name ?? finalId
            let result = "Langsung OK: \(name) di "
                + "\(route.base.absoluteString)"
                + healthNote + "."
            status = result
            return result
        } catch {
            if error is CancellationError {
                return "Langsung: tes dibatalkan."
            }
            directConnected = false
            let result = "Langsung gagal: "
                + error.localizedDescription + healthNote
            status = result
            return result
        }
    }

    // Tes kedua jalur device yang sama, hasil masing-
    // masing ditampilkan apa adanya.
    func testBothConnections(deviceId: String) async
        -> String {
        let direct = await testDirectConnection(
            deviceId: deviceId)
        let relay = await testRelayConnection()
        let result = direct + "\n" + relay
        status = result
        return result
    }

    private static func parseDevice(
        _ row: [String: Any],
        onlineDefault: Bool = false) -> AgentDevice? {
        guard let id = row["id"] as? String, !id.isEmpty
        else { return nil }
        var shells: [AgentShell] = []
        if let rawShells = row["shells"] as? [Any] {
            for raw in rawShells {
                if let dict = raw as? [String: Any],
                   let shellId = dict["id"] as? String,
                   !shellId.isEmpty {
                    shells.append(AgentShell(
                        id: shellId,
                        label: (dict["label"] as? String)
                            ?? shellId))
                } else if let shellId = raw as? String,
                          !shellId.isEmpty {
                    shells.append(AgentShell(
                        id: shellId, label: shellId))
                }
            }
        }
        let lastSeen: String
        if let text = row["last_seen"] as? String {
            lastSeen = text
        } else if let epoch = row["last_seen"] as? NSNumber {
            lastSeen = "\(epoch.doubleValue)"
        } else {
            lastSeen = ""
        }
        return AgentDevice(
            id: id,
            name: (row["name"] as? String) ?? id,
            os: (row["os"] as? String) ?? "",
            arch: (row["arch"] as? String) ?? "",
            shells: shells,
            online: (row["online"] as? Bool)
                ?? onlineDefault,
            lastSeen: lastSeen)
    }

    // MARK: Run + streaming + kill

    // POST run (relay /devices/{id}/run, langsung /run),
    // lalu poll GET /jobs/{id}/chunks?after=N tiap
    // ±400 ms DI JALUR YANG SAMA yang membuat job.
    // Fallback Otomatis hanya saat pembuatan job gagal
    // sebelum job ada; sesudah job dibuat tidak ada
    // rerun di jalur lain. onChunk menerima potongan
    // output BARU. Stop/cancel = kill job remote lewat
    // jalur pembuat job, bukan cuma berhenti polling.
    func run(deviceId: String, shell: String,
             command: String, timeout: Int = 300,
             onChunk: (@MainActor (String) -> Void)? = nil)
        async throws -> AgentRunResult {
        let created = try await routed(
            deviceId: deviceId,
            allowAmbiguousFallback: false
        ) { route, resolvedId in
            let json = try await self.requestJSON(
                route: route,
                path: self.devicePath(
                    route: route, deviceId: resolvedId,
                    suffix: "/run"),
                method: "POST",
                body: ["shell": shell, "command": command,
                       "timeout": timeout],
                timeout: 30)
            let dict = json as? [String: Any] ?? [:]
            guard let jobId = (dict["job_id"] as? String)
                    ?? (dict["id"] as? String),
                  !jobId.isEmpty else {
                // Server menjawab tanpa job_id: job tidak
                // terbukti dibuat, tapi juga tidak terbukti
                // tidak jalan — jangan fallback.
                throw AgentFailure(
                    message: "\(route.path.label) MJR Agent "
                        + "tidak mengembalikan job_id untuk "
                        + "perintah di device \(resolvedId).",
                    mayFallback: false)
            }
            return jobId
        }
        let jobId = created.value
        let route = created.route
        activeJobId = jobId
        activeRoute = route
        activeJobDeviceId = created.deviceId
        activePathLabel = route.path.label
        defer {
            if activeJobId == jobId {
                activeJobId = ""
                activeRoute = nil
                activeJobDeviceId = ""
                activePathLabel = ""
            }
        }
        var output = ""
        var after = 0
        var pollFailures = 0
        let deadline = Date().addingTimeInterval(
            TimeInterval(timeout) + 60)
        do {
            while true {
                if Task.isCancelled {
                    throw CancellationError()
                }
                let json: Any
                do {
                    json = try await requestJSON(
                        route: route,
                        path: "/jobs/\(jobId)/chunks",
                        query: [URLQueryItem(
                            name: "after",
                            value: "\(after)")],
                        timeout: 20)
                    pollFailures = 0
                } catch {
                    if error is CancellationError {
                        throw CancellationError()
                    }
                    // Job tetap jalan di desktop; gangguan
                    // polling sesaat di jalur yang sama
                    // dicoba lagi, tidak rerun perintah.
                    pollFailures += 1
                    if pollFailures > 5
                        || Date() > deadline {
                        throw RemoteError.message(
                            "Polling job MJR Agent lewat "
                            + "\(route.path.label) gagal: "
                            + error.localizedDescription
                            + " Job mungkin masih jalan di "
                            + "desktop; perintah tidak "
                            + "dijalankan ulang di jalur/"
                            + "device lain. Output sebagian:"
                            + "\n" + output)
                    }
                    try await Task.sleep(
                        nanoseconds: 1_000_000_000)
                    continue
                }
                let page = json as? [String: Any] ?? [:]
                let chunks = (page["chunks"]
                    as? [[String: Any]]) ?? []
                for chunk in chunks {
                    let text = (chunk["text"] as? String) ?? ""
                    if !text.isEmpty {
                        // Cap tampilan lokal supaya output
                        // raksasa tidak membekukan UI; server
                        // sendiri membatasi simpanan job.
                        if output.count < 512_000 {
                            output += text
                            onChunk?(text)
                        }
                    }
                }
                if let next = page["next_after"] as? NSNumber {
                    after = next.intValue
                } else {
                    after += chunks.count
                }
                let done = (page["done"] as? Bool) ?? false
                if done {
                    let killed = (page["killed"] as? Bool)
                        ?? false
                    let timedOut = (page["timed_out"] as? Bool)
                        ?? false
                    if let jobError = page["error"] as? String,
                       !jobError.isEmpty, !killed {
                        throw RemoteError.message(
                            "Job MJR Agent gagal: \(jobError)")
                    }
                    return AgentRunResult(
                        output: output,
                        exitCode: (page["exit_code"]
                            as? NSNumber)?.intValue,
                        jobId: jobId, killed: killed,
                        timedOut: timedOut,
                        pathLabel: route.path.label)
                }
                if Date() > deadline {
                    await kill(jobId: jobId, route: route)
                    throw RemoteError.message(
                        "Job MJR Agent melewati batas "
                        + "\(timeout) detik dan sudah "
                        + "diminta berhenti (kill lewat "
                        + "\(route.path.label)). Output "
                        + "sebagian:\n" + output)
                }
                try await Task.sleep(
                    nanoseconds: 400_000_000)
            }
        } catch {
            if error is CancellationError {
                // Task ini sudah cancelled: kill lewat task
                // baru yang tidak ikut cancelled, tetap di
                // jalur pembuat job.
                Task { [weak self] in
                    await self?.kill(jobId: jobId,
                                     route: route)
                }
                throw CancellationError()
            }
            throw error
        }
    }

    private func kill(jobId: String, route: Route) async {
        guard !jobId.isEmpty else { return }
        _ = try? await requestJSON(
            route: route, path: "/jobs/\(jobId)/kill",
            method: "POST", body: [:], timeout: 10)
    }

    func kill(jobId: String) async {
        guard !jobId.isEmpty else { return }
        if jobId == activeJobId, let activeRoute {
            await kill(jobId: jobId, route: activeRoute)
            return
        }
        // Job bukan job aktif: coba jalur device aktif
        // terakhir bila ada; selain itu tidak menebak
        // device/jalur lain.
        if !activeJobDeviceId.isEmpty,
           let route = try? routes(
               for: activeJobDeviceId).first {
            await kill(jobId: jobId, route: route)
        }
    }

    // Tombol Stop AI Chat / Kill terminal: kill lewat
    // jalur yang membuat job aktif.
    func killActiveJob() {
        let jobId = activeJobId
        guard !jobId.isEmpty, let route = activeRoute
        else { return }
        Task { [weak self] in
            await self?.kill(jobId: jobId, route: route)
        }
    }

    // MARK: File device (akses penuh level user)

    // GET files (relay /devices/{id}/files?path=,
    // langsung /files?path=) -> entries. Path apa pun
    // yang bisa diakses user desktop boleh dibuka (tanpa
    // batas folder); path kosong = titik mulai bawaan
    // agent (home user desktop).
    func listFiles(deviceId: String, path: String)
        async throws -> [AgentFileEntry] {
        let result = try await routed(
            deviceId: deviceId,
            allowAmbiguousFallback: true
        ) { route, resolvedId in
            let json = try await self.requestJSON(
                route: route,
                path: self.devicePath(
                    route: route, deviceId: resolvedId,
                    suffix: "/files"),
                query: [URLQueryItem(
                    name: "path", value: path)],
                timeout: 30)
            let rows: [[String: Any]]
            if let array = json as? [[String: Any]] {
                rows = array
            } else if let dict = json as? [String: Any] {
                rows = (dict["entries"]
                    as? [[String: Any]])
                    ?? (dict["files"] as? [[String: Any]])
                    ?? []
            } else {
                rows = []
            }
            let entries: [AgentFileEntry] = rows.compactMap {
                (row: [String: Any]) -> AgentFileEntry? in
                let entryPath = (row["path"] as? String) ?? ""
                let name = (row["name"] as? String)
                    ?? (entryPath as NSString)
                        .lastPathComponent
                guard !name.isEmpty || !entryPath.isEmpty
                else { return nil }
                let kind = ((row["type"] as? String)
                    ?? (row["kind"] as? String) ?? "")
                    .lowercased()
                let isDirectory = (row["is_dir"] as? Bool)
                    ?? (row["is_directory"] as? Bool)
                    ?? (kind == "dir" || kind == "directory"
                        || kind == "folder")
                return AgentFileEntry(
                    name: name.isEmpty ? entryPath : name,
                    path: entryPath.isEmpty ? name : entryPath,
                    isDirectory: isDirectory,
                    size: (row["size"] as? NSNumber)?
                        .int64Value)
            }
            return entries.sorted {
                (a: AgentFileEntry, b: AgentFileEntry) -> Bool in
                if a.isDirectory != b.isDirectory {
                    return a.isDirectory
                }
                return a.name.lowercased()
                    < b.name.lowercased()
            }
        }
        return result.value
    }

    // GET file (relay /devices/{id}/file?path=, langsung
    // /file?path=) -> {content_base64} atau
    // {content}/{text}. Teks saja yang ditampilkan
    // editor; biner ditolak jujur, tidak diganti
    // karakter rusak.
    func readFile(deviceId: String, path: String)
        async throws -> String {
        let result = try await routed(
            deviceId: deviceId,
            allowAmbiguousFallback: true
        ) { route, resolvedId in
            let json = try await self.requestJSON(
                route: route,
                path: self.devicePath(
                    route: route, deviceId: resolvedId,
                    suffix: "/file"),
                query: [URLQueryItem(
                    name: "path", value: path)],
                timeout: 30)
            let dict = json as? [String: Any] ?? [:]
            if let base64 = dict["content_base64"]
                    as? String {
                guard let data = Data(
                        base64Encoded: base64) else {
                    throw AgentFailure(
                        message: "Isi file \(path) dari "
                            + "device bukan base64 yang "
                            + "valid.",
                        mayFallback: false)
                }
                guard let text = String(
                        data: data, encoding: .utf8) else {
                    throw AgentFailure(
                        message: "File \(path) bukan teks "
                            + "UTF-8 (\(data.count) byte); "
                            + "editor teks tidak "
                            + "menampilkannya.",
                        mayFallback: false)
                }
                return text
            }
            if let text = (dict["content"] as? String)
                ?? (dict["text"] as? String) {
                return text
            }
            throw AgentFailure(message:
                "\(route.path.label) MJR Agent tidak "
                + "mengembalikan isi file \(path).")
        }
        return result.value
    }

    // POST file {path,content_base64} (relay
    // /devices/{id}/file, langsung /file). Isi yang sama
    // ditulis ulang bila fallback, jadi aman idempoten.
    func writeFile(deviceId: String, path: String,
                   content: String) async throws {
        _ = try await routed(
            deviceId: deviceId,
            allowAmbiguousFallback: true
        ) { route, resolvedId in
            _ = try await self.requestJSON(
                route: route,
                path: self.devicePath(
                    route: route, deviceId: resolvedId,
                    suffix: "/file"),
                method: "POST",
                body: [
                    "path": path,
                    "content_base64": Data(content.utf8)
                        .base64EncodedString(),
                ],
                timeout: 30)
            return ()
        }
    }
}
