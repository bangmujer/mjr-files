import Foundation

// MARK: - Klien panel + alat AI (macOS native)
//
// Ekstrak layer client + AI-action dari CPanelViews.swift /
// PanelsViews.swift (iOS-only) supaya target macOS native punya
// paritas alat AI panel: cpanel_action, directadmin_action,
// plesk_action, cloudflare_action. Foundation saja, tanpa
// UIKit/SwiftUI. HostProfile/ProfileType/RemoteError berasal dari
// MJRFilesApp.swift yang dibagi kedua target. Endpoint, header
// auth, dan pesan error klien sama persis dengan iOS; hanya
// wording guard profil yang disesuaikan ke UI Mac (kolom server /
// Settings). Kredensial hanya dikirim ke panel itu sendiri,
// tidak pernah dilog atau ditampilkan ulang; detail kartu
// persetujuan menyensor nilai pass/token/secret/key.

/// Executor modul panel generik: (module, function, params).
/// Sama dengan typealias iOS di CPanelViews.swift.
typealias PanelCall = (String, String, [String: String]) async throws -> Any

// MARK: - Klien cPanel UAPI
//
// Profil cPanel memakai field HostProfile yang sama: host = domain
// hosting, user = username cPanel, apiToken = API Token cPanel,
// port = 2083. Token hanya dikirim sebagai header Authorization ke
// hosting itu sendiri, tidak pernah dilog atau ditampilkan ulang.
// Profil tersimpan di Keychain (Store), sama seperti kredensial lain.

struct CPanelClient {
    let profile: HostProfile

    var cleanHost: String {
        var h = profile.host.trimmingCharacters(in: .whitespaces)
        for prefix in ["https://", "http://"] where h.hasPrefix(prefix) {
            h = String(h.dropFirst(prefix.count))
        }
        h = h.split(separator: "/").first.map(String.init) ?? h
        if let colon = h.lastIndex(of: ":") {
            h = String(h[..<colon])
        }
        return h
    }

    var port: Int { profile.port == 22 || profile.port <= 0 ? 2083 : profile.port }

    private func makeURL(path: String, params: [String: String]) -> URL? {
        var comps = URLComponents()
        comps.scheme = "https"
        comps.host = cleanHost
        comps.port = port
        comps.path = path
        if !params.isEmpty {
            comps.queryItems = params.sorted { $0.key < $1.key }
                .map { URLQueryItem(name: $0.key, value: $0.value) }
        }
        return comps.url
    }

