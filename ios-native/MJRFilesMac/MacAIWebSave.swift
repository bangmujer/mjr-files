import Foundation

// MARK: - Helper AI bersama untuk target macOS native
//
// Di iOS simbol-simbol ini tinggal di AIChatViews.swift /
// FeatureViews.swift (UI iOS, tidak ikut target Mac), padahal
// BrowserEngine.swift (bersama) dan tool AI memanggilnya:
// aiBrowserURL, aiSaveFileURL, aiUniqueFileURL, aiDocumentsURL,
// aiFileSizeText, aiSaveScriptToLibrary. File ini menyediakan
// semuanya dengan semantik yang sama seperti iOS, disesuaikan
// ke Mac:
// - Documents = ~/Documents (di dalam container bila app
//   di-sandbox; FileManager yang menentukan, bukan path
//   hardcode), file AI di Documents/MJR Files/AI[/folder].
// - save_script menulis DUA tempat: UserDefaults scripts_v1
//   (format SavedScript iOS, sumber yang sama dengan menu
//   Script iOS) DAN scripts.json Mac (MacSavedScript di
//   MacScript.swift) supaya script-nya benar-benar muncul di
//   menu Script Mac. Tidak pernah auto-run.
// - web_search/web_fetch jalan dari Mac langsung, tanpa API
//   key dan tanpa kredensial server yang dikirim ke web.

// MARK: - save_file ke Documents/MJR Files/AI
//
// File yang sudah ada TIDAK ditimpa diam-diam: diberi suffix
// " (2)", " (3)", dst, dan nama finalnya disebut di hasil tool.

func aiSanitizeFileComponent(_ raw: String) throws -> String {
    let name = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    let illegal = CharacterSet(charactersIn: "/\\:*?\"<>|")
        .union(.controlCharacters)
    guard !name.isEmpty, name != ".", name != "..",
          name.rangeOfCharacter(from: illegal) == nil,
          !name.contains("..") else {
        throw RemoteError.message(
            "Nama file/folder tidak valid: \(raw). Pakai nama "
            + "sederhana tanpa / atau ..")
    }
    return name
}

func aiDocumentsURL() -> URL {
    FileManager.default.urls(for: .documentDirectory,
                             in: .userDomainMask)[0]
}

func aiSaveFileURL(name: String, folder: String) throws -> URL {
    var dir = aiDocumentsURL()
        .appendingPathComponent("MJR Files", isDirectory: true)
        .appendingPathComponent("AI", isDirectory: true)
    let cleanFolder = folder.trimmingCharacters(
        in: .whitespacesAndNewlines)
    if !cleanFolder.isEmpty {
        for part in cleanFolder.split(separator: "/") {
            dir = dir.appendingPathComponent(
                try aiSanitizeFileComponent(String(part)),
                isDirectory: true)
        }
    }
    return dir.appendingPathComponent(
        try aiSanitizeFileComponent(name))
}

func aiUniqueFileURL(_ url: URL) -> URL {
    let fm = FileManager.default
    guard fm.fileExists(atPath: url.path) else { return url }
    let ext = url.pathExtension
    let base = url.deletingPathExtension().lastPathComponent
    var n = 2
    while true {
        let candidate = url.deletingLastPathComponent()
            .appendingPathComponent(
                ext.isEmpty ? "\(base) (\(n))"
                    : "\(base) (\(n)).\(ext)")
        if !fm.fileExists(atPath: candidate.path) {
            return candidate
        }
        n += 1
    }
}

// Tulis teks UTF-8 maks 5 MB. Mengembalikan (path relatif
// Documents untuk kartu/hasil tool, ukuran byte).
func aiSaveFileToDocuments(name: String, content: String,
                           folder: String) throws -> (String, Int) {
    let data = Data(content.utf8)
    guard data.count <= 5 * 1024 * 1024 else {
        throw RemoteError.message(
            "Isi file \(data.count) byte melebihi batas 5 MB.")
    }
    let target = aiUniqueFileURL(
        try aiSaveFileURL(name: name, folder: folder))
    try FileManager.default.createDirectory(
        at: target.deletingLastPathComponent(),
        withIntermediateDirectories: true)
    try data.write(to: target, options: .atomic)
    let docs = aiDocumentsURL().path
    let relative = target.path.hasPrefix(docs + "/")
        ? String(target.path.dropFirst(docs.count + 1))
        : target.lastPathComponent
    return (relative, data.count)
}

