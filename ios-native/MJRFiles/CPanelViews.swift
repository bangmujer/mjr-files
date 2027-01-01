import SwiftUI
import UniformTypeIdentifiers
import UIKit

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

    /// API2 lama untuk operasi yang tidak ada di UAPI (Fileman fileop:
    /// unlink/rename/chmod/compress/extract).
    func api2(_ module: String, _ function: String,
              _ params: [String: String]) async throws -> Any {
        var all = params
        all["cpanel_jsonapi_user"] = profile.user
        all["cpanel_jsonapi_apiversion"] = "2"
        all["cpanel_jsonapi_module"] = module
        all["cpanel_jsonapi_func"] = function
        guard let url = makeURL(path: "/json-api/cpanel", params: all)
        else { throw RemoteError.message("Domain hosting tidak valid.") }
        let (data, response) = try await URLSession.shared.data(
            for: request(url))
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        let json = (try? JSONSerialization.jsonObject(with: data))
            as? [String: Any] ?? [:]
        let result = (json["cpanelresult"] as? [String: Any]) ?? [:]
        if let error = result["error"] as? String, !error.isEmpty {
            throw RemoteError.message(error)
        }
        let rows = (result["data"] as? [[String: Any]]) ?? []
        if let first = rows.first,
           let resultText = first["result"] as? String,
           resultText.lowercased().contains("error")
            || resultText.lowercased().contains("failed") {
            throw RemoteError.message(resultText)
        }
        if code >= 400 {
            throw RemoteError.message(
                "cPanel API2 \(module)::\(function) HTTP \(code).")
        }
        return result["data"] ?? []
    }

    func fileOp(_ op: String, source: String, dest: String = "",
                extra: [String: String] = [:]) async throws {
        var params = extra
        params["op"] = op
        params["sourcefiles"] = source
        if !dest.isEmpty { params["destfiles"] = dest }
        _ = try await api2("Fileman", "fileop", params)
    }

    /// Upload multipart ke Fileman::upload_files.
    func upload(dir: String, fileName: String, data: Data) async throws {
        guard let url = makeURL(
            path: "/execute/Fileman/upload_files", params: [:])
        else { throw RemoteError.message("Domain hosting tidak valid.") }
        let boundary = "MJRFiles-\(UUID().uuidString)"
        var req = request(url)
        req.httpMethod = "POST"
        req.setValue("multipart/form-data; boundary=\(boundary)",
                     forHTTPHeaderField: "Content-Type")
        var body = Data()
        func field(_ name: String, _ value: String) {
            body.append(Data(
                "--\(boundary)\r\nContent-Disposition: form-data; "
                .utf8))
            body.append(Data("name=\"\(name)\"\r\n\r\n\(value)\r\n".utf8))
        }
        field("dir", dir)
        field("overwrite", "1")
        body.append(Data(
            "--\(boundary)\r\nContent-Disposition: form-data; ".utf8))
        body.append(Data(
            "name=\"file-0\"; filename=\"\(fileName)\"\r\n".utf8))
        body.append(Data(
            "Content-Type: application/octet-stream\r\n\r\n".utf8))
        body.append(data)
        body.append(Data("\r\n--\(boundary)--\r\n".utf8))
        req.httpBody = body
        let (respData, response) = try await URLSession.shared.data(
            for: req)
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        let json = (try? JSONSerialization.jsonObject(with: respData))
            as? [String: Any] ?? [:]
        let status = (json["status"] as? NSNumber)?.intValue ?? 0
        if status != 1 {
            let errors = (json["errors"] as? [String]) ?? []
            throw RemoteError.message(
                errors.joined(separator: "; ").isEmpty
                    ? "Upload gagal (HTTP \(code))."
                    : errors.joined(separator: "; "))
        }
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

func cpRowTitle(_ row: [String: Any]) -> String {
    let keys = ["domain", "subdomain", "email", "user", "username",
                "name", "database", "db", "host", "ip", "record",
                "command", "file", "filename", "main_domain",
                "parked_domain", "addon_domain", "cert_id", "id",
                "line", "nilai", "_grup"]
    for key in keys {
        if let value = cpString(row[key]) { return value }
    }
    return row.keys.sorted().first ?? "(kosong)"
}

func cpRowSubtitle(_ row: [String: Any]) -> String {
    let title = cpRowTitle(row)
    var parts: [String] = []
    for key in row.keys.sorted() where key != "_grup" {
        guard let value = cpString(row[key]), value != title,
              value.count <= 80 else { continue }
        parts.append("\(key): \(value)")
        if parts.count >= 4 { break }
    }
    if let grup = cpString(row["_grup"]) {
        parts.insert(grup, at: 0)
    }
    return parts.joined(separator: " · ")
}

// MARK: - Liquid Glass

struct CPGlassCard: ViewModifier {
    var radius: CGFloat = 20
    func body(content: Content) -> some View {
        #if targetEnvironment(macCatalyst)
        // Mac: jangan pakai glassEffect iOS 26 (availability
        // macOS 26 berbeda dari iOS 26); material biasa
        // yang sama dengan fallback iOS <26.
        content
            .background(.ultraThinMaterial,
                        in: RoundedRectangle(cornerRadius: radius))
            .overlay(
                RoundedRectangle(cornerRadius: radius)
                    .stroke(.white.opacity(0.35), lineWidth: 1))
            .shadow(color: .black.opacity(0.08), radius: 12, y: 4)
        #else
        if #available(iOS 26.0, *) {
            content.glassEffect(
                .regular, in: RoundedRectangle(cornerRadius: radius))
        } else {
            content
                .background(.ultraThinMaterial,
                            in: RoundedRectangle(cornerRadius: radius))
                .overlay(
                    RoundedRectangle(cornerRadius: radius)
                        .stroke(.white.opacity(0.35), lineWidth: 1))
                .shadow(color: .black.opacity(0.08), radius: 12, y: 4)
        }
        #endif
    }
}

extension View {
    func cpGlass(radius: CGFloat = 20) -> some View {
        modifier(CPGlassCard(radius: radius))
    }
}

struct CPBackground: View {
    var body: some View {
        LinearGradient(
            colors: [Color(red: 0.85, green: 0.92, blue: 1.0),
                     Color(red: 0.92, green: 0.88, blue: 1.0),
                     Color(red: 0.88, green: 0.98, blue: 0.95)],
            startPoint: .topLeading, endPoint: .bottomTrailing)
            .ignoresSafeArea()
    }
}

// MARK: - Definisi modul generik

struct CPField: Identifiable {
    let key: String
    let label: String
    var placeholder: String = ""
    var secure: Bool = false
    var id: String { key }
}

struct CPAction: Identifiable {
    let title: String
    let module: String
    let function: String
    var fields: [CPField] = []
    var fixed: [String: String] = [:]
    var id: String { title + module + function }
}

