import Foundation
import Crypto
import Security
import Darwin

// MARK: - Backend file FTP/FTPS, WebDAV, S3-compatible (Mac)
//
// Port dari backend iOS di PanelsViews.swift (tanpa UIKit):
// PanelEntry/RemoteBackend generik + WebDAV PROPFIND/GET/PUT/
// DELETE/MKCOL/MOVE, S3 SigV4 path-style (AWS/R2/MinIO/B2),
// FTP/FTPS socket POSIX + SecureTransport (plain, eksplisit
// AUTH TLS, implisit; pin sertifikat TOFU SHA-256). Helper
// panelCleanHost/panelHTTP/panelJSONError sudah ada di
// MacAIPanels.swift dan dipakai bersama, tidak diduplikasi.
// Kredensial dari field HostProfile (Keychain lewat Store);
// tidak dilog, tidak ditampilkan ulang. Path backend relatif
// tanpa slash awal: FTP/WebDAV relatif root/URL dasar, S3
// "bucket/prefix". Dipakai MacSFTPView + Tes Koneksi
// MacSettings.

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
        throw RemoteError.message(
            "Tes koneksi panel tidak berlaku untuk tipe "
            + profile.type.rawValue + ".")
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