func aiFileSizeText(_ bytes: Int) -> String {
    if bytes >= 1024 * 1024 {
        return String(format: "%.1f MB",
                      Double(bytes) / 1_048_576)
    }
    if bytes >= 1024 {
        return String(format: "%.1f KB", Double(bytes) / 1024)
    }
    return "\(bytes) B"
}

func aiBrowserURL(_ rawURL: String) throws -> URL {
    var text = rawURL.trimmingCharacters(in: .whitespacesAndNewlines)
    if !text.contains("://") { text = "https://" + text }
    guard let url = URL(string: text),
          let scheme = url.scheme?.lowercased(),
          scheme == "http" || scheme == "https",
          url.host != nil else {
        throw RemoteError.message(
            "URL tidak valid / hanya http(s) yang bisa dibuka: \(rawURL)")
    }
    return url
}

// MARK: - Script Library compat (format SavedScript iOS)
//
// Bentuk persis FeatureViews.swift iOS supaya JSON scripts_v1
// bisa dibaca/ditulis dengan semantik yang sama. Di Mac daftar
// yang DITAMPILKAN menu Script adalah scripts.json
// (MacSavedScript); scripts_v1 di sini lapisan compat untuk
// pemanggil bersama (BrowserEngine.saveScript membaca
// .name/.group/.id dari hasil aiSaveScriptToLibrary).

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

// Bungkus isi file .py jadi heredoc. Sudah terbungkus = apa
// adanya (tidak bungkus dobel). Isi yang mengandung baris
// delimiter persis diganti delimiter lain supaya tidak putus
// di tengah. Sama persis dengan iOS.
func wrapPythonScript(_ text: String) -> String {
    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
    if trimmed.hasPrefix("python3 - <<'") { return text }
    let lines = text.components(separatedBy: "\n")
    var delimiter = "PYEOF"
    while lines.contains(delimiter) { delimiter = "MJR" + delimiter }
    let body = text.hasSuffix("\n") ? text : text + "\n"
    return "python3 - <<'\(delimiter)'\n" + body + delimiter
}

// Nama duplikat diberi " (2)" dst. Sama persis dengan iOS.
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