/// Aksi per baris. paramMap: nama parameter API -> kunci baris,
/// atau literal bila diawali "=".
struct CPRowAction: Identifiable {
    let title: String
    let module: String
    let function: String
    var paramMap: [String: String] = [:]
    var destructive: Bool = false
    var id: String { title + module + function }
}

struct CPSection: Identifiable {
    let title: String
    let listModule: String
    let listFunction: String
    var listParams: [String: String] = [:]
    /// Parameter yang bisa diisi user sebelum daftar dimuat
    /// (mis. domain untuk DNS Zone Editor).
    var paramField: CPField? = nil
    var actions: [CPAction] = []
    var rowActions: [CPRowAction] = []
    var id: String { title + listModule + listFunction }
}

struct CPModule: Identifiable {
    let id: String
    let title: String
    let icon: String
    let color: Color
    let sections: [CPSection]
}

func cpField(_ key: String, _ label: String,
             _ placeholder: String = "", secure: Bool = false) -> CPField {
    CPField(key: key, label: label, placeholder: placeholder,
            secure: secure)
}

/// Semua menu cPanel dalam satu tempat. Setiap seksi benar-benar
/// memanggil UAPI; bila hosting tidak menyediakan fungsinya, error
/// asli API ditampilkan sebagai "tidak tersedia".
func cpModules(mainDomain: String) -> [CPModule] {
    [
        CPModule(id: "database", title: "Database MySQL",
                 icon: "cylinder.split.1x2", color: .purple, sections: [
            CPSection(title: "Database", listModule: "Mysql",
                      listFunction: "list_databases",
                      actions: [CPAction(
                        title: "Buat Database", module: "Mysql",
                        function: "create_database",
                        fields: [cpField("name", "Nama database",
                                         "tanpa awalan user_")])],
                      rowActions: [CPRowAction(
                        title: "Hapus Database", module: "Mysql",
                        function: "delete_database",
                        paramMap: ["name": "database"],
                        destructive: true)]),
            CPSection(title: "User Database", listModule: "Mysql",
                      listFunction: "list_users",
                      actions: [
                        CPAction(title: "Buat User", module: "Mysql",
                                 function: "create_user",
                                 fields: [
                                    cpField("name", "Nama user"),
                                    cpField("password", "Password",
                                            secure: true)]),
                        CPAction(title: "Beri Hak Akses", module: "Mysql",
                                 function: "set_privileges_on_database",
                                 fields: [
                                    cpField("user", "User database"),
                                    cpField("database", "Database"),
                                    cpField("privileges", "Privileges",
                                            "ALL PRIVILEGES")]),
                      ],
                      rowActions: [CPRowAction(
                        title: "Hapus User", module: "Mysql",
                        function: "delete_user",
                        paramMap: ["name": "user"], destructive: true)]),
            CPSection(title: "Remote MySQL Host", listModule: "Mysql",
                      listFunction: "get_remote_hosts",
                      actions: [CPAction(
                        title: "Tambah Host", module: "Mysql",
                        function: "add_host",
                        fields: [cpField("host", "Host / IP",
                                         "% untuk semua")])],
                      rowActions: [CPRowAction(
                        title: "Hapus Host", module: "Mysql",
                        function: "delete_host",
                        paramMap: ["host": "host"], destructive: true)]),
        ]),
        CPModule(id: "domain", title: "Domain", icon: "globe",
                 color: .teal, sections: [
            CPSection(title: "Semua Domain", listModule: "DomainInfo",
                      listFunction: "list_domains"),
            CPSection(title: "Subdomain", listModule: "DomainInfo",
                      listFunction: "list_domains",
                      listParams: ["format": "hash"],
                      actions: [CPAction(
                        title: "Buat Subdomain", module: "SubDomain",
                        function: "addsubdomain",
                        fields: [
                            cpField("domain", "Nama subdomain", "api"),
                            cpField("rootdomain", "Domain utama",
                                    mainDomain),
                            cpField("dir", "Folder (opsional)",
                                    "public_html/api")])],
                      rowActions: [CPRowAction(
                        title: "Hapus Subdomain", module: "SubDomain",
                        function: "delsubdomain",
                        paramMap: ["domain": "domain"],
                        destructive: true)]),
            CPSection(title: "Addon Domain", listModule: "AddonDomain",
                      listFunction: "listaddondomains",
                      actions: [CPAction(
                        title: "Tambah Addon Domain",
                        module: "AddonDomain",
                        function: "addaddondomain",
                        fields: [
                            cpField("newdomain", "Domain baru"),
                            cpField("subdomain", "Subdomain internal"),
                            cpField("dir", "Folder dokumen",
                                    "public_html/domainbaru")])],
                      rowActions: [CPRowAction(
                        title: "Hapus Addon Domain",
                        module: "AddonDomain",
                        function: "deladdondomain",
                        paramMap: ["domain": "domain",
                                   "subdomain": "rootdomain"],
                        destructive: true)]),
            CPSection(title: "Alias / Parked Domain", listModule: "Park",
                      listFunction: "listparkeddomains",
                      actions: [CPAction(
                        title: "Tambah Alias", module: "Park",
                        function: "park",
                        fields: [cpField("domain", "Domain alias")])],
                      rowActions: [CPRowAction(
                        title: "Hapus Alias", module: "Park",
                        function: "unpark",
                        paramMap: ["domain": "domain"],
                        destructive: true)]),
            CPSection(title: "Redirect", listModule: "Mime",
                      listFunction: "list_redirects",
                      actions: [CPAction(
                        title: "Buat Redirect", module: "Mime",
                        function: "add_redirect",
                        fields: [
                            cpField("domain", "Domain", mainDomain),
                            cpField("src", "Dari path", "/lama"),
                            cpField("redirect", "Ke URL",
                                    "https://contoh.com/baru"),
                            cpField("type", "Tipe", "permanent"),
                            cpField("redirect_wildcard", "Wildcard 0/1",
                                    "0"),
                            cpField("redirect_www", "www 0/1/2", "1")])],
                      rowActions: [CPRowAction(
                        title: "Hapus Redirect", module: "Mime",
                        function: "delete_redirect",
                        paramMap: ["domain": "domain", "src": "src"],
                        destructive: true)]),
        ]),
        CPModule(id: "dns", title: "DNS Zone Editor",
                 icon: "list.bullet.rectangle", color: .indigo,
                 sections: [
            CPSection(title: "Record DNS", listModule: "ZoneEdit",
                      listFunction: "fetch_zone_records",
                      paramField: cpField("domain", "Domain", mainDomain),
                      actions: [CPAction(
                        title: "Tambah Record", module: "ZoneEdit",
                        function: "add_zone_record",
                        fields: [
                            cpField("domain", "Domain", mainDomain),
                            cpField("name", "Nama", "www"),
                            cpField("type", "Tipe", "A / CNAME / MX / TXT"),
                            cpField("address", "Alamat / nilai"),
                            cpField("ttl", "TTL", "14400"),
                            cpField("preference", "Preference (MX)",
                                    "0")])],
                      rowActions: [CPRowAction(
                        title: "Hapus Record", module: "ZoneEdit",
                        function: "remove_zone_record",
                        paramMap: ["domain": "=\(mainDomain)",
                                   "line": "line"],
                        destructive: true)]),
        ]),
        CPModule(id: "ssl", title: "SSL / TLS", icon: "lock.shield",
                 color: .green, sections: [
            CPSection(title: "Sertifikat Terpasang", listModule: "SSL",
                      listFunction: "installed_hosts"),
            CPSection(title: "Semua Sertifikat", listModule: "SSL",
                      listFunction: "list_certs",
                      actions: [
                        CPAction(title: "Jalankan AutoSSL",
                                 module: "SSL",
                                 function: "start_autossl_check"),
                        CPAction(title: "Paksa HTTPS (Force Redirect)",
                                 module: "SSL",
                                 function: "toggle_ssl_redirect_for_domains",
                                 fields: [
                                    cpField("domain", "Domain",
                                            mainDomain),
                                    cpField("enable", "1 nyala / 0 mati",
                                            "1")]),
                      ]),
            CPSection(title: "Masalah AutoSSL", listModule: "SSL",
                      listFunction: "get_autossl_problems"),
        ]),
        CPModule(id: "email", title: "Email", icon: "envelope",
                 color: .orange, sections: [
            CPSection(title: "Akun Email", listModule: "Email",
                      listFunction: "list_pops",
                      actions: [
                        CPAction(title: "Buat Akun Email", module: "Email",
                                 function: "add_pop",
                                 fields: [
                                    cpField("email", "Alamat email",
                                            "nama@\(mainDomain)"),
                                    cpField("password", "Password",
                                            secure: true),
                                    cpField("quota", "Kuota MB (0=tak "
                                            + "terbatas)", "0")]),
                        CPAction(title: "Ganti Password", module: "Email",
                                 function: "passwd_pop",
                                 fields: [
                                    cpField("email", "Alamat email"),
                                    cpField("password", "Password baru",
                                            secure: true)]),
                        CPAction(title: "Ubah Kuota", module: "Email",
                                 function: "edit_pop_quota",
                                 fields: [
                                    cpField("email", "Alamat email"),
                                    cpField("quota", "Kuota MB", "1024")]),
                      ],
                      rowActions: [CPRowAction(
                        title: "Hapus Akun", module: "Email",
                        function: "delete_pop",
                        paramMap: ["email": "email"], destructive: true)]),
            CPSection(title: "Forwarder", listModule: "Email",
                      listFunction: "list_forwarders",
                      listParams: ["domain": mainDomain],
                      actions: [CPAction(
                        title: "Buat Forwarder", module: "Email",
                        function: "add_forwarder",
                        fields: [
                            cpField("email", "Dari alamat"),
                            cpField("fwdopt", "Opsi", "fwd"),
                            cpField("fwdemail", "Ke alamat tujuan")])],
                      rowActions: [CPRowAction(
                        title: "Hapus Forwarder", module: "Email",
                        function: "delete_forwarder",
                        paramMap: ["address": "dest",
                                   "forwarder": "forward"],
                        destructive: true)]),
            CPSection(title: "Autoresponder", listModule: "Email",
                      listFunction: "list_auto_responders",
                      actions: [CPAction(
                        title: "Buat Autoresponder", module: "Email",
                        function: "add_auto_responder",
                        fields: [
                            cpField("email", "Alamat email"),
                            cpField("from", "Nama pengirim"),
                            cpField("subject", "Subjek"),
                            cpField("body", "Isi balasan otomatis"),
                            cpField("interval", "Jeda jam", "8")])],
                      rowActions: [CPRowAction(
                        title: "Hapus Autoresponder", module: "Email",
                        function: "delete_auto_responder",
                        paramMap: ["email": "email"], destructive: true)]),
            CPSection(title: "Filter Email", listModule: "Email",
                      listFunction: "list_filters",
                      actions: [CPAction(
                        title: "Buat Filter", module: "Email",
                        function: "store_filter",
                        fields: [
                            cpField("filtername", "Nama filter"),
                            cpField("action-1", "Aksi", "deliver"),
                            cpField("dest-1", "Tujuan"),
                            cpField("part-1", "Bagian", "$header_from:"),
                            cpField("match-1", "Cocok", "contains"),
                            cpField("val-1", "Nilai")])],
                      rowActions: [CPRowAction(
                        title: "Hapus Filter", module: "Email",
                        function: "delete_filter",
                        paramMap: ["filtername": "filtername"],
                        destructive: true)]),
        ]),
        CPModule(id: "ftp", title: "Akun FTP",
                 icon: "arrow.up.arrow.down.circle", color: .blue,
                 sections: [
            CPSection(title: "Akun FTP", listModule: "Ftp",
                      listFunction: "list_ftp",
                      actions: [
                        CPAction(title: "Buat Akun FTP", module: "Ftp",
                                 function: "add_ftp",
                                 fields: [
                                    cpField("user", "Username FTP"),
                                    cpField("pass", "Password",
                                            secure: true),
                                    cpField("homedir", "Folder",
                                            "public_html"),
                                    cpField("quota", "Kuota MB (0=tak "
                                            + "terbatas)", "0")]),
                        CPAction(title: "Ganti Password FTP", module: "Ftp",
                                 function: "passwd_ftp",
                                 fields: [
                                    cpField("user", "Username FTP"),
                                    cpField("pass", "Password baru",
                                            secure: true)]),
                      ],
                      rowActions: [CPRowAction(
                        title: "Hapus Akun FTP", module: "Ftp",
                        function: "delete_ftp",
                        paramMap: ["user": "user", "destroy": "=0"],
                        destructive: true)]),
        ]),
        CPModule(id: "cron", title: "Cron Job", icon: "clock",
                 color: .pink, sections: [
            CPSection(title: "Jadwal Cron", listModule: "Cron",
                      listFunction: "list_cron",
                      actions: [CPAction(
                        title: "Tambah Cron", module: "Cron",
                        function: "add_line",
                        fields: [
                            cpField("minute", "Menit", "0"),
                            cpField("hour", "Jam", "*"),
                            cpField("day", "Tanggal", "*"),
                            cpField("month", "Bulan", "*"),
                            cpField("weekday", "Hari (0=Minggu)", "*"),
                            cpField("command", "Perintah",
                                    "/usr/bin/php ~/public_html/cron.php")])],
                      rowActions: [CPRowAction(
                        title: "Hapus Cron", module: "Cron",
                        function: "remove_line",
                        paramMap: ["linekey": "linekey"],
                        destructive: true)]),
        ]),
        CPModule(id: "backup", title: "Backup",
                 icon: "externaldrive.badge.timemachine", color: .brown,
                 sections: [
            CPSection(title: "Backup Penuh", listModule: "Backup",
                      listFunction: "list_full_backups",
                      actions: [
                        CPAction(title: "Buat Backup Penuh ke Home",
                                 module: "Backup",
                                 function: "fullbackup_to_homedir",
                                 fields: [cpField(
                                    "email", "Email notifikasi (opsional)")]),
                        CPAction(title: "Buat Backup Penuh via FTP",
                                 module: "Backup",
                                 function: "fullbackup_to_ftp",
                                 fields: [
                                    cpField("host", "Host FTP"),
                                    cpField("user", "User FTP"),
                                    cpField("pass", "Password FTP",
                                            secure: true),
                                    cpField("dir", "Folder tujuan", "/"),
                                    cpField("port", "Port", "21")]),
                      ]),
            CPSection(title: "Backup Database", listModule: "Backup",
                      listFunction: "list_backups",
                      actions: [CPAction(
                        title: "Unduh Info Backup", module: "Backup",
                        function: "get_backup_info")]),
        ]),
        CPModule(id: "php", title: "PHP", icon: "chevron.left.forwardslash.chevron.right",
                 color: .purple, sections: [
            CPSection(title: "Versi PHP per Domain", listModule: "LangPHP",
                      listFunction: "php_get_vhost_versions",
                      actions: [CPAction(
                        title: "Ubah Versi PHP Domain", module: "LangPHP",
                        function: "php_set_vhost_version",
                        fields: [
                            cpField("vhost", "Domain", mainDomain),
                            cpField("version", "Versi", "ea-php82")])]),
            CPSection(title: "Versi Default Sistem", listModule: "LangPHP",
                      listFunction: "php_get_system_default_version"),
            CPSection(title: "Ekstensi / Info PHP", listModule: "LangPHP",
                      listFunction: "php_get_installed_versions"),
        ]),
        CPModule(id: "logs", title: "Logs & Statistik",
                 icon: "chart.bar", color: .cyan, sections: [
            CPSection(title: "Error Log Terakhir", listModule: "LogManager",
                      listFunction: "get_last_error_logs",
                      listParams: ["domain": mainDomain]),
            CPSection(title: "Statistik Visitor", listModule: "Stats",
                      listFunction: "get_site_stats",
                      listParams: ["domain": mainDomain]),
            CPSection(title: "Bandwidth", listModule: "Bandwidth",
                      listFunction: "query",
                      listParams: ["grouping": "domain"]),
            CPSection(title: "Kuota Akun", listModule: "Quota",
                      listFunction: "get_quota_info"),
        ]),
        CPModule(id: "security", title: "Keamanan", icon: "shield",
                 color: .red, sections: [
            CPSection(title: "IP Blocker", listModule: "IPBlock",
                      listFunction: "list",
                      actions: [CPAction(
                        title: "Blokir IP", module: "IPBlock",
                        function: "add",
                        fields: [cpField("ip", "Alamat IP / range")])],
                      rowActions: [CPRowAction(
                        title: "Buka Blokir", module: "IPBlock",
                        function: "remove",
                        paramMap: ["ip": "ip"], destructive: true)]),
            CPSection(title: "Hotlink Protection", listModule: "Hotlink",
                      listFunction: "get_hotlink_protection",
                      actions: [
                        CPAction(title: "Nyalakan Hotlink Protection",
                                 module: "Hotlink", function: "enable",
                                 fields: [
                                    cpField("urls", "URL yang diizinkan",
                                            "https://\(mainDomain)"),
                                    cpField("extensions", "Ekstensi",
                                            "jpg,jpeg,png,gif"),
                                    cpField("redirect_url",
                                            "Redirect (opsional)")]),
                        CPAction(title: "Matikan Hotlink Protection",
                                 module: "Hotlink", function: "disable"),
                      ]),
            CPSection(title: "SSH Keys", listModule: "SSH",
                      listFunction: "list_keys",
                      actions: [
                        CPAction(title: "Generate Key Pair", module: "SSH",
                                 function: "gen_key",
                                 fields: [
                                    cpField("name", "Nama key"),
                                    cpField("password", "Passphrase "
                                            + "(opsional)", secure: true),
                                    cpField("keytype", "Tipe", "ed25519")]),
                        CPAction(title: "Impor Public Key", module: "SSH",
                                 function: "import_key",
                                 fields: [
                                    cpField("name", "Nama key"),
                                    cpField("public_key", "Public key "
                                            + "OpenSSH")]),
                      ],
                      rowActions: [
                        CPRowAction(title: "Authorize Key", module: "SSH",
                                    function: "authorize_key",
                                    paramMap: ["name": "name"]),
                        CPRowAction(title: "Hapus Key", module: "SSH",
                                    function: "delete_key",
                                    paramMap: ["name": "name"],
                                    destructive: true),
                      ]),
        ]),
        CPModule(id: "apps", title: "WordPress / Installer",
                 icon: "square.grid.2x2", color: .blue, sections: [
            CPSection(title: "Instalasi WordPress",
                      listModule: "WordPressInstanceManager",
                      listFunction: "get_instances"),
            CPSection(title: "Softaculous",
                      listModule: "Softaculous",
                      listFunction: "get_installations"),
        ]),
    ]
}