    private func request(_ url: URL) -> URLRequest {
        var req = URLRequest(url: url)
        req.timeoutInterval = 60
        req.setValue("cpanel \(profile.user):\(profile.apiToken)",
                     forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        return req
    }

    /// Panggil UAPI: GET /execute/<Module>/<function>. Mengembalikan
    /// field `data`. Error API asli diteruskan apa adanya supaya menu
    /// yang tidak tersedia di hosting tampil jujur, bukan pura-pura.
    func call(_ module: String, _ function: String,
              _ params: [String: String] = [:]) async throws -> Any {
        guard !cleanHost.isEmpty, !profile.user.isEmpty,
              !profile.apiToken.isEmpty else {
            throw RemoteError.message(
                "Profil cPanel belum lengkap: isi domain hosting, "
                + "username, dan API Token (cPanel → Manage API Tokens).")
        }
        guard let url = makeURL(
            path: "/execute/\(module)/\(function)", params: params)
        else { throw RemoteError.message("Domain hosting tidak valid.") }
        let (data, response) = try await URLSession.shared.data(
            for: request(url))
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        let json = (try? JSONSerialization.jsonObject(with: data))
            as? [String: Any] ?? [:]
        if code == 401 || code == 403 {
            throw RemoteError.message(
                "HTTP \(code): username/API Token ditolak hosting. "
                + "Buat token baru di cPanel → Manage API Tokens.")
        }
        let status = (json["status"] as? NSNumber)?.intValue ?? 0
        if status != 1 {
            let errors = (json["errors"] as? [String]) ?? []
            let messages = (json["messages"] as? [String]) ?? []
            let detail = (errors + messages).joined(separator: "; ")
            throw RemoteError.message(
                detail.isEmpty
                    ? "cPanel \(module)::\(function) gagal (HTTP \(code))."
                    : detail)
        }
        return json["data"] ?? [:]
    }

    func testConnection() async throws -> String {
        let data = try await call("DomainInfo", "list_domains")
        let rows = cpRows(data)
        let main = rows.first.flatMap { cpString($0["main_domain"]) }
            ?? cleanHost
        return "Terhubung ke \(cleanHost) sebagai \(profile.user). "
            + "Domain utama: \(main)."
    }
}

// MARK: - Bantu JSON generik

func cpString(_ value: Any?) -> String? {
    guard let value else { return nil }
    if let s = value as? String {
        return s.isEmpty ? nil : s
    }
    if let n = value as? NSNumber {
        return n.stringValue
    }
    if value is NSNull { return nil }
    if JSONSerialization.isValidJSONObject(value),
       let data = try? JSONSerialization.data(withJSONObject: value),
       let s = String(data: data, encoding: .utf8) {
        return s
    }
    return "\(value)"
}

func cpPretty(_ value: Any) -> String {
    if JSONSerialization.isValidJSONObject(value),
       let data = try? JSONSerialization.data(
        withJSONObject: value, options: [.prettyPrinted, .sortedKeys]),
       let s = String(data: data, encoding: .utf8) {
        return s
    }
    return cpString(value) ?? "\(value)"
}

/// Ratakan `data` UAPI menjadi baris-baris kamus: array kamus apa
/// adanya; kamus berisi array kamus digabung dengan label grup;
/// kamus skalar menjadi satu baris.
func cpRows(_ data: Any) -> [[String: Any]] {
    if let list = data as? [[String: Any]] { return list }
    if let list = data as? [Any] {
        return list.map { item in
            if let dict = item as? [String: Any] { return dict }
            return ["nilai": item]
        }
    }
    if let dict = data as? [String: Any] {
        var rows: [[String: Any]] = []
        var scalars: [String: Any] = [:]
        for (key, value) in dict {
            if let list = value as? [[String: Any]], !list.isEmpty {
                for var row in list {
                    row["_grup"] = key
                    rows.append(row)
                }
            } else if let list = value as? [Any], !list.isEmpty,
                      list.allSatisfy({ !($0 is [String: Any]) }) {
                scalars[key] = list.compactMap { cpString($0) }
                    .joined(separator: ", ")
            } else if !(value is [String: Any]) {
                scalars[key] = value
            } else if let sub = value as? [String: Any] {
                var row = sub
                row["_grup"] = key
                rows.append(row)
            }
        }
        if !scalars.isEmpty { rows.insert(scalars, at: 0) }
        return rows
    }
    if let s = cpString(data) { return [["nilai": s]] }
    return []
}

// MARK: - Bantu panel lain (DirectAdmin/Plesk/Cloudflare)

func panelCleanHost(_ raw: String) -> String {
    var h = raw.trimmingCharacters(in: .whitespaces)
    for prefix in ["https://", "http://"] where h.hasPrefix(prefix) {
        h = String(h.dropFirst(prefix.count))
    }
    h = h.split(separator: "/").first.map(String.init) ?? h
    if let colon = h.lastIndex(of: ":") { h = String(h[..<colon]) }
    return h
}

func panelHTTP(_ req: URLRequest) async throws -> (Data, Int) {
    let (data, response) = try await URLSession.shared.data(for: req)
    return (data, (response as? HTTPURLResponse)?.statusCode ?? 0)
}

func panelJSONError(_ data: Data, _ code: Int, _ what: String) -> String {
    if let json = (try? JSONSerialization.jsonObject(with: data))
        as? [String: Any] {
        if let errors = json["errors"] as? [[String: Any]] {
            let text = errors.compactMap { cpString($0["message"]) }
                .joined(separator: "; ")
            if !text.isEmpty { return text }
        }
        for key in ["message", "error", "detail", "title"] {
            if let text = cpString(json[key]) { return text }
        }
    }
    let text = String(data: data, encoding: .utf8) ?? ""
    return "\(what) HTTP \(code)"
        + (text.isEmpty ? "" : ": " + String(text.prefix(300)))
}

// MARK: DirectAdmin (CMD_API_*, Basic auth user + login key/password)

struct DirectAdminClient {
    let profile: HostProfile
    var host: String { panelCleanHost(profile.host) }
    var port: Int { profile.port == 22 || profile.port <= 0 ? 2222 : profile.port }