// Komentar target di awal file .md Timpa, mis.
// <!-- target: /opt/.../file.md --> atau <!-- target=/opt/... -->
// Isi file tidak diubah; komentar hanya dibaca untuk mengisi
// path. Sama seperti parseMdTargetComment iOS (di sini private
// + prefix mac supaya tidak tabrakan bila helper impor iOS
// suatu saat ikut diport).
private func macParseMdTargetComment(_ text: String) -> String? {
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

// Lepas bungkus heredoc shell satu perintah
// (python3 - <<'PYEOF' ... PYEOF / php <<'PHPEOF' ... PHPEOF,
// termasuk delimiter MJRPYEOF/MJRPHPEOF dari
// MacSavedScript.runnableCode). Mengembalikan isi mentahnya,
// atau nil bila bentuknya bukan heredoc tunggal yang utuh
// (baris pertama bukan perintah heredoc, atau baris terakhir
// bukan delimiternya) — pemanggil lalu memakai kode apa adanya.
private func macUnwrapHeredoc(_ code: String,
                              commands: [String]) -> String? {
    var lines = code.components(separatedBy: "\n")
    // Buang baris kosong di ujung (newline penutup lazim).
    while let last = lines.last,
          last.trimmingCharacters(in: .whitespaces).isEmpty {
        lines.removeLast()
    }
    guard lines.count >= 2, let first = lines.first,
          let last = lines.last else { return nil }
    let head = first.trimmingCharacters(in: .whitespaces)
    for command in commands where head.hasPrefix(command) {
        let rest = String(head.dropFirst(command.count))
            .trimmingCharacters(in: .whitespaces)
        // Sisa harus persis: <<'DELIM' / <<DELIM / <<-'DELIM'
        // (tanda "-" opsional, kutip tunggal opsional).
        var tail = rest
        guard tail.hasPrefix("<<") else { continue }
        tail = String(tail.dropFirst(2))
        if tail.hasPrefix("-") { tail = String(tail.dropFirst()) }
        tail = tail.trimmingCharacters(in: .whitespaces)
        if tail.hasPrefix("'") && tail.hasSuffix("'")
            && tail.count >= 2 {
            tail = String(tail.dropFirst().dropLast())
        }
        let delimiter = tail
        guard !delimiter.isEmpty,
              delimiter.allSatisfy({
                  $0.isLetter || $0.isNumber || $0 == "_"
              }),
              last.trimmingCharacters(in: .whitespaces)
                  == delimiter
        else { continue }
        return lines.dropFirst().dropLast()
            .joined(separator: "\n")
    }
    return nil
}

// Bungkus PHP mentah jadi heredoc shell untuk sisi scripts_v1
// (konvensi iOS/BrowserEngine: code SavedScript adalah perintah
// shell, PHP dijalankan `php <<'PHPEOF'`). Sudah terbungkus =
// apa adanya.
private func macWrapPHPScript(_ text: String) -> String {
    if macUnwrapHeredoc(text, commands: ["php"]) != nil {
        return text
    }
    let lines = text.components(separatedBy: "\n")
    var delimiter = "PHPEOF"
    while lines.contains(delimiter) { delimiter = "MJR" + delimiter }
    let body = text.hasSuffix("\n") ? text : text + "\n"
    return "php <<'\(delimiter)'\n" + body + delimiter
}

// Baca scripts.json Mac. File belum ada = daftar kosong.
// File ada tapi tidak ter-decode = error jujur, TIDAK
// ditimpa daftar kosong (menu Script Mac sendiri diam-diam
// menampilkan kosong untuk file rusak; save_script tidak
// boleh ikut menghapus isinya).
private func macLoadMacScripts() throws -> [MacSavedScript] {
    guard let url = MacSupportDir.file("scripts.json") else {
        throw RemoteError.message(
            "Tidak bisa membuka folder Application Support "
            + "untuk scripts.json.")
    }
    guard FileManager.default.fileExists(atPath: url.path)
    else { return [] }
    let data = try Data(contentsOf: url)
    if data.isEmpty { return [] }
    do {
        return try JSONDecoder().decode(
            [MacSavedScript].self, from: data)
    } catch {
        throw RemoteError.message(
            "scripts.json Mac tidak bisa dibaca "
            + "(\(error.localizedDescription)); script tidak "
            + "disimpan supaya daftar lama tidak tertimpa.")
    }
}

private func macPersistMacScripts(
    _ scripts: [MacSavedScript]) throws {
    guard let url = MacSupportDir.file("scripts.json") else {
        throw RemoteError.message(
            "Tidak bisa membuka folder Application Support "
            + "untuk scripts.json.")
    }
    let data = try JSONEncoder().encode(scripts)
    try data.write(to: url, options: .atomic)
}

// MARK: - save_script AI ke menu Script (scripts_v1 + Mac)
//
// Menyimpan langsung ke daftar Script, TIDAK auto-run. Nama
// duplikat default diberi suffix (2) — script lama hanya
// ditimpa bila updateExisting eksplisit true. Keunikan nama
// dicek terhadap GABUNGAN kedua daftar supaya nama final sama
// di scripts_v1 dan scripts.json; updateExisting mengganti
// entri senama di tiap daftar dengan mempertahankan id
// masing-masing daftar (id hasil = id scripts_v1).
//
// Pemetaan kind:
// - python: scripts_v1 = heredoc python3 (konvensi iOS, tidak
//   dobel), Mac = kind python dengan kode Python MENTAH
//   (heredoc dilepas bila ada, karena runnableCode Mac
//   membungkusnya sendiri). Grup default Python.
// - php (kind "php", atau kind shell grup PHP berisi heredoc
//   php dari generator HAR BrowserEngine): Mac = kind php
//   dengan kode PHP mentah hasil lepas heredoc; bila heredoc
//   tidak terdeteksi utuh, Mac tetap kind shell dengan kode
//   apa adanya (jujur: tidak menebak isi PHP-nya).
//   scripts_v1 = heredoc php (dibungkus bila masih mentah).
//   Grup default PHP.
// - timpa/md/markdown: scripts_v1 = file script .md seperti
//   iOS (fileName/targetPath/fileContent, grup default VM).
//   Menu Script Mac TIDAK punya konsep Timpa/file script,
//   jadi sisi Mac disimpan kind shell dengan code = isi .md
//   apa adanya HANYA supaya script-nya terlihat di menu —
//   menjalankannya dari menu Mac akan mengeksekusi markdown
//   sebagai shell, itu BUKAN Timpa. Timpa sungguhan tetap
//   lewat jalur iOS/file script.
// - shell/lainnya: kode apa adanya di kedua daftar, grup
//   default VM.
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
    let group = rawGroup.trimmingCharacters(in: .whitespaces)
    let kindLower = kind.lowercased()

    // Bentuk sisi compat (SavedScript) + sisi Mac
    // (kind/code MacSavedScript) sebelum penamaan final.
    var script: SavedScript
    let macKind: String
    let macCode: String
    switch kindLower {
    case "python":
        script = SavedScript(
            name: name, code: wrapPythonScript(code),
            group: group.isEmpty ? "Python" : group)
        macKind = "python"
        macCode = macUnwrapHeredoc(
            code, commands: ["python3 -", "python -",
                             "python3", "python"]) ?? code
    case "php":
        script = SavedScript(
            name: name, code: macWrapPHPScript(code),
            group: group.isEmpty ? "PHP" : group)
        if let raw = macUnwrapHeredoc(code, commands: ["php"]) {
            macKind = "php"
            macCode = raw
        } else if code.trimmingCharacters(
            in: .whitespacesAndNewlines).hasPrefix("php ") {
            // Diawali perintah php tapi bukan heredoc utuh:
            // jangan tebak, simpan sebagai shell apa adanya.
            macKind = "shell"
            macCode = code
        } else {
            macKind = "php"
            macCode = code
        }
    case "timpa", "md", "markdown":
        let fileName = name.lowercased().hasSuffix(".md")
            ? name : name + ".md"
        var text = code
        if text.hasPrefix("\u{FEFF}") { text.removeFirst() }
        // Sama seperti parseScriptImport iOS untuk .md:
        // komentar target menang, tebakan model_refusal
        // cadangan, selain itu kosong.
        let target = macParseMdTargetComment(text)
            ?? (fileName.contains("model_refusal")
                ? "/opt/hatch-private/prompts/hatch-safety/"
                    + "crates/hatch-safety/prompts/"
                    + "model_refusal_response.md"
                : "")
        script = SavedScript(
            name: name, code: "",
            group: group.isEmpty ? "VM" : group,
            fileName: fileName,
            targetPath: target,
            fileContent: text)
        macKind = "shell"
        macCode = text
    default:
        // Shell apa adanya, kecuali pola generator HAR:
        // kind shell + grup PHP + heredoc php utuh -> kind
        // php mentah di Mac (runnableCode membungkus ulang).
        script = SavedScript(
            name: name, code: code,
            group: group.isEmpty ? "VM" : group)
        if group == "PHP",
           let raw = macUnwrapHeredoc(code, commands: ["php"]) {
            macKind = "php"
            macCode = raw
        } else {
            macKind = "shell"
            macCode = code
        }
    }

    var scripts = loadSavedScripts()
    var macScripts = try macLoadMacScripts()

    let finalName: String
    if updateExisting,
       (scripts.contains(where: { $0.name == name })
        || macScripts.contains(where: { $0.name == name })) {
        finalName = name
    } else {
        finalName = uniqueScriptName(
            name,
            existing: Set(scripts.map(\.name))
                .union(macScripts.map(\.name)))
    }
    script.name = finalName

    if updateExisting,
       let index = scripts.firstIndex(
        where: { $0.name == finalName }) {
        script.id = scripts[index].id
        scripts[index] = script
    } else {
        scripts.append(script)
    }

    var macScript = MacSavedScript(
        name: finalName, kind: macKind,
        group: script.group, code: macCode)
    if updateExisting,
       let index = macScripts.firstIndex(
        where: { $0.name == finalName }) {
        macScript.id = macScripts[index].id
        macScripts[index] = macScript
    } else {
        macScripts.append(macScript)
    }

    // Tulis scripts.json dulu: bila gagal, error naik dan
    // scripts_v1 belum berubah. UserDefaults sesudahnya
    // praktis tidak bisa gagal.
    try macPersistMacScripts(macScripts)
    persistSavedScripts(scripts)
    return script
}