// MARK: - Dashboard Liquid Glass

struct CPanelDashboardView: View {
    let profile: HostProfile
    @State var online: Bool? = nil
    @State var quotaRows: [[String: Any]] = []
    @State var statusText = "Memeriksa hosting…"
    @State var mainDomain = ""

    var client: CPanelClient { CPanelClient(profile: profile) }
    var domain: String {
        mainDomain.isEmpty ? client.cleanHost : mainDomain
    }

    var body: some View {
        ZStack {
            CPBackground()
            ScrollView {
                VStack(spacing: 16) {
                    headerCard
                    quotaCard
                    moduleGrid
                }
                .padding(16)
            }
        }
        .navigationTitle(profile.name)
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
        .refreshable { await load() }
    }

    var headerCard: some View {
        HStack(spacing: 12) {
            MJRIconTile(systemName: "rectangle.3.group",
                        accent: MJRAccent.teal, size: 52)
            VStack(alignment: .leading, spacing: 3) {
                Text(domain).font(.headline).lineLimit(1)
                HStack(spacing: 6) {
                    Circle()
                        .fill(online == true ? Color.green
                              : online == false ? Color.red : Color.gray)
                        .frame(width: 9, height: 9)
                    Text(online == true ? "Online · \(profile.user)"
                         : online == false ? "Tidak terhubung"
                         : "Memeriksa…")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
                if online == false {
                    Text(statusText).font(.caption).foregroundStyle(.red)
                }
            }
            Spacer()
        }
        .padding(16)
        .cpGlass()
    }

    func quotaIcon(_ title: String) -> String {
        let t = title.lowercased()
        if t.contains("disk") || t.contains("storage")
            || t.contains("space") { return "internaldrive" }
        if t.contains("bandwidth") || t.contains("transfer") {
            return "arrow.up.arrow.down"
        }
        if t.contains("email") || t.contains("mail") {
            return "envelope"
        }
        if t.contains("database") || t.contains("mysql") {
            return "cylinder"
        }
        if t.contains("domain") { return "globe" }
        if t.contains("inode") || t.contains("file") {
            return "doc.on.doc"
        }
        if t.contains("cpu") { return "cpu" }
        if t.contains("memory") || t.contains("ram") {
            return "memorychip"
        }
        return "gauge.with.dots.needle.50percent"
    }

    var quotaCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                MJRPlainIcon(
                    systemName: "gauge.with.dots.needle.50percent",
                    accent: MJRAccent.teal, size: 20)
                Text("Kuota Hosting").font(.headline)
            }
            if quotaRows.isEmpty {
                Text(online == nil ? "Memuat kuota…"
                     : "Kuota tidak terbaca dari API hosting ini.")
                    .font(.subheadline).foregroundStyle(.secondary)
            } else {
                ForEach(Array(quotaRows.prefix(6).enumerated()),
                        id: \.offset) { _, row in
                    HStack(spacing: 10) {
                        MJRPlainIcon(
                            systemName: quotaIcon(cpRowTitle(row)),
                            accent: MJRAccent.teal, size: 18)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(cpRowTitle(row))
                                .font(.subheadline.bold())
                            Text(cpRowSubtitle(row))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .cpGlass()
    }

    var moduleGrid: some View {
        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()),
                            GridItem(.flexible())], spacing: 12) {
            NavigationLink {
                CPanelFileManagerView(profile: profile, dir: "public_html")
            } label: {
                moduleTile(title: "File Manager", icon: "folder",
                           color: .blue)
            }
            .buttonStyle(.plain)
            ForEach(cpModules(mainDomain: domain)) { module in
                NavigationLink {
                    CPanelModuleView(profile: profile, module: module)
                } label: {
                    moduleTile(title: module.title, icon: module.icon,
                               color: module.color)
                }
                .buttonStyle(.plain)
            }
        }
    }

    func moduleTile(title: String, icon: String, color: Color) -> some View {
        VStack(spacing: 8) {
            MJRIconTile(systemName: icon, accent: color, size: 46)
            Text(title)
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

    func load() async {
        do {
            let domains = try await client.call(
                "DomainInfo", "list_domains")
            let rows = cpRows(domains)
            if let main = rows.first.flatMap({ cpString($0["main_domain"]) }) {
                mainDomain = main
            }
            online = true
            statusText = "Terhubung"
        } catch {
            online = false
            statusText = error.localizedDescription
        }
        if let quota = try? await client.call("Quota", "get_quota_info") {
            quotaRows = cpRows(quota)
        } else if let stats = try? await client.call(
            "StatsBar", "get_stats",
            ["display": "diskusage|bandwidthusage|inodes"]) {
            quotaRows = cpRows(stats)
        }
    }
}

// MARK: - Modul generik

typealias PanelCall = (String, String, [String: String]) async throws -> Any

struct CPanelModuleView: View {
    let module: CPModule
    let call: PanelCall
    init(profile: HostProfile, module: CPModule) {
        self.module = module
        let client = CPanelClient(profile: profile)
        self.call = { try await client.call($0, $1, $2) }
    }
    init(module: CPModule, call: @escaping PanelCall) {
        self.module = module
        self.call = call
    }

    var body: some View {
        ZStack {
            CPBackground()
            ScrollView {
                VStack(spacing: 16) {
                    ForEach(module.sections) { section in
                        CPanelSectionView(section: section, call: call)
                    }
                }
                .padding(16)
            }
        }
        .navigationTitle(module.title)
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct CPanelSectionView: View {
    let section: CPSection
    let call: PanelCall
    @State var rows: [[String: Any]] = []
    @State var error: String?
    @State var loading = true
    @State var paramValue = ""
    @State var activeAction: CPAction?
    @State var message: String?
    @State var detailRow: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(section.title).font(.headline)
                Spacer()
                if loading { ProgressView().controlSize(.small) }
                Button {
                    Task { await load() }
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
            }
            if let field = section.paramField {
                HStack {
                    TextField(field.placeholder.isEmpty
                              ? field.label : field.placeholder,
                              text: $paramValue)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .padding(10)
                        .background(.white.opacity(0.55),
                                    in: RoundedRectangle(cornerRadius: 10))
                    Button("Muat") { Task { await load() } }
                        .buttonStyle(.borderedProminent)
                }
            }
            if let error {
                Label("Tidak tersedia di hosting ini: \(error)",
                      systemImage: "exclamationmark.triangle")
                    .font(.caption).foregroundStyle(.orange)
            } else if rows.isEmpty && !loading {
                Text("Kosong.").font(.subheadline)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                    HStack(alignment: .top, spacing: 10) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(cpRowTitle(row))
                                .font(.subheadline.bold()).lineLimit(1)
                            let sub = cpRowSubtitle(row)
                            if !sub.isEmpty {
                                Text(sub).font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(3)
                            }
                        }
                        Spacer()
                        Menu {
                            Button("Lihat Detail") {
                                detailRow = cpPretty(row)
                            }
                            ForEach(section.rowActions) { action in
                                Button(action.title,
                                       role: action.destructive
                                        ? .destructive : nil) {
                                    Task { await runRow(action, row) }
                                }
                            }
                        } label: {
                            Image(systemName: "ellipsis.circle")
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 4)
                    if row.count > 0 { Divider().opacity(0.4) }
                }
            }
            if !section.actions.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(section.actions) { action in
                            Button(action.title) { activeAction = action }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                        }
                    }
                }
            }
            if let message {
                Text(message).font(.caption).foregroundStyle(.green)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .cpGlass()
        .task {
            if let field = section.paramField {
                paramValue = field.placeholder
            }
            await load()
        }
        .sheet(item: $activeAction) { action in
            CPanelActionForm(action: action, call: call) { result in
                message = result
                Task { await load() }
            }
        }
        .sheet(isPresented: Binding(
            get: { detailRow != nil },
            set: { if !$0 { detailRow = nil } })) {
            NavigationStack {
                ScrollView {
                    Text(detailRow ?? "")
                        .font(.caption.monospaced())
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding()
                        .textSelection(.enabled)
                }
                .navigationTitle("Detail")
                .navigationBarTitleDisplayMode(.inline)
            }
            .presentationDetents([.medium, .large])
        }
    }

    func load() async {
        loading = true
        error = nil
        var params = section.listParams
        if let field = section.paramField {
            params[field.key] = paramValue.isEmpty
                ? field.placeholder : paramValue
        }
        do {
            let data = try await call(
                section.listModule, section.listFunction, params)
            rows = cpRows(data)
        } catch {
            rows = []
            self.error = error.localizedDescription
        }
        loading = false
    }

    func runRow(_ action: CPRowAction, _ row: [String: Any]) async {
        var params: [String: String] = [:]
        for (param, source) in action.paramMap {
            if source.hasPrefix("=") {
                params[param] = String(source.dropFirst())
            } else if let value = cpString(row[source]) {
                params[param] = value
            }
        }
        do {
            _ = try await call(action.module, action.function, params)
            message = "\(action.title): berhasil."
            await load()
        } catch {
            message = "\(action.title) gagal: "
                + error.localizedDescription
        }
    }
}