    func call(_ command: String, _ params: [String: String]) async throws -> Any {
        guard !host.isEmpty, !profile.user.isEmpty else {
            throw RemoteError.message(
                "Profil DirectAdmin belum lengkap: isi host dan username.")
        }
        var comps = URLComponents()
        comps.scheme = "https"
        comps.host = host
        comps.port = port
        comps.path = "/" + command
        var all = params
        all["json"] = "yes"
        comps.queryItems = all.sorted { $0.key < $1.key }
            .map { URLQueryItem(name: $0.key, value: $0.value) }
        guard let url = comps.url else {
            throw RemoteError.message("Host DirectAdmin tidak valid.")
        }
        var req = URLRequest(url: url)
        req.timeoutInterval = 60
        let secret = profile.password.isEmpty
            ? profile.apiToken : profile.password
        let basic = Data("\(profile.user):\(secret)".utf8)
            .base64EncodedString()
        req.setValue("Basic \(basic)", forHTTPHeaderField: "Authorization")
        let (data, code) = try await panelHTTP(req)
        if code == 401 || code == 403 {
            throw RemoteError.message(
                "HTTP \(code): username/login key DirectAdmin ditolak.")
        }
        if let json = try? JSONSerialization.jsonObject(with: data) {
            if let dict = json as? [String: Any] {
                if let error = cpString(dict["error"]), error != "0",
                   let text = cpString(dict["text"]) ?? cpString(dict["details"]) {
                    throw RemoteError.message(text)
                }
                if let success = cpString(dict["success"]),
                   success.lowercased().contains("error") {
                    throw RemoteError.message(success)
                }
            }
            return json
        }
        // Respons lama format urlencoded: error=0&text=...&list[]=...
        let text = String(data: data, encoding: .utf8) ?? ""
        var rows: [[String: Any]] = []
        var scalars: [String: Any] = [:]
        for pair in text.split(separator: "&") {
            let parts = pair.split(separator: "=", maxSplits: 1)
            guard parts.count == 2 else { continue }
            let key = String(parts[0]).removingPercentEncoding ?? String(parts[0])
            let value = String(parts[1])
                .replacingOccurrences(of: "+", with: " ")
                .removingPercentEncoding ?? String(parts[1])
            if key.hasSuffix("[]") {
                rows.append(["nilai": value])
            } else {
                scalars[key] = value
            }
        }
        if let error = scalars["error"] as? String, error != "0" {
            throw RemoteError.message(
                (scalars["text"] as? String) ?? "DirectAdmin error.")
        }
        if rows.isEmpty && scalars.isEmpty {
            throw RemoteError.message(
                panelJSONError(data, code, "DirectAdmin \(command)"))
        }
        if !scalars.isEmpty { rows.insert(scalars, at: 0) }
        return rows
    }

    var panelCall: PanelCall {
        { module, function, params in
            // Modul generik: module = command CMD_API_*, function kosong
            // atau sub-aksi yang digabung ke params oleh definisi menu.
            try await call(module, params)
        }
    }

    func testConnection() async throws -> String {
        let data = try await call("CMD_API_SHOW_DOMAINS", [:])
        let rows = cpRows(data)
        return "Terhubung ke DirectAdmin \(host) sebagai \(profile.user). "
            + "Domain terbaca: \(rows.count)."
    }
}

// MARK: Plesk (REST API v2, X-API-Key)

struct PleskClient {
    let profile: HostProfile
    var host: String { panelCleanHost(profile.host) }
    var port: Int { profile.port == 22 || profile.port <= 0 ? 8443 : profile.port }