// MARK: - Alat browser AI (web_search / web_fetch)
//
// Dijalankan dari Mac langsung (URLSession, tanpa API key dan
// tanpa kredensial server). web_search memakai DuckDuckGo
// Lite (tanpa key), web_fetch mengambil halaman lewat browser
// lokal ber-JavaScript (BrowserStore) dan jatuh ke fetch biasa
// bila gagal.

private func aiRegexReplace(_ text: String, _ pattern: String,
                            _ template: String) -> String {
    guard let re = try? NSRegularExpression(
        pattern: pattern, options: [.caseInsensitive, .dotMatchesLineSeparators])
    else { return text }
    return re.stringByReplacingMatches(
        in: text, range: NSRange(text.startIndex..., in: text),
        withTemplate: template)
}

private func aiDecodeEntities(_ text: String) -> String {
    var out = text
    if let re = try? NSRegularExpression(pattern: #"&#(\d+);"#) {
        var result = ""
        var last = out.startIndex
        for m in re.matches(in: out,
                            range: NSRange(out.startIndex..., in: out)) {
            guard let r = Range(m.range, in: out),
                  let nr = Range(m.range(at: 1), in: out),
                  let code = UInt32(out[nr]),
                  let scalar = UnicodeScalar(code) else { continue }
            result += out[last..<r.lowerBound]
            result.append(Character(scalar))
            last = r.upperBound
        }
        result += out[last...]
        out = result
    }
    for (entity, ch) in [("&nbsp;", " "), ("&lt;", "<"), ("&gt;", ">"),
                         ("&quot;", "\""), ("&#39;", "'"),
                         ("&apos;", "'"), ("&amp;", "&")] {
        out = out.replacingOccurrences(of: entity, with: ch)
    }
    return out
}

