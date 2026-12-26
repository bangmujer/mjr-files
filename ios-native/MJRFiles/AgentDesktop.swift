import Foundation
import Security

// MARK: - MJR Agent Desktop (v0.3.73)
//
// AI Chat + terminal + file browse ke Mac/Windows user lewat
// agent desktop yang connect OUT ke relay di VPS
// (backend/agent_relay.py + desktop/mjr_agent.py). App hanya
// bicara HTTP ke relay dengan header X-MJR-Token; tidak ada
// port inbound di desktop. Token hanya di Keychain, tidak
// pernah ditampilkan ulang penuh atau di-log. Endpoint relay
// di UserDefaults. Daftar device terakhir di-cache supaya
// picker target tetap menampilkan device (offline) sebelum
// fetch pertama / saat relay tidak terjangkau — status
// online cache TIDAK dianggap bukti: run_script selalu
// fetch segar dulu dan error jujur bila offline/tidak
// terkonfigurasi, tidak pernah dialihkan ke target lain.
//
// Akses PENUH level user desktop (keputusan user
// 2026-12-26): TIDAK ada batas folder/allowed-roots.
// run_script (termasuk cwd perintah), list/read/write
// file bisa mengakses path mana pun yang bisa diakses
// user yang menjalankan agent di desktop. Batasnya hanya
// izin OS user itu: tidak ada elevasi root/admin
// otomatis (sudo/UAC tetap urusan manual user di
// desktop). Pengaman yang tetap berlaku: token relay,
// approval per alat di app, dan audit log di agent
// desktop.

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

    var detailText: String {
        [os, arch].filter { !$0.isEmpty }
            .joined(separator: " · ")
    }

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
}

// Target agent di AISession.localTarget: "agent:<deviceId>".
func aiAgentDeviceId(_ localTarget: String?) -> String? {
    guard let localTarget,
          localTarget.hasPrefix("agent:") else { return nil }
    let id = String(localTarget.dropFirst("agent:".count))
    return id.isEmpty ? nil : id
}

@MainActor
final class AgentDesktopStore: ObservableObject {
    static let shared = AgentDesktopStore()

    @Published var endpoint: String = ""
    // Token di memori + Keychain saja (pola Remote VPS).
    @Published var token: String = ""
    @Published var devices: [AgentDevice] = []
    @Published var status: String = ""
    @Published var connected: Bool? = nil
    // Job run_script/terminal yang sedang jalan, supaya
    // tombol Stop AI Chat bisa kill job remote-nya juga,
    // bukan cuma membatalkan polling lokal.
    @Published private(set) var activeJobId: String = ""

    private let defaults = UserDefaults.standard
    private let endpointKey = "agent_relay_endpoint_v1"
    private let tokenKey = "agent_relay_token_v1"
    private let devicesCacheKey = "agent_devices_cache_v1"

    private init() {
        endpoint = defaults.string(forKey: endpointKey) ?? ""
        if let data = Keychain.read(tokenKey) {
            token = String(data: data, encoding: .utf8) ?? ""
        }
        if let data = defaults.data(forKey: devicesCacheKey),
           let cached = try? JSONDecoder().decode(
               [AgentDevice].self, from: data) {
            // Cache tidak membuktikan online: tandai offline
            // sampai fetch segar membuktikan sebaliknya.
            devices = cached.map { device in
                var copy = device
                copy.online = false
                return copy
            }
        }
    }

    var configured: Bool {
        !endpoint.trimmingCharacters(
            in: .whitespacesAndNewlines).isEmpty
            && !token.trimmingCharacters(
                in: .whitespacesAndNewlines).isEmpty
    }

    func device(id: String) -> AgentDevice? {
        devices.first { $0.id == id }
    }

    func saveSettings() {
        endpoint = endpoint.trimmingCharacters(
            in: .whitespacesAndNewlines)
        token = token.trimmingCharacters(
            in: .whitespacesAndNewlines)
        defaults.set(endpoint, forKey: endpointKey)
        Keychain.write(tokenKey, Data(token.utf8))
    }