struct CPanelActionForm: View {
    let action: CPAction
    let call: PanelCall
    var onDone: (String) -> Void
    @Environment(\.dismiss) var dismiss
    @State var values: [String: String] = [:]
    @State var busy = false
    @State var error: String?

    var body: some View {
        NavigationStack {
            Form {
                Section(header: MJRSectionHeader(title: action.title, systemName: "wrench.and.screwdriver", accent: MJRAccent.teal)) {
                    ForEach(action.fields) { field in
                        if field.secure {
                            SecureField(field.label, text: binding(field))
                        } else {
                            TextField(field.placeholder.isEmpty
                                      ? field.label : field.placeholder,
                                      text: binding(field))
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                        }
                    }
                    if action.fields.isEmpty {
                        Text("Jalankan \(action.module)::\(action.function) "
                             + "di hosting ini?")
                    }
                }
                if let error {
                    Text(error).font(.caption).foregroundStyle(.red)
                }
            }
            .navigationTitle(action.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Batal") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(busy ? "Menjalankan…" : "Jalankan") { run() }
                        .disabled(busy)
                }
            }
            .onAppear {
                for field in action.fields where values[field.key] == nil {
                    values[field.key] = field.placeholder
                }
            }
        }
    }

    func binding(_ field: CPField) -> Binding<String> {
        Binding(get: { values[field.key] ?? "" },
                set: { values[field.key] = $0 })
    }

    func run() {
        busy = true
        error = nil
        Task {
            var params = action.fixed
            for field in action.fields {
                let value = (values[field.key] ?? "")
                    .trimmingCharacters(in: .whitespaces)
                if !value.isEmpty { params[field.key] = value }
            }
            do {
                let data = try await call(
                    action.module, action.function, params)
                let detail = cpPretty(data)
                onDone("\(action.title): berhasil."
                       + (detail == "{}" || detail == "[]"
                          ? "" : " \(String(detail.prefix(300)))"))
                dismiss()
            } catch {
                self.error = error.localizedDescription
            }
            busy = false
        }
    }
}