// HTML -> teks bersih: buang script/style/head, tag jadi spasi/baris.
private func aiHTMLClean(_ html: String) -> String {
    var text = aiRegexReplace(
        html, #"<(script|style|noscript|svg|head)[^>]*>.*?</\1>"#, " ")
    text = aiRegexReplace(text, #"(?i)<br\s*/?>|</(p|div|li|tr|h[1-6]|section|article)>"#, "\n")
    text = aiRegexReplace(text, #"<[^>]+>"#, " ")
    text = aiDecodeEntities(text)
    let lines = text.components(separatedBy: "\n").map { line in
        line.split(whereSeparator: { $0 == " " || $0 == "\t" })
            .joined(separator: " ")
    }
    var out: [String] = []
    var blank = false
    for line in lines {
        if line.isEmpty {
            if !blank && !out.isEmpty { out.append("") }
            blank = true
        } else {
            out.append(line)
            blank = false
        }
    }
    return out.joined(separator: "\n")
        .trimmingCharacters(in: .whitespacesAndNewlines)
}

private func aiWebGET(_ url: URL) async throws
    -> (data: Data, code: Int, finalURL: URL, mime: String) {
    var request = URLRequest(url: url)
    request.timeoutInterval = 30
    request.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) "
                     + "AppleWebKit/605.1.15 (KHTML, like Gecko) "
                     + "Version/17.0 Safari/605.1.15",
                     forHTTPHeaderField: "User-Agent")
    request.setValue("text/html,application/xhtml+xml,text/plain;q=0.9,*/*;q=0.5",
                     forHTTPHeaderField: "Accept")
    // Sengaja tanpa Authorization/cookie/kredensial: sesi
    // ephemeral tanpa cookie storage dan tanpa credential
    // storage, jadi tidak ada key atau kredensial server yang
    // dikirim ke web (iOS memakai URLSession.shared; di Mac
    // dibuat eksplisit bersih).
    let config = URLSessionConfiguration.ephemeral
    config.httpShouldSetCookies = false
    config.httpCookieStorage = nil
    config.urlCredentialStorage = nil
    let session = URLSession(configuration: config)
    defer { session.finishTasksAndInvalidate() }
    let (data, response) = try await session.data(for: request)
    let http = response as? HTTPURLResponse
    return (data, http?.statusCode ?? 0, response.url ?? url,
            response.mimeType ?? "")
}

func aiWebSearch(_ query: String) async throws -> String {
    let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !q.isEmpty else {
        throw RemoteError.message("Query pencarian kosong.")
    }
    var components = URLComponents(string: "https://lite.duckduckgo.com/lite/")!
    components.queryItems = [URLQueryItem(name: "q", value: q)]
    let (data, code, _, _) = try await aiWebGET(components.url!)
    guard code < 400 else {
        throw RemoteError.message(
            "HTTP \(code) dari DuckDuckGo saat mencari \"\(q)\".")
    }
    let html = String(data: data, encoding: .utf8) ?? ""
    func captures(_ pattern: String) -> [[String]] {
        guard let re = try? NSRegularExpression(
            pattern: pattern,
            options: [.caseInsensitive, .dotMatchesLineSeparators])
        else { return [] }
        return re.matches(in: html,
                          range: NSRange(html.startIndex..., in: html))
            .map { m in
                (0..<m.numberOfRanges).map { i in
                    Range(m.range(at: i), in: html)
                        .map { String(html[$0]) } ?? ""
                }
            }
    }
    var links = captures(
        #"<a[^>]+href=["']([^"']+)["'][^>]*class=['"]result-link['"][^>]*>(.*?)</a>"#)
    if links.isEmpty {
        links = captures(
            #"<a[^>]+class=['"]result-link['"][^>]*href=["']([^"']+)["'][^>]*>(.*?)</a>"#)
    }
    let snippets = captures(
        #"class=['"]result-snippet['"][^>]*>(.*?)</td>"#)
    guard !links.isEmpty else {
        throw RemoteError.message(
            "Tidak ada hasil untuk \"\(q)\" (atau DuckDuckGo "
            + "memblokir permintaan). Coba query lain.")
    }
    var out = "Hasil pencarian web: \(q)\n"
    for (i, link) in links.prefix(8).enumerated() {
        var href = link[1].replacingOccurrences(of: "&amp;", with: "&")
        if href.hasPrefix("//") { href = "https:" + href }
        if let comps = URLComponents(string: href),
           let uddg = comps.queryItems?
               .first(where: { $0.name == "uddg" })?.value {
            href = uddg
        }
        out += "\n\(i + 1). \(aiHTMLClean(link[2]))\n   \(href)"
        if i < snippets.count {
            let snippet = aiHTMLClean(snippets[i][1])
            if !snippet.isEmpty {
                out += "\n   " + String(snippet.prefix(300))
            }
        }
        out += "\n"
    }
    return out.trimmingCharacters(in: .whitespacesAndNewlines)
}

// web_fetch: browser lokal ber-JS dulu (BrowserStore yang sama
// dengan tab Browser Mac — halaman dibuka di tab browser lokal
// dan teks hasil render-nya diambil, jadi SPA/JS sungguhan
// jalan; cookie hanya yang dibuat halaman itu sendiri selama
// sesi browser, tidak ada API key/kredensial server yang
// disuntikkan, captcha/OTP tidak diselesaikan alat ini).
// Gagal/timeout jatuh ke fetch biasa tanpa JS, dengan catatan
// jujur di hasil. Beda dari iOS yang memakai WKWebView
// persembunyi terpisah: di Mac tab-nya terlihat di UI Browser.
func aiWebFetch(_ rawURL: String) async throws -> String {
    let url = try aiBrowserURL(rawURL)
    do {
        return try await BrowserStore.shared.localOpen(
            urlString: url.absoluteString)
    } catch {
        if Task.isCancelled { throw error }
        let plain = try await aiWebFetchPlain(rawURL)
        return "(Browser lokal gagal: \(error.localizedDescription) — "
            + "fallback fetch biasa tanpa JS)\n\n" + plain
    }
}

func aiWebFetchPlain(_ rawURL: String) async throws -> String {
    let url = try aiBrowserURL(rawURL)
    let (data, code, finalURL, mime) = try await aiWebGET(url)
    guard code < 400 else {
        throw RemoteError.message(
            "HTTP \(code) saat membuka \(finalURL.absoluteString)")
    }
    let lowerMime = mime.lowercased()
    guard lowerMime.isEmpty || lowerMime.contains("text/")
            || lowerMime.contains("json") || lowerMime.contains("xml")
            || lowerMime.contains("javascript") else {
        throw RemoteError.message(
            "Konten bukan teks (\(mime)) di \(finalURL.absoluteString), "
            + "tidak bisa dibaca sebagai teks.")
    }
    let capped = data.prefix(2_000_000)
    let body = String(data: capped, encoding: .utf8)
        ?? String(data: capped, encoding: .isoLatin1) ?? ""
    var title = ""
    if let re = try? NSRegularExpression(
        pattern: #"<title[^>]*>(.*?)</title>"#,
        options: [.caseInsensitive, .dotMatchesLineSeparators]),
       let m = re.firstMatch(in: body,
                             range: NSRange(body.startIndex..., in: body)),
       let r = Range(m.range(at: 1), in: body) {
        title = aiHTMLClean(String(body[r]))
    }
    let isHTML = lowerMime.contains("html")
        || body.lowercased().contains("<html")
    var cleaned = isHTML ? aiHTMLClean(body) : body
        .trimmingCharacters(in: .whitespacesAndNewlines)
    if cleaned.isEmpty {
        cleaned = "(halaman kosong atau isinya butuh JavaScript)"
    }
    var out = ""
    if !title.isEmpty { out += "Judul: \(title)\n" }
    out += "URL: \(finalURL.absoluteString)\n\n"
    if cleaned.count > 10000 {
        out += String(cleaned.prefix(10000))
            + "\n\n[…dipotong, total \(cleaned.count) karakter]"
    } else {
        out += cleaned
    }
    return out
}