    // Token pairing baru (32 byte acak, base64url). Mengganti
    // token lama: app + agent + relay harus memakai token
    // yang sama, jadi sesudah generate user wajib memasang
    // token ini di relay (MJR_RELAY_TOKEN) dan di agent
    // desktop (MJR_AGENT_TOKEN / --init) sebelum tes koneksi
    // bisa hijau lagi. Nilai hanya dikembalikan ke pemanggil
    // UI untuk disalin user; tidak di-log.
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

    // MARK: Klien HTTP relay

    private func baseURL() throws -> URL {
        let raw = endpoint.trimmingCharacters(
            in: .whitespacesAndNewlines)
        guard !raw.isEmpty else {
            throw RemoteError.message(
                "MJR Agent Desktop belum dikonfigurasi: "
                + "endpoint relay kosong. Isi endpoint + "
                + "token di menu Agent / Chat Settings > "
                + "MJR Agent Desktop. Perintah tidak "
                + "dialihkan ke target lain.")
        }
        guard !token.trimmingCharacters(
                in: .whitespacesAndNewlines).isEmpty else {
            throw RemoteError.message(
                "MJR Agent Desktop belum dikonfigurasi: "
                + "token relay kosong. Isi/generate token "
                + "di menu Agent / Chat Settings > MJR "
                + "Agent Desktop. Perintah tidak dialihkan "
                + "ke target lain.")
        }
        let withScheme = raw.contains("://")
            ? raw : "https://" + raw
        guard let url = URL(string: withScheme),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              url.host != nil else {
            throw RemoteError.message(
                "Endpoint relay MJR Agent tidak valid: \(raw)")
        }
        return url
    }

    private func request(
        path: String, method: String = "GET",
        query: [URLQueryItem] = [],
        body: [String: Any]? = nil,
        timeout: TimeInterval = 20) async throws -> Data {
        let base = try baseURL()
        var url = base
        for part in path.split(separator: "/") {
            url = url.appendingPathComponent(String(part))
        }
        if !query.isEmpty {
            guard var components = URLComponents(
                    url: url, resolvingAgainstBaseURL: false)
            else {
                throw RemoteError.message(
                    "URL relay MJR Agent tidak valid.")
            }
            components.queryItems = query
            guard let withQuery = components.url else {
                throw RemoteError.message(
                    "URL relay MJR Agent tidak valid.")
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
            connected = false
            throw RemoteError.message(
                "Relay MJR Agent tidak terjangkau di "
                + "\(base.absoluteString): "
                + error.localizedDescription
                + " Pastikan agent_relay.py jalan di VPS "
                + "dan endpoint/port/TLS benar. Perintah "
                + "tidak dialihkan ke target lain.")
        }
        let code = (response as? HTTPURLResponse)?
            .statusCode ?? 0
        guard (200..<300).contains(code) else {
            connected = false
            let json = (try? JSONSerialization.jsonObject(
                with: data)) as? [String: Any] ?? [:]
            let detail = (json["error"] as? String)
                ?? (json["message"] as? String)
                ?? String(data: data.prefix(300),
                          encoding: .utf8) ?? ""
            let hint = code == 401 || code == 403
                ? " Token app tidak cocok dengan "
                    + "MJR_RELAY_APP_TOKEN/MJR_RELAY_TOKEN "
                    + "di relay."
                : ""
            throw RemoteError.message(
                "Relay MJR Agent HTTP \(code) di \(path)"
                + (detail.isEmpty ? "" : ": " + detail) + hint)
        }
        connected = true
        return data
    }

    private func requestJSON(
        path: String, method: String = "GET",
        query: [URLQueryItem] = [],
        body: [String: Any]? = nil,
        timeout: TimeInterval = 20) async throws -> Any {
        let data = try await request(
            path: path, method: method, query: query,
            body: body, timeout: timeout)
        if data.isEmpty { return [String: Any]() }
        return (try? JSONSerialization.jsonObject(with: data))
            ?? [String: Any]()
    }

    // MARK: Device

    // GET /devices -> [{id,name,os,arch,shells,online,
    // last_seen}] (shells: [{id,label}] dari agent; string
    // polos juga diterima supaya relay lama tetap terbaca).
    @discardableResult
    func fetchDevices() async throws -> [AgentDevice] {
        let json = try await requestJSON(path: "/devices")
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
        let parsed = rows.compactMap(Self.parseDevice)
        devices = parsed
        if let data = try? JSONEncoder().encode(parsed) {
            defaults.set(data, forKey: devicesCacheKey)
        }
        let onlineCount = parsed.filter { $0.online }.count
        status = parsed.isEmpty
            ? "Relay terhubung, belum ada device terdaftar. "
                + "Jalankan mjr_agent.py di Mac/Windows "
                + "dengan token yang sama."
            : "Relay terhubung: \(parsed.count) device, "
                + "\(onlineCount) online."
        return parsed
    }

    // Refresh non-throwing untuk UI: kegagalan tampil di
    // status apa adanya, daftar cache lama tetap ditandai
    // offline (bukan diklaim online).
    func refreshDevices() async {
        guard configured else {
            connected = nil
            status = "Belum dikonfigurasi: isi endpoint "
                + "relay + token, lalu Tes koneksi."
            return
        }
        do {
            _ = try await fetchDevices()
        } catch {
            if error is CancellationError { return }
            devices = devices.map { device in
                var copy = device
                copy.online = false
                return copy
            }
            status = error.localizedDescription
        }
    }

    private static func parseDevice(
        _ row: [String: Any]) -> AgentDevice? {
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
            online: (row["online"] as? Bool) ?? false,
            lastSeen: lastSeen)
    }