// MARK: - File Manager (layout B + Liquid Glass)

struct CPFileEntry: Identifiable {
    let name: String
    let isDir: Bool
    let sizeText: String
    var sizeBytes: Int64 = 0
    let perms: String
    let mtime: String
    var id: String { name }
}

let cpBinaryExtensions: Set<String> = [
    "zip", "tar", "gz", "tgz", "bz2", "xz", "7z", "rar", "iso",
    "img", "dmg", "exe", "dll", "so", "dylib", "apk", "ipa", "pdf",
    "jpg", "jpeg", "png", "gif", "webp", "heic", "mp4", "mov",
    "mkv", "avi", "mp3", "wav", "flac", "ogg", "bin", "dat", "db",
    "sqlite", "sqlite3", "keystore", "p12", "der", "docx", "xlsx",
    "pptx", "odt", "epub", "mobi", "woff", "woff2", "ttf", "otf",
]

/// File biner atau besar: jangan lewat get_file_content cPanel
/// (teks, merusak biner); arahkan ke FTP/SFTP.
func cpIsBinaryOrLarge(name: String, sizeBytes: Int64) -> Bool {
    let ext = (name as NSString).pathExtension.lowercased()
    return cpBinaryExtensions.contains(ext)
        || sizeBytes > 2 * 1024 * 1024
}

