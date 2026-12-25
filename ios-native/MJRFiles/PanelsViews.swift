import SwiftUI
import UniformTypeIdentifiers
import UIKit
import Network
import Crypto
import Security
import Darwin

// MARK: - Panel lain satu tempat (DirectAdmin, Plesk, Cloudflare,
// FTP/FTPS, WebDAV, S3-compatible) gaya Liquid Glass yang sama.
// Kredensial memakai field HostProfile dan tersimpan di Keychain
// lewat Store; tidak dilog, tidak ditampilkan ulang. Menu yang API
// panel/hosting tidak sediakan menampilkan error asli API.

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

func directAdminModules(domain: String) -> [CPModule] {
    func sec(_ title: String, _ command: String,
             params: [String: String] = [:],
             paramField: CPField? = nil,
             actions: [CPAction] = [],
             rowActions: [CPRowAction] = []) -> CPSection {
        CPSection(title: title, listModule: command, listFunction: "",
                  listParams: params, paramField: paramField,
                  actions: actions, rowActions: rowActions)
    }
    func act(_ title: String, _ command: String,
             _ fields: [CPField] = [],
             fixed: [String: String] = [:]) -> CPAction {
        CPAction(title: title, module: command, function: "",
                 fields: fields, fixed: fixed)
    }
    return [
        CPModule(id: "da-domain", title: "Domain", icon: "globe",
                 color: .teal, sections: [
            sec("Domain", "CMD_API_SHOW_DOMAINS",
                actions: [act("Tambah Domain", "CMD_API_DOMAIN", [
                    cpField("action", "Aksi", "create"),
                    cpField("domain", "Domain baru"),
                    cpField("php", "PHP 1/0", "1"),
                    cpField("ssl", "SSL 1/0", "1")])],
                rowActions: [CPRowAction(
                    title: "Hapus Domain", module: "CMD_API_DOMAIN",
                    function: "",
                    paramMap: ["action": "=delete", "domain": "nilai"],
                    destructive: true)]),
            sec("Subdomain", "CMD_API_SUBDOMAINS",
                paramField: cpField("domain", "Domain", domain),
                actions: [act("Buat Subdomain", "CMD_API_SUBDOMAINS", [
                    cpField("domain", "Domain", domain),
                    cpField("action", "Aksi", "create"),
                    cpField("subdomain", "Nama subdomain", "api")])],
                rowActions: [CPRowAction(
                    title: "Hapus Subdomain", module: "CMD_API_SUBDOMAINS",
                    function: "",
                    paramMap: ["domain": "=\(domain)",
                               "action": "=delete", "select0": "nilai"],
                    destructive: true)]),
            sec("Domain Pointer / Alias", "CMD_API_DOMAIN_POINTER",
                paramField: cpField("domain", "Domain", domain),
                actions: [act("Tambah Pointer", "CMD_API_DOMAIN_POINTER", [
                    cpField("domain", "Domain", domain),
                    cpField("action", "Aksi", "add"),
                    cpField("from", "Domain pointer")])]),
            sec("DNS", "CMD_API_DNS_CONTROL",
                paramField: cpField("domain", "Domain", domain),
                actions: [act("Tambah Record DNS", "CMD_API_DNS_CONTROL", [
                    cpField("domain", "Domain", domain),
                    cpField("action", "Aksi", "add"),
                    cpField("type", "Tipe", "A"),
                    cpField("name", "Nama", "www"),
                    cpField("value", "Nilai")])]),
        ]),
        CPModule(id: "da-db", title: "Database", icon: "cylinder.split.1x2",
                 color: .purple, sections: [
            sec("Database MySQL", "CMD_API_DATABASES",
                actions: [act("Buat Database", "CMD_API_DATABASES", [
                    cpField("action", "Aksi", "create"),
                    cpField("name", "Nama database"),
                    cpField("user", "User database"),
                    cpField("passwd", "Password", secure: true),
                    cpField("passwd2", "Ulangi password", secure: true)])],
                rowActions: [CPRowAction(
                    title: "Hapus Database", module: "CMD_API_DATABASES",
                    function: "",
                    paramMap: ["action": "=delete", "select0": "nilai"],
                    destructive: true)]),
        ]),
        CPModule(id: "da-email", title: "Email", icon: "envelope",
                 color: .orange, sections: [
            sec("Akun Email", "CMD_API_EMAIL_POP",
                params: ["action": "list"],
                paramField: cpField("domain", "Domain", domain),
                actions: [
                    act("Buat Akun Email", "CMD_API_EMAIL_POP", [
                        cpField("domain", "Domain", domain),
                        cpField("action", "Aksi", "create"),
                        cpField("user", "Nama user email"),
                        cpField("passwd", "Password", secure: true),
                        cpField("quota", "Kuota MB (0=tak terbatas)", "0")]),
                    act("Ganti Password", "CMD_API_EMAIL_POP", [
                        cpField("domain", "Domain", domain),
                        cpField("action", "Aksi", "modify"),
                        cpField("user", "Nama user email"),
                        cpField("passwd", "Password baru", secure: true)]),
                ],
                rowActions: [CPRowAction(
                    title: "Hapus Akun", module: "CMD_API_EMAIL_POP",
                    function: "",
                    paramMap: ["domain": "=\(domain)",
                               "action": "=delete", "user": "nilai"],
                    destructive: true)]),
            sec("Forwarder", "CMD_API_EMAIL_FORWARDERS",
                paramField: cpField("domain", "Domain", domain),
                actions: [act("Buat Forwarder",
                              "CMD_API_EMAIL_FORWARDERS", [
                    cpField("domain", "Domain", domain),
                    cpField("action", "Aksi", "create"),
                    cpField("user", "Dari user"),
                    cpField("email", "Ke alamat tujuan")])]),
            sec("Autoresponder", "CMD_API_EMAIL_AUTORESPONDER",
                paramField: cpField("domain", "Domain", domain),
                actions: [act("Buat Autoresponder",
                              "CMD_API_EMAIL_AUTORESPONDER", [
                    cpField("domain", "Domain", domain),
                    cpField("action", "Aksi", "create"),
                    cpField("user", "User email"),
                    cpField("subject", "Subjek"),
                    cpField("message", "Isi balasan")])]),
        ]),
        CPModule(id: "da-system", title: "Sistem & Kuota",
                 icon: "gauge.with.dots.needle.50percent", color: .blue,
                 sections: [
            sec("Pemakaian / Kuota", "CMD_API_SHOW_USER_USAGE"),
            sec("Cron Job", "CMD_API_CRON_JOBS",
                actions: [act("Tambah Cron", "CMD_API_CRON_JOBS", [
                    cpField("action", "Aksi", "create"),
                    cpField("minute", "Menit", "0"),
                    cpField("hour", "Jam", "*"),
                    cpField("dayofmonth", "Tanggal", "*"),
                    cpField("month", "Bulan", "*"),
                    cpField("dayofweek", "Hari", "*"),
                    cpField("command", "Perintah")])],
                rowActions: [CPRowAction(
                    title: "Hapus Cron", module: "CMD_API_CRON_JOBS",
                    function: "",
                    paramMap: ["action": "=delete", "select0": "id"],
                    destructive: true)]),
            sec("SSL", "CMD_API_SSL",
                paramField: cpField("domain", "Domain", domain),
                actions: [act("Minta Sertifikat Let's Encrypt",
                              "CMD_API_SSL", [
                    cpField("domain", "Domain", domain),
                    cpField("action", "Aksi", "save"),
                    cpField("type", "Tipe", "create"),
                    cpField("request", "Request", "letsencrypt"),
                    cpField("name", "Nama domain", domain),
                    cpField("keysize", "Ukuran key", "4096"),
                    cpField("encryption", "Enkripsi", "sha256")])]),
            sec("Backup", "CMD_API_SITE_BACKUP",
                actions: [act("Buat Backup", "CMD_API_SITE_BACKUP", [
                    cpField("action", "Aksi", "backup"),
                    cpField("type", "Tipe", "full")])]),
            sec("FTP", "CMD_API_FTP",
                actions: [act("Buat Akun FTP", "CMD_API_FTP", [
                    cpField("action", "Aksi", "create"),
                    cpField("user", "Username FTP"),
                    cpField("passwd", "Password", secure: true),
                    cpField("type", "Tipe", "domain"),
                    cpField("domain", "Domain", domain)])],
                rowActions: [CPRowAction(
                    title: "Hapus Akun FTP", module: "CMD_API_FTP",
                    function: "",
                    paramMap: ["action": "=delete", "select0": "nilai"],
                    destructive: true)]),
            sec("File Manager (API)", "CMD_API_FILE_MANAGER",
                params: ["action": "list", "path": "/domains"]),
        ]),
    ]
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

func pleskModules() -> [CPModule] {
    func sec(_ title: String, _ path: String,
             paramField: CPField? = nil,
             actions: [CPAction] = [],
             rowActions: [CPRowAction] = []) -> CPSection {
        CPSection(title: title, listModule: "GET", listFunction: path,
                  paramField: paramField, actions: actions,
                  rowActions: rowActions)
    }
    func act(_ title: String, _ method: String, _ path: String,
             _ fields: [CPField]) -> CPAction {
        CPAction(title: title, module: method, function: path,
                 fields: fields)
    }
    return [
        CPModule(id: "plesk-domain", title: "Domain & Hosting",
                 icon: "globe", color: .teal, sections: [
            sec("Domain", "/domains",
                actions: [act("Buat Domain", "POST", "/domains", [
                    cpField("_json", "Body JSON",
                            "{\"name\":\"contoh.com\",\"hosting_type\":"
                            + "\"virtual\",\"hosting_settings\":{}}")])],
                rowActions: [CPRowAction(
                    title: "Hapus Domain", module: "DELETE",
                    function: "/domains/{id}", paramMap: ["id": "id"],
                    destructive: true)]),
            sec("Server", "/server"),
            sec("Klien / Customer", "/clients"),
            sec("Service Plan", "/service-plans"),
        ]),
        CPModule(id: "plesk-db", title: "Database",
                 icon: "cylinder.split.1x2", color: .purple, sections: [
            sec("Database per Domain", "/domains/{domain_id}/databases",
                paramField: cpField("domain_id", "ID domain", "1"),
                actions: [act("Buat Database", "POST",
                              "/domains/{domain_id}/databases", [
                    cpField("domain_id", "ID domain", "1"),
                    cpField("_json", "Body JSON",
                            "{\"name\":\"db_baru\",\"type\":\"mysql\"}")])]),
            sec("Server Database", "/dbservers"),
        ]),
        CPModule(id: "plesk-mail", title: "Email", icon: "envelope",
                 color: .orange, sections: [
            sec("Akun Email per Domain", "/domains/{domain_id}/mail",
                paramField: cpField("domain_id", "ID domain", "1"),
                actions: [act("Buat Akun Email", "POST",
                              "/domains/{domain_id}/mail", [
                    cpField("domain_id", "ID domain", "1"),
                    cpField("_json", "Body JSON",
                            "{\"name\":\"nama\",\"password\":\"ganti\","
                            + "\"quota\":-1}")])]),
        ]),
        CPModule(id: "plesk-file", title: "File & Ekstensi",
                 icon: "folder", color: .blue, sections: [
            sec("File Domain (API)", "/domains/{domain_id}/files",
                paramField: cpField("domain_id", "ID domain", "1")),
            sec("Ekstensi Terpasang", "/extensions"),
            sec("Sertifikat SSL", "/certificates"),
        ]),
    ]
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

func cloudflareModules() -> [CPModule] {
    func sec(_ title: String, _ path: String,
             paramField: CPField? = nil,
             params: [String: String] = [:],
             actions: [CPAction] = [],
             rowActions: [CPRowAction] = []) -> CPSection {
        CPSection(title: title, listModule: "GET", listFunction: path,
                  listParams: params, paramField: paramField,
                  actions: actions, rowActions: rowActions)
    }
    func act(_ title: String, _ method: String, _ path: String,
             _ fields: [CPField] = []) -> CPAction {
        CPAction(title: title, module: method, function: path,
                 fields: fields)
    }
    let zone = cpField("zone_id", "Zone ID (dari daftar Zona)")
    let account = cpField("account_id", "Account ID")
    func setting(_ title: String, _ name: String,
                 _ valueHint: String) -> CPAction {
        act(title, "PATCH", "/zones/{zone_id}/settings/\(name)",
            [zone, cpField("value", "Nilai", valueHint)])
    }
    return [
        CPModule(id: "cf-zona", title: "Zona & Domain", icon: "globe",
                 color: .orange, sections: [
            sec("Zona (status + plan)", "/zones",
                params: ["per_page": "50"],
                rowActions: [
                    CPRowAction(
                        title: "Purge Cache Semua", module: "POST",
                        function: "/zones/{id}/purge_cache",
                        paramMap: ["id": "id",
                                   "_json": "={\"purge_everything\":true}"]),
                    CPRowAction(
                        title: "Development Mode ON", module: "PATCH",
                        function: "/zones/{id}/settings/development_mode",
                        paramMap: ["id": "id", "value": "=on"]),
                    CPRowAction(
                        title: "Development Mode OFF", module: "PATCH",
                        function: "/zones/{id}/settings/development_mode",
                        paramMap: ["id": "id", "value": "=off"]),
                    CPRowAction(
                        title: "Under Attack Mode ON", module: "PATCH",
                        function: "/zones/{id}/settings/security_level",
                        paramMap: ["id": "id", "value": "=under_attack"]),
                    CPRowAction(
                        title: "Security Level Medium", module: "PATCH",
                        function: "/zones/{id}/settings/security_level",
                        paramMap: ["id": "id", "value": "=medium"]),
                ]),
            sec("Registrar Domain", "/accounts/{account_id}/registrar/domains",
                paramField: account),
            sec("Analytics Zona (24 jam)", "/zones/{zone_id}/analytics/dashboard",
                paramField: zone, params: ["since": "-1440"]),
        ]),
        CPModule(id: "cf-dns", title: "DNS Records",
                 icon: "list.bullet.rectangle", color: .indigo, sections: [
            sec("DNS Record", "/zones/{zone_id}/dns_records",
                paramField: zone, params: ["per_page": "100"],
                actions: [
                    act("Tambah Record", "POST",
                        "/zones/{zone_id}/dns_records", [
                            zone,
                            cpField("type", "Tipe",
                                    "A/AAAA/CNAME/MX/TXT/NS/SRV/CAA"),
                            cpField("name", "Nama", "www"),
                            cpField("content", "Isi / tujuan"),
                            cpField("ttl", "TTL (1=auto)", "1"),
                            cpField("proxied", "Proxy true/false",
                                    "true"),
                            cpField("priority", "Priority (MX/SRV)",
                                    "10")]),
                    act("Ubah Record", "PUT",
                        "/zones/{zone_id}/dns_records/{record_id}", [
                            zone,
                            cpField("record_id", "Record ID"),
                            cpField("type", "Tipe", "A"),
                            cpField("name", "Nama"),
                            cpField("content", "Isi / tujuan"),
                            cpField("ttl", "TTL (1=auto)", "1"),
                            cpField("proxied", "Proxy true/false",
                                    "true")]),
                ],
                rowActions: [CPRowAction(
                    title: "Hapus Record", module: "DELETE",
                    function: "/zones/{zone_id}/dns_records/{id}",
                    paramMap: ["zone_id": "zone_id", "id": "id"],
                    destructive: true)]),
        ]),
        CPModule(id: "cf-cache", title: "Cache & Mode",
                 icon: "bolt", color: .yellow, sections: [
            sec("Pengaturan Zona", "/zones/{zone_id}/settings",
                paramField: zone,
                actions: [
                    act("Purge Cache Semua", "POST",
                        "/zones/{zone_id}/purge_cache",
                        [zone, cpField("_json", "Body JSON",
                                       "{\"purge_everything\":true}")]),
                    act("Purge Cache URL", "POST",
                        "/zones/{zone_id}/purge_cache",
                        [zone, cpField("_json", "Body JSON",
                                       "{\"files\":[\"https://contoh.com/"
                                       + "file.css\"]}")]),
                    setting("Development Mode", "development_mode", "on/off"),
                    setting("Under Attack / Security Level",
                            "security_level",
                            "under_attack/high/medium/low/essentially_off"),
                    setting("Cache Level", "cache_level",
                            "aggressive/basic/simplified"),
                    setting("Browser Cache TTL (detik)",
                            "browser_cache_ttl", "14400"),
                    setting("Always Online", "always_online", "on/off"),
                ]),
        ]),
        CPModule(id: "cf-ssl", title: "SSL / TLS", icon: "lock.shield",
                 color: .green, sections: [
            sec("Pengaturan SSL", "/zones/{zone_id}/settings/ssl",
                paramField: zone,
                actions: [
                    setting("Mode SSL", "ssl",
                            "off/flexible/full/strict"),
                    setting("Always Use HTTPS", "always_use_https",
                            "on/off"),
                    setting("Minimum TLS Version", "min_tls_version",
                            "1.0/1.1/1.2/1.3"),
                    setting("TLS 1.3", "tls_1_3", "on/off/zrt"),
                    setting("Automatic HTTPS Rewrites",
                            "automatic_https_rewrites", "on/off"),
                    act("HSTS (security_header)", "PATCH",
                        "/zones/{zone_id}/settings/security_header",
                        [zone, cpField("_json", "Body JSON",
                                       "{\"value\":{\"strict_transport_"
                                       + "security\":{\"enabled\":true,"
                                       + "\"max_age\":31536000,"
                                       + "\"include_subdomains\":true,"
                                       + "\"preload\":false,"
                                       + "\"nosniff\":true}}}")]),
                ]),
            sec("Sertifikat Edge", "/zones/{zone_id}/ssl/certificate_packs",
                paramField: zone),
        ]),
        CPModule(id: "cf-speed", title: "Speed",
                 icon: "speedometer", color: .cyan, sections: [
            sec("Pengaturan Speed", "/zones/{zone_id}/settings/brotli",
                paramField: zone,
                actions: [
                    setting("Brotli", "brotli", "on/off"),
                    act("Auto Minify", "PATCH",
                        "/zones/{zone_id}/settings/minify",
                        [zone, cpField("_json", "Body JSON",
                                       "{\"value\":{\"css\":true,"
                                       + "\"html\":true,\"js\":true}}")]),
                    setting("HTTP/2", "http2", "on/off"),
                    setting("HTTP/3", "http3", "on/off"),
                    setting("WebSockets", "websockets", "on/off"),
                    setting("Rocket Loader", "rocket_loader", "on/off"),
                    setting("Polish (gambar)", "polish",
                            "off/lossless/lossy"),
                    setting("Early Hints", "early_hints", "on/off"),
                ]),
        ]),
        CPModule(id: "cf-rules", title: "Rules & Firewall",
                 icon: "shield", color: .red, sections: [
            sec("Page Rules", "/zones/{zone_id}/pagerules",
                paramField: zone,
                actions: [act("Buat Page Rule", "POST",
                              "/zones/{zone_id}/pagerules", [
                    zone,
                    cpField("_json", "Body JSON",
                            "{\"targets\":[{\"target\":\"url\","
                            + "\"constraint\":{\"operator\":\"matches\","
                            + "\"value\":\"*contoh.com/lama*\"}}],"
                            + "\"actions\":[{\"id\":\"forwarding_url\","
                            + "\"value\":{\"url\":\"https://contoh.com/"
                            + "baru\",\"status_code\":301}}],"
                            + "\"priority\":1,\"status\":\"active\"}")])],
                rowActions: [CPRowAction(
                    title: "Hapus Page Rule", module: "DELETE",
                    function: "/zones/{zone_id}/pagerules/{id}",
                    paramMap: ["zone_id": "zone_id", "id": "id"],
                    destructive: true)]),
            sec("Redirect Rules (ruleset)",
                "/zones/{zone_id}/rulesets/phases/"
                + "http_request_dynamic_redirect/entrypoint",
                paramField: zone,
                actions: [act("Tulis Redirect Ruleset", "PUT",
                              "/zones/{zone_id}/rulesets/phases/"
                              + "http_request_dynamic_redirect/entrypoint",
                              [zone, cpField("_json", "Body JSON ruleset",
                                             "{\"rules\":[]}")])]),
            sec("WAF Custom Rules (ruleset)",
                "/zones/{zone_id}/rulesets/phases/"
                + "http_request_firewall_custom/entrypoint",
                paramField: zone,
                actions: [act("Tulis WAF Custom Ruleset", "PUT",
                              "/zones/{zone_id}/rulesets/phases/"
                              + "http_request_firewall_custom/entrypoint",
                              [zone, cpField("_json", "Body JSON ruleset",
                                             "{\"rules\":[]}")])]),
            sec("Rate Limiting (ruleset)",
                "/zones/{zone_id}/rulesets/phases/"
                + "http_ratelimit/entrypoint",
                paramField: zone,
                actions: [act("Tulis Rate Limit Ruleset", "PUT",
                              "/zones/{zone_id}/rulesets/phases/"
                              + "http_ratelimit/entrypoint",
                              [zone, cpField("_json", "Body JSON ruleset",
                                             "{\"rules\":[]}")])]),
            sec("IP Access Rules",
                "/zones/{zone_id}/firewall/access_rules/rules",
                paramField: zone, params: ["per_page": "100"],
                actions: [act("Tambah IP Access Rule", "POST",
                              "/zones/{zone_id}/firewall/access_rules/rules",
                              [zone,
                               cpField("mode", "Mode",
                                       "block/whitelist/challenge"),
                               cpField("_json", "Body JSON (kosongkan "
                                       + "mode bila pakai ini)",
                                       "{\"mode\":\"block\","
                                       + "\"configuration\":{\"target\":"
                                       + "\"ip\",\"value\":\"1.2.3.4\"},"
                                       + "\"notes\":\"dari MJR Files\"}")])],
                rowActions: [CPRowAction(
                    title: "Hapus IP Access Rule", module: "DELETE",
                    function: "/zones/{zone_id}/firewall/access_rules"
                        + "/rules/{id}",
                    paramMap: ["zone_id": "zone_id", "id": "id"],
                    destructive: true)]),
        ]),
        CPModule(id: "cf-email", title: "Email Routing",
                 icon: "envelope", color: .orange, sections: [
            sec("Status Email Routing", "/zones/{zone_id}/email/routing",
                paramField: zone,
                actions: [
                    act("Aktifkan Email Routing", "POST",
                        "/zones/{zone_id}/email/routing/enable", [zone]),
                    act("Nonaktifkan Email Routing", "POST",
                        "/zones/{zone_id}/email/routing/disable", [zone]),
                ]),
            sec("Alamat Tujuan",
                "/accounts/{account_id}/email/routing/addresses",
                paramField: account,
                actions: [act("Tambah Alamat Tujuan", "POST",
                              "/accounts/{account_id}/email/routing"
                              + "/addresses",
                              [account, cpField("email", "Alamat email")])],
                rowActions: [CPRowAction(
                    title: "Hapus Alamat", module: "DELETE",
                    function: "/accounts/{account_id}/email/routing"
                        + "/addresses/{id}",
                    paramMap: ["account_id": "account_id", "id": "id"],
                    destructive: true)]),
            sec("Rule Email Routing",
                "/zones/{zone_id}/email/routing/rules",
                paramField: zone,
                actions: [act("Buat Rule", "POST",
                              "/zones/{zone_id}/email/routing/rules",
                              [zone, cpField("_json", "Body JSON",
                                             "{\"name\":\"rule\","
                                             + "\"enabled\":true,"
                                             + "\"matchers\":[{\"type\":"
                                             + "\"literal\",\"field\":\"to\","
                                             + "\"value\":\"info@contoh.com\"}],"
                                             + "\"actions\":[{\"type\":"
                                             + "\"forward\",\"value\":"
                                             + "[\"tujuan@gmail.com\"]}]}")])],
                rowActions: [CPRowAction(
                    title: "Hapus Rule", module: "DELETE",
                    function: "/zones/{zone_id}/email/routing/rules/{id}",
                    paramMap: ["zone_id": "zone_id", "id": "id"],
                    destructive: true)]),
        ]),
        CPModule(id: "cf-workers", title: "Workers, R2, KV",
                 icon: "square.grid.2x2", color: .purple, sections: [
            sec("Workers Scripts",
                "/accounts/{account_id}/workers/scripts",
                paramField: account,
                rowActions: [CPRowAction(
                    title: "Hapus Script", module: "DELETE",
                    function: "/accounts/{account_id}/workers/scripts/{id}",
                    paramMap: ["account_id": "account_id", "id": "id"],
                    destructive: true)]),
            sec("Workers Routes", "/zones/{zone_id}/workers/routes",
                paramField: zone,
                actions: [act("Buat Route", "POST",
                              "/zones/{zone_id}/workers/routes",
                              [zone,
                               cpField("pattern", "Pattern",
                                       "contoh.com/api/*"),
                               cpField("script", "Nama script")])],
                rowActions: [CPRowAction(
                    title: "Hapus Route", module: "DELETE",
                    function: "/zones/{zone_id}/workers/routes/{id}",
                    paramMap: ["zone_id": "zone_id", "id": "id"],
                    destructive: true)]),
            sec("R2 Buckets", "/accounts/{account_id}/r2/buckets",
                paramField: account,
                actions: [act("Buat Bucket R2", "POST",
                              "/accounts/{account_id}/r2/buckets",
                              [account, cpField("name", "Nama bucket")])],
                rowActions: [CPRowAction(
                    title: "Hapus Bucket", module: "DELETE",
                    function: "/accounts/{account_id}/r2/buckets/{name}",
                    paramMap: ["account_id": "account_id", "name": "name"],
                    destructive: true)]),
            sec("KV Namespaces",
                "/accounts/{account_id}/storage/kv/namespaces",
                paramField: account,
                actions: [act("Buat Namespace KV", "POST",
                              "/accounts/{account_id}/storage/kv/namespaces",
                              [account, cpField("title", "Judul")])],
                rowActions: [CPRowAction(
                    title: "Hapus Namespace", module: "DELETE",
                    function: "/accounts/{account_id}/storage/kv"
                        + "/namespaces/{id}",
                    paramMap: ["account_id": "account_id", "id": "id"],
                    destructive: true)]),
        ]),
    ]
}

// MARK: - Dashboard panel generik (Liquid Glass)

struct PanelDashboardView: View {
    @EnvironmentObject var store: Store
    let profile: HostProfile
    @State var status: String?
    @State var error: String?
    @State var showR2 = false
    @State var r2Busy = false
    @State var r2AccountId = ""
    @State var openS3: HostProfile?
    @State var creatingS3: HostProfile?

    var r2Endpoint: String {
        r2AccountId.isEmpty ? ""
            : "https://\(r2AccountId).r2.cloudflarestorage.com"
    }
    var s3Profiles: [HostProfile] {
        store.profiles.filter { $0.type == .s3 }.sorted {
            let a = !r2AccountId.isEmpty
                && $0.host.contains(r2AccountId)
            let b = !r2AccountId.isEmpty
                && $1.host.contains(r2AccountId)
            return a && !b
        }
    }

    var config: (title: String, icon: String, color: Color,
                 modules: [CPModule], call: PanelCall,
                 test: () async throws -> String) {
        switch profile.type {
        case .directadmin:
            let client = DirectAdminClient(profile: profile)
            let spec = mjrProfileIconSpec(.directadmin)
            return ("DirectAdmin", spec.symbol, spec.accent,
                    directAdminModules(domain: client.host),
                    client.panelCall, { try await client.testConnection() })
        case .plesk:
            let client = PleskClient(profile: profile)
            let spec = mjrProfileIconSpec(.plesk)
            return ("Plesk", spec.symbol, spec.accent, pleskModules(),
                    client.panelCall, { try await client.testConnection() })
        case .cloudflare:
            let client = CloudflareClient(profile: profile)
            let spec = mjrProfileIconSpec(.cloudflare)
            return ("Cloudflare", spec.symbol, spec.accent,
                    cloudflareModules(), client.panelCall,
                    { try await client.testConnection() })
        default:
            return (profile.name, "server.rack", .gray, [],
                    { _, _, _ in [:] }, { "OK" })
        }
    }

    var body: some View {
        let cfg = config
        ZStack {
            CPBackground()
            ScrollView {
                VStack(spacing: 16) {
                    HStack(spacing: 12) {
                        MJRIconTile(systemName: cfg.icon,
                                    accent: cfg.color, size: 52)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(cfg.title).font(.headline)
                            Text(profile.detail)
                                .font(.subheadline.monospaced())
                                .foregroundStyle(.secondary).lineLimit(1)
                            if let status {
                                Text(status).font(.caption)
                                    .foregroundStyle(.green)
                            }
                            if let error {
                                Text(error).font(.caption)
                                    .foregroundStyle(.red)
                            }
                        }
                        Spacer()
                    }
                    .padding(16)
                    .cpGlass()
                    if profile.type == .cloudflare {
                        VStack(alignment: .leading, spacing: 8) {
                            Label("Objek R2",
                                  systemImage: "cylinder")
                                .font(.headline)
                            Text("Objek R2 dibuka lewat profil S3 "
                                 + "(endpoint R2 + access key R2). "
                                 + "Menu yang izin tokennya kurang "
                                 + "menampilkan error Cloudflare "
                                 + "asli.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Button {
                                r2Busy = true
                                Task {
                                    r2AccountId = await
                                        CloudflareClient(
                                            profile: profile)
                                        .accountId() ?? ""
                                    r2Busy = false
                                    showR2 = true
                                }
                            } label: {
                                Label(r2Busy
                                        ? "Mengambil account ID…"
                                        : "Buka lewat profil S3",
                                      systemImage: "cylinder")
                            }
                            .buttonStyle(.borderedProminent)
                            .disabled(r2Busy)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(16)
                        .cpGlass()
                    }
                    LazyVGrid(columns: [GridItem(.flexible()),
                                        GridItem(.flexible()),
                                        GridItem(.flexible())],
                              spacing: 12) {
                        ForEach(cfg.modules) { module in
                            NavigationLink {
                                CPanelModuleView(module: module,
                                                 call: cfg.call)
                            } label: {
                                VStack(spacing: 8) {
                                    MJRIconTile(
                                        systemName: module.icon,
                                        accent: module.color,
                                        size: 46)
                                    Text(module.title)
                                        .font(.caption.bold())
                                        .multilineTextAlignment(.center)
                                        .foregroundStyle(.primary)
                                        .lineLimit(2)
                                        .frame(minHeight: 30)
                                }
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 14)
                                .padding(.horizontal, 6)
                                .cpGlass(radius: 18)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .padding(16)
            }
        }
        .navigationTitle(profile.name)
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
        .refreshable { await load() }
        .sheet(isPresented: $showR2) {
            NavigationStack {
                List {
                    Section {
                        Text(r2Endpoint.isEmpty
                            ? "Account ID tidak terbaca dari token "
                                + "ini. Buat profil S3 dan isi "
                                + "endpoint https://<account-id>"
                                + ".r2.cloudflarestorage.com + "
                                + "access key R2 sendiri di editor."
                            : "Endpoint R2: \(r2Endpoint) "
                                + "(region auto). Pilih profil S3 "
                                + "tersimpan atau buat baru; Access "
                                + "Key ID + Secret R2 diisi sendiri "
                                + "di editor, tidak diminta di chat.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    ForEach(s3Profiles) { target in
                        Button {
                            showR2 = false
                            openS3 = target
                        } label: {
                            MJRMenuRow(
                                systemName: "cylinder",
                                accent: MJRAccent.cyan,
                                title: target.name,
                                subtitle: target.host)
                        }
                    }
                    Button {
                        var draft = HostProfile(
                            name: "R2 Cloudflare", type: .s3)
                        draft.host = r2Endpoint
                        draft.apiBase = "auto"
                        draft.user = ""
                        draft.path = ""
                        showR2 = false
                        creatingS3 = draft
                    } label: {
                        Label("Buat profil S3 R2…",
                              systemImage: "plus.circle")
                    }
                }
                .navigationTitle("Objek R2 lewat S3")
                .navigationBarTitleDisplayMode(.inline)
            }
        }
        .navigationDestination(item: $openS3) { target in
            RemoteBrowserView(profile: target)
        }
        .sheet(item: $creatingS3) { draft in
            ProfileEditor(profile: draft)
        }
    }

    func load() async {
        do {
            status = try await config.test()
            error = nil
        } catch {
            status = nil
            self.error = error.localizedDescription
        }
    }
}

// MARK: - Browser file generik (FTP / WebDAV / S3)

struct PanelEntry: Identifiable {
    let name: String
    let isDir: Bool
    var size: Int64 = 0
    var isSymlink: Bool = false
    var id: String { name }
}

struct RemoteBackend {
    var list: (String) async throws -> [PanelEntry]
    var download: (String) async throws -> Data
    var upload: (String, Data) async throws -> Void
    var delete: (String, Bool) async throws -> Void
    var mkdir: (String) async throws -> Void
    var rename: (String, String) async throws -> Void
}

func joinPanelPath(_ base: String, _ name: String) -> String {
    if base.isEmpty || base == "/" { return name }
    return base.hasSuffix("/") ? base + name : base + "/" + name
}

struct RemoteBrowserView: View {
    @EnvironmentObject var store: Store
    @State var profile: HostProfile
    var backend: RemoteBackend { panelBackend(profile) }
    @State var tofuPrompt: FtpCertTofuError?
    @State var path: String
    @State var entries: [PanelEntry] = []
    @State var loading = true
    @State var error: String?
    @State var message: String?
    @State var showUpload = false
    @State var promptKind: String?
    @State var newName = ""
    @State var editing: PanelEntry?
    @State var editText = ""

    init(profile: HostProfile, initialPath: String? = nil) {
        _profile = State(initialValue: profile)
        _path = State(initialValue: initialPath ?? (
            profile.type == .s3
                ? profile.path.trimmingCharacters(
                    in: CharacterSet(charactersIn: "/"))
                : (profile.path == "/" ? "" : profile.path)))
    }

    var title: String {
        switch profile.type {
        case .ftp: return profile.ftpModeLabel
        case .webdav: return "WebDAV"
        case .s3: return "S3"
        default: return profile.name
        }
    }

    func tofuMessageText(_ prompt: FtpCertTofuError) -> String {
        var text: String = prompt.reason
        text += "\n\nSubjek: " + prompt.subject
        text += "\nSHA-256:\n" + prompt.fingerprint
        text += "\n\nPercaya sertifikat ini dan simpan "
        text += "pin-nya di profile \(profile.name)?"
        return text
    }

    var body: some View {
        ZStack {
            CPBackground()
            VStack(spacing: 12) {
                HStack(spacing: 8) {
                    Button {
                        path = parentDirPath(of: "/" + path)
                            .trimmingCharacters(
                                in: CharacterSet(charactersIn: "/"))
                        Task { await load() }
                    } label: { Image(systemName: "chevron.up") }
                    .disabled(path.isEmpty)
                    MJRPlainIcon(systemName: "folder", accent: MJRAccent.orange, size: 18)
                    Text(path.isEmpty ? "/" : path)
                        .font(.subheadline.monospaced()).lineLimit(1)
                    Spacer()
                    Button { Task { await load() } } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                }
                .padding(.horizontal, 14).padding(.vertical, 10)
                .cpGlass(radius: 16)
                .padding(.horizontal, 16)
                if loading {
                    ProgressView("Memuat…")
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if let error {
                    MJREmptyState(
                        title: "Tidak bisa membuka",
                        systemName: "folder",
                        accent: MJRAccent.red,
                        message: error)
                        .frame(maxWidth: .infinity,
                               maxHeight: .infinity)
                } else {
                    ScrollView {
                        LazyVStack(spacing: 8) {
                            ForEach(entries) { entry in row(entry) }
                            if entries.isEmpty {
                                MJREmptyState(
                                    title: "Folder kosong",
                                    systemName: "folder",
                                    accent: MJRAccent.orange,
                                    message: "Upload file atau buat "
                                        + "folder baru dari menu di "
                                        + "kanan atas.")
                            }
                        }
                        .padding(.horizontal, 16)
                    }
                    HStack {
                        Text("\(entries.count) item")
                            .font(.caption).foregroundStyle(.secondary)
                        Spacer()
                        Button("Upload") { showUpload = true }
                            .font(.caption.bold())
                    }
                    .padding(.horizontal, 14).padding(.vertical, 10)
                    .cpGlass(radius: 16)
                    .padding(.horizontal, 16)
                }
                if let message {
                    Text(message).font(.caption)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 16).lineLimit(3)
                }
            }
            .padding(.vertical, 12)
        }
        .navigationTitle("\(title) · \(profile.name)")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button { showUpload = true } label: {
                    Image(systemName: "arrow.up.doc")
                }
                Menu {
                    Button { promptKind = "folder" } label: {
                        Label("Folder Baru",
                              systemImage: "folder.badge.plus")
                    }
                    Button { promptKind = "file" } label: {
                        Label("File Baru",
                              systemImage: "doc.badge.plus")
                    }
                    Button { Task { await load() } } label: {
                        Label("Muat Ulang",
                              systemImage: "arrow.clockwise")
                    }
                } label: { Image(systemName: "ellipsis.circle") }
            }
        }
        .task { await load() }
        .alert(
            tofuPrompt?.pinMismatch == true
                ? "Sertifikat FTPS berubah"
                : "Sertifikat FTPS tidak terpercaya",
            isPresented: Binding(
                get: { tofuPrompt != nil },
                set: { if !$0 { tofuPrompt = nil } })
        ) {
            Button("Batal", role: .cancel) { tofuPrompt = nil }
            Button("Percaya & simpan pin") {
                if let prompt = tofuPrompt {
                    profile.ftpCertPin = prompt.fingerprint
                    store.upsert(profile)
                }
                tofuPrompt = nil
                Task { await load() }
            }
        } message: {
            if let prompt = tofuPrompt {
                Text(tofuMessageText(prompt))
            }
        }
        .fileImporter(isPresented: $showUpload,
                      allowedContentTypes: [.item],
                      allowsMultipleSelection: true) { result in
            if case .success(let urls) = result {
                Task { await upload(urls) }
            }
        }
        .alert(promptKind == "folder" ? "Folder Baru"
               : promptKind == "file" ? "File Baru" : "Ganti Nama",
               isPresented: Binding(
                get: { promptKind != nil },
                set: { if !$0 { promptKind = nil } })) {
            TextField("nama", text: $newName)
                .textInputAutocapitalization(.never)
            Button("Batal", role: .cancel) { promptKind = nil }
            Button("OK") { Task { await runPrompt() } }
        }
        .sheet(item: $editing) { entry in
            NavigationStack {
                TextEditor(text: $editText)
                    .font(.caption.monospaced())
                    .navigationTitle(entry.name)
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Tutup") { editing = nil }
                        }
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Simpan") {
                                Task {
                                    do {
                                        try await backend.upload(
                                            joinPanelPath(path, entry.name),
                                            Data(editText.utf8))
                                        message = "\(entry.name) tersimpan."
                                        editing = nil
                                        await load()
                                    } catch {
                                        message = "Simpan gagal: "
                                            + error.localizedDescription
                                    }
                                }
                            }
                        }
                    }
            }
        }
    }

    func row(_ entry: PanelEntry) -> some View {
        HStack(spacing: 12) {
            MJRFileIconView(name: entry.name, isDir: entry.isDir,
                            isSymlink: entry.isSymlink, size: 38)
            VStack(alignment: .leading, spacing: 2) {
                Text(entry.name).font(.subheadline.bold()).lineLimit(1)
                if !entry.isDir {
                    Text(ByteCountFormatter.string(
                        fromByteCount: entry.size, countStyle: .file))
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer()
            Menu {
                if !entry.isDir {
                    Button { Task { await openEdit(entry) } } label: {
                        Label("Edit Teks", systemImage: "pencil")
                    }
                    Button { Task { await download(entry) } } label: {
                        Label("Download ke HP",
                              systemImage: "arrow.down.circle")
                    }
                }
                Button {
                    newName = entry.name
                    promptKind = "rename:\(entry.name)"
                } label: {
                    Label("Ganti Nama", systemImage: "pencil.line")
                }
                Button(role: .destructive) {
                    Task {
                        do {
                            try await backend.delete(
                                joinPanelPath(path, entry.name), entry.isDir)
                            message = "\(entry.name) dihapus."
                            await load()
                        } catch {
                            message = "Hapus gagal: "
                                + error.localizedDescription
                        }
                    }
                } label: {
                    Label("Hapus", systemImage: "trash")
                }
            } label: {
                Image(systemName: "ellipsis.circle")
                    .foregroundStyle(.secondary)
                    .frame(width: 32, height: 32)
            }
            .accessibilityLabel("Menu \(entry.name)")
        }
        .padding(10)
        .cpGlass(radius: 16)
        .contentShape(Rectangle())
        .onTapGesture {
            if entry.isDir {
                path = joinPanelPath(path, entry.name)
                Task { await load() }
            } else {
                Task { await openEdit(entry) }
            }
        }
    }

    func load() async {
        loading = true
        error = nil
        do {
            entries = try await backend.list(path).sorted {
                if $0.isDir != $1.isDir { return $0.isDir }
                return $0.name.lowercased() < $1.name.lowercased()
            }
        } catch let tofu as FtpCertTofuError {
            self.error = tofu.localizedDescription
            entries = []
            tofuPrompt = tofu
        } catch {
            self.error = error.localizedDescription
            entries = []
        }
        loading = false
    }

    func upload(_ urls: [URL]) async {
        for url in urls {
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            do {
                let data = try Data(contentsOf: url)
                try await backend.upload(
                    joinPanelPath(path, url.lastPathComponent), data)
                message = "\(url.lastPathComponent) terupload."
            } catch {
                message = "Upload gagal: " + error.localizedDescription
            }
        }
        await load()
    }

    func openEdit(_ entry: PanelEntry) async {
        do {
            let data = try await backend.download(
                joinPanelPath(path, entry.name))
            guard let text = String(data: data, encoding: .utf8) else {
                message = "\(entry.name) bukan teks UTF-8; "
                    + "pakai Download ke HP."
                return
            }
            editText = text
            editing = entry
        } catch {
            message = "Gagal membaca: " + error.localizedDescription
        }
    }

    func download(_ entry: PanelEntry) async {
        do {
            let data = try await backend.download(
                joinPanelPath(path, entry.name))
            let docs = FileManager.default.urls(
                for: .documentDirectory, in: .userDomainMask).first
            guard let docs else {
                throw RemoteError.message("Folder Local tidak tersedia.")
            }
            try data.write(to: docs.appendingPathComponent(entry.name))
            message = "\(entry.name) terdownload ke Local."
        } catch {
            message = "Download gagal: " + error.localizedDescription
        }
    }

    func runPrompt() async {
        guard let kind = promptKind else { return }
        let name = newName.trimmingCharacters(in: .whitespaces)
        promptKind = nil
        newName = ""
        guard !name.isEmpty else { return }
        do {
            if kind == "folder" {
                try await backend.mkdir(joinPanelPath(path, name))
            } else if kind == "file" {
                try await backend.upload(joinPanelPath(path, name), Data())
            } else if kind.hasPrefix("rename:") {
                let old = String(kind.dropFirst("rename:".count))
                try await backend.rename(joinPanelPath(path, old),
                                         joinPanelPath(path, name))
            }
            await load()
        } catch {
            message = "Gagal: " + error.localizedDescription
        }
    }
}

func panelBackend(_ profile: HostProfile) -> RemoteBackend {
    switch profile.type {
    case .webdav: return webdavBackend(profile)
    case .s3: return s3Backend(profile)
    default: return ftpBackend(profile)
    }
}

func panelTestConnection(_ profile: HostProfile) async throws -> String {
    switch profile.type {
    case .cpanel:
        return try await CPanelClient(profile: profile).testConnection()
    case .directadmin:
        return try await DirectAdminClient(profile: profile)
            .testConnection()
    case .plesk:
        return try await PleskClient(profile: profile).testConnection()
    case .cloudflare:
        return try await CloudflareClient(profile: profile)
            .testConnection()
    case .ftp:
        return try await Task.detached(priority: .userInitiated) {
            let ftp = FTPConnection(profile: profile)
            do {
                try ftp.connect()
                let start = profile.path == "/" ? "" : profile.path
                let entries = try ftp.list(start)
                let info = ftp.tlsInfo
                ftp.close()
                return "Terhubung. " + info + ". "
                    + "\(entries.count) item di "
                    + (start.isEmpty ? "root" : start) + "."
            } catch {
                ftp.close()
                throw error
            }
        }.value
    case .webdav, .s3:
        let backend = panelBackend(profile)
        let start = profile.type == .s3
            ? profile.path.trimmingCharacters(
                in: CharacterSet(charactersIn: "/"))
            : (profile.path == "/" ? "" : profile.path)
        let entries = try await backend.list(start)
        return "Terhubung. \(entries.count) item di "
            + (start.isEmpty ? "root" : start) + "."
    default:
        return "OK"
    }
}

// MARK: XML bantu (WebDAV/S3)

func xmlValues(_ xml: String, _ tag: String) -> [String] {
    let pattern = "<(?:[A-Za-z0-9]+:)?\(tag)(?:\\s[^>]*)?>([^<]*)</"
        + "(?:[A-Za-z0-9]+:)?\(tag)>"
    guard let regex = try? NSRegularExpression(pattern: pattern) else {
        return []
    }
    let range = NSRange(xml.startIndex..., in: xml)
    return regex.matches(in: xml, range: range).compactMap { match in
        guard match.numberOfRanges > 1,
              let r = Range(match.range(at: 1), in: xml) else { return nil }
        return xmlDecode(String(xml[r]))
    }
}

func xmlDecode(_ text: String) -> String {
    text.replacingOccurrences(of: "&lt;", with: "<")
        .replacingOccurrences(of: "&gt;", with: ">")
        .replacingOccurrences(of: "&quot;", with: "\"")
        .replacingOccurrences(of: "&apos;", with: "'")
        .replacingOccurrences(of: "&amp;", with: "&")
}

// MARK: WebDAV

func webdavBackend(_ profile: HostProfile) -> RemoteBackend {
    func url(_ path: String) -> URL? {
        var base = profile.apiBase.trimmingCharacters(in: .whitespaces)
        while base.hasSuffix("/") { base.removeLast() }
        let encoded = path.split(separator: "/").map {
            String($0).addingPercentEncoding(
                withAllowedCharacters: .urlPathAllowed) ?? String($0)
        }.joined(separator: "/")
        return URL(string: base + (encoded.isEmpty ? "/" : "/" + encoded))
    }
    func request(_ method: String, _ path: String,
                 body: Data? = nil,
                 headers: [String: String] = [:]) async throws -> (Data, Int) {
        guard let url = url(path) else {
            throw RemoteError.message("URL WebDAV tidak valid.")
        }
        var req = URLRequest(url: url)
        req.httpMethod = method
        req.timeoutInterval = 60
        if !profile.user.isEmpty {
            let basic = Data("\(profile.user):\(profile.password)".utf8)
                .base64EncodedString()
            req.setValue("Basic \(basic)",
                         forHTTPHeaderField: "Authorization")
        }
        for (key, value) in headers { req.setValue(value, forHTTPHeaderField: key) }
        req.httpBody = body
        let (data, code) = try await panelHTTP(req)
        if code == 401 || code == 403 {
            throw RemoteError.message(
                "HTTP \(code): username/password WebDAV ditolak.")
        }
        return (data, code)
    }
    return RemoteBackend(
        list: { path in
            let body = Data("""
            <?xml version="1.0"?><d:propfind xmlns:d="DAV:"><d:prop>\
            <d:displayname/><d:resourcetype/><d:getcontentlength/>\
            </d:prop></d:propfind>
            """.utf8)
            let (data, code) = try await request(
                "PROPFIND", path, body: body,
                headers: ["Depth": "1",
                          "Content-Type": "application/xml"])
            guard code == 207 || code == 200 else {
                throw RemoteError.message(
                    panelJSONError(data, code, "WebDAV PROPFIND"))
            }
            let xml = String(data: data, encoding: .utf8) ?? ""
            let responses = xml.components(separatedBy: "<d:response>")
                .dropFirst()
                + xml.components(separatedBy: "<D:response>").dropFirst()
            var entries: [PanelEntry] = []
            for chunk in responses {
                let href = xmlValues(chunk, "href").first ?? ""
                var name = xmlValues(chunk, "displayname").first ?? ""
                if name.isEmpty {
                    name = href.removingPercentEncoding?
                        .split(separator: "/").last.map(String.init) ?? ""
                }
                let isDir = chunk.contains("collection")
                let size = Int64(xmlValues(chunk, "getcontentlength")
                    .first ?? "") ?? 0
                let current = path.split(separator: "/").last
                    .map(String.init) ?? ""
                if name.isEmpty || name == current { continue }
                entries.append(PanelEntry(name: name, isDir: isDir,
                                          size: size))
            }
            return entries
        },
        download: { path in
            let (data, code) = try await request("GET", path)
            guard code == 200 else {
                throw RemoteError.message(
                    panelJSONError(data, code, "WebDAV GET"))
            }
            return data
        },
        upload: { path, data in
            let (resp, code) = try await request("PUT", path, body: data)
            guard [200, 201, 204].contains(code) else {
                throw RemoteError.message(
                    panelJSONError(resp, code, "WebDAV PUT"))
            }
        },
        delete: { path, _ in
            let (resp, code) = try await request("DELETE", path)
            guard [200, 204].contains(code) else {
                throw RemoteError.message(
                    panelJSONError(resp, code, "WebDAV DELETE"))
            }
        },
        mkdir: { path in
            let (resp, code) = try await request("MKCOL", path)
            guard [200, 201, 204, 405].contains(code) else {
                throw RemoteError.message(
                    panelJSONError(resp, code, "WebDAV MKCOL"))
            }
        },
        rename: { from, to in
            guard let dest = url(to) else {
                throw RemoteError.message("URL tujuan tidak valid.")
            }
            let (resp, code) = try await request(
                "MOVE", from, headers: ["Destination": dest.absoluteString,
                                        "Overwrite": "T"])
            guard [200, 201, 204].contains(code) else {
                throw RemoteError.message(
                    panelJSONError(resp, code, "WebDAV MOVE"))
            }
        })
}

// MARK: S3-compatible (SigV4, path-style: AWS/R2/MinIO/B2)

struct S3Client {
    let profile: HostProfile
    var endpoint: String {
        var host = profile.host.trimmingCharacters(in: .whitespaces)
        if host.hasPrefix("http://") || host.hasPrefix("https://") {
            while host.hasSuffix("/") { host.removeLast() }
            return host
        }
        return "https://" + panelCleanHost(host)
    }
    var region: String {
        let value = profile.apiBase.trimmingCharacters(in: .whitespaces)
        return value.isEmpty || value.contains("://") ? "auto" : value
    }

    func sha256Hex(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }
            .joined()
    }

    func hmac(_ key: Data, _ text: String) -> Data {
        let mac = HMAC<SHA256>.authenticationCode(
            for: Data(text.utf8), using: SymmetricKey(data: key))
        return Data(mac)
    }

    func request(method: String, path: String,
                 query: [String: String] = [:],
                 body: Data = Data()) async throws -> (Data, Int) {
        guard !profile.user.isEmpty, !profile.apiToken.isEmpty else {
            throw RemoteError.message(
                "Profil S3 belum lengkap: isi Access Key dan Secret Key.")
        }
        let encodedPath = "/" + path.split(separator: "/").map {
            String($0).addingPercentEncoding(
                withAllowedCharacters: CharacterSet(
                    charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZ"
                    + "abcdefghijklmnopqrstuvwxyz0123456789-_.~"))
                ?? String($0)
        }.joined(separator: "/")
        let queryString = query.sorted { $0.key < $1.key }
            .map { pair in
                let allowed = CharacterSet(
                    charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZ"
                        + "abcdefghijklmnopqrstuvwxyz0123456789-_.~/")
                let encoded = pair.value.addingPercentEncoding(
                    withAllowedCharacters: allowed) ?? pair.value
                return "\(pair.key)=\(encoded)"
            }.joined(separator: "&")
        let urlText = endpoint + (path.isEmpty ? "/" : encodedPath)
            + (queryString.isEmpty ? "" : "?" + queryString)
        guard let url = URL(string: urlText), let host = url.host else {
            throw RemoteError.message("Endpoint S3 tidak valid.")
        }
        let now = Date()
        let stampFormatter = DateFormatter()
        stampFormatter.locale = Locale(identifier: "en_US_POSIX")
        stampFormatter.timeZone = TimeZone(secondsFromGMT: 0)
        stampFormatter.dateFormat = "yyyyMMdd'T'HHmmss'Z'"
        let stamp = stampFormatter.string(from: now)
        let date = String(stamp.prefix(8))
        let payloadHash = sha256Hex(body)
        let canonical = [
            method, path.isEmpty ? "/" : encodedPath, queryString,
            "host:\(host)\nx-amz-content-sha256:\(payloadHash)\n"
                + "x-amz-date:\(stamp)\n",
            "host;x-amz-content-sha256;x-amz-date", payloadHash,
        ].joined(separator: "\n")
        let scope = "\(date)/\(region)/s3/aws4_request"
        let toSign = "AWS4-HMAC-SHA256\n\(stamp)\n\(scope)\n"
            + sha256Hex(Data(canonical.utf8))
        var key = hmac(Data(("AWS4" + profile.apiToken).utf8), date)
        key = hmac(key, region)
        key = hmac(key, "s3")
        key = hmac(key, "aws4_request")
        let signature = hmac(key, toSign)
            .map { String(format: "%02x", $0) }.joined()
        var req = URLRequest(url: url)
        req.httpMethod = method
        req.timeoutInterval = 120
        req.setValue(stamp, forHTTPHeaderField: "x-amz-date")
        req.setValue(payloadHash, forHTTPHeaderField: "x-amz-content-sha256")
        req.setValue(
            "AWS4-HMAC-SHA256 Credential=\(profile.user)/\(scope), "
            + "SignedHeaders=host;x-amz-content-sha256;x-amz-date, "
            + "Signature=\(signature)",
            forHTTPHeaderField: "Authorization")
        if !body.isEmpty { req.httpBody = body }
        return try await panelHTTP(req)
    }

    func checked(method: String, path: String,
                 query: [String: String] = [:],
                 body: Data = Data()) async throws -> Data {
        let (data, code) = try await request(
            method: method, path: path, query: query, body: body)
        guard (200..<300).contains(code) else {
            let xml = String(data: data, encoding: .utf8) ?? ""
            let message = xmlValues(xml, "Message").first
                ?? xmlValues(xml, "Code").first
                ?? panelJSONError(data, code, "S3 \(method) \(path)")
            throw RemoteError.message("S3 HTTP \(code): \(message)")
        }
        return data
    }
}

func s3Backend(_ profile: HostProfile) -> RemoteBackend {
    let client = S3Client(profile: profile)
    func splitBucket(_ path: String) -> (bucket: String, key: String) {
        let parts = path.split(separator: "/", maxSplits: 1)
        if parts.isEmpty { return ("", "") }
        return (String(parts[0]),
                parts.count > 1 ? String(parts[1]) : "")
    }
    return RemoteBackend(
        list: { path in
            if path.isEmpty {
                let data = try await client.checked(method: "GET", path: "")
                let xml = String(data: data, encoding: .utf8) ?? ""
                return xmlValues(xml, "Name").map {
                    PanelEntry(name: $0, isDir: true)
                }
            }
            let (bucket, prefix) = splitBucket(path)
            let data = try await client.checked(
                method: "GET", path: bucket,
                query: ["list-type": "2", "delimiter": "/",
                        "prefix": prefix.isEmpty ? "" : prefix + "/"])
            let xml = String(data: data, encoding: .utf8) ?? ""
            var entries: [PanelEntry] = []
            for common in xml.components(separatedBy: "<CommonPrefixes>")
                .dropFirst() {
                if let full = xmlValues(common, "Prefix").first {
                    let name = full.trimmingCharacters(
                        in: CharacterSet(charactersIn: "/"))
                        .split(separator: "/").last.map(String.init) ?? full
                    entries.append(PanelEntry(name: name, isDir: true))
                }
            }
            for chunk in xml.components(separatedBy: "<Contents>")
                .dropFirst() {
                guard let key = xmlValues(chunk, "Key").first,
                      !key.hasSuffix("/") else { continue }
                let name = key.split(separator: "/").last
                    .map(String.init) ?? key
                let size = Int64(xmlValues(chunk, "Size").first ?? "") ?? 0
                entries.append(PanelEntry(name: name, isDir: false,
                                          size: size))
            }
            return entries
        },
        download: { path in
            try await client.checked(method: "GET", path: path)
        },
        upload: { path, data in
            _ = try await client.checked(
                method: "PUT", path: path, body: data)
        },
        delete: { path, isDir in
            if isDir {
                // Hapus prefix: daftar lalu hapus satu-satu (maks 200).
                let backend = s3Backend(profile)
                let children = try await backend.list(path)
                for child in children.prefix(200) {
                    try await backend.delete(
                        joinPanelPath(path, child.name), child.isDir)
                }
                return
            }
            _ = try await client.checked(method: "DELETE", path: path)
        },
        mkdir: { path in
            _ = try await client.checked(
                method: "PUT", path: path + "/", body: Data())
        },
        rename: { from, to in
            let data = try await client.checked(method: "GET", path: from)
            _ = try await client.checked(
                method: "PUT", path: to, body: data)
            _ = try await client.checked(method: "DELETE", path: from)
        })
}

// MARK: FTP / FTPS (biasa, eksplisit AUTH TLS, implisit 990)
//
// NWConnection tidak bisa upgrade socket polos menjadi TLS di
// tengah koneksi, jadi transport FTP memakai socket POSIX +
// SecureTransport (SSLContext) di background queue. Mode eksplisit
// nyata: connect polos -> banner -> AUTH TLS -> handshake TLS
// kontrol (validasi sertifikat + hostname; self-signed hanya lewat
// pin SHA-256 TOFU yang dikonfirmasi user) -> PBSZ 0 -> PROT P
// (default) / PROT C (hanya pilihan eksplisit user) -> login
// sesudah TLS. Data channel EPSV/PASV; PROT P = TLS data dengan
// peerID yang sama dengan kontrol supaya sesi TLS bisa di-reuse
// (server require_ssl_reuse). Mode eksplisit TIDAK PERNAH turun
// diam-diam ke plain: AUTH TLS/PROT P ditolak = error jelas.

/// Sertifikat tidak terpercaya dan belum ada pin yang cocok. UI
/// menangkap ini, menampilkan fingerprint untuk konfirmasi user,
/// menyimpan pin ke profile, lalu mencoba lagi.
struct FtpCertTofuError: LocalizedError {
    let fingerprint: String
    let subject: String
    let reason: String
    let pinMismatch: Bool
    var errorDescription: String? {
        (pinMismatch
            ? "Sertifikat FTPS berubah dari pin yang tersimpan. "
            : "Sertifikat FTPS tidak terpercaya (self-signed / "
                + "tidak valid untuk host ini). ")
            + reason + " Subjek: " + subject
            + " SHA-256: " + fingerprint
            + " [FTPS_CERT_TOFU fp=" + fingerprint + "]"
    }
}

func ftpCleanHost(_ raw: String) -> String {
    var h = raw.trimmingCharacters(in: .whitespaces)
    for prefix in ["ftps://", "ftp://", "https://", "http://"]
    where h.hasPrefix(prefix) {
        h = String(h.dropFirst(prefix.count))
    }
    h = h.split(separator: "/").first.map(String.init) ?? h
    if h.hasPrefix("["), let close = h.firstIndex(of: "]") {
        return String(h[h.index(after: h.startIndex)..<close])
    }
    if h.filter({ $0 == ":" }).count == 1,
       let colon = h.lastIndex(of: ":") {
        h = String(h[..<colon])
    }
    return h
}

// Callback IO SecureTransport: connection ref = fd socket.
private func ftpSSLRead(
    _ connection: SSLConnectionRef,
    _ data: UnsafeMutableRawPointer,
    _ dataLength: UnsafeMutablePointer<Int>
) -> OSStatus {
    let fd = Int32(Int(bitPattern: connection))
    let requested = dataLength.pointee
    let n = Darwin.recv(fd, data, requested, 0)
    if n > 0 {
        dataLength.pointee = n
        return errSecSuccess
    }
    dataLength.pointee = 0
    if n == 0 { return OSStatus(-9805) }  // errSSLClosedGraceful
    if errno == EAGAIN || errno == EWOULDBLOCK {
        return OSStatus(-9803)  // errSSLWouldBlock
    }
    return errSecIO
}

private func ftpSSLWrite(
    _ connection: SSLConnectionRef,
    _ data: UnsafeRawPointer,
    _ dataLength: UnsafeMutablePointer<Int>
) -> OSStatus {
    let fd = Int32(Int(bitPattern: connection))
    let requested = dataLength.pointee
    let n = Darwin.send(fd, data, requested, 0)
    if n >= 0 {
        dataLength.pointee = n
        return n == requested ? errSecSuccess : OSStatus(-9803)
    }
    dataLength.pointee = 0
    if errno == EAGAIN || errno == EWOULDBLOCK {
        return OSStatus(-9803)
    }
    return errSecIO
}

/// Satu socket FTP (kontrol atau data), polos atau TLS.
final class FtpTransport {
    private var fd: Int32 = -1
    private var ssl: SSLContext?
    private var lineBuffer = Data()

    init(host: String, port: Int) throws {
        fd = try Self.openSocket(host: host, port: port)
    }

    private static func openSocket(host: String, port: Int) throws
        -> Int32 {
        var hints = addrinfo()
        hints.ai_family = AF_UNSPEC
        hints.ai_socktype = SOCK_STREAM
        hints.ai_protocol = IPPROTO_TCP
        var result: UnsafeMutablePointer<addrinfo>?
        let gai = getaddrinfo(host, String(port), &hints, &result)
        guard gai == 0, let first = result else {
            throw RemoteError.message(
                "Host FTP tidak ter-resolve: \(host) "
                + "(getaddrinfo \(gai)).")
        }
        defer { freeaddrinfo(result) }
        var lastError = "tidak ada alamat"
        var node: UnsafeMutablePointer<addrinfo>? = first
        while let current = node {
            let sock = Darwin.socket(
                current.pointee.ai_family,
                current.pointee.ai_socktype,
                current.pointee.ai_protocol)
            if sock >= 0 {
                var noSigPipe: Int32 = 1
                setsockopt(sock, SOL_SOCKET, SO_NOSIGPIPE,
                           &noSigPipe,
                           socklen_t(MemoryLayout<Int32>.size))
                // Connect dengan timeout 20 detik (nonblocking +
                // select), lalu kembali blocking dengan timeout IO.
                let flags = fcntl(sock, F_GETFL, 0)
                _ = fcntl(sock, F_SETFL, flags | O_NONBLOCK)
                let rc = Darwin.connect(
                    sock, current.pointee.ai_addr,
                    current.pointee.ai_addrlen)
                var connected = rc == 0
                if !connected, errno == EINPROGRESS {
                    var writeSet = fd_set()
                    fdZero(&writeSet)
                    fdSet(sock, &writeSet)
                    var tv = timeval(tv_sec: 20, tv_usec: 0)
                    let ready = Darwin.select(
                        sock + 1, nil, &writeSet, nil, &tv)
                    if ready > 0 {
                        var soError: Int32 = 0
                        var len = socklen_t(
                            MemoryLayout<Int32>.size)
                        getsockopt(sock, SOL_SOCKET, SO_ERROR,
                                   &soError, &len)
                        connected = soError == 0
                        if !connected {
                            lastError = String(cString:
                                strerror(soError))
                        }
                    } else {
                        lastError = "timeout connect 20 detik"
                    }
                } else if !connected {
                    lastError = String(cString: strerror(errno))
                }
                _ = fcntl(sock, F_SETFL, flags)
                if connected {
                    var ioTimeout = timeval(tv_sec: 60, tv_usec: 0)
                    setsockopt(sock, SOL_SOCKET, SO_RCVTIMEO,
                               &ioTimeout,
                               socklen_t(
                                MemoryLayout<timeval>.size))
                    setsockopt(sock, SOL_SOCKET, SO_SNDTIMEO,
                               &ioTimeout,
                               socklen_t(
                                MemoryLayout<timeval>.size))
                    return sock
                }
                Darwin.close(sock)
            }
            node = current.pointee.ai_next
        }
        throw RemoteError.message(
            "Tidak bisa connect ke \(host):\(port) — \(lastError).")
    }

    var isTLS: Bool { ssl != nil }

    /// Upgrade socket polos ini menjadi TLS (AUTH TLS / implisit /
    /// data PROT P). peerID sama untuk kontrol+data = session
    /// resumption cache SecureTransport dipakai ulang.
    func startTLS(host: String, pin: String, peerID: String,
                  what: String) throws -> String {
        guard let context = SSLCreateContext(
            nil, .clientSide, .streamType) else {
            throw RemoteError.message(
                "\(what): SSLContext tidak bisa dibuat.")
        }
        ssl = context
        SSLSetIOFuncs(context, ftpSSLRead, ftpSSLWrite)
        if let ref = UnsafeRawPointer(bitPattern: Int(fd)) {
            SSLSetConnection(context, ref)
        }
        let isIP = host.contains(":")
            || host.allSatisfy { $0.isNumber || $0 == "." }
        if !isIP {
            _ = host.withCString {
                SSLSetPeerDomainName(context, $0, host.utf8.count)
            }
        }
        SSLSetProtocolVersionMin(context, .tlsProtocol12)
        let peerBytes = Array(peerID.utf8)
        peerBytes.withUnsafeBufferPointer { buffer in
            if let base = buffer.baseAddress {
                SSLSetPeerID(context, base, buffer.count)
            }
        }
        // Berhenti sesudah sertifikat server diterima supaya
        // validasi + TOFU pin diputuskan di sini, bukan diam-diam.
        SSLSetSessionOption(context, .breakOnServerAuth, true)
        var status = SSLHandshake(context)
        var evaluated = false
        while status == OSStatus(-9841) {  // errSSLServerAuthCompleted
            var trust: SecTrust?
            let copyStatus = SSLCopyPeerTrust(context, &trust)
            guard copyStatus == errSecSuccess, let trust else {
                throw RemoteError.message(
                    "\(what): sertifikat server tidak terbaca "
                    + "(OSStatus \(copyStatus)).")
            }
            try Self.evaluate(trust: trust, host: host, pin: pin)
            evaluated = true
            status = SSLHandshake(context)
        }
        while status == OSStatus(-9803) {  // errSSLWouldBlock
            status = SSLHandshake(context)
        }
        guard status == errSecSuccess else {
            throw RemoteError.message(
                "\(what) gagal (OSStatus \(status)). Mode FTPS "
                + "tidak diturunkan ke FTP biasa.")
        }
        _ = evaluated
        var version = SSLProtocol.tlsProtocol12
        SSLGetNegotiatedProtocolVersion(context, &version)
        var cipher = SSLCipherSuite(0)
        SSLGetNegotiatedCipher(context, &cipher)
        return Self.versionName(version) + " · "
            + Self.cipherName(cipher)
    }

    private static func evaluate(trust: SecTrust, host: String,
                                 pin: String) throws {
        let policy = SecPolicyCreateSSL(true, host as CFString)
        SecTrustSetPolicies(trust, policy)
        var cfError: CFError?
        let trusted = SecTrustEvaluateWithError(trust, &cfError)
        let chain = SecTrustCopyCertificateChain(trust)
            as? [SecCertificate]
        guard let leaf = chain?.first else {
            throw RemoteError.message(
                "Server tidak mengirim sertifikat TLS.")
        }
        let der = SecCertificateCopyData(leaf) as Data
        let fingerprint = SHA256.hash(data: der)
            .map { String(format: "%02x", $0) }.joined()
        if trusted { return }
        let savedPin = pin.lowercased()
            .replacingOccurrences(of: ":", with: "")
            .replacingOccurrences(of: " ", with: "")
        if !savedPin.isEmpty, savedPin == fingerprint { return }
        let subject = (SecCertificateCopySubjectSummary(leaf)
            as String?) ?? "-"
        let detail = cfError.map {
            CFErrorCopyDescription($0) as String
        } ?? "validasi sertifikat gagal"
        throw FtpCertTofuError(
            fingerprint: fingerprint,
            subject: subject,
            reason: "Validasi sertifikat untuk \(host) gagal: "
                + detail + ".",
            pinMismatch: !savedPin.isEmpty)
    }

    private static func versionName(_ version: SSLProtocol) -> String {
        switch version {
        case .tlsProtocol13: return "TLS 1.3"
        case .tlsProtocol12: return "TLS 1.2"
        case .tlsProtocol11: return "TLS 1.1"
        case .tlsProtocol1: return "TLS 1.0"
        default: return "TLS"
        }
    }

    private static func cipherName(_ cipher: SSLCipherSuite) -> String {
        switch cipher {
        case 0x1301: return "TLS_AES_128_GCM_SHA256"
        case 0x1302: return "TLS_AES_256_GCM_SHA384"
        case 0x1303: return "TLS_CHACHA20_POLY1305_SHA256"
        case 0xC02F: return "ECDHE-RSA-AES128-GCM-SHA256"
        case 0xC030: return "ECDHE-RSA-AES256-GCM-SHA384"
        case 0xC02B: return "ECDHE-ECDSA-AES128-GCM-SHA256"
        case 0xC02C: return "ECDHE-ECDSA-AES256-GCM-SHA384"
        case 0xCCA8: return "ECDHE-RSA-CHACHA20-POLY1305"
        case 0xCCA9: return "ECDHE-ECDSA-CHACHA20-POLY1305"
        default:
            return String(format: "cipher 0x%04X", Int(cipher))
        }
    }

    func write(_ data: Data) throws {
        if let ssl {
            var sent = 0
            try data.withUnsafeBytes { raw in
                guard let base = raw.baseAddress else { return }
                while sent < data.count {
                    var processed = 0
                    let status = SSLWrite(
                        ssl, base.advanced(by: sent),
                        data.count - sent, &processed)
                    sent += processed
                    if status == errSecSuccess { continue }
                    if status == OSStatus(-9803), processed > 0 {
                        continue
                    }
                    throw RemoteError.message(
                        "Kirim TLS gagal (OSStatus \(status)).")
                }
            }
            return
        }
        var sent = 0
        try data.withUnsafeBytes { raw in
            guard let base = raw.baseAddress else { return }
            while sent < data.count {
                let n = Darwin.send(
                    fd, base.advanced(by: sent), data.count - sent, 0)
                if n <= 0 {
                    throw RemoteError.message(
                        "Kirim FTP gagal: "
                        + String(cString: strerror(errno)))
                }
                sent += n
            }
        }
    }

    /// Baca sebagian data; Data kosong = EOF/tertutup rapi.
    func readSome(max: Int = 262144) throws -> Data {
        var buffer = [UInt8](repeating: 0, count: max)
        if let ssl {
            var processed = 0
            let status = SSLRead(ssl, &buffer, max, &processed)
            if processed > 0 {
                return Data(buffer[0..<processed])
            }
            if status == OSStatus(-9805)
                || status == OSStatus(-9806) {
                return Data()  // closed graceful / abort
            }
            throw RemoteError.message(
                "Baca TLS gagal (OSStatus \(status)).")
        }
        let n = Darwin.recv(fd, &buffer, max, 0)
        if n > 0 { return Data(buffer[0..<n]) }
        if n == 0 { return Data() }
        throw RemoteError.message(
            "Baca FTP gagal: " + String(cString: strerror(errno)))
    }

    func readLine() throws -> String {
        while true {
            if let range = lineBuffer.range(of: Data([13, 10])) {
                let line = lineBuffer[..<range.lowerBound]
                lineBuffer = Data(lineBuffer[range.upperBound...])
                return String(data: line, encoding: .utf8) ?? ""
            }
            let chunk = try readSome(max: 65536)
            if chunk.isEmpty {
                throw RemoteError.message(
                    "Koneksi FTP tertutup server.")
            }
            lineBuffer.append(chunk)
        }
    }

    func readAll() throws -> Data {
        var collected = lineBuffer
        lineBuffer = Data()
        while true {
            let chunk = try readSome()
            if chunk.isEmpty { return collected }
            collected.append(chunk)
        }
    }

    func shutdownWrite() {
        if let ssl {
            SSLClose(ssl)
        } else if fd >= 0 {
            Darwin.shutdown(fd, SHUT_WR)
        }
    }

    func close() {
        if let ssl {
            SSLClose(ssl)
            self.ssl = nil
        }
        if fd >= 0 {
            Darwin.close(fd)
            fd = -1
        }
    }
}

// fd_set tidak punya helper Swift; set bit manual (Darwin layout:
// 32 x Int32).
private func fdZero(_ set: inout fd_set) {
    set = fd_set()
    withUnsafeMutableBytes(of: &set) { raw in
        for index in raw.indices { raw[index] = 0 }
    }
}

private func fdSet(_ fd: Int32, _ set: inout fd_set) {
    let index = Int(fd) / 32
    let bit = Int32(1) << Int32(Int(fd) % 32)
    withUnsafeMutableBytes(of: &set) { raw in
        let words = raw.bindMemory(to: Int32.self)
        if index < words.count {
            words[index] |= bit
        }
    }
}

final class FTPConnection {
    let profile: HostProfile
    private var control: FtpTransport?
    private(set) var tlsInfo = ""

    init(profile: HostProfile) { self.profile = profile }

    var host: String { ftpCleanHost(profile.host) }
    var port: Int { profile.resolvedFtpPort }
    var mode: String { profile.resolvedFtpMode }
    var prot: String { profile.resolvedFtpProt }
    private var peerID: String { "mjr-ftp:\(host):\(port)" }

    func connect() throws {
        guard !host.isEmpty else {
            throw RemoteError.message("Host FTP masih kosong.")
        }
        let transport = try FtpTransport(host: host, port: port)
        control = transport
        do {
            switch mode {
            case "implicit":
                let info = try transport.startTLS(
                    host: host, pin: profile.ftpCertPin ?? "",
                    peerID: peerID,
                    what: "Handshake TLS implisit")
                tlsInfo = profile.ftpModeLabel + " · " + info
                    + " · PROT " + prot
                try readBanner()
                // Implisit: data selalu TLS; PBSZ/PROT dicoba
                // untuk server yang memintanya, penolakan tidak
                // fatal di mode ini.
                _ = try? command("PBSZ 0")
                _ = try? command("PROT " + prot)
            case "explicit":
                try readBanner()
                let auth = try command("AUTH TLS")
                guard auth.0 == 234 else {
                    throw RemoteError.message(
                        "AUTH TLS ditolak server (\(auth.0) "
                        + auth.1.trimmingCharacters(
                            in: .whitespacesAndNewlines)
                        + "). Server ini mungkin hanya FTP biasa "
                        + "atau FTPS implisit; mode eksplisit tidak "
                        + "diturunkan diam-diam ke plain. Ganti "
                        + "mode di profile bila memang mau plain.")
                }
                let info = try transport.startTLS(
                    host: host, pin: profile.ftpCertPin ?? "",
                    peerID: peerID,
                    what: "Handshake TLS sesudah AUTH TLS")
                tlsInfo = profile.ftpModeLabel + " · " + info
                    + " · PROT " + prot
                let pbsz = try command("PBSZ 0")
                guard pbsz.0 == 200 else {
                    throw RemoteError.message(
                        "PBSZ 0 ditolak server (\(pbsz.0) "
                        + pbsz.1.trimmingCharacters(
                            in: .whitespacesAndNewlines)
                        + "); FTPS eksplisit tidak dilanjutkan "
                        + "tanpa PBSZ/PROT.")
                }
                let protReply = try command("PROT " + prot)
                guard protReply.0 == 200 else {
                    throw RemoteError.message(
                        prot == "P"
                            ? "PROT P ditolak server "
                                + "(\(protReply.0) "
                                + protReply.1.trimmingCharacters(
                                    in: .whitespacesAndNewlines)
                                + "); data channel terenkripsi "
                                + "tidak tersedia dan tidak "
                                + "diturunkan ke PROT C diam-diam. "
                                + "Pilih PROT C eksplisit di "
                                + "profile hanya bila data polos "
                                + "memang diterima."
                            : "PROT C ditolak server "
                                + "(\(protReply.0) "
                                + protReply.1.trimmingCharacters(
                                    in: .whitespacesAndNewlines)
                                + ").")
                }
            default:
                tlsInfo = "FTP biasa (tanpa TLS)"
                try readBanner()
            }
            // Login SELALU sesudah TLS pada mode FTPS.
            var reply = try command("USER \(profile.user)")
            if reply.0 == 331 {
                reply = try command("PASS \(profile.password)")
            }
            guard reply.0 == 230 else {
                throw RemoteError.message(
                    "Login \(profile.ftpModeLabel) gagal: "
                    + "\(reply.0) "
                    + reply.1.trimmingCharacters(
                        in: .whitespacesAndNewlines))
            }
            _ = try? command("OPTS UTF8 ON")
            _ = try command("TYPE I")
        } catch {
            transport.close()
            control = nil
            throw error
        }
    }

    private func readBanner() throws {
        let banner = try readReply()
        guard banner.0 == 220 else {
            throw RemoteError.message(
                "Banner FTP tidak siap (\(banner.0) "
                + banner.1.trimmingCharacters(
                    in: .whitespacesAndNewlines) + ").")
        }
    }

    func close() {
        if control != nil {
            _ = try? command("QUIT")
        }
        control?.close()
        control = nil
    }

    func readReply() throws -> (Int, String) {
        guard let control else {
            throw RemoteError.message("Koneksi FTP belum terbuka.")
        }
        var lines: [String] = []
        while true {
            let line = try control.readLine()
            lines.append(line)
            if line.count >= 4,
               let code = Int(line.prefix(3)),
               line[line.index(line.startIndex, offsetBy: 3)] == " " {
                return (code, lines.joined(separator: "\n"))
            }
            if line.count == 3, let code = Int(line) {
                return (code, lines.joined(separator: "\n"))
            }
        }
    }

    @discardableResult
    func command(_ text: String) throws -> (Int, String) {
        guard let control else {
            throw RemoteError.message("Koneksi FTP belum terbuka.")
        }
        try control.write(Data((text + "\r\n").utf8))
        return try readReply()
    }

    /// Socket data polos (EPSV dulu, fallback PASV). TLS data
    /// dibungkus SESUDAH perintah transfer diterima server:
    /// server FTPS baru accept+handshake data sesudah
    /// LIST/RETR/STOR, membungkus lebih dulu bisa deadlock.
    private func openDataPlain() throws -> (FtpTransport, Int) {
        var dataHost = host
        var dataPort: Int?
        if let epsv = try? command("EPSV"), epsv.0 == 229,
           let open = epsv.1.firstIndex(of: "("),
           let close = epsv.1.firstIndex(of: ")") {
            let inside = epsv.1[epsv.1.index(after: open)..<close]
            let parts = inside.split(separator: "|",
                                     omittingEmptySubsequences: false)
            if parts.count >= 4 {
                dataPort = Int(parts[3])
            }
        }
        if dataPort == nil {
            let reply = try command("PASV")
            guard reply.0 == 227,
                  let open = reply.1.firstIndex(of: "("),
                  let close = reply.1.firstIndex(of: ")") else {
                throw RemoteError.message(
                    "EPSV dan PASV ditolak server: \(reply.0) "
                    + reply.1.trimmingCharacters(
                        in: .whitespacesAndNewlines))
            }
            let numbers = reply.1[reply.1.index(after: open)..<close]
                .split(separator: ",").compactMap {
                    Int($0.trimmingCharacters(in: .whitespaces))
                }
            guard numbers.count == 6 else {
                throw RemoteError.message(
                    "Respons PASV tidak terbaca.")
            }
            let pasvHost = numbers[0...3].map(String.init)
                .joined(separator: ".")
            dataPort = numbers[4] * 256 + numbers[5]
            // Server di belakang NAT sering mengumumkan IP privat
            // di PASV; pakai host kontrol supaya data bisa sampai.
            let pasvPrivate = pasvHost.hasPrefix("10.")
                || pasvHost.hasPrefix("192.168.")
                || (pasvHost.hasPrefix("172.")
                    && (16...31).contains(numbers[1]))
            dataHost = (pasvPrivate && pasvHost != host)
                ? host : pasvHost
        }
        guard let port = dataPort, (1...65535).contains(port) else {
            throw RemoteError.message("Port data FTP tidak valid.")
        }
        return (try FtpTransport(host: dataHost, port: port), port)
    }

    private func prepareData(_ transport: FtpTransport) throws {
        if mode == "plain" || prot == "C" { return }
        do {
            _ = try transport.startTLS(
                host: host, pin: profile.ftpCertPin ?? "",
                peerID: peerID, what: "Data channel TLS")
        } catch let tofu as FtpCertTofuError {
            throw tofu
        } catch {
            throw RemoteError.message(
                "Data channel TLS gagal padahal kontrol TLS OK: "
                + error.localizedDescription
                + ". Penyebab umum: server mewajibkan session "
                + "reuse (peerID sesi kontrol sudah dipakai ulang "
                + "di sini), firewall memblokir port data, atau "
                + "PROT P tidak didukung penuh. Tidak diturunkan "
                + "ke data polos diam-diam.")
        }
    }

    func list(_ path: String) throws -> [PanelEntry] {
        let (data, _) = try openDataPlain()
        let reply = try command(path.isEmpty ? "LIST" : "LIST \(path)")
        guard [125, 150].contains(reply.0) else {
            data.close()
            throw RemoteError.message(
                "LIST gagal: \(reply.0) "
                + reply.1.trimmingCharacters(
                    in: .whitespacesAndNewlines))
        }
        try prepareData(data)
        let raw = try data.readAll()
        data.close()
        _ = try readReply()
        let text = String(data: raw, encoding: .utf8) ?? ""
        return text.split(separator: "\n").compactMap { rawLine in
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.isEmpty { return nil }
            let parts = line.split(separator: " ",
                                   omittingEmptySubsequences: true)
            if parts.count >= 9,
               let first = parts.first,
               first.first == "d" || first.first == "l"
                || first.first == "-" {
                var name = parts[8...].joined(separator: " ")
                if let arrow = name.range(of: " -> ") {
                    name = String(name[..<arrow.lowerBound])
                }
                if name == "." || name == ".." { return nil }
                return PanelEntry(
                    name: name, isDir: first.first == "d",
                    size: Int64(parts[4]) ?? 0,
                    isSymlink: first.first == "l")
            }
            if parts.count >= 4 {
                let name = parts[3...].joined(separator: " ")
                return PanelEntry(
                    name: name, isDir: line.contains("<DIR>"),
                    size: Int64(parts[2]) ?? 0)
            }
            return PanelEntry(name: line, isDir: false)
        }
    }

    func download(_ path: String) throws -> Data {
        let (data, _) = try openDataPlain()
        let reply = try command("RETR \(path)")
        guard [125, 150].contains(reply.0) else {
            data.close()
            throw RemoteError.message(
                "RETR gagal: \(reply.0) "
                + reply.1.trimmingCharacters(
                    in: .whitespacesAndNewlines))
        }
        try prepareData(data)
        let raw = try data.readAll()
        data.close()
        _ = try readReply()
        return raw
    }

    func upload(_ path: String, _ body: Data) throws {
        let (data, _) = try openDataPlain()
        let reply = try command("STOR \(path)")
        guard [125, 150].contains(reply.0) else {
            data.close()
            throw RemoteError.message(
                "STOR gagal: \(reply.0) "
                + reply.1.trimmingCharacters(
                    in: .whitespacesAndNewlines))
        }
        try prepareData(data)
        try data.write(body)
        data.shutdownWrite()
        data.close()
        let done = try readReply()
        guard [226, 250].contains(done.0) else {
            throw RemoteError.message(
                "Upload FTP gagal: \(done.0) "
                + done.1.trimmingCharacters(
                    in: .whitespacesAndNewlines))
        }
    }
}

func ftpBackend(_ profile: HostProfile) -> RemoteBackend {
    // Socket blocking: semua operasi FTP di background, bukan
    // MainActor, supaya UI tidak membeku saat handshake/transfer.
    func run<T>(_ body: @escaping (FTPConnection) throws -> T)
        async throws -> T {
        try await Task.detached(priority: .userInitiated) {
            let ftp = FTPConnection(profile: profile)
            do {
                try ftp.connect()
                let result = try body(ftp)
                ftp.close()
                return result
            } catch {
                ftp.close()
                throw error
            }
        }.value
    }
    return RemoteBackend(
        list: { path in try await run { try $0.list(path) } },
        download: { path in try await run { try $0.download(path) } },
        upload: { path, data in
            try await run { try $0.upload(path, data) }
        },
        delete: { path, isDir in
            try await run { ftp in
                let reply = try ftp.command(
                    isDir ? "RMD \(path)" : "DELE \(path)")
                guard [250, 200].contains(reply.0) else {
                    throw RemoteError.message(
                        "Hapus FTP gagal: \(reply.0) "
                        + reply.1.trimmingCharacters(
                            in: .whitespacesAndNewlines))
                }
            }
        },
        mkdir: { path in
            try await run { ftp in
                let reply = try ftp.command("MKD \(path)")
                guard [257, 250].contains(reply.0) else {
                    throw RemoteError.message(
                        "MKD gagal: \(reply.0) "
                        + reply.1.trimmingCharacters(
                            in: .whitespacesAndNewlines))
                }
            }
        },
        rename: { from, to in
            try await run { ftp in
                var reply = try ftp.command("RNFR \(from)")
                guard reply.0 == 350 else {
                    throw RemoteError.message(
                        "RNFR gagal: \(reply.0) "
                        + reply.1.trimmingCharacters(
                            in: .whitespacesAndNewlines))
                }
                reply = try ftp.command("RNTO \(to)")
                guard [250, 200].contains(reply.0) else {
                    throw RemoteError.message(
                        "RNTO gagal: \(reply.0) "
                        + reply.1.trimmingCharacters(
                            in: .whitespacesAndNewlines))
                }
            }
        })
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
            + "server target. Pilih profil itu dari chip server, atau "
            + "tambah dulu di tab SFTP → +.")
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