    // MARK: Run + streaming + kill

    // POST /devices/{id}/run {shell,command,timeout}, lalu
    // poll GET /jobs/{id}/chunks?after=N tiap ±400 ms.
    // onChunk menerima potongan output BARU (append ke kartu
    // tool / terminal). Stop/cancel = kill job remote dulu
    // (POST /jobs/{id}/kill), bukan cuma berhenti polling.
    func run(deviceId: String, shell: String,
             command: String, timeout: Int = 300,
             onChunk: (@MainActor (String) -> Void)? = nil)
        async throws -> AgentRunResult {
        let created = try await requestJSON(
            path: "/devices/\(deviceId)/run", method: "POST",
            body: ["shell": shell, "command": command,
                   "timeout": timeout],
            timeout: 30)
        let dict = created as? [String: Any] ?? [:]
        guard let jobId = (dict["job_id"] as? String)
                ?? (dict["id"] as? String), !jobId.isEmpty
        else {
            throw RemoteError.message(
                "Relay MJR Agent tidak mengembalikan job_id "
                + "untuk perintah di device \(deviceId).")
        }
        activeJobId = jobId
        defer {
            if activeJobId == jobId { activeJobId = "" }
        }
        var output = ""
        var after = 0
        let deadline = Date().addingTimeInterval(
            TimeInterval(timeout) + 60)
        do {
            while true {
                if Task.isCancelled {
                    throw CancellationError()
                }
                let json = try await requestJSON(
                    path: "/jobs/\(jobId)/chunks",
                    query: [URLQueryItem(
                        name: "after", value: "\(after)")],
                    timeout: 20)
                let page = json as? [String: Any] ?? [:]
                let chunks = (page["chunks"]
                    as? [[String: Any]]) ?? []
                for chunk in chunks {
                    let text = (chunk["text"] as? String) ?? ""
                    if !text.isEmpty {
                        // Cap tampilan lokal supaya output
                        // raksasa tidak membekukan UI; relay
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
                    if let relayError = page["error"] as? String,
                       !relayError.isEmpty, !killed {
                        throw RemoteError.message(
                            "Job MJR Agent gagal: \(relayError)")
                    }
                    return AgentRunResult(
                        output: output,
                        exitCode: (page["exit_code"]
                            as? NSNumber)?.intValue,
                        jobId: jobId, killed: killed,
                        timedOut: timedOut)
                }
                if Date() > deadline {
                    await kill(jobId: jobId)
                    throw RemoteError.message(
                        "Job MJR Agent melewati batas "
                        + "\(timeout) detik dan sudah "
                        + "diminta berhenti (kill). Output "
                        + "sebagian:\n" + output)
                }
                try await Task.sleep(
                    nanoseconds: 400_000_000)
            }
        } catch {
            if error is CancellationError {
                // Task ini sudah cancelled: kill lewat task
                // baru yang tidak ikut cancelled.
                Task { [weak self] in
                    await self?.kill(jobId: jobId)
                }
                throw CancellationError()
            }
            throw error
        }
    }

    func kill(jobId: String) async {
        guard !jobId.isEmpty else { return }
        _ = try? await requestJSON(
            path: "/jobs/\(jobId)/kill", method: "POST",
            body: [:], timeout: 10)
    }

    // Tombol Stop AI Chat / Kill terminal.
    func killActiveJob() {
        let jobId = activeJobId
        guard !jobId.isEmpty else { return }
        Task { [weak self] in
            await self?.kill(jobId: jobId)
        }
    }

    // MARK: File device (akses penuh level user)

    // GET /devices/{id}/files?path= -> entries. Path apa
    // pun yang bisa diakses user desktop boleh dibuka
    // (tanpa batas folder); path kosong = titik mulai
    // bawaan agent (home user desktop).
    func listFiles(deviceId: String, path: String)
        async throws -> [AgentFileEntry] {
        let json = try await requestJSON(
            path: "/devices/\(deviceId)/files",
            query: [URLQueryItem(name: "path", value: path)],
            timeout: 30)
        let rows: [[String: Any]]
        if let array = json as? [[String: Any]] {
            rows = array
        } else if let dict = json as? [String: Any] {
            rows = (dict["entries"] as? [[String: Any]])
                ?? (dict["files"] as? [[String: Any]])
                ?? []
        } else {
            rows = []
        }
        return rows.compactMap { row in
            let entryPath = (row["path"] as? String) ?? ""
            let name = (row["name"] as? String)
                ?? (entryPath as NSString).lastPathComponent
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
                size: (row["size"] as? NSNumber)?.int64Value)
        }
        .sorted {
            if $0.isDirectory != $1.isDirectory {
                return $0.isDirectory
            }
            return $0.name.lowercased() < $1.name.lowercased()
        }
    }