func cpHostMatches(_ profileHost: String,
                   _ targetHost: String) -> Bool {
    let a = panelCleanHost(profileHost).lowercased()
    let b = panelCleanHost(targetHost).lowercased()
    if a.isEmpty || b.isEmpty { return false }
    return a == b || a.hasSuffix("." + b) || b.hasSuffix("." + a)
}

/// Petakan folder cPanel (relatif home, mis. public_html/sub) ke
/// path awal profile FTP/SFTP tujuan.
func cpMappedPath(target: HostProfile, cpanelDir: String) -> String {
    let dir = cpanelDir.trimmingCharacters(
        in: CharacterSet(charactersIn: "/"))
    if target.type == .ftp { return dir }
    var base = target.path.trimmingCharacters(in: .whitespaces)
    while base.hasSuffix("/") && base.count > 1 {
        base.removeLast()
    }
    if base.isEmpty || base == "/" { return "/" + dir }
    if base.hasSuffix("/" + dir) || base == dir { return base }
    return base + "/" + dir
}

struct CPanelFileManagerView: View {
    @EnvironmentObject var store: Store
    let profile: HostProfile
    @State var dir: String
    @State var binaryPromptName: String?
    @State var binaryPromptDir = ""
    @State var openTarget: HostProfile?
    @State var creatingFtp: HostProfile?

    var matchingProfiles: [HostProfile] {
        store.profiles.filter {
            ($0.type == .ftp || $0.isSSH)
                && cpHostMatches($0.host, profile.host)
        }
    }
    @State var entries: [CPFileEntry] = []
    @State var loading = true
    @State var error: String?
    @State var message: String?
    @State var showUpload = false
    @State var newName = ""
    @State var promptKind: String? // folder | file | rename:<name> | chmod:<name>
    @State var editing: CPFileEntry?
    @State var editText = ""
    @State var editLoading = false
    // Generasi load: hasil load lama tidak boleh menimpa daftar baru
    // (mis. arsip hasil Kompres ZIP hilang sampai folder dibuka ulang).
    @State var loadGeneration = 0
    @State var highlightName: String?

    var client: CPanelClient { CPanelClient(profile: profile) }

    var binaryPromptMessage: String {
        var text: String = "\(binaryPromptName ?? "File ini") tidak "
            + "diunduh/diunggah lewat get_file_content "
            + "cPanel karena jalur itu teks dan merusak file "
            + "biner. Pakai FTP/SFTP ke folder "
            + "\(binaryPromptDir)."
        if matchingProfiles.isEmpty {
            text += " Belum ada profile FTP/SFTP dengan host "
                + "cocok (\(profile.host)); buat profile "
                + "FTP terisi host cPanel ini, password "
                + "FTP diisi sendiri di editor."
        }
        return text
    }