    func call(method: String, path: String,
              body: [String: Any]? = nil) async throws -> Any {
        guard !host.isEmpty, !profile.apiToken.isEmpty else {
            throw RemoteError.message(
                "Profil Plesk belum lengkap: isi host dan API key "
                + "(Plesk → Tools & Settings → API Keys).")
        }
        var cleanPath = path
        if !cleanPath.hasPrefix("/") { cleanPath = "/" + cleanPath }
        if !cleanPath.hasPrefix("/api/v2") {
            cleanPath = "/api/v2" + cleanPath
        }
        guard let url = URL(string: "https://\(host):\(port)\(cleanPath)")
        else { throw RemoteError.message("Host/path Plesk tidak valid.") }
        var req = URLRequest(url: url)
        req.httpMethod = method.uppercased()
        req.timeoutInterval = 60
        req.setValue(profile.apiToken, forHTTPHeaderField: "X-API-Key")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        if let body {
            req.setValue("application/json",
                         forHTTPHeaderField: "Content-Type")
            req.httpBody = try JSONSerialization.data(withJSONObject: body)
        }
        let (data, code) = try await panelHTTP(req)
        if code >= 400 {
            throw RemoteError.message(
                panelJSONError(data, code, "Plesk \(method) \(cleanPath)"))
        }
        if data.isEmpty { return ["hasil": "OK (HTTP \(code))"] }
        return (try? JSONSerialization.jsonObject(with: data))
            ?? ["hasil": String(data: data, encoding: .utf8) ?? ""]
    }

    var panelCall: PanelCall {
        { module, function, params in
            // module = method HTTP, function = path template {param}
            var path = function
            var rest = params
            for (key, value) in params where path.contains("{\(key)}") {
                path = path.replacingOccurrences(
                    of: "{\(key)}", with: value)
                rest.removeValue(forKey: key)
            }
            var body: [String: Any]? = nil
            if module.uppercased() != "GET" {
                if let json = rest["_json"],
                   let obj = (try? JSONSerialization.jsonObject(
                    with: Data(json.utf8))) as? [String: Any] {
                    body = obj
                } else if !rest.isEmpty {
                    body = rest
                }
            } else if !rest.isEmpty {
                let query = rest.sorted { $0.key < $1.key }.map { pair in
                    let encoded = pair.value.addingPercentEncoding(
                        withAllowedCharacters: .urlQueryAllowed)
                        ?? pair.value
                    return "\(pair.key)=\(encoded)"
                }.joined(separator: "&")
                path += (path.contains("?") ? "&" : "?") + query
            }
            return try await call(method: module, path: path, body: body)
        }
    }

    func testConnection() async throws -> String {
        let data = try await call(method: "GET", path: "/server")
        let rows = cpRows(data)
        let name = rows.first.flatMap {
            cpString($0["hostname"]) ?? cpString($0["name"])
        } ?? host
        return "Terhubung ke Plesk \(host). Server: \(name)."
    }
}

// MARK: Cloudflare (API v4, Bearer token)

struct CloudflareClient {
    let profile: HostProfile