    // GET /devices/{id}/file?path= -> {content_base64} atau
    // {content}/{text}. Teks saja yang ditampilkan editor;
    // biner ditolak jujur, tidak diganti karakter rusak.
    func readFile(deviceId: String, path: String)
        async throws -> String {
        let json = try await requestJSON(
            path: "/devices/\(deviceId)/file",
            query: [URLQueryItem(name: "path", value: path)],
            timeout: 30)
        let dict = json as? [String: Any] ?? [:]
        if let base64 = dict["content_base64"] as? String {
            guard let data = Data(base64Encoded: base64)
            else {
                throw RemoteError.message(
                    "Isi file \(path) dari device bukan "
                    + "base64 yang valid.")
            }
            guard let text = String(data: data,
                                    encoding: .utf8) else {
                throw RemoteError.message(
                    "File \(path) bukan teks UTF-8 "
                    + "(\(data.count) byte); editor teks "
                    + "tidak menampilkannya.")
            }
            return text
        }
        if let text = (dict["content"] as? String)
            ?? (dict["text"] as? String) {
            return text
        }
        throw RemoteError.message(
            "Relay MJR Agent tidak mengembalikan isi file "
            + "\(path).")
    }

    // POST /devices/{id}/file {path,content_base64}.
    func writeFile(deviceId: String, path: String,
                   content: String) async throws {
        _ = try await requestJSON(
            path: "/devices/\(deviceId)/file", method: "POST",
            body: [
                "path": path,
                "content_base64": Data(content.utf8)
                    .base64EncodedString(),
            ],
            timeout: 30)
    }
}