    var body: some View {
        ZStack {
            CPBackground()
            VStack(spacing: 12) {
                pathBar
                if loading {
                    ProgressView("Memuat \(dir)…")
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if let error {
                    MJREmptyState(
                        title: "Tidak bisa membuka folder",
                        systemName: "folder.badge.questionmark",
                        accent: MJRAccent.red,
                        message: error)
                        .frame(maxWidth: .infinity,
                               maxHeight: .infinity)
                } else {
                    ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: 8) {
                            ForEach(entries) { entry in
                                fileRow(entry).id(entry.name)
                            }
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
                    .onChange(of: highlightName) { newValue in
                        if let newValue {
                            withAnimation {
                                proxy.scrollTo(newValue, anchor: .center)
                            }
                        }
                    }
                    }
                    footerBar
                }
                if let message {
                    Text(message).font(.caption)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 16)
                        .lineLimit(3)
                }
            }
            .padding(.vertical, 12)
        }
        .navigationTitle("File Manager")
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
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
            }
        }
        .task { await load() }
        .confirmationDialog(
            "File biner / besar",
            isPresented: Binding(
                get: { binaryPromptName != nil },
                set: { if !$0 { binaryPromptName = nil } }),
            titleVisibility: .visible
        ) {
            ForEach(matchingProfiles) { target in
                Button("Buka \(target.name) ("
                       + (target.type == .ftp
                            ? target.ftpModeLabel : "SFTP")
                       + ") di \(binaryPromptDir)") {
                    openTarget = target
                    binaryPromptName = nil
                }
            }
            Button("Buat profile FTP (FTPS eksplisit)…") {
                var draft = HostProfile(
                    name: "FTP \(profile.host)", type: .ftp)
                draft.host = panelCleanHost(profile.host)
                draft.port = 21
                draft.user = profile.user
                draft.path = binaryPromptDir
                draft.ftpMode = "explicit"
                draft.ftpProt = "P"
                creatingFtp = draft
                binaryPromptName = nil
            }
            Button("Batal", role: .cancel) {
                binaryPromptName = nil
            }
        } message: {
            Text(binaryPromptMessage)
        }
        .navigationDestination(item: $openTarget) { target in
            if target.type == .ftp {
                RemoteBrowserView(
                    profile: target,
                    initialPath: cpMappedPath(
                        target: target,
                        cpanelDir: binaryPromptDir))
            } else {
                BrowserView(
                    profile: target,
                    path: cpMappedPath(
                        target: target,
                        cpanelDir: binaryPromptDir))
            }
        }
        .sheet(item: $creatingFtp) { draft in
            ProfileEditor(profile: draft)
        }
        .fileImporter(isPresented: $showUpload,
                      allowedContentTypes: [.item],
                      allowsMultipleSelection: true) { result in
            if case .success(let urls) = result {
                Task { await upload(urls) }
            }
        }
        .alert(promptTitle, isPresented: Binding(
            get: { promptKind != nil },
            set: { if !$0 { promptKind = nil } })) {
            TextField(promptPlaceholder, text: $newName)
                .textInputAutocapitalization(.never)
            Button("Batal", role: .cancel) { promptKind = nil }
            Button("OK") { Task { await runPrompt() } }
        }
        .sheet(item: $editing) { entry in
            NavigationStack {
                Group {
                    if editLoading {
                        ProgressView("Memuat file…")
                    } else {
                        TextEditor(text: $editText)
                            .font(.caption.monospaced())
                    }
                }
                .navigationTitle(entry.name)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Tutup") { editing = nil }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Simpan") {
                            Task { await saveEdit(entry) }
                        }
                        .disabled(editLoading)
                    }
                }
            }
        }
    }

    var promptTitle: String {
        switch promptKind {
        case "folder": return "Folder Baru"
        case "file": return "File Baru"
        case let kind? where kind.hasPrefix("rename:"): return "Ganti Nama"
        case let kind? where kind.hasPrefix("chmod:"): return "Permission"
        default: return ""
        }
    }

    var promptPlaceholder: String {
        switch promptKind {
        case "chmod:": return "644"
        case let kind? where kind.hasPrefix("rename:"):
            return "nama baru"
        default: return "nama"
        }
    }

    var pathBar: some View {
        HStack(spacing: 8) {
            Button {
                dir = parentDirPath(of: "/" + dir)
                    .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
                if dir.isEmpty { dir = "public_html" }
                Task { await load() }
            } label: {
                Image(systemName: "chevron.up")
            }
            .disabled(dir == "public_html" || dir.isEmpty)
            MJRPlainIcon(systemName: "folder", accent: MJRAccent.orange, size: 18)
            Text(dir).font(.subheadline.monospaced()).lineLimit(1)
            Spacer()
            Button { Task { await load() } } label: {
                Image(systemName: "arrow.clockwise")
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .cpGlass(radius: 16)
        .padding(.horizontal, 16)
    }

    var footerBar: some View {
        HStack {
            Text("\(entries.count) item · "
                 + "\(entries.filter { $0.isDir }.count) folder")
                .font(.caption).foregroundStyle(.secondary)
            Spacer()
            Button("Upload") { showUpload = true }
                .font(.caption.bold())
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .cpGlass(radius: 16)
        .padding(.horizontal, 16)
    }

    func fileRow(_ entry: CPFileEntry) -> some View {
        HStack(spacing: 12) {
            MJRFileIconView(name: entry.name, isDir: entry.isDir,
                            size: 38)
            VStack(alignment: .leading, spacing: 2) {
                Text(entry.name).font(.subheadline.bold()).lineLimit(1)
                Text([entry.sizeText, entry.perms, entry.mtime]
                    .filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.caption).foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer()
            Menu {
                if !entry.isDir {
                    Button { Task { await openEdit(entry) } } label: {
                        Label("Edit", systemImage: "pencil")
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
                    Label("Ganti Nama",
                          systemImage: "pencil.line")
                }
                Button {
                    newName = entry.perms
                    promptKind = "chmod:\(entry.name)"
                } label: {
                    Label("Permission", systemImage: "lock.shield")
                }
                Button { Task { await compress(entry) } } label: {
                    Label("Kompres ZIP", systemImage: "archivebox")
                }
                if entry.name.hasSuffix(".zip")
                    || entry.name.hasSuffix(".tar.gz")
                    || entry.name.hasSuffix(".tgz") {
                    Button { Task { await extract(entry) } } label: {
                        Label("Ekstrak di Sini",
                              systemImage: "archivebox")
                    }
                }
                Button(role: .destructive) {
                    Task { await delete(entry) }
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
        .overlay(
            RoundedRectangle(cornerRadius: 16)
                .stroke(highlightName == entry.name
                        ? Color.accentColor : Color.clear,
                        lineWidth: 2))
        .contentShape(Rectangle())
        .onTapGesture {
            if entry.isDir {
                dir = dir + "/" + entry.name
                Task { await load() }
            } else {
                Task { await openEdit(entry) }
            }
        }
    }

    func load() async {
        loadGeneration += 1
        let generation = loadGeneration
        let targetDir = dir
        loading = true
        error = nil
        do {
            let data = try await client.call(
                "Fileman", "list_files",
                ["dir": targetDir, "show_hidden": "1"])
            guard generation == loadGeneration,
                  targetDir == dir else { return }
            entries = cpRows(data).compactMap { row in
                guard let name = cpString(row["file"]),
                      name != ".", name != ".." else { return nil }
                let type = cpString(row["type"]) ?? ""
                return CPFileEntry(
                    name: name,
                    isDir: type == "dir",
                    sizeText: cpString(row["humansize"])
                        ?? cpString(row["size"]) ?? "",
                    sizeBytes: Int64(cpString(row["size"]) ?? "")
                        ?? 0,
                    perms: cpString(row["nicemode"])
                        ?? cpString(row["mode"]) ?? "",
                    mtime: cpString(row["humantime"])
                        ?? cpString(row["mtime"]) ?? "")
            }
            .sorted {
                if $0.isDir != $1.isDir { return $0.isDir }
                return $0.name.lowercased() < $1.name.lowercased()
            }
        } catch {
            guard generation == loadGeneration,
                  targetDir == dir else { return }
            self.error = error.localizedDescription
            entries = []
        }
        if generation == loadGeneration { loading = false }
    }

    func markHighlight(_ name: String) {
        guard entries.contains(where: { $0.name == name }) else { return }
        highlightName = name
        Task {
            try? await Task.sleep(nanoseconds: 10_000_000_000)
            if highlightName == name { highlightName = nil }
        }
    }

    func upload(_ urls: [URL]) async {
        var done: [String] = []
        for url in urls {
            let size = (try? FileManager.default
                .attributesOfItem(atPath: url.path)[.size]
                as? NSNumber)?.int64Value ?? 0
            if cpIsBinaryOrLarge(name: url.lastPathComponent,
                                 sizeBytes: size)
                || size > 5 * 1024 * 1024 {
                binaryPromptName = url.lastPathComponent
                binaryPromptDir = dir
                continue
            }
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            do {
                let data = try Data(contentsOf: url)
                try await client.upload(
                    dir: dir, fileName: url.lastPathComponent, data: data)
                done.append(url.lastPathComponent)
            } catch {
                message = "Upload \(url.lastPathComponent) gagal: "
                    + error.localizedDescription
            }
        }
        if !done.isEmpty {
            message = "Terupload: " + done.joined(separator: ", ")
        }
        await load()
    }

    func openEdit(_ entry: CPFileEntry) async {
        if cpIsBinaryOrLarge(name: entry.name,
                             sizeBytes: entry.sizeBytes) {
            binaryPromptName = entry.name
            binaryPromptDir = dir
            return
        }
        editing = entry
        editLoading = true
        editText = ""
        do {
            let data = try await client.call(
                "Fileman", "get_file_content",
                ["dir": dir, "file": entry.name])
            if let dict = data as? [String: Any] {
                editText = cpString(dict["content"]) ?? cpPretty(dict)
            } else {
                editText = cpString(data) ?? ""
            }
        } catch {
            editText = ""
            message = "Gagal membaca \(entry.name): "
                + error.localizedDescription
        }
        editLoading = false
    }

    func saveEdit(_ entry: CPFileEntry) async {
        do {
            _ = try await client.call(
                "Fileman", "save_file_content",
                ["dir": dir, "file": entry.name, "content": editText])
            message = "\(entry.name) tersimpan."
            editing = nil
            await load()
        } catch {
            message = "Simpan gagal: " + error.localizedDescription
        }
    }

    func download(_ entry: CPFileEntry) async {
        if cpIsBinaryOrLarge(name: entry.name,
                             sizeBytes: entry.sizeBytes) {
            binaryPromptName = entry.name
            binaryPromptDir = dir
            return
        }
        do {
            let data = try await client.call(
                "Fileman", "get_file_content",
                ["dir": dir, "file": entry.name])
            let content: String
            if let dict = data as? [String: Any] {
                content = cpString(dict["content"]) ?? ""
            } else {
                content = cpString(data) ?? ""
            }
            let docs = FileManager.default.urls(
                for: .documentDirectory, in: .userDomainMask).first
            guard let docs else {
                throw RemoteError.message("Folder Local tidak tersedia.")
            }
            try Data(content.utf8).write(
                to: docs.appendingPathComponent(entry.name))
            message = "\(entry.name) terdownload ke Local "
                + "(file teks kecil lewat get_file_content)."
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
                _ = try await client.call(
                    "Fileman", "mkdir", ["path": dir, "name": name])
                message = "Folder \(name) dibuat."
            } else if kind == "file" {
                _ = try await client.call(
                    "Fileman", "save_file_content",
                    ["dir": dir, "file": name, "content": ""])
                message = "File \(name) dibuat."
            } else if kind.hasPrefix("rename:") {
                let old = String(kind.dropFirst("rename:".count))
                try await client.fileOp(
                    "rename", source: dir + "/" + old,
                    dest: dir + "/" + name)
                message = "\(old) → \(name)."
            } else if kind.hasPrefix("chmod:") {
                let target = String(kind.dropFirst("chmod:".count))
                try await client.fileOp(
                    "chmod", source: dir + "/" + target,
                    extra: ["metadata": name])
                message = "Permission \(target) = \(name)."
            }
            await load()
        } catch {
            message = "Gagal: " + error.localizedDescription
        }
    }

    func delete(_ entry: CPFileEntry) async {
        do {
            try await client.fileOp("unlink", source: dir + "/" + entry.name)
            message = "\(entry.name) dihapus."
            await load()
        } catch {
            message = "Hapus gagal: " + error.localizedDescription
        }
    }

    func compress(_ entry: CPFileEntry) async {
        do {
            try await client.fileOp(
                "compress", source: dir + "/" + entry.name,
                dest: dir + "/" + entry.name + ".zip")
            await load()
            markHighlight(entry.name + ".zip")
            message = "Compress selesai: \(entry.name).zip"
        } catch {
            message = "Kompres gagal: " + error.localizedDescription
        }
    }

    func extract(_ entry: CPFileEntry) async {
        do {
            try await client.fileOp(
                "extract", source: dir + "/" + entry.name, dest: dir)
            await load()
            var stem = entry.name
            for ext in [".tar.gz", ".tgz", ".zip"] {
                if stem.lowercased().hasSuffix(ext) {
                    stem = String(stem.dropLast(ext.count))
                    break
                }
            }
            markHighlight(stem)
            message = "Decompress selesai: \(stem) di \(dir)."
        } catch {
            message = "Ekstrak gagal: " + error.localizedDescription
        }
    }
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
            + "Pilih profil cPanel dari chip server di bawah composer "
            + "(tambah dulu di tab SFTP → + → cPanel bila belum ada).")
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