    func call(method: String, path: String,
              body: [String: Any]? = nil) async throws -> Any {
        guard !profile.apiToken.isEmpty else {
            throw RemoteError.message(
                "Profil Cloudflare belum lengkap: isi API Token "
                + "(Cloudflare → My Profile → API Tokens).")
        }
        var cleanPath = path
        if !cleanPath.hasPrefix("/") { cleanPath = "/" + cleanPath }
        guard let url = URL(
            string: "https://api.cloudflare.com/client/v4" + cleanPath)
        else { throw RemoteError.message("Path Cloudflare tidak valid.") }
        var req = URLRequest(url: url)
        req.httpMethod = method.uppercased()
        req.timeoutInterval = 60
        req.setValue("Bearer \(profile.apiToken)",
                     forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        if let body {
            req.setValue("application/json",
                         forHTTPHeaderField: "Content-Type")
            req.httpBody = try JSONSerialization.data(withJSONObject: body)
        }
        let (data, code) = try await panelHTTP(req)
        let json = (try? JSONSerialization.jsonObject(with: data))
            as? [String: Any] ?? [:]
        let success = (json["success"] as? NSNumber)?.boolValue ?? false
        if code >= 400 || !success {
            throw RemoteError.message(
                panelJSONError(data, code,
                               "Cloudflare \(method) \(cleanPath)")
                + " — cek izin API Token untuk menu ini.")
        }
        return json["result"] ?? [:]
    }

    /// Executor modul generik: module = method, function = path
    /// template {param}. Sisa params menjadi query (GET) atau body
    /// JSON (tulis); _json = body mentah; value = {"value": ...}
    /// dengan konversi bool/angka; ttl/proxied/priority dikonversi.
    var panelCall: PanelCall {
        { module, function, params in
            var path = function
            var rest = params
            for (key, value) in params where path.contains("{\(key)}") {
                path = path.replacingOccurrences(
                    of: "{\(key)}", with: value)
                rest.removeValue(forKey: key)
            }
            let method = module.uppercased()
            if method == "GET" {
                if !rest.isEmpty {
                    let query = rest.sorted { $0.key < $1.key }
                        .map { pair in
                            let encoded = pair.value
                                .addingPercentEncoding(
                                    withAllowedCharacters:
                                        .urlQueryAllowed) ?? pair.value
                            return "\(pair.key)=\(encoded)"
                        }.joined(separator: "&")
                    path += (path.contains("?") ? "&" : "?") + query
                }
                return try await call(method: method, path: path)
            }
            var body: [String: Any]? = nil
            if let json = rest["_json"],
               let obj = (try? JSONSerialization.jsonObject(
                with: Data(json.utf8))) as? [String: Any] {
                body = obj
            } else if let value = rest["value"], rest.count == 1 {
                body = ["value": cfTypedValue(value)]
            } else if !rest.isEmpty {
                var converted: [String: Any] = [:]
                for (key, value) in rest {
                    converted[key] = cfTypedValue(value)
                }
                body = converted
            }
            return try await call(method: method, path: path, body: body)
        }
    }

    /// Account ID Cloudflare dari API (untuk endpoint R2 S3);
    /// nil bila token tidak mengizinkan membaca akun/zona.
    func accountId() async -> String? {
        if let data = try? await call(
            method: "GET", path: "/accounts?per_page=5"),
           let first = cpRows(data).first,
           let id = cpString(first["id"]) {
            return id
        }
        if let data = try? await call(
            method: "GET", path: "/zones?per_page=1"),
           let first = cpRows(data).first,
           let account = first["account"] as? [String: Any],
           let id = cpString(account["id"]) {
            return id
        }
        return nil
    }

    func testConnection() async throws -> String {
        let data = try await call(method: "GET", path: "/zones?per_page=5")
        let rows = cpRows(data)
        let names = rows.compactMap { cpString($0["name"]) }
            .joined(separator: ", ")
        return "Terhubung ke Cloudflare. Zona terbaca: \(rows.count)"
            + (names.isEmpty ? "." : " (\(names)).")
    }
}

func cfTypedValue(_ value: String) -> Any {
    if value == "true" { return true }
    if value == "false" { return false }
    if let int = Int(value) { return int }
    return value
}

// MARK: - Alat AI cpanel_action

/// Detail aman untuk kartu persetujuan: nilai password/token/pass
/// tidak ditampilkan.
func aiCPanelDetail(_ args: [String: Any]) -> String {
    let module = (args["module"] as? String) ?? "?"
    let function = (args["function"] as? String) ?? "?"
    var parts: [String] = []
    if let params = args["params"] as? [String: Any] {
        for key in params.keys.sorted() {
            let lower = key.lowercased()
            if lower.contains("pass") || lower.contains("token")
                || lower.contains("secret") {
                parts.append("\(key)=•••")
            } else if let value = cpString(params[key]) {
                parts.append("\(key)=\(String(value.prefix(120)))")
            }
        }
    }
    return "\(module)::\(function)"
        + (parts.isEmpty ? "" : " " + parts.joined(separator: " "))
}

func aiCPanelAction(profile: HostProfile?,
                    args: [String: Any]) async throws -> String {
    guard let profile, profile.type == .cpanel else {
        throw RemoteError.message(
            "Alat cPanel butuh profil cPanel sebagai server target. "
            + "Pilih profil cPanel di kolom server "
            + "(tambah dulu di Settings bila belum ada).")
    }
    let module = (args["module"] as? String) ?? ""
    let function = (args["function"] as? String) ?? ""
    guard !module.isEmpty, !function.isEmpty else {
        throw RemoteError.message(
            "cpanel_action butuh module dan function UAPI, mis. "
            + "DomainInfo/list_domains, Mysql/list_databases, "
            + "Fileman/list_files dir=public_html.")
    }
    var params: [String: String] = [:]
    if let raw = args["params"] as? [String: Any] {
        for (key, value) in raw {
            if let text = cpString(value) { params[key] = text }
        }
    }
    let data = try await CPanelClient(profile: profile)
        .call(module, function, params)
    return String(cpPretty(data).prefix(10000))
}

// MARK: - Alat AI panel lain

func aiPanelActionDetail(_ tool: String, _ args: [String: Any]) -> String {
    switch tool {
    case "cpanel_action":
        return aiCPanelDetail(args)
    case "directadmin_action":
        let command = (args["command"] as? String) ?? "?"
        return command + aiParamsDetail(args["params"])
    case "plesk_action", "cloudflare_action":
        let method = ((args["method"] as? String) ?? "GET").uppercased()
        let path = (args["path"] as? String) ?? "?"
        return "\(method) \(path)" + aiParamsDetail(args["body"])
    default:
        return ""
    }
}

func aiParamsDetail(_ raw: Any?) -> String {
    guard let params = raw as? [String: Any], !params.isEmpty else {
        return ""
    }
    let parts = params.keys.sorted().map { key -> String in
        let lower = key.lowercased()
        if lower.contains("pass") || lower.contains("token")
            || lower.contains("secret") || lower.contains("key") {
            return "\(key)=•••"
        }
        return "\(key)=\(String((cpString(params[key]) ?? "").prefix(100)))"
    }
    return " " + parts.joined(separator: " ")
}

func aiPanelAction(tool: String, profile: HostProfile?,
                   args: [String: Any]) async throws -> String {
    let expected: ProfileType
    switch tool {
    case "directadmin_action": expected = .directadmin
    case "plesk_action": expected = .plesk
    default: expected = .cloudflare
    }
    guard let profile, profile.type == expected else {
        throw RemoteError.message(
            "Alat \(tool) butuh profil \(expected.rawValue) sebagai "
            + "server target. Pilih profil itu di kolom server, atau "
            + "tambah dulu di Settings.")
    }
    let data: Any
    switch tool {
    case "directadmin_action":
        let command = (args["command"] as? String) ?? ""
        guard command.hasPrefix("CMD_") else {
            throw RemoteError.message(
                "directadmin_action butuh command CMD_API_*, mis. "
                + "CMD_API_SHOW_DOMAINS.")
        }
        var params: [String: String] = [:]
        if let raw = args["params"] as? [String: Any] {
            for (key, value) in raw {
                if let text = cpString(value) { params[key] = text }
            }
        }
        data = try await DirectAdminClient(profile: profile)
            .call(command, params)
    case "plesk_action":
        data = try await PleskClient(profile: profile).call(
            method: (args["method"] as? String) ?? "GET",
            path: (args["path"] as? String) ?? "/server",
            body: args["body"] as? [String: Any])
    default:
        data = try await CloudflareClient(profile: profile).call(
            method: (args["method"] as? String) ?? "GET",
            path: (args["path"] as? String) ?? "/zones",
            body: args["body"] as? [String: Any])
    }
    return String(cpPretty(data).prefix(10000))
}
