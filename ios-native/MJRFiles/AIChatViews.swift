import SwiftUI
import UIKit
import AVFoundation
import PhotosUI
import UniformTypeIdentifiers
import WebKit

// MARK: - AI Chat bawaan (gaya NeoServer)
//
// Agen OpenAI-compatible dengan alat run_script (dieksekusi
// lewat Remote(profile target) yang sudah ada (SSH untuk SFTP/VPS,
// /api/exec untuk Backend). API key hanya di Keychain, tidak pernah
// ditampilkan ulang penuh atau di-log.

struct AISkill: Identifiable, Codable, Equatable {
    var id = UUID().uuidString
    var name: String
    var instruction: String
    var enabled: Bool = true
}

struct AIItem: Identifiable, Codable, Equatable {
    var id = UUID().uuidString
    var kind: String            // user | assistant | tool | error | reasoning
    var tool: String? = nil     // run_script | web_search | web_fetch | browser_action
    var text: String = ""
    var script: String = ""
    var output: String = ""
    var duration: Double = 0
    var state: String = "done"  // done | failed | cancelled
    // Gambar lampiran foto (data URL) supaya tampil di bubble user.
    var images: [String]? = nil
    // Bar aksi jawaban AI: like | dislike (eksklusif) dan reaksi
    // emoji pilihan user. Opsional supaya sesi lama tetap terbaca.
    var feedback: String? = nil
    var reaction: String? = nil
}

struct AISession: Identifiable, Codable, Equatable {
    var id = UUID().uuidString
    var title: String = "Chat baru"
    var serverId: String = ""
    var serverName: String = ""
    var model: String = ""
    var created: Double = Date().timeIntervalSince1970
    var items: [AIItem] = []
    // Skill aktif khusus chat ini; nil = ikut skill enabled global.
    var skillIds: [String]? = nil
    // Token terpakai chat ini, akumulasi usage resmi dari server
    // per request. nil = sesi lama/belum ada data server.
    var usage: AITokenUsage? = nil
    // Riwayat pesan API mentah (JSON per pesan) supaya tool loop
    // bisa dilanjutkan setelah sesi dibuka lagi.
    var historyJSON: [String] = []
}

// Angka token HANYA dari field usage resmi respons server.
// Request yang servernya tidak melaporkan usage dihitung di
// `unreported` dan tokennya tidak ditebak/diestimasi lokal.
struct AITokenUsage: Codable, Equatable {
    var total: Int = 0
    var input: Int = 0
    var cached: Int = 0
    var output: Int = 0
    var requests: Int = 0
    var context: Int = 0
    var unreported: Int = 0

    var totalShort: String { aiShortNumber(total) }
    // Chip composer: total chat ini; belum ada data server = —.
    var chipText: String { requests > 0 ? totalShort : "—" }

    mutating func addServerUsage(input: Int, output: Int,
                                 cached: Int, total: Int) {
        self.input += input
        self.output += output
        self.cached += cached
        self.total += total
        requests += 1
        context = input
    }

    enum CodingKeys: String, CodingKey {
        case total, input, cached, output, requests, context
        case unreported
    }
}

extension AITokenUsage {
    // Data lama (sebelum ada unreported) tetap terbaca.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        total = try c.decodeIfPresent(Int.self, forKey: .total) ?? 0
        input = try c.decodeIfPresent(Int.self, forKey: .input) ?? 0
        cached = try c.decodeIfPresent(Int.self, forKey: .cached) ?? 0
        output = try c.decodeIfPresent(Int.self, forKey: .output) ?? 0
        requests = try c.decodeIfPresent(Int.self,
                                         forKey: .requests) ?? 0
        context = try c.decodeIfPresent(Int.self, forKey: .context) ?? 0
        unreported = try c.decodeIfPresent(Int.self,
                                           forKey: .unreported) ?? 0
    }
}

// Angka persis dengan pemisah ribuan untuk sheet Token Usage.
func aiFullNumber(_ n: Int) -> String {
    let f = NumberFormatter()
    f.numberStyle = .decimal
    f.groupingSeparator = "."
    f.usesGroupingSeparator = true
    return f.string(from: NSNumber(value: n)) ?? "\(n)"
}

func aiShortNumber(_ n: Int) -> String {
    if n >= 1_000_000 {
        return String(format: "%.2fM", Double(n) / 1_000_000)
    }
    if n >= 1_000 {
        return String(format: "%.1fK", Double(n) / 1_000)
    }
    return "\(n)"
}

struct AIProviderPreset: Identifiable {
    let id: String
    let name: String
    let defaultBase: String
    let defaultModel: String
    let defaultModels: [String]
    let note: String
}

enum AIStore {
    private static let defaults = UserDefaults.standard

    // Preset provider: ArxPays default tetap (data lama di kunci
    // legacy), ChatGPT OpenAI, Gemini (endpoint OpenAI-compatible
    // Google), Claude Anthropic (Messages API), Custom bebas.
    // Base URL/model/daftar model/API key tersimpan PER provider,
    // tidak saling menimpa.
    static let providers: [AIProviderPreset] = [
        AIProviderPreset(
            id: "arxpays", name: "ArxPays",
            defaultBase: "https://arxpay.my.id/v1",
            defaultModel: "deepseek-v4.1-flash-1214-uncensored",
            defaultModels: ["deepseek-v4.1-flash-1214-uncensored",
                            "qwen4-35b-abliterated"],
            note: "OpenAI-compatible, auth Bearer. Default lama, "
                + "key/model tersimpanmu tetap di sini."),
        AIProviderPreset(
            id: "openai", name: "ChatGPT (OpenAI)",
            defaultBase: "https://api.openai.com/v1",
            defaultModel: "gpt-4o",
            defaultModels: ["gpt-4o", "gpt-4o-mini", "o4-mini"],
            note: "API OpenAI resmi, auth Bearer. Key dari "
                + "platform.openai.com (bukan langganan ChatGPT)."),
        AIProviderPreset(
            id: "gemini", name: "Gemini (Google)",
            defaultBase: "https://generativelanguage.googleapis.com"
                + "/v1beta/openai",
            defaultModel: "gemini-2.5-flash",
            defaultModels: ["gemini-2.5-flash", "gemini-2.5-pro",
                            "gemini-2.0-flash"],
            note: "Endpoint OpenAI-compatible Google, auth Bearer "
                + "dengan API key AI Studio."),
        AIProviderPreset(
            id: "claude", name: "Claude (Anthropic)",
            defaultBase: "https://api.anthropic.com",
            defaultModel: "claude-sonnet-4-5",
            defaultModels: ["claude-sonnet-4-5", "claude-opus-4-5",
                            "claude-haiku-4-5"],
            note: "Messages API Anthropic, auth x-api-key + "
                + "anthropic-version. Tool use diterjemahkan "
                + "otomatis; gambar lampiran dikirim sebagai "
                + "image block."),
        AIProviderPreset(
            id: "custom", name: "Custom (OpenAI-compatible)",
            defaultBase: "https://api.example.com/v1",
            defaultModel: "",
            defaultModels: [],
            note: "Provider OpenAI-compatible apa pun: isi Base URL "
                + "sendiri, auth Bearer."),
    ]
    static var provider: String {
        get { defaults.string(forKey: "ai_provider") ?? "arxpays" }
        set { defaults.set(newValue, forKey: "ai_provider") }
    }
    static var preset: AIProviderPreset {
        providers.first { $0.id == provider } ?? providers[0]
    }
    static var isClaude: Bool { provider == "claude" }
    private static func scoped(_ field: String) -> String {
        // ArxPays memakai kunci legacy supaya pengaturan lama utuh.
        provider == "arxpays" ? "ai_\(field)" : "ai_\(field)_\(provider)"
    }
    static var baseURL: String {
        get { defaults.string(forKey: scoped("base_url"))
            ?? preset.defaultBase }
        set { defaults.set(newValue, forKey: scoped("base_url")) }
    }
    static var model: String {
        get { defaults.string(forKey: scoped("model"))
            ?? preset.defaultModel }
        set { defaults.set(newValue, forKey: scoped("model")) }
    }
    static var models: [String] {
        get {
            defaults.stringArray(forKey: scoped("models"))
                ?? preset.defaultModels
        }
        set { defaults.set(newValue, forKey: scoped("models")) }
    }
    static var approvalMode: String {
        get { defaults.string(forKey: "ai_approval_mode") ?? "ask" }
        set { defaults.set(newValue, forKey: "ai_approval_mode") }
    }
    // Tool yang dipilih "Selalu izinkan tool ini" di kartu Run:
    // tool itu saja tidak ditanya lagi selamanya, tool lain tetap
    // tanya setiap kali (default). Dicabut di Chat Settings.
    static var alwaysAllowedTools: [String] {
        get { defaults.stringArray(forKey: "ai_always_allowed_tools") ?? [] }
        set { defaults.set(newValue, forKey: "ai_always_allowed_tools") }
    }
    static var apiKey: String {
        get {
            // Key per provider di Keychain, tidak saling menimpa
            // dan tidak pernah ditampilkan/log.
            let key = provider == "arxpays"
                ? "ai_api_key" : "ai_api_key_\(provider)"
            guard let data = Keychain.read(key) else { return "" }
            return String(data: data, encoding: .utf8) ?? ""
        }
        set {
            let key = provider == "arxpays"
                ? "ai_api_key" : "ai_api_key_\(provider)"
            Keychain.write(key, Data(newValue.utf8))
        }
    }
    static var skills: [AISkill] {
        get {
            guard let data = defaults.data(forKey: "ai_skills_v1"),
                  let decoded = try? JSONDecoder().decode(
                    [AISkill].self, from: data) else { return [] }
            return decoded
        }
        set {
            if let data = try? JSONEncoder().encode(newValue) {
                defaults.set(data, forKey: "ai_skills_v1")
            }
        }
    }
    static var sessions: [AISession] {
        get {
            guard let data = defaults.data(forKey: "ai_sessions_v1"),
                  let decoded = try? JSONDecoder().decode(
                    [AISession].self, from: data) else { return [] }
            return decoded
        }
        set {
            if let data = try? JSONEncoder().encode(newValue) {
                defaults.set(data, forKey: "ai_sessions_v1")
            }
        }
    }
    static var usage: AITokenUsage {
        get {
            guard let data = defaults.data(forKey: "ai_usage_v1"),
                  let decoded = try? JSONDecoder().decode(
                    AITokenUsage.self, from: data) else {
                return AITokenUsage()
            }
            return decoded
        }
        set {
            if let data = try? JSONEncoder().encode(newValue) {
                defaults.set(data, forKey: "ai_usage_v1")
            }
        }
    }
    static var providerHost: String {
        URL(string: baseURL)?.host ?? baseURL
    }
}

struct AIPendingApproval: Identifiable {
    let id = UUID()
    let tool: String
    let script: String
    let serverName: String
}

// Lampiran composer (tombol +): file/foto/video/kamera dari HP.
// Saat kirim diupload ke ~/workspace/ai-workdir/ di server target,
// path-nya disisipkan ke pesan; foto juga dikirim sebagai image_url
// data URL ke model (bila model mendukung vision).
struct AIAttachment: Identifiable, Equatable {
    var id = UUID()
    var name: String
    var kind: String        // file | photo | video
    var mime: String
    var data: Data
    var sizeText: String {
        ByteCountFormatter.string(fromByteCount: Int64(data.count),
                                  countStyle: .file)
    }
    var icon: String {
        switch kind {
        case "photo": return "photo"
        case "video": return "video"
        default: return "doc"
        }
    }
}

struct AIUploadedAttachment {
    var name: String
    var path: String
    var kind: String
    var imageDataURL: String?
}

func aiWorkdirName(_ raw: String) -> String {
    let clean = raw.unicodeScalars.map { scalar -> Character in
        if CharacterSet.alphanumerics.contains(scalar)
            || scalar == "." || scalar == "-" || scalar == "_" {
            return Character(scalar)
        }
        return "-"
    }
    let name = String(clean).trimmingCharacters(
        in: CharacterSet(charactersIn: "-."))
    return name.isEmpty ? "lampiran" : name
}

// Isi pesan asisten -> teks markdown. Selain content string,
// tangani content array (part text/image_url) dan field images
// (hasil generate gambar beberapa provider) jadi ![..](url).
func aiMessageContentText(_ message: [String: Any]) -> String {
    var text = ""
    if let s = message["content"] as? String {
        text = s
    } else if let parts = message["content"] as? [[String: Any]] {
        for part in parts {
            let partType = (part["type"] as? String) ?? ""
            if partType == "thinking" || partType == "reasoning"
                || (part["thought"] as? Bool) == true {
                continue  // reasoning dipisah, bukan jawaban
            }
            if let t = part["text"] as? String {
                text += t
            } else if let img = part["image_url"] as? [String: Any],
                      let url = img["url"] as? String {
                text += "\n\n![gambar](\(url))"
            } else if let src = part["source"] as? [String: Any],
                      let data = src["data"] as? String {
                let mime = (src["media_type"] as? String) ?? "image/png"
                text += "\n\n![gambar](data:\(mime);base64,\(data))"
            }
        }
    }
    if let images = message["images"] as? [[String: Any]] {
        for img in images {
            if let inner = img["image_url"] as? [String: Any],
               let url = inner["url"] as? String {
                text += "\n\n![gambar hasil generate](\(url))"
            } else if let url = img["url"] as? String {
                text += "\n\n![gambar hasil generate](\(url))"
            }
        }
    }
    return text.trimmingCharacters(in: .whitespacesAndNewlines)
}

// Reasoning terpisah dari jawaban: field reasoning_content/
// reasoning/thinking, atau content part thought/thinking (Gemini/
// Claude). Provider yang mencampur reasoning ke content tanpa
// field terpisah tidak ditebak-tebak pemotongannya.
func aiMessageReasoningText(_ message: [String: Any]) -> String {
    for key in ["reasoning_content", "reasoning", "thinking"] {
        if let v = message[key] as? String,
           !v.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return v.trimmingCharacters(in: .whitespacesAndNewlines)
        }
    }
    var out = ""
    if let parts = message["content"] as? [[String: Any]] {
        for part in parts {
            let partType = (part["type"] as? String) ?? ""
            if partType == "thinking" || partType == "reasoning"
                || (part["thought"] as? Bool) == true {
                out += (part["thinking"] as? String)
                    ?? (part["text"] as? String) ?? ""
            }
        }
    }
    return out.trimmingCharacters(in: .whitespacesAndNewlines)
}

func aiUsageInt(_ u: [String: Any], _ key: String) -> Int? {
    if let v = u[key] as? Int { return v }
    if let v = u[key] as? Double { return Int(v) }
    return nil
}

// Usage dianggap data server hanya bila ada field token resmi
// (OpenAI-compatible / Anthropic ternormalisasi / Gemini
// usageMetadata). Objek usage kosong bukan data.
func aiUsageHasServerData(_ u: [String: Any]) -> Bool {
    ["prompt_tokens", "completion_tokens", "total_tokens",
     "promptTokenCount", "candidatesTokenCount", "totalTokenCount"]
        .contains { aiUsageInt(u, $0) != nil }
}

@MainActor
final class AIChatEngine: ObservableObject {
    @Published var session: AISession
    @Published var thinking = false
    @Published var planMode = false
    // Token chat ini (dari sesi) dan total semua chat (global).
    var usage: AITokenUsage { session.usage ?? AITokenUsage() }
    var allUsage: AITokenUsage { AIStore.usage }
    @Published var pendingApproval: AIPendingApproval?
    // Kartu alat yang sedang waiting/running (belum masuk session).
    @Published var liveTool: AIItem?
    @Published var liveToolState: String = ""   // waiting | running
    // Teks jawaban yang sedang streaming (dirender markdown
    // langsung; fence/tabel belum tertutup tetap rapi).
    @Published var streamingText: String = ""
    // Reasoning yang sedang streaming; tampil pill terlipat,
    // tidak dicampur ke streamingText/jawaban.
    @Published var streamingReasoning: String = ""

    var activeSkills: [AISkill] {
        if let ids = session.skillIds {
            return AIStore.skills.filter { ids.contains($0.id) }
        }
        return AIStore.skills.filter { $0.enabled }
    }
    func setSkillIds(_ ids: [String]) {
        session.skillIds = ids
        persist()
    }

    // Like/dislike eksklusif per pesan; tap yang sama = batal.
    func setFeedback(id: String, _ value: String?) {
        guard let i = session.items.firstIndex(
            where: { $0.id == id }) else { return }
        session.items[i].feedback = value
        persist()
    }

    // Reaksi emoji per pesan; nil = hapus reaksi.
    func setReaction(id: String, _ value: String?) {
        guard let i = session.items.firstIndex(
            where: { $0.id == id }) else { return }
        session.items[i].reaction = value
        persist()
    }

    // Buat ulang jawaban AI terakhir: buang item sesudah pesan
    // user terakhir (jawaban/reasoning/kartu alat/error) dan
    // potong history API sampai pesan user itu, lalu jalan lagi
    // dari prompt yang sama.
    func regenerate(server: HostProfile?) {
        guard !isRunning,
              let lastUser = session.items.lastIndex(
                where: { $0.kind == "user" }),
              session.items[lastUser...].contains(
                where: { $0.kind == "assistant" })
        else { return }
        session.items = Array(session.items[...lastUser])
        if let h = session.historyJSON.lastIndex(where: { raw in
            guard let data = raw.data(using: .utf8),
                  let obj = try? JSONSerialization.jsonObject(
                    with: data) as? [String: Any]
            else { return false }
            return (obj["role"] as? String) == "user"
        }) {
            session.historyJSON = Array(session.historyJSON[...h])
        }
        persist()
        thinking = true
        task = Task { await runLoop(server: server) }
    }

    // Indeks entri user ke-`ordinal` (0-based) di history API.
    // Urutan entri user di history sama dengan urutan item user
    // di sesi (tiap send menambah tepat satu entri user).
    private func historyUserIndex(ordinal: Int) -> Int? {
        var seen = 0
        for (i, raw) in session.historyJSON.enumerated() {
            guard let data = raw.data(using: .utf8),
                  let obj = try? JSONSerialization.jsonObject(
                    with: data) as? [String: Any],
                  (obj["role"] as? String) == "user"
            else { continue }
            if seen == ordinal { return i }
            seen += 1
        }
        return nil
    }

    // Potong sesi sampai item user di `itemIndex`: item sesudahnya
    // (jawaban/reasoning/alat/error lama) dibuang, history API
    // dipotong sampai entri user itu. Bila `editedText` diisi,
    // teks item + content entri history diganti (bagian gambar
    // lampiran di content dipertahankan).
    private func truncateToUser(itemIndex: Int,
                                editedText: String?) {
        if let editedText {
            session.items[itemIndex].text = editedText
        }
        let ordinal = session.items[...itemIndex]
            .filter { $0.kind == "user" }.count - 1
        let item = session.items[itemIndex]
        session.items = Array(session.items[...itemIndex])
        if let h = historyUserIndex(ordinal: ordinal) {
            if let editedText,
               let data = session.historyJSON[h].data(using: .utf8),
               var obj = try? JSONSerialization.jsonObject(
                with: data) as? [String: Any] {
                if var parts = obj["content"] as? [[String: Any]] {
                    if let t = parts.firstIndex(
                        where: { ($0["type"] as? String) == "text" }) {
                        parts[t]["text"] = editedText
                    } else {
                        parts.insert(
                            ["type": "text", "text": editedText],
                            at: 0)
                    }
                    obj["content"] = parts
                } else {
                    obj["content"] = editedText
                }
                if let out = try? JSONSerialization.data(
                    withJSONObject: obj),
                   let raw = String(data: out, encoding: .utf8) {
                    session.historyJSON[h] = raw
                }
            }
            session.historyJSON = Array(session.historyJSON[...h])
        } else {
            // Sesi lama tanpa entri history user yang cocok:
            // bangun ulang entri prompt ini supaya loop jalan.
            session.historyJSON = []
            let images = item.images ?? []
            if images.isEmpty {
                appendHistory(["role": "user",
                               "content": item.text])
            } else {
                var parts: [[String: Any]] = [
                    ["type": "text", "text": item.text],
                ]
                for url in images {
                    parts.append(["type": "image_url",
                                  "image_url": ["url": url]])
                }
                appendHistory(["role": "user", "content": parts])
            }
        }
        persist()
    }

    private func rerunFromUser(itemIndex: Int,
                               editedText: String?,
                               server: HostProfile?) {
        truncateToUser(itemIndex: itemIndex,
                       editedText: editedText)
        thinking = true
        task = Task { await runLoop(server: server) }
    }

    // Coba lagi dari pesan user ini: kirim ulang prompt yang sama,
    // error/jawaban lama sesudahnya dibuang dulu supaya tidak
    // menumpuk. Gagal lagi = satu bubble error baru saja.
    func retryFromUser(id: String, server: HostProfile?) {
        guard !isRunning,
              let i = session.items.firstIndex(
                where: { $0.id == id && $0.kind == "user" })
        else { return }
        rerunFromUser(itemIndex: i, editedText: nil,
                      server: server)
    }

    // Tombol "Coba lagi" di bubble error: prompt user terakhir
    // sebelum error itu yang dikirim ulang.
    func retryError(id: String, server: HostProfile?) {
        guard !isRunning,
              let e = session.items.firstIndex(
                where: { $0.id == id && $0.kind == "error" }),
              let u = session.items[..<e].lastIndex(
                where: { $0.kind == "user" })
        else { return }
        rerunFromUser(itemIndex: u, editedText: nil,
                      server: server)
    }

    // Edit pesan user lalu kirim ulang: teks diganti, semua item
    // sesudahnya dibuang, loop jalan dari prompt hasil edit.
    // Lampiran gambar pesan lama tetap ikut.
    func editAndResend(id: String, newText: String,
                       server: HostProfile?) {
        let text = newText.trimmingCharacters(
            in: .whitespacesAndNewlines)
        guard !isRunning,
              let i = session.items.firstIndex(
                where: { $0.id == id && $0.kind == "user" }),
              !text.isEmpty
                || !(session.items[i].images ?? []).isEmpty
        else { return }
        rerunFromUser(itemIndex: i,
                      editedText: text.isEmpty
                        ? session.items[i].text : text,
                      server: server)
    }

    private var task: Task<Void, Never>?
    private var approvalContinuation: CheckedContinuation<Bool, Never>?

    init(session: AISession) {
        self.session = session
    }

    var isRunning: Bool { thinking || liveTool != nil }

    func stop() {
        task?.cancel()
        AIBrowserSession.shared.cancel()
        resolveApproval(false)
    }

    func resolveApproval(_ ok: Bool) {
        pendingApproval = nil
        approvalContinuation?.resume(returning: ok)
        approvalContinuation = nil
    }

    private func persist() {
        var all = AIStore.sessions
        if let i = all.firstIndex(where: { $0.id == session.id }) {
            all[i] = session
        } else {
            all.insert(session, at: 0)
        }
        AIStore.sessions = all
    }

    private func systemPrompt(server: HostProfile?) -> String {
        var text = """
        Kamu asisten server di aplikasi MJR Files. Target server: \
        \(server?.name ?? "-") (\(server?.detail ?? "-")). Kamu punya \
        alat run_script untuk menjalankan perintah shell di server itu, \
        plus alat browser web_search (mencari web), web_fetch \
        (membuka URL di WebView ber-JavaScript dan membaca teks + \
        linknya), dan browser_action (navigasi sesi browser yang \
        sama: open/click/type/scroll/back/extract untuk halaman \
        JS/SPA langkah demi langkah) yang dijalankan dari HP untuk \
        info terkini, dokumentasi, atau halaman web. Batas browser: \
        tidak ada login otomatis, captcha/OTP harus diselesaikan \
        user sendiri, dan jangan pernah memasukkan kredensial, \
        password, atau kode OTP ke halaman web. Bila target server \
        profil cPanel, pakai alat cpanel_action (module+function \
        UAPI+params, mis. DomainInfo/list_domains, \
        Mysql/list_databases, Fileman/list_files dir=public_html, \
        Email/add_pop, ZoneEdit/add_zone_record) untuk mengelola \
        hosting; run_script tidak jalan di cPanel. Bila target \
        DirectAdmin pakai directadmin_action (command CMD_API_* + \
        params), Plesk pakai plesk_action (method+path REST /api/v2), \
        Cloudflare pakai cloudflare_action (method+path API v4). Pakai \
        alat-alat itu untuk memeriksa dan mengerjakan permintaan user, \
        jangan mengarang isi file atau hasil perintah. Perintah harus \
        non-interaktif dan selesai sendiri. Lampiran user ada di \
        /home/hatch/workspace/ai-workdir/ (AI workdir), baca lewat \
        run_script bila perlu. Jawab dalam bahasa yang dipakai user, \
        ringkas dan jelas. Jangan menulis reasoning, monolog \
        internal, atau rencana berpikir ("The user says...", "Let me \
        check...") di jawaban akhir; langsung sampaikan hasil atau \
        tindakanmu.
        """
        let active = activeSkills
        if !active.isEmpty {
            text += "\n\nSkills aktif:\n" + active
                .map { "- \($0.name): \($0.instruction)" }
                .joined(separator: "\n")
        }
        if planMode {
            text += "\n\nMode Plan: susun rencana langkah saja, "
                + "jangan menjalankan alat apa pun."
        }
        return text
    }

    func send(_ rawText: String,
              attachments: [AIUploadedAttachment] = [],
              server: HostProfile?) {
        var text = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty || !attachments.isEmpty, !isRunning else { return }
        if text.isEmpty { text = "Lihat lampiran ini." }
        if session.items.isEmpty {
            session.title = String(text.prefix(48))
        }
        session.serverId = server?.id ?? ""
        session.serverName = server?.name ?? ""
        session.model = AIStore.model
        var display = text
        if !attachments.isEmpty {
            display += "\n\nLampiran di AI workdir:"
            for att in attachments {
                display += "\n- \(att.path)"
            }
        }
        let images = attachments.compactMap { $0.imageDataURL }
        session.items.append(AIItem(kind: "user", text: display,
                                    images: images.isEmpty
                                        ? nil : images))
        if images.isEmpty {
            appendHistory(["role": "user", "content": display])
        } else {
            var parts: [[String: Any]] = [
                ["type": "text", "text": display],
            ]
            for url in images {
                parts.append(["type": "image_url",
                              "image_url": ["url": url]])
            }
            appendHistory(["role": "user", "content": parts])
        }
        persist()
        thinking = true
        task = Task { await runLoop(server: server) }
    }

    private func appendHistory(_ message: [String: Any]) {
        if let data = try? JSONSerialization.data(withJSONObject: message),
           let s = String(data: data, encoding: .utf8) {
            session.historyJSON.append(s)
        }
    }

    private func runLoop(server: HostProfile?) async {
        defer {
            thinking = false
            streamingText = ""
            streamingReasoning = ""
            liveTool = nil
            liveToolState = ""
            persist()
        }
        let key = AIStore.apiKey.trimmingCharacters(in: .whitespaces)
        guard !key.isEmpty else {
            session.items.append(AIItem(
                kind: "error",
                text: "API Key belum diisi. Buka menu … → Model Settings, "
                    + "isi Base URL + API Key, lalu muat daftar model."))
            return
        }
        for _ in 0..<25 {
            if Task.isCancelled { return }
            thinking = true
            let reply: [String: Any]
            do {
                reply = try await callModel(server: server, key: key)
            } catch {
                if Task.isCancelled { return }
                session.items.append(AIItem(
                    kind: "error",
                    text: "Error API: \(error.localizedDescription)"))
                return
            }
            thinking = false
            guard let choices = reply["choices"] as? [[String: Any]],
                  var message = choices.first?["message"] as? [String: Any]
            else {
                session.items.append(AIItem(
                    kind: "error",
                    text: "Respons API tidak berisi choices/message. "
                        + "Cek Base URL dan nama model di Model Settings."))
                return
            }
            // Reasoning disimpan terpisah sebagai item terlipat;
            // tidak dikirim balik sebagai assistant content.
            let reasoning = ((reply["reasoning"] as? String) ?? "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let reasoningSecs = (reply["reasoning_seconds"]
                as? Double) ?? 0
            for k in ["reasoning_content", "reasoning", "thinking"] {
                message.removeValue(forKey: k)
            }
            appendHistory(message)
            streamingText = ""
            streamingReasoning = ""
            if !reasoning.isEmpty {
                session.items.append(AIItem(
                    kind: "reasoning", text: reasoning,
                    duration: reasoningSecs))
            }
            let toolCalls = (message["tool_calls"] as? [[String: Any]]) ?? []
            let content = aiMessageContentText(message)
            if toolCalls.isEmpty || planMode {
                if !content.isEmpty {
                    session.items.append(AIItem(kind: "assistant",
                                                text: content))
                } else if toolCalls.isEmpty {
                    session.items.append(AIItem(
                        kind: "error",
                        text: "Model menjawab kosong. Coba lagi atau "
                            + "ganti model."))
                }
                return
            }
            if !content.isEmpty {
                session.items.append(AIItem(kind: "assistant", text: content))
            }
            for call in toolCalls {
                if Task.isCancelled { return }
                let callId = (call["id"] as? String) ?? UUID().uuidString
                let fn = (call["function"] as? [String: Any]) ?? [:]
                let argsText = (fn["arguments"] as? String) ?? "{}"
                let args = (try? JSONSerialization.jsonObject(
                    with: Data(argsText.utf8))) as? [String: Any] ?? [:]
                let toolName = (fn["name"] as? String) ?? "run_script"
                let detail: String
                switch toolName {
                case "web_search":
                    detail = (args["query"] as? String) ?? ""
                case "web_fetch":
                    detail = (args["url"] as? String) ?? ""
                case "browser_action":
                    detail = aiBrowserActionDetail(args)
                case "cpanel_action", "directadmin_action",
                     "plesk_action", "cloudflare_action":
                    detail = aiPanelActionDetail(toolName, args)
                default:
                    detail = (args["script"] as? String) ?? ""
                }
                let output = await execute(tool: toolName,
                                           script: detail, args: args,
                                           server: server)
                appendHistory([
                    "role": "tool",
                    "tool_call_id": callId,
                    "content": String(output.prefix(12000)),
                ])
                persist()
            }
        }
        session.items.append(AIItem(
            kind: "error",
            text: "Berhenti: batas 25 langkah alat tercapai. "
                + "Kirim pesan lagi untuk melanjutkan."))
    }

    private func execute(tool: String, script: String,
                         args: [String: Any] = [:],
                         server: HostProfile?) async -> String {
        var item = AIItem(kind: "tool", tool: tool, script: script)
        liveTool = item
        if AIStore.approvalMode != "auto"
            && !AIStore.alwaysAllowedTools.contains(tool) {
            liveToolState = "waiting"
            pendingApproval = AIPendingApproval(
                tool: tool, script: script,
                serverName: tool.hasPrefix("web_")
                        || tool == "browser_action"
                    ? "Browser (dari HP)" : (server?.name ?? "-"))
            let ok = await withCheckedContinuation { cont in
                approvalContinuation = cont
            }
            if !ok {
                item.state = "cancelled"
                item.output = "Dibatalkan user."
                session.items.append(item)
                liveTool = nil
                liveToolState = ""
                return "User membatalkan alat \(tool) ini. Jangan "
                    + "ulangi yang sama; tanya atau usulkan cara lain."
            }
        }
        liveToolState = "running"
        let start = Date()
        do {
            let out: String
            switch tool {
            case "web_search":
                out = try await aiWebSearch(script)
            case "web_fetch":
                out = try await aiWebFetch(script)
            case "browser_action":
                out = try await AIBrowserSession.shared.perform(args)
            case "cpanel_action":
                out = try await aiCPanelAction(profile: server, args: args)
            case "directadmin_action", "plesk_action",
                 "cloudflare_action":
                out = try await aiPanelAction(
                    tool: tool, profile: server, args: args)
            default:
                guard let server else {
                    throw RemoteError.message(
                        "Belum ada server target. Pilih server dari "
                        + "chip di bawah composer (profil SFTP/Backend).")
                }
                out = try await Remote(profile: server)
                    .execRemote(script)
            }
            item.output = out
            item.state = "done"
        } catch {
            item.output = "GAGAL: \(error.localizedDescription)"
            item.state = "failed"
        }
        item.duration = Date().timeIntervalSince(start)
        session.items.append(item)
        liveTool = nil
        liveToolState = ""
        return item.output.isEmpty ? "(tidak ada output)" : item.output
    }

    private func callModel(server: HostProfile?,
                           key: String) async throws -> [String: Any] {
        var history: [[String: Any]] = []
        for raw in session.historyJSON {
            if let obj = try? JSONSerialization.jsonObject(
                with: Data(raw.utf8)) as? [String: Any] {
                history.append(obj)
            }
        }
        streamingText = ""
        streamingReasoning = ""
        let callStart = Date()
        let reply = try await aiCallProvider(
            system: systemPrompt(server: server), history: history,
            tools: planMode ? nil : aiToolDefinitions(), key: key,
            onText: { [weak self] text in
                Task { @MainActor in self?.streamingText = text }
            },
            onReasoning: { [weak self] text in
                Task { @MainActor in
                    self?.streamingReasoning = text
                }
            })
        let reasoningSecs = reply.reasoning.isEmpty
            ? 0 : Date().timeIntervalSince(callStart)
        // Hanya angka usage resmi server. Tidak ada usage =
        // request dicatat tidak dilaporkan, token tidak ditebak.
        var sessionUsage = session.usage ?? AITokenUsage()
        var globalUsage = AIStore.usage
        if let u = reply.usage, aiUsageHasServerData(u) {
            let input = aiUsageInt(u, "prompt_tokens")
                ?? aiUsageInt(u, "promptTokenCount") ?? 0
            let output = aiUsageInt(u, "completion_tokens")
                ?? aiUsageInt(u, "candidatesTokenCount") ?? 0
            let cached = ((u["prompt_tokens_details"]
                as? [String: Any]).flatMap {
                    aiUsageInt($0, "cached_tokens") })
                ?? aiUsageInt(u, "cached_tokens")
                ?? aiUsageInt(u, "cachedContentTokenCount") ?? 0
            let total = aiUsageInt(u, "total_tokens")
                ?? aiUsageInt(u, "totalTokenCount")
                ?? (input + output)
            sessionUsage.addServerUsage(input: input, output: output,
                                        cached: cached, total: total)
            globalUsage.addServerUsage(input: input, output: output,
                                       cached: cached, total: total)
        } else {
            sessionUsage.unreported += 1
            globalUsage.unreported += 1
        }
        session.usage = sessionUsage
        AIStore.usage = globalUsage
        persist()
        return ["choices": [["message": reply.message]],
                "reasoning": reply.reasoning,
                "reasoning_seconds": reasoningSecs]
    }

    static func fetchModels() async throws -> [String] {
        try await aiFetchProviderModels()
    }
}


// MARK: - Alat browser AI (web_search / web_fetch)
//
// Dijalankan dari HP langsung (URLSession, tanpa API key dan tanpa
// kredensial server). web_search memakai DuckDuckGo Lite (tanpa key),
// web_fetch mengambil halaman dan mengembalikan teks bersihnya.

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
    request.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) "
                     + "AppleWebKit/605.1.15 (KHTML, like Gecko) "
                     + "Version/17.0 Mobile/15E148 Safari/604.1",
                     forHTTPHeaderField: "User-Agent")
    request.setValue("text/html,application/xhtml+xml,text/plain;q=0.9,*/*;q=0.5",
                     forHTTPHeaderField: "Accept")
    // Sengaja tanpa Authorization/cookie: tidak ada key atau
    // kredensial server yang dikirim ke web.
    let (data, response) = try await URLSession.shared.data(for: request)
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


// MARK: - Sesi browser WebView ber-JavaScript (web_fetch/browser_action)
//
// Satu WKWebView persisten (di luar layar) menjalankan JavaScript
// halaman/SPA sungguhan. Tanpa login otomatis: cookie hanya yang
// dibuat halaman itu sendiri selama sesi; tidak ada API key atau
// kredensial server yang disuntikkan. Captcha/OTP tidak diselesaikan
// alat ini — user yang menyelesaikan, dan type menolak field
// password/kartu.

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

func aiBrowserActionDetail(_ args: [String: Any]) -> String {
    let action = (args["action"] as? String) ?? "extract"
    var parts = [action]
    for key in ["url", "text", "selector", "value", "direction"] {
        if let v = args[key] as? String, !v.isEmpty {
            parts.append("\(key)=\(v)")
        }
    }
    if let amount = args["amount"] as? Int {
        parts.append("amount=\(amount)")
    }
    return parts.joined(separator: " ")
}

private func aiJSString(_ value: String) -> String {
    if let data = try? JSONSerialization.data(
        withJSONObject: [value]),
       let s = String(data: data, encoding: .utf8) {
        return String(s.dropFirst().dropLast())
    }
    return "\"\""
}

@MainActor
final class AIBrowserSession: NSObject, WKNavigationDelegate {
    static let shared = AIBrowserSession()
    private var webView: WKWebView?
    private var navContinuation: CheckedContinuation<Void, Error>?
    private var timeoutTask: Task<Void, Never>?

    private func view() -> WKWebView {
        if let webView { return webView }
        let config = WKWebViewConfiguration()
        config.defaultWebpagePreferences.allowsContentJavaScript = true
        config.websiteDataStore = .nonPersistent()
        let created = WKWebView(
            frame: CGRect(x: 0, y: 0, width: 390, height: 844),
            configuration: config)
        created.customUserAgent =
            "Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) "
            + "AppleWebKit/605.1.15 (KHTML, like Gecko) "
            + "Version/17.0 Mobile/15E148 Safari/604.1"
        created.navigationDelegate = self
        webView = created
        return created
    }

    func cancel() {
        webView?.stopLoading()
        finishNavigation(RemoteError.message("Browser dibatalkan user."))
    }

    private func finishNavigation(_ error: Error?) {
        timeoutTask?.cancel()
        timeoutTask = nil
        let cont = navContinuation
        navContinuation = nil
        if let error {
            cont?.resume(throwing: error)
        } else {
            cont?.resume()
        }
    }

    func webView(_ webView: WKWebView,
                 didFinish navigation: WKNavigation!) {
        finishNavigation(nil)
    }

    func webView(_ webView: WKWebView,
                 didFail navigation: WKNavigation!,
                 withError error: Error) {
        finishNavigation(error)
    }

    func webView(_ webView: WKWebView,
                 didFailProvisionalNavigation navigation: WKNavigation!,
                 withError error: Error) {
        finishNavigation(error)
    }

    private func waitNavigation(_ start: () -> Void) async throws {
        try await withCheckedThrowingContinuation { cont in
            self.navContinuation = cont
            self.timeoutTask = Task { [weak self] in
                try? await Task.sleep(nanoseconds: 25_000_000_000)
                if Task.isCancelled { return }
                await MainActor.run {
                    self?.webView?.stopLoading()
                    self?.finishNavigation(RemoteError.message(
                        "Timeout 25 detik menunggu halaman browser."))
                }
            }
            start()
        }
    }

    private func settle() async {
        // Beri waktu SPA/JS render setelah load selesai.
        for _ in 0..<8 {
            if Task.isCancelled { return }
            try? await Task.sleep(nanoseconds: 500_000_000)
            let ready = try? await evaluate("document.readyState")
            if ready == "complete" { break }
        }
        try? await Task.sleep(nanoseconds: 700_000_000)
    }

    private func evaluate(_ js: String) async throws -> String {
        let result = try await view().evaluateJavaScript(js)
        return (result as? String) ?? ""
    }

    func open(_ rawURL: String) async throws -> String {
        let url = try aiBrowserURL(rawURL)
        try await waitNavigation { view().load(URLRequest(url: url)) }
        await settle()
        if Task.isCancelled {
            throw RemoteError.message("Browser dibatalkan user.")
        }
        return try await extract()
    }

    func extract() async throws -> String {
        guard webView?.url != nil else {
            throw RemoteError.message(
                "Browser belum membuka halaman. Pakai "
                + "browser_action open dulu.")
        }
        let js = """
        (function(){
          const clean=s=>(s||'').replace(/[ \\t]+/g,' ')
            .replace(/\\n{3,}/g,'\\n\\n').trim();
          const text=clean(document.body?document.body.innerText:'');
          const seen=new Set(),links=[];
          document.querySelectorAll('a[href]').forEach(a=>{
            const href=a.href;
            const label=clean(a.innerText
              ||a.getAttribute('aria-label')||'');
            if(!href||!/^https?:/.test(href)||seen.has(href))return;
            seen.add(href);
            if(links.length<40)
              links.push({text:label.slice(0,120),href:href});
          });
          const controls=[];
          document.querySelectorAll(
            'button,input,textarea,select,[role=button]')
            .forEach(el=>{
              if(controls.length>=30)return;
              const label=clean(el.innerText||el.value
                ||el.placeholder||el.getAttribute('aria-label')
                ||el.name||el.type||el.tagName);
              if(label)controls.push(label.slice(0,100));
            });
          return JSON.stringify({title:document.title||'',
            url:location.href,text:text.slice(0,30000),
            total:text.length,links:links,controls:controls});
        })()
        """
        let raw = try await evaluate(js)
        guard let data = raw.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data)
                as? [String: Any] else {
            throw RemoteError.message(
                "Gagal membaca isi halaman dari WebView.")
        }
        let title = (obj["title"] as? String) ?? ""
        let url = (obj["url"] as? String) ?? ""
        var text = (obj["text"] as? String) ?? ""
        let total = (obj["total"] as? Int) ?? text.count
        if text.isEmpty {
            text = "(halaman tidak menampilkan teks; mungkin "
                + "butuh login/captcha yang diselesaikan user)"
        }
        var out = ""
        if !title.isEmpty { out += "Judul: \(title)\n" }
        out += "URL: \(url)\n\n"
        if text.count > 10000 {
            out += String(text.prefix(10000))
                + "\n\n[…dipotong, total \(total) karakter]"
        } else {
            out += text
        }
        if let links = obj["links"] as? [[String: Any]],
           !links.isEmpty {
            out += "\n\nLink penting:"
            for link in links {
                let label = (link["text"] as? String) ?? ""
                let href = (link["href"] as? String) ?? ""
                out += "\n- \(label.isEmpty ? href : label) — \(href)"
            }
        }
        if let controls = obj["controls"] as? [String],
           !controls.isEmpty {
            out += "\n\nKontrol: " + controls.joined(separator: " | ")
        }
        return out
    }

    func perform(_ args: [String: Any]) async throws -> String {
        let action = ((args["action"] as? String) ?? "extract")
            .lowercased()
        switch action {
        case "open":
            return try await open((args["url"] as? String) ?? "")
        case "extract":
            return try await extract()
        case "back":
            guard view().canGoBack else {
                return "Tidak ada halaman sebelumnya.\n\n"
                    + (try await extract())
            }
            try await waitNavigation { view().goBack() }
            await settle()
            return try await extract()
        case "scroll":
            let direction = ((args["direction"] as? String) ?? "down")
                .lowercased()
            let amount = min(max((args["amount"] as? Int) ?? 800,
                                 100), 5000)
            let delta = direction == "up" ? -amount : amount
            _ = try await evaluate(
                "window.scrollBy(0,\(delta)); 'ok'")
            try? await Task.sleep(nanoseconds: 600_000_000)
            return try await extract()
        case "click":
            let selector = (args["selector"] as? String) ?? ""
            let text = (args["text"] as? String) ?? ""
            guard !selector.isEmpty || !text.isEmpty else {
                throw RemoteError.message(
                    "click butuh text (label tombol/link) "
                    + "atau selector CSS.")
            }
            let js = """
            (function(){
              const sel=\(aiJSString(selector));
              const wanted=\(aiJSString(text)).toLowerCase();
              let el=null;
              if(sel){try{el=document.querySelector(sel);}catch(e){
                return JSON.stringify({ok:false,
                  msg:'Selector tidak valid: '+sel});}}
              if(!el&&wanted){
                const all=[...document.querySelectorAll(
                  'a,button,[role=button],input[type=submit],'
                  +'input[type=button]')];
                const visible=all.filter(e=>{
                  const r=e.getBoundingClientRect();
                  return r.width>0&&r.height>0;});
                const label=e=>(e.innerText||e.value
                  ||e.getAttribute('aria-label')||'')
                  .trim().toLowerCase();
                el=visible.find(e=>label(e)===wanted)
                  ||visible.find(e=>label(e).includes(wanted));
              }
              if(!el)return JSON.stringify({ok:false,
                msg:'Elemen klik tidak ditemukan.'});
              el.scrollIntoView({block:'center'});
              const desc=(el.innerText||el.value||el.href
                ||el.tagName||'').trim().slice(0,120);
              el.click();
              return JSON.stringify({ok:true,msg:desc});
            })()
            """
            let raw = try await evaluate(js)
            let obj = (try? JSONSerialization.jsonObject(
                with: Data(raw.utf8))) as? [String: Any] ?? [:]
            guard (obj["ok"] as? Bool) == true else {
                throw RemoteError.message(
                    (obj["msg"] as? String)
                    ?? "Elemen klik tidak ditemukan.")
            }
            // Klik bisa memicu navigasi atau render SPA.
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            await settle()
            return "Klik: \((obj["msg"] as? String) ?? "")\n\n"
                + (try await extract())
        case "type":
            let selector = (args["selector"] as? String) ?? ""
            let value = (args["value"] as? String)
                ?? (args["text"] as? String) ?? ""
            guard !selector.isEmpty else {
                throw RemoteError.message(
                    "type butuh selector CSS field-nya.")
            }
            let js = """
            (function(){
              const sel=\(aiJSString(selector));
              const value=\(aiJSString(value));
              let el=null;
              try{el=document.querySelector(sel);}catch(e){
                return JSON.stringify({ok:false,
                  msg:'Selector tidak valid: '+sel});}
              if(!el)return JSON.stringify({ok:false,
                msg:'Field tidak ditemukan: '+sel});
              const type=(el.type||'').toLowerCase();
              const auto=(el.autocomplete||'').toLowerCase();
              if(type==='password'||auto.includes('password')
                ||auto.includes('cc-')||auto.includes('one-time-code'))
                return JSON.stringify({ok:false,
                  msg:'Field password/kartu/OTP ditolak: '
                    +'kredensial tidak dimasukkan AI.'});
              el.focus();
              if(el.isContentEditable){
                el.innerText=value;
              }else{
                const proto=el.tagName==='TEXTAREA'
                  ?HTMLTextAreaElement.prototype
                  :HTMLInputElement.prototype;
                const setter=Object.getOwnPropertyDescriptor(
                  proto,'value');
                if(setter&&setter.set)setter.set.call(el,value);
                else el.value=value;
              }
              el.dispatchEvent(new Event('input',{bubbles:true}));
              el.dispatchEvent(new Event('change',{bubbles:true}));
              return JSON.stringify({ok:true,
                msg:'Terisi: '+(el.name||el.placeholder||sel)});
            })()
            """
            let raw = try await evaluate(js)
            let obj = (try? JSONSerialization.jsonObject(
                with: Data(raw.utf8))) as? [String: Any] ?? [:]
            guard (obj["ok"] as? Bool) == true else {
                throw RemoteError.message(
                    (obj["msg"] as? String) ?? "Field tidak ditemukan.")
            }
            try? await Task.sleep(nanoseconds: 800_000_000)
            return "\((obj["msg"] as? String) ?? "Terisi")\n\n"
                + (try await extract())
        default:
            throw RemoteError.message(
                "action browser tidak dikenal: \(action). Pakai "
                + "open/click/type/scroll/back/extract.")
        }
    }
}

// web_fetch: WebView ber-JS dulu; gagal/timeout jatuh ke fetch biasa.
func aiWebFetch(_ rawURL: String) async throws -> String {
    do {
        return try await AIBrowserSession.shared.open(rawURL)
    } catch {
        if Task.isCancelled { throw error }
        let plain = try await aiWebFetchPlain(rawURL)
        return "(WebView gagal: \(error.localizedDescription) — "
            + "fallback fetch biasa tanpa JS)\n\n" + plain
    }
}

func aiWebFetchPlain(_ rawURL: String) async throws -> String {
    var text = rawURL.trimmingCharacters(in: .whitespacesAndNewlines)
    if !text.contains("://") { text = "https://" + text }
    guard let url = URL(string: text),
          let scheme = url.scheme?.lowercased(),
          scheme == "http" || scheme == "https",
          url.host != nil else {
        throw RemoteError.message(
            "URL tidak valid / hanya http(s) yang bisa dibuka: \(rawURL)")
    }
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

// MARK: - Layar AI Chat

struct AIChatView: View {
    @Environment(\.colorScheme) var colorScheme
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) var dismiss
    @StateObject var engine: AIChatEngine
    @State var serverId: String = ""
    @State var input: String = ""
    @State var showModelPopup = false
    @State var showHistory = false
    @State var showSent = false
    @State var showModelSettings = false
    @State var showChatSettings = false
    @State var showSkills = false
    @State var showUsage = false
    @State var modelName: String = AIStore.model
    @State var attachments: [AIAttachment] = []
    @State var showAttachSheet = false
    @State var showPhotoPicker = false
    @State var showVideoPicker = false
    @State var showCamera = false
    @State var photoItem: PhotosPickerItem?
    @State var videoItem: PhotosPickerItem?
    @State var attachError: String = ""
    @State var uploading = false
    @State var pickerPresenter = TemplatePickerPresenter()
    // Pesan user yang sedang diedit (sheet Edit pesan).
    @State var editTarget: AIEditTarget? = nil

    init() {
        let last = AIStore.sessions.first
        _engine = StateObject(wrappedValue: AIChatEngine(
            session: last ?? AISession()))
        _serverId = State(initialValue: last?.serverId ?? "")
    }

    var server: HostProfile? {
        store.profiles.first { $0.id == serverId }
            ?? store.profiles.first
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            messages
            composer
        }
        .background(
            LinearGradient(
                colors: colorScheme == .dark
                    ? [Color(red: 0.04, green: 0.05, blue: 0.07),
                       Color(red: 0.07, green: 0.09, blue: 0.13)]
                    : [Color.white,
                       Color(red: 0.92, green: 0.95, blue: 1.0)],
                startPoint: .top, endPoint: .bottom)
            .ignoresSafeArea())
        .navigationBarBackButtonHidden(true)
        .toolbar(.hidden, for: .navigationBar)
        .sheet(isPresented: $showModelPopup) { modelPopup }
        .sheet(isPresented: $showHistory) {
            AIHistoryView { picked in
                engine.session = picked
                serverId = picked.serverId
                showHistory = false
            }
        }
        .sheet(isPresented: $showSent) {
            AISentView { picked in
                input = picked
                showSent = false
            }
        }
        .sheet(isPresented: $showAttachSheet) { attachSheet }
        .photosPicker(isPresented: $showPhotoPicker,
                      selection: $photoItem, matching: .images)
        .photosPicker(isPresented: $showVideoPicker,
                      selection: $videoItem, matching: .videos)
        .sheet(isPresented: $showCamera) {
            AICameraPicker { att in
                if let att { addAttachment(att) }
                showCamera = false
            }
            .ignoresSafeArea()
        }
        .onChange(of: photoItem) { item in
            guard let item else { return }
            photoItem = nil
            Task { await loadPicked(item, kind: "photo") }
        }
        .onChange(of: videoItem) { item in
            guard let item else { return }
            videoItem = nil
            Task { await loadPicked(item, kind: "video") }
        }
        .alert("Lampiran", isPresented: Binding(
            get: { !attachError.isEmpty },
            set: { if !$0 { attachError = "" } })) {
            Button("OK", role: .cancel) { attachError = "" }
        } message: { Text(attachError) }
        .sheet(isPresented: $showModelSettings) {
            AIModelSettingsView(modelName: $modelName)
        }
        .sheet(isPresented: $showChatSettings) { AIChatSettingsView() }
        .sheet(isPresented: $showSkills) {
            AISkillsView(
                activeIds: engine.session.skillIds
                    ?? AIStore.skills.filter { $0.enabled }.map { $0.id },
                onActiveChange: { engine.setSkillIds($0) })
        }
        .sheet(isPresented: $showUsage) {
            AIUsageView(usage: engine.usage, all: engine.allUsage)
                .presentationDetents([.medium])
        }
        .sheet(item: $editTarget) { target in
            AIEditMessageSheet(initialText: target.text) { edited in
                editTarget = nil
                if let edited {
                    engine.editAndResend(id: target.id,
                                         newText: edited,
                                         server: server)
                }
            }
        }
        .confirmationDialog(
            engine.pendingApproval?.tool == "web_search"
                ? "Search the web?"
                : engine.pendingApproval?.tool == "web_fetch"
                    ? "Fetch this URL?"
                    : engine.pendingApproval?.tool == "browser_action"
                        ? "Browser action?"
                        : engine.pendingApproval?.tool == "cpanel_action"
                        ? "cPanel action?"
                        : engine.pendingApproval?.tool
                            == "directadmin_action"
                        ? "DirectAdmin action?"
                        : engine.pendingApproval?.tool == "plesk_action"
                        ? "Plesk action?"
                        : engine.pendingApproval?.tool
                            == "cloudflare_action"
                        ? "Cloudflare action?" : "Run this command?",
            isPresented: Binding(
                get: { engine.pendingApproval != nil },
                set: { if !$0 { engine.resolveApproval(false) } }),
            titleVisibility: .visible,
            presenting: engine.pendingApproval) { pending in
            Button(pending.tool == "run_script"
                   ? "Run (tanya setiap kali)"
                   : "Jalankan (tanya setiap kali)") {
                engine.resolveApproval(true)
            }
            Button("Selalu izinkan tool ini (\(pending.tool))") {
                if !AIStore.alwaysAllowedTools.contains(pending.tool) {
                    AIStore.alwaysAllowedTools += [pending.tool]
                }
                engine.resolveApproval(true)
            }
            Button("Cancel", role: .cancel) {
                engine.resolveApproval(false)
            }
        } message: { pending in
            Text(pending.tool.hasPrefix("web_")
                    || pending.tool == "browser_action"
                 ? "\(pending.script)\n\nDijalankan dari HP langsung, "
                   + "tanpa API key dan tanpa kredensial server."
                   + (pending.tool == "browser_action"
                      ? " Tanpa login otomatis; captcha/OTP "
                        + "diselesaikan user, jangan masukkan "
                        + "kredensial."
                      : "")
                 : "\(pending.serverName)\n\n\(pending.script)")
        }
        .onAppear {
            modelName = AIStore.model
            if serverId.isEmpty { serverId = store.profiles.first?.id ?? "" }
        }
    }

    private var header: some View {
        HStack(spacing: 10) {
            Button { dismiss() } label: {
                Image(systemName: "chevron.left")
                    .font(.headline)
                    .frame(width: 40, height: 40)
                    .background(Circle().fill(Color(.secondarySystemBackground).opacity(0.9)))
            }
            .accessibilityLabel("Kembali")
            Button { showHistory = true } label: {
                Image(systemName: "clock.arrow.circlepath")
                    .font(.title3)
                    .frame(width: 40, height: 40)
                    .background(Circle().fill(Color(.secondarySystemBackground).opacity(0.9)))
            }
            .accessibilityLabel("Riwayat chat")
            MJRProviderTile(providerId: AIStore.provider,
                            providerName: AIStore.preset.name, size: 36)
            Button { showModelPopup = true } label: {
                VStack(spacing: 1) {
                    Text(modelName)
                        .font(.subheadline.bold())
                        .lineLimit(1)
                        .truncationMode(.middle)
                    HStack(spacing: 4) {
                        MJRPlainIcon(systemName: "server.rack",
                                     accent: MJRAccent.teal, size: 11)
                        Circle().fill(Color.green)
                            .frame(width: 7, height: 7)
                        Text(server?.name ?? "Belum ada server")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
            }
            .buttonStyle(.plain)
            Spacer()
            Button { newChat() } label: {
                Image(systemName: "square.and.pencil").font(.title3)
                    .foregroundStyle(Color.primary)
            }
            .accessibilityLabel("Chat baru")
            Menu {
                Button { newChat() } label: {
                    Label("New Chat", systemImage: "plus.message")
                }
                Button { showHistory = true } label: {
                    Label("Open Chats", systemImage: "tray.full")
                }
                Button { showHistory = true } label: {
                    Label("Chat History", systemImage: "clock.arrow.circlepath")
                }
                Button { showSent = true } label: {
                    Label("Sent Messages", systemImage: "text.bubble")
                }
                Divider()
                Button { showModelSettings = true } label: {
                    Label("Model Settings",
                              systemImage: "cpu")
                }
                Button { showChatSettings = true } label: {
                    Label("Chat Settings", systemImage: "slider.horizontal.3")
                }
                Button { showSkills = true } label: {
                    Label("Skills", systemImage: "wand.and.stars")
                }
                Divider()
                Button { showUsage = true } label: {
                    Label("Token Usage chat ini: "
                        + engine.usage.chipText,
                          systemImage: "gauge")
                }
            } label: {
                Image(systemName: "ellipsis.circle").font(.title3)
                    .foregroundStyle(Color.primary)
            }
            .accessibilityLabel("Menu AI Chat")
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(.ultraThinMaterial,
                    in: RoundedRectangle(cornerRadius: 28))
        .overlay(RoundedRectangle(cornerRadius: 28)
            .stroke(Color.primary.opacity(0.12), lineWidth: 1))
        .shadow(color: Color.black.opacity(0.07),
                radius: 14, x: 0, y: 5)
        .padding(.horizontal, 10)
        .padding(.top, 6)
        .padding(.bottom, 4)
    }

    private func newChat() {
        engine.stop()
        engine.session = AISession(serverId: server?.id ?? "",
                                   serverName: server?.name ?? "",
                                   model: AIStore.model)
    }

    private var lastAssistantIndex: Int? {
        engine.session.items.lastIndex(where: { $0.kind == "assistant" })
    }

    private var lastUserIndex: Int? {
        engine.session.items.lastIndex(where: { $0.kind == "user" })
    }

    // Baris pesan dibuat di fungsi bertipe eksplisit supaya closure
    // bar aksi dan ternary regenerate tidak diinferensi di dalam
    // ekspresi ForEach raksasa (timeout type-check run #294).
    private func itemRow(offset: Int, item: AIItem) -> AIItemView {
        let expanded: Bool =
            offset == engine.session.items.count - 1
        let feedback: (String?) -> Void = { value in
            engine.setFeedback(id: item.id, value)
        }
        let reaction: (String?) -> Void = { value in
            engine.setReaction(id: item.id, value)
        }
        var regenerate: (() -> Void)? = nil
        if offset == lastAssistantIndex && !engine.isRunning {
            regenerate = { engine.regenerate(server: server) }
        }
        // Retry: bubble error kirim ulang prompt user sebelumnya;
        // jawaban AI terakhir memakai regenerate (ikon retry di
        // bar aksi). Edit: bubble user dirinya, bubble error
        // mengedit prompt user sebelumnya.
        var retry: (() -> Void)? = nil
        var edit: (() -> Void)? = nil
        if item.kind == "error" {
            retry = { engine.retryError(id: item.id,
                                         server: server) }
            let items = engine.session.items
            if offset < items.count,
               let u = items[..<offset].lastIndex(
                where: { $0.kind == "user" }) {
                let target = AIEditTarget(id: items[u].id,
                                          text: items[u].text)
                edit = { editTarget = target }
            }
        } else if item.kind == "user" {
            let target = AIEditTarget(id: item.id, text: item.text)
            edit = { editTarget = target }
        }
        return AIItemView(item: item,
                          initiallyExpanded: expanded,
                          onFeedback: feedback,
                          onReaction: reaction,
                          onRegenerate: regenerate,
                          onRetry: retry,
                          onEdit: edit,
                          showEditIcon: item.kind == "user"
                            && offset == lastUserIndex
                            && !engine.isRunning,
                          actionsEnabled: !engine.isRunning)
    }

    private var messages: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 10) {
                    if engine.session.items.isEmpty && !engine.isRunning {
                        MJREmptyState(
                            title: "Mulai chat",
                            systemName: "sparkles",
                            accent: MJRAccent.purple,
                            message: "Tanya apa saja tentang "
                                + "\(server?.name ?? "server") — AI bisa "
                                + "menjalankan perintah lewat "
                                + "SFTP/Backend dengan persetujuanmu.")
                    }
                    ForEach(Array(engine.session.items.enumerated()),
                            id: \.element.id) { pair in
                        itemRow(offset: pair.offset, item: pair.element)
                    }
                    if let live = engine.liveTool {
                        AIToolCard(item: live,
                                   liveState: engine.liveToolState)
                    }
                    if !engine.streamingReasoning.isEmpty {
                        AIReasoningView(
                            text: engine.streamingReasoning,
                            duration: 0, live: true)
                    }
                    if !engine.streamingText.isEmpty {
                        AIMarkdownView(text: engine.streamingText)
                    }
                    if engine.thinking
                        && engine.streamingText.isEmpty
                        && engine.streamingReasoning.isEmpty {
                        HStack(spacing: 6) {
                            MJRPlainIcon(systemName: "sparkles",
                                         accent: MJRAccent.purple,
                                         size: 14)
                            ForEach(0..<3, id: \.self) { _ in
                                Circle()
                                    .fill(Color.primary.opacity(0.55))
                                    .frame(width: 7, height: 7)
                            }
                            Text("Thinking...")
                                .foregroundStyle(.secondary)
                        }
                        .padding(.vertical, 4)
                    }
                    Color.clear.frame(height: 1).id("ai-bottom")
                }
                .padding(14)
            }
            .scrollDismissesKeyboard(.interactively)
            .dismissKeyboardOnEmptyTap()
            .onChange(of: engine.session.items.count) { _ in
                withAnimation { proxy.scrollTo("ai-bottom", anchor: .bottom) }
            }
            .onChange(of: engine.thinking) { _ in
                withAnimation { proxy.scrollTo("ai-bottom", anchor: .bottom) }
            }
            .onChange(of: engine.streamingText) { _ in
                proxy.scrollTo("ai-bottom", anchor: .bottom)
            }
            .onChange(of: engine.streamingReasoning) { _ in
                proxy.scrollTo("ai-bottom", anchor: .bottom)
            }
        }
    }

    private var composer: some View {
        VStack(spacing: 8) {
            if !attachments.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(attachments) { att in
                            HStack(spacing: 6) {
                                MJRPlainIcon(
                                    systemName: att.icon,
                                    accent: att.icon == "photo"
                                        ? MJRAccent.green
                                        : att.icon == "video"
                                            ? MJRAccent.purple
                                            : MJRAccent.blue,
                                    size: 15)
                                VStack(alignment: .leading, spacing: 0) {
                                    Text(att.name)
                                        .font(.caption.bold())
                                        .lineLimit(1)
                                    Text(att.sizeText)
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                                Button {
                                    attachments.removeAll { $0.id == att.id }
                                } label: {
                                    Image(systemName: "xmark.circle")
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(Capsule().fill(
                                Color.primary.opacity(0.06)))
                            .overlay(Capsule().stroke(
                                Color.primary.opacity(0.18),
                                lineWidth: 1))
                        }
                        if uploading {
                            ProgressView().controlSize(.small)
                            MJRPlainIcon(systemName: "arrow.up.circle",
                                         accent: MJRAccent.blue,
                                         size: 14)
                            Text("Mengupload ke AI workdir…")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
            TextField("Ask about \(server?.name ?? "server")...",
                      text: $input, axis: .vertical)
                .lineLimit(1...5)
                .textFieldStyle(.plain)
            // + fixed kiri, kirim/stop fixed kanan; hanya chip
            // tengah (/ Plan Skills server token) yang scroll.
            HStack(spacing: 8) {
                Button { showAttachSheet = true } label: {
                    Image(systemName: "plus")
                        .font(.subheadline.bold())
                        .frame(width: 34, height: 34)
                        .background(Circle().fill(
                            Color(.secondarySystemBackground).opacity(0.95)))
                }
                .accessibilityLabel("Lampiran")
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                    Menu {
                        Button { newChat() } label: {
                            Label("/new — chat baru",
                                  systemImage: "plus.message")
                        }
                        Button { engine.planMode.toggle() } label: {
                            Label("/plan — mode rencana",
                                  systemImage: "list.bullet.indent")
                        }
                        Button { showModelPopup = true } label: {
                            Label("/model — pilih model",
                                  systemImage: "cpu")
                        }
                        Button { showSkills = true } label: {
                            Label("/skills — kelola skills",
                                  systemImage: "wand.and.stars")
                        }
                        Button { showUsage = true } label: {
                            Label("/usage — token usage",
                                  systemImage: "gauge")
                        }
                    } label: {
                        chipLabel("/")
                    }
                    Button { engine.planMode.toggle() } label: {
                        chipLabel("Plan", icon: "list.bullet.indent",
                                  active: engine.planMode)
                    }
                    Button { showSkills = true } label: {
                        chipLabel(
                            engine.activeSkills.isEmpty
                                ? "Skills"
                                : "Skills \(engine.activeSkills.count): "
                                    + engine.activeSkills
                                        .map { $0.name }
                                        .joined(separator: ", "),
                            icon: "wand.and.stars",
                            active: !engine.activeSkills.isEmpty)
                    }
                    Menu {
                        ForEach(store.profiles) { profile in
                            Button {
                                serverId = profile.id
                            } label: {
                                Label(
                                    profile.name,
                                    systemImage: profile.id == server?.id
                                        ? "checkmark"
                                        : mjrProfileIconSpec(profile.type)
                                            .symbol)
                            }
                        }
                        if store.profiles.isEmpty {
                            Text("Belum ada profil server")
                        }
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "server.rack")
                            Text(server?.name ?? "Pilih server")
                                .lineLimit(1)
                            Image(systemName: "chevron.down")
                                .font(.caption2)
                        }
                        .font(.subheadline.bold())
                        .foregroundStyle(Color.primary)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(Capsule()
                            .fill(Color.primary.opacity(0.06)))
                        .overlay(Capsule().stroke(
                            Color.primary.opacity(0.18), lineWidth: 1))
                    }
                    Button { showUsage = true } label: {
                        chipLabel(engine.usage.chipText, icon: "gauge")
                    }
                    }
                    .padding(.horizontal, 2)
                }
                .mask(
                    LinearGradient(
                        stops: [
                            .init(color: .clear, location: 0),
                            .init(color: .black, location: 0.04),
                            .init(color: .black, location: 0.96),
                            .init(color: .clear, location: 1),
                        ],
                        startPoint: .leading, endPoint: .trailing))
                if engine.isRunning {
                        Button { engine.stop() } label: {
                            Image(systemName: "stop.fill")
                                .foregroundStyle(Color.primary)
                                .frame(width: 38, height: 38)
                                .overlay(Circle().stroke(
                                    Color.primary.opacity(0.45),
                                    lineWidth: 1))
                        }
                        .accessibilityLabel("Berhenti")
                    } else {
                        Button { submit() } label: {
                            ZStack(alignment: .bottomTrailing) {
                                Image(systemName: "arrow.up")
                                    .bold()
                                    .foregroundStyle(
                                        canSend ? Color.primary
                                            : Color.secondary)
                                    .frame(width: 38, height: 38)
                                    .overlay(Circle().stroke(
                                        Color.primary.opacity(
                                            canSend ? 0.45 : 0.15),
                                        lineWidth: 1))
                                if canSend {
                                    Circle().fill(MJRAccent.purple)
                                        .frame(width: 7, height: 7)
                                }
                            }
                        }
                        .accessibilityLabel("Kirim")
                        .disabled(!canSend)
                    }
            }
        }
        .padding(12)
        .background(.ultraThinMaterial,
                    in: RoundedRectangle(cornerRadius: 26))
        .overlay(RoundedRectangle(cornerRadius: 26)
            .stroke(Color.primary.opacity(0.12), lineWidth: 1))
        .shadow(color: Color.black.opacity(0.09),
                radius: 16, x: 0, y: 6)
        .padding(.horizontal, 10)
        .padding(.bottom, 8)
    }

    private func chipLabel(_ text: String, icon: String? = nil,
                           active: Bool = false) -> some View {
        HStack(spacing: 5) {
            if let icon {
                MJRPlainIcon(
                    systemName: icon,
                    accent: icon == "wand.and.stars"
                        ? MJRAccent.purple
                        : icon == "gauge"
                            ? MJRAccent.purple
                            : MJRAccent.indigo,
                    size: 14)
            }
            Text(text)
        }
        .font(.subheadline)
        .foregroundStyle(Color.primary)
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Capsule().fill(
            active ? Color.primary.opacity(0.12)
                : Color(.secondarySystemBackground)))
        .overlay(Capsule().stroke(
            Color.primary.opacity(active ? 0.45 : 0.12),
            lineWidth: 1))
    }

    private var canSend: Bool {
        !uploading && (!input.trimmingCharacters(
            in: .whitespaces).isEmpty || !attachments.isEmpty)
    }

    private func submit() {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty || !attachments.isEmpty else { return }
        if attachments.isEmpty {
            input = ""
            switch text.lowercased() {
            case "/new": newChat(); return
            case "/plan": engine.planMode.toggle(); return
            case "/model": showModelPopup = true; return
            case "/skills": showSkills = true; return
            case "/usage": showUsage = true; return
            default: break
            }
            engine.send(text, server: server)
            return
        }
        guard let server else {
            attachError = "Pilih server target dulu dari chip di bawah "
                + "composer, lampiran diupload ke AI workdir server itu."
            return
        }
        let pending = attachments
        uploading = true
        Task {
            do {
                let remote = Remote(profile: server)
                _ = try await remote.execRemote(
                    "mkdir -p /home/hatch/workspace/ai-workdir")
                var uploaded: [AIUploadedAttachment] = []
                for att in pending {
                    let name = aiWorkdirName(att.name)
                    let path = "/home/hatch/workspace/ai-workdir/" + name
                    try await remote.upload(att.data, to: path)
                    var dataURL: String? = nil
                    if att.kind == "photo" {
                        dataURL = "data:\(att.mime);base64,"
                            + att.data.base64EncodedString()
                    }
                    uploaded.append(AIUploadedAttachment(
                        name: name, path: path, kind: att.kind,
                        imageDataURL: dataURL))
                }
                attachments = []
                input = ""
                uploading = false
                engine.send(text, attachments: uploaded, server: server)
            } catch {
                uploading = false
                attachError = "Upload lampiran ke AI workdir gagal: "
                    + error.localizedDescription
                    + " Lampiran tetap di composer, coba lagi."
            }
        }
    }

    private func addAttachment(_ att: AIAttachment) {
        guard att.data.count <= 100 * 1024 * 1024 else {
            attachError = "\(att.name) terlalu besar "
                + "(\(att.sizeText), maks 100 MB)."
            return
        }
        attachments.append(att)
    }

    private func loadPicked(_ item: PhotosPickerItem,
                            kind: String) async {
        do {
            guard let data = try await item.loadTransferable(
                type: Data.self) else {
                attachError = "Gagal membaca \(kind == "photo" ? "foto" : "video") dari Photos."
                return
            }
            let type = item.supportedContentTypes.first
            let ext = type?.preferredFilenameExtension
                ?? (kind == "photo" ? "jpg" : "mov")
            let mime = type?.preferredMIMEType
                ?? (kind == "photo" ? "image/jpeg" : "video/quicktime")
            let stamp = Int(Date().timeIntervalSince1970)
            if kind == "photo",
               let image = UIImage(data: data),
               let jpeg = aiJPEGData(image) {
                addAttachment(AIAttachment(
                    name: "photo-\(stamp).jpg", kind: kind,
                    mime: "image/jpeg", data: jpeg))
            } else {
                addAttachment(AIAttachment(
                    name: "\(kind)-\(stamp).\(ext)", kind: kind,
                    mime: mime, data: data))
            }
        } catch {
            attachError = "Gagal membaca lampiran: "
                + error.localizedDescription
        }
    }

    private func pickFiles() {
        pickerPresenter.present { urls in
            for url in urls {
                do {
                    let data = try Data(contentsOf: url)
                    let type = UTType(filenameExtension: url.pathExtension)
                    let kind: String
                    if type?.conforms(to: .image) == true {
                        kind = "photo"
                    } else if type?.conforms(to: .movie) == true
                        || type?.conforms(to: .video) == true {
                        kind = "video"
                    } else {
                        kind = "file"
                    }
                    if kind == "photo",
                       let image = UIImage(data: data),
                       let jpeg = aiJPEGData(image) {
                        addAttachment(AIAttachment(
                            name: url.deletingPathExtension()
                                .lastPathComponent + ".jpg",
                            kind: kind, mime: "image/jpeg", data: jpeg))
                    } else {
                        addAttachment(AIAttachment(
                            name: url.lastPathComponent, kind: kind,
                            mime: type?.preferredMIMEType
                                ?? "application/octet-stream",
                            data: data))
                    }
                } catch {
                    attachError = "Gagal membaca \(url.lastPathComponent): "
                        + error.localizedDescription
                }
            }
        }
    }

    private var attachSheet: some View {
        VStack(spacing: 4) {
            attachRow(icon: "doc", color: MJRAccent.blue, title: "File",
                      subtitle: "Copy a file into the AI workdir") {
                showAttachSheet = false
                pickFiles()
            }
            attachRow(icon: "photo", color: MJRAccent.green, title: "Photo",
                      subtitle: "Choose an image from Photos") {
                showAttachSheet = false
                showPhotoPicker = true
            }
            attachRow(icon: "video", color: MJRAccent.purple, title: "Video",
                      subtitle: "Choose a video from Photos") {
                showAttachSheet = false
                showVideoPicker = true
            }
            attachRow(icon: "camera", color: MJRAccent.orange, title: "Camera",
                      subtitle: "Take a photo or record a video") {
                showAttachSheet = false
                if UIImagePickerController.isSourceTypeAvailable(.camera) {
                    showCamera = true
                } else {
                    attachError = "Kamera tidak tersedia di perangkat ini."
                }
            }
            Divider().padding(.vertical, 6)
            attachRow(icon: "text.bubble", color: MJRAccent.teal,
                      title: "Sent Messages",
                      subtitle: "Reuse a message you sent before") {
                showAttachSheet = false
                showSent = true
            }
            Spacer(minLength: 0)
        }
        .padding(16)
        .presentationDetents([.medium])
    }

    private func attachRow(icon: String, color: Color, title: String,
                           subtitle: String,
                           action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 14) {
                MJRIconTile(systemName: icon, accent: color,
                            size: 44)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).bold().foregroundStyle(.primary)
                    Text(subtitle).font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }
            .padding(.vertical, 8)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var modelPopup: some View {
        NavigationStack {
            List {
                Section {
                    HStack(spacing: 12) {
                        MJRProviderTile(
                            providerId: AIStore.provider,
                            providerName: AIStore.preset.name,
                            size: 40)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(AIStore.preset.name).bold()
                            Text(AIStore.providerHost)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                Section(header: MJRSectionHeader(title: "Model", systemName: "cpu", accent: MJRAccent.purple)) {
                    ForEach(AIStore.models, id: \.self) { name in
                        Button {
                            AIStore.model = name
                            modelName = name
                            showModelPopup = false
                        } label: {
                            HStack(spacing: 10) {
                                MJRPlainIcon(
                                    systemName: "cpu",
                                    accent: MJRAccent.purple,
                                    size: 20)
                                Text(name).foregroundStyle(.primary)
                                Spacer()
                                if name == modelName {
                                    Image(systemName: "checkmark")
                                        .foregroundStyle(Color.blue)
                                        .accessibilityLabel("Model aktif")
                                }
                            }
                        }
                    }
                }
                Section {
                    Menu {
                        ForEach(store.profiles) { profile in
                            Button { serverId = profile.id } label: {
                                Label(
                                    profile.name,
                                    systemImage:
                                        mjrProfileIconSpec(profile.type)
                                            .symbol)
                            }
                        }
                    } label: {
                        Label("Target Server: \(server?.name ?? "-")",
                              systemImage: "server.rack")
                    }
                    Button {
                        showModelPopup = false
                        showModelSettings = true
                    } label: {
                        Label("Model Settings",
                              systemImage: "slider.horizontal.3")
                    }
                }
            }
            .navigationTitle("Model")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Tutup") { showModelPopup = false }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

struct AIItemView: View {
    @Environment(\.colorScheme) var colorScheme
    let item: AIItem
    var initiallyExpanded: Bool = false
    var onFeedback: (String?) -> Void = { _ in }
    var onReaction: (String?) -> Void = { _ in }
    var onRegenerate: (() -> Void)? = nil
    // Coba lagi (bubble error) dan Edit pesan (bubble user /
    // prompt sebelum error). showEditIcon = pensil kecil di
    // bawah bubble user terakhir. actionsEnabled false saat
    // streaming/loop berjalan.
    var onRetry: (() -> Void)? = nil
    var onEdit: (() -> Void)? = nil
    var showEditIcon: Bool = false
    var actionsEnabled: Bool = true
    @State var userExpanded: Bool
    // Init eksplisit WAJIB memuat semua parameter: init kustom di
    // badan struct menekan memberwise init, jadi parameter bar aksi
    // (onFeedback/onReaction/onRegenerate) yang tidak ada di sini
    // membuat call site tidak punya init yang cocok dan compiler
    // timeout type-check (run #294, AIChatViews.swift:1698).
    init(item: AIItem, initiallyExpanded: Bool = false,
         onFeedback: @escaping (String?) -> Void = { _ in },
         onReaction: @escaping (String?) -> Void = { _ in },
         onRegenerate: (() -> Void)? = nil,
         onRetry: (() -> Void)? = nil,
         onEdit: (() -> Void)? = nil,
         showEditIcon: Bool = false,
         actionsEnabled: Bool = true) {
        self.item = item
        self.initiallyExpanded = initiallyExpanded
        self.onFeedback = onFeedback
        self.onReaction = onReaction
        self.onRegenerate = onRegenerate
        self.onRetry = onRetry
        self.onEdit = onEdit
        self.showEditIcon = showEditIcon
        self.actionsEnabled = actionsEnabled
        _userExpanded = State(initialValue: initiallyExpanded)
    }
    private var userLong: Bool {
        item.text.count > 900
            || item.text.components(separatedBy: "\n").count > 12
    }
    var body: some View {
        switch item.kind {
        case "user":
            userBubble
        case "tool":
            AIToolCard(item: item, liveState: "")
        case "reasoning":
            AIReasoningView(text: item.text,
                            duration: item.duration, live: false)
        case "error":
            errorBubble
        default:
            assistantBubble
        }
    }

    @ViewBuilder
    private var userBubble: some View {
            HStack {
                Spacer(minLength: 40)
                VStack(alignment: .trailing, spacing: 8) {
                    ForEach(item.images ?? [], id: \.self) { url in
                        AIChatImageView(urlString: url, alt: "Lampiran")
                    }
                    VStack(alignment: .leading, spacing: 6) {
                        Text(userLong && !userExpanded
                             ? aiTruncateWords(item.text, 700)
                             : item.text)
                        if userLong {
                            Button {
                                withAnimation(
                                    .easeInOut(duration: 0.2)) {
                                    userExpanded.toggle()
                                }
                            } label: {
                                HStack(spacing: 4) {
                                    Text(userExpanded
                                         ? "Sembunyikan"
                                         : "Lihat selengkapnya")
                                    Image(systemName: userExpanded
                                          ? "chevron.up"
                                          : "chevron.down")
                                        .font(.caption2.bold())
                                }
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(Color.blue)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .foregroundStyle(Color.primary.opacity(0.92))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 11)
                    .background(
                        LinearGradient(
                            colors: colorScheme == .dark
                                ? [Color(red: 0.13, green: 0.24, blue: 0.40),
                                   Color(red: 0.10, green: 0.19, blue: 0.34)]
                                : [Color(red: 0.82, green: 0.90, blue: 1.0),
                                   Color(red: 0.68, green: 0.83, blue: 1.0)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing),
                        in: RoundedRectangle(cornerRadius: 20))
                    .shadow(color: Color.blue.opacity(0.14),
                            radius: 8, x: 0, y: 3)
                    .contextMenu {
                        if let onEdit {
                            Button(action: onEdit) {
                                Label("Edit pesan",
                                      systemImage: "pencil")
                            }
                            .disabled(!actionsEnabled)
                        }
                        Button {
                            UIPasteboard.general.string = item.text
                        } label: {
                            Label("Salin", systemImage: "doc.on.doc")
                        }
                        Menu {
                            ForEach(aiReactionEmojis, id: \.self) { e in
                                Button(e) {
                                    onReaction(item.reaction == e
                                               ? nil : e)
                                }
                            }
                            if item.reaction != nil {
                                Button("Hapus reaksi",
                                       role: .destructive) {
                                    onReaction(nil)
                                }
                            }
                        } label: {
                            Label("Reaksi emoji",
                                  systemImage: "face.smiling")
                        }
                    }
                    HStack(spacing: 6) {
                        if showEditIcon, let onEdit {
                            Button(action: onEdit) {
                                Image(systemName: "pencil")
                                    .font(.caption)
                                    .foregroundStyle(Color.secondary)
                                    .frame(width: 28, height: 24)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Edit pesan")
                        }
                        if let reaction = item.reaction {
                            AIReactionChip(emoji: reaction) {
                                onReaction(nil)
                            }
                        }
                    }
                }
            }
    }

    @ViewBuilder
    private var errorBubble: some View {
            VStack(alignment: .leading, spacing: 9) {
                Text(item.text)
                    .font(.subheadline)
                    .foregroundStyle(Color.red)
                if onRetry != nil || onEdit != nil {
                    HStack(spacing: 8) {
                        if let onRetry {
                            Button(action: onRetry) {
                                Label("Coba lagi",
                                      systemImage:
                                        "arrow.clockwise")
                                    .font(.subheadline
                                        .weight(.semibold))
                                    .padding(.horizontal, 13)
                                    .padding(.vertical, 7)
                                    .background(Capsule().fill(
                                        Color.red.opacity(0.16)))
                            }
                            .buttonStyle(.plain)
                            .foregroundStyle(Color.red)
                            .disabled(!actionsEnabled)
                            .opacity(actionsEnabled ? 1 : 0.45)
                        }
                        if let onEdit {
                            Button(action: onEdit) {
                                Label("Edit pesan",
                                      systemImage: "pencil")
                                    .font(.subheadline
                                        .weight(.semibold))
                                    .padding(.horizontal, 13)
                                    .padding(.vertical, 7)
                                    .background(Capsule().stroke(
                                        Color.red.opacity(0.45),
                                        lineWidth: 1))
                            }
                            .buttonStyle(.plain)
                            .foregroundStyle(Color.red)
                            .disabled(!actionsEnabled)
                            .opacity(actionsEnabled ? 1 : 0.45)
                        }
                        Spacer()
                    }
                }
            }
            .padding(11)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 14)
                .fill(Color.red.opacity(0.12)))
    }

    @ViewBuilder
    private var assistantBubble: some View {
            VStack(alignment: .leading, spacing: 6) {
                AICollapsibleMarkdownView(
                    text: item.text,
                    initiallyExpanded: initiallyExpanded)
                    .foregroundStyle(Color.primary.opacity(0.92))
                if let reaction = item.reaction {
                    AIReactionChip(emoji: reaction) {
                        onReaction(nil)
                    }
                }
                AIAssistantActionBar(
                    item: item,
                    onFeedback: onFeedback,
                    onReaction: onReaction,
                    onRegenerate: onRegenerate)
            }
    }
}

// Reaksi emoji yang bisa dipilih dari menu titik 3 / long-press.
let aiReactionEmojis = ["👍", "❤️", "😂", "😮", "😢", "🔥"]

// Target sheet Edit pesan: id item user + teks lamanya.
struct AIEditTarget: Identifiable {
    let id: String
    let text: String
}

// Sheet edit pesan user: teks lama terisi, Kirim ulang mengganti
// pesan itu dan membuang semua item sesudahnya (di engine),
// Batal tidak mengubah apa pun.
struct AIEditMessageSheet: View {
    let initialText: String
    var onDone: (String?) -> Void
    @State var text: String = ""
    @FocusState var focused: Bool

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 10) {
                Text("Pesan hasil edit dikirim ulang; jawaban dan "
                     + "error sesudah pesan ini dibuang. Lampiran "
                     + "pesan lama tetap ikut.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                TextEditor(text: $text)
                    .focused($focused)
                    .frame(minHeight: 140)
                    .padding(8)
                    .background(RoundedRectangle(cornerRadius: 14)
                        .fill(Color(.secondarySystemBackground)
                            .opacity(0.7)))
                    .overlay(RoundedRectangle(cornerRadius: 14)
                        .stroke(Color.primary.opacity(0.12),
                                lineWidth: 1))
                Spacer()
            }
            .padding(16)
            .navigationTitle("Edit pesan")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Batal") { onDone(nil) }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Kirim ulang") { onDone(text) }
                        .fontWeight(.semibold)
                        .disabled(text.trimmingCharacters(
                            in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .onAppear {
                text = initialText
                focused = true
            }
        }
        .presentationDetents([.medium, .large])
    }
}

// Chip reaksi terpasang di pesan; tap = hapus reaksi.
struct AIReactionChip: View {
    let emoji: String
    var onTap: () -> Void
    var body: some View {
        Button(action: onTap) {
            Text(emoji)
                .font(.subheadline)
                .padding(.horizontal, 9)
                .padding(.vertical, 3)
                .background(Capsule().fill(
                    Color(.secondarySystemBackground).opacity(0.9)))
                .overlay(Capsule().stroke(
                    Color.primary.opacity(0.12), lineWidth: 1))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Reaksi \(emoji), ketuk untuk menghapus")
    }
}

// Teks jawaban dibersihkan untuk dibacakan speaker: blok kode
// diganti sebutan, simbol markdown/link dibuang, dipotong wajar.
func aiSpeechText(_ markdown: String) -> String {
    var text = markdown
    // Blok kode ```...``` jangan dibacakan mentah.
    while let open = text.range(of: "```") {
        if let close = text.range(
            of: "```", range: open.upperBound..<text.endIndex) {
            text.replaceSubrange(
                open.lowerBound..<close.upperBound,
                with: " blok kode. ")
        } else {
            text.replaceSubrange(
                open.lowerBound..<text.endIndex,
                with: " blok kode. ")
            break
        }
    }
    // Gambar ![alt](url) -> alt; link [teks](url) -> teks.
    text = text.replacingOccurrences(
        of: "!\\[([^\\]]*)\\]\\([^)]*\\)", with: "$1",
        options: .regularExpression)
    text = text.replacingOccurrences(
        of: "\\[([^\\]]*)\\]\\([^)]*\\)", with: "$1",
        options: .regularExpression)
    // Simbol markdown dan tabel.
    for ch in ["#", "*", "_", "`", ">", "|", "~"] {
        text = text.replacingOccurrences(of: ch, with: " ")
    }
    text = text.replacingOccurrences(
        of: "\\s+", with: " ", options: .regularExpression)
        .trimmingCharacters(in: .whitespacesAndNewlines)
    return String(text.prefix(4000))
}

// Speaker TTS bawaan; satu suara pada satu waktu, tap lagi stop.
@MainActor
final class AISpeaker: NSObject, ObservableObject,
    AVSpeechSynthesizerDelegate {
    static let shared = AISpeaker()
    @Published var speakingId: String? = nil
    private let synth = AVSpeechSynthesizer()
    override init() {
        super.init()
        synth.delegate = self
    }
    func toggle(id: String, markdown: String) {
        if speakingId == id {
            synth.stopSpeaking(at: .immediate)
            speakingId = nil
            return
        }
        synth.stopSpeaking(at: .immediate)
        let utterance = AVSpeechUtterance(
            string: aiSpeechText(markdown))
        // Bahasa Indonesia bila suara tersedia, selain itu default.
        if let voice = AVSpeechSynthesisVoice(language: "id-ID") {
            utterance.voice = voice
        }
        speakingId = id
        synth.speak(utterance)
    }
    nonisolated func speechSynthesizer(
        _ synthesizer: AVSpeechSynthesizer,
        didFinish utterance: AVSpeechUtterance) {
        Task { @MainActor in self.speakingId = nil }
    }
    nonisolated func speechSynthesizer(
        _ synthesizer: AVSpeechSynthesizer,
        didCancel utterance: AVSpeechUtterance) {
        Task { @MainActor in self.speakingId = nil }
    }
}

// Bar aksi di bawah jawaban AI selesai, gaya ChatGPT: salin,
// like/dislike, speaker, bagikan, titik 3 (reaksi emoji, buat
// ulang, salin markdown, ekspor .md).
struct AIAssistantActionBar: View {
    let item: AIItem
    var onFeedback: (String?) -> Void
    var onReaction: (String?) -> Void
    var onRegenerate: (() -> Void)? = nil
    @State var copied = false
    @State var exportURL: URL? = nil
    @ObservedObject var speaker = AISpeaker.shared

    private var speaking: Bool { speaker.speakingId == item.id }

    private func iconButton(_ name: String, label: String,
                            active: Bool = false,
                            action: @escaping () -> Void)
        -> some View {
        Button(action: action) {
            Image(systemName: name)
                .font(.subheadline)
                .foregroundStyle(active ? Color.blue : Color.secondary)
                .frame(width: 32, height: 28)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    var body: some View {
        HStack(spacing: 2) {
            copyButton
            likeButton
            dislikeButton
            speakerButton
            shareButton
            moreMenu
            if onRegenerate != nil {
                retryButton
            }
            Spacer()
        }
        .sheet(item: $exportURL) { url in
            AIShareSheet(url: url)
        }
    }

    @ViewBuilder
    private var copyButton: some View {
            iconButton(copied ? "checkmark" : "doc.on.doc",
                       label: "Salin jawaban",
                       active: copied) {
                UIPasteboard.general.string = item.text
                copied = true
                DispatchQueue.main.asyncAfter(
                    deadline: .now() + 1.6) { copied = false }
            }
    }

    @ViewBuilder
    private var likeButton: some View {
            iconButton(item.feedback == "like"
                       ? "hand.thumbsup.fill" : "hand.thumbsup",
                       label: "Suka",
                       active: item.feedback == "like") {
                onFeedback(item.feedback == "like" ? nil : "like")
            }
    }

    @ViewBuilder
    private var dislikeButton: some View {
            iconButton(item.feedback == "dislike"
                       ? "hand.thumbsdown.fill" : "hand.thumbsdown",
                       label: "Tidak suka",
                       active: item.feedback == "dislike") {
                onFeedback(item.feedback == "dislike"
                           ? nil : "dislike")
            }
    }

    @ViewBuilder
    private var speakerButton: some View {
            iconButton(speaking ? "stop.circle.fill"
                       : "speaker.wave.2",
                       label: speaking ? "Berhenti membaca"
                       : "Dengarkan jawaban",
                       active: speaking) {
                speaker.toggle(id: item.id, markdown: item.text)
            }
    }

    @ViewBuilder
    private var shareButton: some View {
            ShareLink(item: item.text) {
                Image(systemName: "square.and.arrow.up")
                    .font(.subheadline)
                    .foregroundStyle(Color.secondary)
                    .frame(width: 32, height: 28)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("Bagikan jawaban")
    }

    @ViewBuilder
    private var retryButton: some View {
            iconButton("arrow.clockwise",
                       label: "Kirim ulang, buat ulang jawaban") {
                onRegenerate?()
            }
    }

    @ViewBuilder
    private var moreMenu: some View {
            Menu {
                Menu {
                    ForEach(aiReactionEmojis, id: \.self) { e in
                        Button {
                            onReaction(item.reaction == e ? nil : e)
                        } label: {
                            if item.reaction == e {
                                Label(e, systemImage: "checkmark")
                            } else {
                                Text(e)
                            }
                        }
                    }
                    if item.reaction != nil {
                        Button("Hapus reaksi", role: .destructive) {
                            onReaction(nil)
                        }
                    }
                } label: {
                    Label("Reaksi emoji", systemImage: "face.smiling")
                }
                if let onRegenerate {
                    Button(action: onRegenerate) {
                        Label("Buat ulang jawaban",
                              systemImage: "arrow.clockwise")
                    }
                }
                Button {
                    UIPasteboard.general.string = item.text
                    copied = true
                    DispatchQueue.main.asyncAfter(
                        deadline: .now() + 1.6) { copied = false }
                } label: {
                    Label("Salin markdown",
                          systemImage: "doc.on.doc")
                }
                Button {
                    let url = FileManager.default.temporaryDirectory
                        .appendingPathComponent("jawaban-ai.md")
                    try? item.text.write(to: url, atomically: true,
                                         encoding: .utf8)
                    exportURL = url
                } label: {
                    Label("Ekspor .md", systemImage: "doc.text")
                }
            } label: {
                Image(systemName: "ellipsis.circle")
                    .font(.subheadline)
                    .foregroundStyle(Color.secondary)
                    .frame(width: 32, height: 28)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("Menu jawaban")
    }
}

struct AIShareSheet: UIViewControllerRepresentable {
    let url: URL
    func makeUIViewController(context: Context)
        -> UIActivityViewController {
        UIActivityViewController(activityItems: [url],
                                 applicationActivities: nil)
    }
    func updateUIViewController(
        _ controller: UIActivityViewController, context: Context) {}
}

// Reasoning model: pill ringkas abu terlipat default
// ("Thinking 3.2s · n baris"), tap expand isi, tap lagi lipat.
struct AIReasoningView: View {
    let text: String
    let duration: Double
    let live: Bool
    @State var expanded = false
    private var lineCount: Int {
        text.isEmpty ? 0 : text.components(separatedBy: "\n").count
    }
    private var label: String {
        if live { return "Thinking… · \(lineCount) baris" }
        if duration > 0 {
            return String(format: "Thinking %.1fs · %d baris",
                          duration, lineCount)
        }
        return "Reasoning · \(lineCount) baris"
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button {
                withAnimation(.easeInOut(duration: 0.18)) {
                    expanded.toggle()
                }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "brain")
                        .font(.caption)
                    Text(label)
                        .font(.caption.weight(.semibold))
                    Image(systemName: expanded
                          ? "chevron.down" : "chevron.right")
                        .font(.caption2.weight(.bold))
                }
                .foregroundStyle(.secondary)
                .padding(.horizontal, 11)
                .padding(.vertical, 6)
                .background(Capsule().fill(
                    Color(.secondarySystemBackground).opacity(0.85)))
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            if expanded {
                Text(text)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                    .background(RoundedRectangle(cornerRadius: 14)
                        .fill(Color(.secondarySystemBackground)
                            .opacity(0.55)))
            }
        }
        .containerRelativeFrame(.horizontal, alignment: .leading) {
            width, _ in width * 0.92
        }
    }
}

// Kartu alat gaya Terminal Mini (opsi B): gelap, lebar maks 85% rata
// kiri, header tiga titik + judul + status, isi maks 3 baris hijau,
// footer Tool output + Copy. Tap header/footer: expand penuh
// (script + output lengkap), tap lagi lipat ke mini.
struct AIToolCard: View {
    let item: AIItem
    let liveState: String   // "" selesai | waiting | running
    @Environment(\.colorScheme) var colorScheme
    @State var expanded = false
    @State var copied = false

    private var statusText: String {
        if liveState == "waiting" { return "waiting" }
        if liveState == "running" { return "running" }
        if item.state == "cancelled" { return "cancelled" }
        if item.state == "failed" {
            return String(format: "gagal · %.1fs", item.duration)
        }
        return String(format: "%.1fs", item.duration)
    }
    private var statusColor: Color {
        if liveState == "waiting" { return .orange }
        if liveState == "running" { return .blue }
        if item.state == "done" { return .green }
        if item.state == "cancelled" { return .gray }
        return .red
    }
    private var toolName: String { item.tool ?? "run_script" }
    private var title: String {
        switch toolName {
        case "web_search": return "Browser"
        case "web_fetch": return "Fetch URL"
        case "browser_action": return "Browser"
        case "cpanel_action": return "cPanel"
        case "directadmin_action": return "DirectAdmin"
        case "plesk_action": return "Plesk"
        case "cloudflare_action": return "Cloudflare"
        default: return "Run script"
        }
    }
    private var toolIcon: String {
        mjrToolIconSpec(toolName).symbol
    }
    private var detailLabel: String {
        switch toolName {
        case "web_search": return "Query"
        case "web_fetch": return "URL"
        case "browser_action", "cpanel_action", "directadmin_action",
             "plesk_action", "cloudflare_action": return "Aksi"
        default: return "Script"
        }
    }
    private var statusIcon: String {
        if liveState == "waiting" { return "clock" }
        if liveState == "running" { return "gearshape" }
        if item.state == "done" { return "checkmark" }
        if item.state == "cancelled" { return "minus.circle" }
        return "xmark"
    }
    private var lineCount: Int {
        item.output.isEmpty
            ? 0 : item.output.components(separatedBy: "\n").count
    }
    private var preview: String {
        let body = item.script.trimmingCharacters(
            in: .whitespacesAndNewlines)
        return toolName == "run_script" && !body.isEmpty
            ? "$ " + body : body
    }
    private let termGreen = Color(red: 0.30, green: 0.92, blue: 0.42)
    // Terang: terminal gelap kontras di chat terang. Gelap: kartu
    // sedikit lebih terang dari latar chat + tepi lebih terang.
    private var termBg: Color {
        colorScheme == .dark
            ? Color(red: 0.085, green: 0.115, blue: 0.16)
            : Color(red: 0.045, green: 0.065, blue: 0.09)
    }
    private var termBorder: Color {
        if liveState == "running" { return Color.blue.opacity(0.55) }
        return colorScheme == .dark
            ? Color.white.opacity(0.28) : Color.white.opacity(0.08)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Header: tiga titik + judul alat + status/durasi.
            Button {
                withAnimation(.easeInOut(duration: 0.18)) {
                    expanded.toggle()
                }
            } label: {
                HStack(spacing: 7) {
                    Circle().fill(Color.red.opacity(0.9))
                        .frame(width: 11, height: 11)
                    Circle().fill(Color.yellow.opacity(0.9))
                        .frame(width: 11, height: 11)
                    Circle().fill(Color.green.opacity(0.9))
                        .frame(width: 11, height: 11)
                    Image(systemName: toolIcon)
                        .font(.caption)
                        .foregroundStyle(Color.white.opacity(0.75))
                        .padding(.leading, 5)
                    Text(title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    Spacer(minLength: 6)
                    HStack(spacing: 4) {
                        Image(systemName: statusIcon)
                            .font(.caption2.weight(.bold))
                        Text(statusText)
                            .font(.caption.monospacedDigit())
                            .lineLimit(1)
                    }
                    .foregroundStyle(statusColor)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Capsule()
                        .fill(statusColor.opacity(0.16)))
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            // Isi: mini maks 3 baris, expand script + output lengkap.
            if expanded {
                VStack(alignment: .leading, spacing: 6) {
                    Text(detailLabel)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(Color.white.opacity(0.45))
                    Text(item.script.isEmpty ? "—" : item.script)
                        .font(.footnote.monospaced())
                        .foregroundStyle(termGreen)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Divider().overlay(Color.white.opacity(0.12))
                    Text("Tool output · \(lineCount) baris")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(Color.white.opacity(0.45))
                    Text(item.output.isEmpty
                         ? "(tidak ada output)" : item.output)
                        .font(.footnote.monospaced())
                        .foregroundStyle(Color.white.opacity(0.85))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.horizontal, 12)
                .padding(.bottom, 10)
            } else {
                Text(preview.isEmpty ? "—" : preview)
                    .font(.footnote.monospaced())
                    .foregroundStyle(termGreen)
                    .lineLimit(3)
                    .truncationMode(.tail)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 12)
                    .padding(.bottom, 10)
                    .contentShape(Rectangle())
                    .onTapGesture {
                        withAnimation(.easeInOut(duration: 0.18)) {
                            expanded = true
                        }
                    }
            }

            Divider().overlay(Color.white.opacity(0.12))

            // Footer: Tool output n baris + chevron + Copy.
            HStack(spacing: 7) {
                Button {
                    withAnimation(.easeInOut(duration: 0.18)) {
                        expanded.toggle()
                    }
                } label: {
                    HStack(spacing: 7) {
                        Image(systemName: "list.bullet.rectangle")
                            .font(.caption)
                        Text("Tool output")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(.white)
                        Text("\(lineCount) baris")
                            .font(.footnote)
                            .foregroundStyle(Color.white.opacity(0.5))
                        Spacer(minLength: 6)
                        Image(systemName: expanded
                              ? "chevron.down" : "chevron.right")
                            .font(.caption.weight(.semibold))
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                Divider()
                    .frame(height: 16)
                    .overlay(Color.white.opacity(0.15))
                Button {
                    UIPasteboard.general.string = item.output.isEmpty
                        ? item.script : item.output
                    copied = true
                    DispatchQueue.main.asyncAfter(
                        deadline: .now() + 1.5) { copied = false }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: copied
                              ? "checkmark" : "doc.on.doc")
                        Text(copied ? "Disalin" : "Copy")
                    }
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.white)
                }
                .buttonStyle(.plain)
            }
            .foregroundStyle(Color.white.opacity(0.65))
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
        }
        .background(RoundedRectangle(cornerRadius: 16).fill(termBg))
        .overlay(RoundedRectangle(cornerRadius: 16)
            .stroke(termBorder))
        .shadow(color: Color.black.opacity(0.18), radius: 10, x: 0, y: 4)
        .containerRelativeFrame(.horizontal, alignment: .leading) {
            width, _ in width * 0.85
        }
    }
}

// MARK: - History / Sent / Settings / Skills / Usage

struct AIHistoryView: View {
    @Environment(\.dismiss) var dismiss
    @State var sessions: [AISession] = AIStore.sessions
    let onPick: (AISession) -> Void

    var body: some View {
        NavigationStack {
            List {
                if sessions.isEmpty {
                    MJREmptyState(
                        title: "Belum ada chat tersimpan",
                        systemName: "clock.arrow.circlepath",
                        accent: MJRAccent.purple,
                        message: "Chat yang kamu mulai akan "
                            + "muncul di sini.")
                }
                ForEach(sessions) { session in
                    Button { onPick(session) } label: {
                        HStack(spacing: 12) {
                            MJRIconTile(
                                systemName: "text.bubble",
                                accent: MJRAccent.purple, size: 38)
                            VStack(alignment: .leading, spacing: 2) {
                            Text(session.title)
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                                Text("\(session.serverName) · \(session.model)")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                        }
                    }
                }
                .onDelete { offsets in
                    sessions.remove(atOffsets: offsets)
                    AIStore.sessions = sessions
                }
            }
            .navigationTitle("Chat History")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Tutup") { dismiss() }
                }
            }
        }
    }
}

struct AISentView: View {
    @Environment(\.dismiss) var dismiss
    var onPick: ((String) -> Void)? = nil
    var sent: [(String, String)] {
        AIStore.sessions.flatMap { session in
            session.items.filter { $0.kind == "user" }
                .map { (session.title, $0.text) }
        }
    }
    var body: some View {
        NavigationStack {
            List {
                if sent.isEmpty {
                    MJREmptyState(
                        title: "Belum ada pesan terkirim",
                        systemName: "text.bubble",
                        accent: MJRAccent.teal,
                        message: "Pesan yang pernah kamu kirim "
                            + "bisa dipakai ulang dari sini.")
                }
                ForEach(Array(sent.enumerated()), id: \.offset) { pair in
                    Button {
                        if let onPick { onPick(pair.element.1) }
                    } label: {
                        HStack(spacing: 12) {
                            MJRIconTile(
                                systemName: "arrow.up.message",
                                accent: MJRAccent.teal, size: 38)
                            VStack(alignment: .leading, spacing: 2) {
                            Text(pair.element.1)
                                .foregroundStyle(.primary)
                                .multilineTextAlignment(.leading)
                            Text(pair.element.0)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
            .navigationTitle("Sent Messages")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Tutup") { dismiss() }
                }
            }
        }
    }
}

struct AIModelSettingsView: View {
    @Environment(\.dismiss) var dismiss
    @Binding var modelName: String
    @State var baseURL: String = AIStore.baseURL
    @State var apiKey: String = ""
    @State var hasKey: Bool = !AIStore.apiKey.isEmpty
    @State var models: [String] = AIStore.models
    @State var newModel: String = ""
    @State var status: String = ""
    @State var loading = false
    @State var provider: String = AIStore.provider

    private func switchProvider(_ id: String) {
        // Simpan isian provider lama dulu supaya tidak hilang,
        // lalu muat base/model/key provider tujuan (terpisah).
        AIStore.baseURL = baseURL.trimmingCharacters(in: .whitespaces)
        if !apiKey.isEmpty {
            AIStore.apiKey = apiKey.trimmingCharacters(in: .whitespaces)
        }
        AIStore.provider = id
        provider = id
        baseURL = AIStore.baseURL
        apiKey = ""
        hasKey = !AIStore.apiKey.isEmpty
        models = AIStore.models
        modelName = AIStore.model
        status = AIStore.preset.note
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Provider", selection: Binding(
                        get: { provider },
                        set: { switchProvider($0) })) {
                        ForEach(AIStore.providers) { preset in
                            HStack(spacing: 10) {
                                MJRProviderTile(
                                    providerId: preset.id,
                                    providerName: preset.name,
                                    size: 30)
                                Text(preset.name)
                            }
                            .tag(preset.id)
                        }
                    }
                    Text(AIStore.preset.note)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                } header: {
                    MJRSectionHeader(title: "Provider",
                                     systemName: "sparkles",
                                     accent: MJRAccent.purple)
                }
                Section {
                    HStack(spacing: 10) {
                        MJRPlainIcon(systemName: "link",
                                     accent: MJRAccent.blue, size: 20)
                        TextField("Base URL", text: $baseURL)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .font(.footnote.monospaced())
                    }
                    HStack(spacing: 10) {
                        MJRPlainIcon(systemName: "key",
                                     accent: MJRAccent.teal, size: 20)
                        SecureField(hasKey
                                    ? "API Key (tersimpan, isi untuk ganti)"
                                    : "API Key",
                                    text: $apiKey)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                    }
                    Button {
                        AIStore.baseURL = baseURL
                            .trimmingCharacters(in: .whitespaces)
                        if !apiKey.isEmpty {
                            AIStore.apiKey = apiKey
                                .trimmingCharacters(in: .whitespaces)
                            apiKey = ""
                            hasKey = true
                        }
                        status = "Tersimpan. Key hanya di Keychain."
                    } label: {
                        Label("Simpan", systemImage: "checkmark.circle")
                    }
                    Button {
                        Task { await loadModels() }
                    } label: {
                        if loading {
                            ProgressView()
                        } else {
                            Label("Muat daftar model \(AIStore.preset.name)",
                                  systemImage: "arrow.down.circle")
                        }
                    }
                    .disabled(loading)
                    if !status.isEmpty {
                        Text(status).font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                } header: {
                    MJRSectionHeader(
                        title: "Koneksi \(AIStore.preset.name)",
                        systemName: "link",
                        accent: MJRAccent.blue)
                }
                Section {

                    ForEach(models, id: \.self) { name in
                        Button {
                            AIStore.model = name
                            modelName = name
                        } label: {
                            HStack(spacing: 10) {
                                MJRPlainIcon(
                                    systemName: "cpu",
                                    accent: MJRAccent.purple,
                                    size: 20)
                                Text(name).foregroundStyle(.primary)
                                Spacer()
                                if name == modelName {
                                    Image(systemName: "checkmark")
                                        .foregroundStyle(Color.blue)
                                        .accessibilityLabel("Model aktif")
                                }
                            }
                        }
                    }
                    .onDelete { offsets in
                        models.remove(atOffsets: offsets)
                        AIStore.models = models
                    }
                    HStack(spacing: 10) {
                        MJRPlainIcon(systemName: "plus.circle",
                                     accent: MJRAccent.green, size: 20)
                        TextField("Tambah model manual", text: $newModel)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        Button {
                            let name = newModel
                                .trimmingCharacters(in: .whitespaces)
                            guard !name.isEmpty,
                                  !models.contains(name) else { return }
                            models.append(name)
                            AIStore.models = models
                            newModel = ""
                        } label: {
                            Label("Tambah", systemImage: "plus")
                        }
                    }
                } header: {
                    MJRSectionHeader(title: "Model aktif",
                                     systemName: "cpu",
                                     accent: MJRAccent.purple)
                }
            }
            .navigationTitle("Model Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Tutup") { dismiss() }
                }
            }
        }
    }

    private func loadModels() async {
        AIStore.baseURL = baseURL.trimmingCharacters(in: .whitespaces)
        if !apiKey.isEmpty {
            AIStore.apiKey = apiKey.trimmingCharacters(in: .whitespaces)
            apiKey = ""
            hasKey = true
        }
        loading = true
        defer { loading = false }
        do {
            let fetched = try await AIChatEngine.fetchModels()
            if fetched.isEmpty {
                status = "Provider tidak mengembalikan model. "
                    + "Tambah manual di bawah."
            } else {
                models = fetched
                AIStore.models = fetched
                status = "\(fetched.count) model dimuat."
            }
        } catch {
            status = "Gagal memuat model: \(error.localizedDescription)"
        }
    }
}

struct AIChatSettingsView: View {
    @Environment(\.dismiss) var dismiss
    @State var approvalMode: String = AIStore.approvalMode
    @State var alwaysAllowed: [String] = AIStore.alwaysAllowedTools

    var body: some View {
        NavigationStack {
            Form {
                Section(header: MJRSectionHeader(title: "Persetujuan perintah", systemName: "checkmark.shield", accent: MJRAccent.green)) {
                    Picker("Mode", selection: $approvalMode) {
                        Text("Tanya dulu").tag("ask")
                        Text("Gas sendiri").tag("auto")
                    }
                    .pickerStyle(.segmented)
                    .onChange(of: approvalMode) { value in
                        AIStore.approvalMode = value
                    }
                    Text(approvalMode == "auto"
                         ? "AI menjalankan perintah tanpa bertanya. "
                           + "Hati-hati: aksesnya root di server target."
                         : "Setiap alat (run_script, web_search, "
                           + "web_fetch, browser_action, cpanel_action, "
                           + "directadmin_action, plesk_action, "
                           + "cloudflare_action) muncul kartu "
                           + "persetujuan. "
                           + "Pilih tanya setiap kali atau Selalu "
                           + "izinkan tool ini — berlaku per tool.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                Section(header: MJRSectionHeader(title: "Tool selalu diizinkan", systemName: "wrench.and.screwdriver", accent: MJRAccent.gray)) {
                    if alwaysAllowed.isEmpty {
                        Text("Belum ada. Semua tool ditanya setiap kali.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(alwaysAllowed, id: \.self) { tool in
                            HStack {
                                Label(tool, systemImage: "checkmark.shield")
                                Spacer()
                                Button(role: .destructive) {
                                    alwaysAllowed.removeAll { $0 == tool }
                                    AIStore.alwaysAllowedTools = alwaysAllowed
                                } label: { Text("Cabut") }
                            }
                        }
                        Button(role: .destructive) {
                            alwaysAllowed = []
                            AIStore.alwaysAllowedTools = []
                        } label: {
                            Label("Reset: tanya lagi semua tool",
                                  systemImage: "arrow.uturn.backward")
                        }
                    }
                }
                Section {
                    Button(role: .destructive) {
                        AIStore.usage = AITokenUsage()
                    } label: {
                        Label("Reset Total Token Semua Chat",
                              systemImage: "trash")
                    }
                }
            }
            .navigationTitle("Chat Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Tutup") { dismiss() }
                }
            }
        }
    }
}

struct AISkillsView: View {
    @Environment(\.dismiss) var dismiss
    @State var skills: [AISkill] = AIStore.skills
    @State var activeIds: [String]
    let onActiveChange: ([String]) -> Void
    @State var name: String = ""
    @State var instruction: String = ""
    @State var editing: AISkill?

    init(activeIds: [String],
         onActiveChange: @escaping ([String]) -> Void) {
        _activeIds = State(initialValue: activeIds)
        self.onActiveChange = onActiveChange
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {

                    if skills.isEmpty {
                        Text("Belum ada skill. Tambah di bawah, mis. "
                             + "\"Jawab singkat\" atau \"Selalu cek "
                             + "findmnt sebelum timpa\".")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    ForEach(skills) { skill in
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(spacing: 10) {
                                MJRIconTile(
                                    systemName: "wand.and.stars",
                                    accent: MJRAccent.purple,
                                    size: 36)
                                Toggle(skill.name, isOn: Binding(
                                get: { activeIds.contains(skill.id) },
                                set: { on in
                                    if on {
                                        if !activeIds.contains(skill.id) {
                                            activeIds.append(skill.id)
                                        }
                                    } else {
                                        activeIds.removeAll {
                                            $0 == skill.id
                                        }
                                    }
                                    onActiveChange(activeIds)
                                }))
                            }
                            Text(skill.instruction)
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                            HStack {
                                Button { editing = skill } label: {
                                    Label("Edit",
                                          systemImage: "pencil")
                                }
                                .font(.footnote)
                                Spacer()
                                Button(role: .destructive) {
                                    skills.removeAll { $0.id == skill.id }
                                    activeIds.removeAll { $0 == skill.id }
                                    save()
                                    onActiveChange(activeIds)
                                } label: {
                                    Label("Hapus",
                                          systemImage: "trash")
                                }
                                .font(.footnote)
                            }
                        }
                    }
                    Text("Toggle berlaku untuk chat ini saja dan "
                         + "kelihatan di chip Skills composer. Skill "
                         + "baru otomatis aktif di chat ini; chat baru "
                         + "mengikuti skill yang enabled global.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                } header: {
                    MJRSectionHeader(
                        title: "Skill aktif di chat ini",
                        systemName: "wand.and.stars",
                        accent: MJRAccent.purple)
                }
                Section {
                    HStack(spacing: 10) {
                        MJRPlainIcon(systemName: "tag",
                                     accent: MJRAccent.purple,
                                     size: 20)
                        TextField("Nama", text: $name)
                    }
                    HStack(alignment: .top, spacing: 10) {
                        MJRPlainIcon(systemName: "text.alignleft",
                                     accent: MJRAccent.indigo,
                                     size: 20)
                        TextField("Instruksi", text: $instruction,
                                  axis: .vertical)
                            .lineLimit(2...5)
                    }
                    Button {
                        let n = name.trimmingCharacters(in: .whitespaces)
                        let i = instruction
                            .trimmingCharacters(in: .whitespaces)
                        guard !n.isEmpty, !i.isEmpty else { return }
                        let skill = AISkill(name: n, instruction: i)
                        skills.append(skill)
                        activeIds.append(skill.id)
                        name = ""
                        instruction = ""
                        save()
                        onActiveChange(activeIds)
                    } label: {
                        Label("Tambah", systemImage: "plus.circle")
                    }
                } header: {
                    MJRSectionHeader(
                        title: "Tambah skill custom",
                        systemName: "plus.circle",
                        accent: MJRAccent.green)
                }
            }
            .navigationTitle("Skills")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Tutup") { dismiss() }
                }
            }
            .sheet(item: $editing) { skill in
                AISkillEditorView(skill: skill) { updated in
                    if let idx = skills.firstIndex(
                        where: { $0.id == updated.id }) {
                        skills[idx] = updated
                    }
                    save()
                }
            }
        }
    }

    private func save() { AIStore.skills = skills }
}

struct AISkillEditorView: View {
    @Environment(\.dismiss) var dismiss
    @State var skill: AISkill
    let onSave: (AISkill) -> Void

    var body: some View {
        NavigationStack {
            Form {
                Section(header: MJRSectionHeader(title: "Nama", systemName: "tag", accent: MJRAccent.teal)) {
                    TextField("Nama skill", text: $skill.name)
                }
                Section(header: MJRSectionHeader(title: "Instruksi", systemName: "text.alignleft", accent: MJRAccent.indigo)) {
                    TextField("Instruksi", text: $skill.instruction,
                              axis: .vertical)
                        .lineLimit(3...10)
                }
                Section {
                    Toggle("Enabled global (chat baru)", isOn: $skill.enabled)
                }
            }
            .navigationTitle("Edit Skill")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Batal") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Simpan") {
                        skill.name = skill.name
                            .trimmingCharacters(in: .whitespaces)
                        skill.instruction = skill.instruction
                            .trimmingCharacters(in: .whitespaces)
                        if !skill.name.isEmpty,
                           !skill.instruction.isEmpty {
                            onSave(skill)
                        }
                        dismiss()
                    }
                }
            }
        }
    }
}

struct AIUsageView: View {
    @Environment(\.dismiss) var dismiss
    let usage: AITokenUsage
    let all: AITokenUsage

    var body: some View {
        NavigationStack {
            List {
                Section(header: MJRSectionHeader(title: "Chat ini", systemName: "text.bubble", accent: MJRAccent.purple)) {
                    if usage.requests == 0 && usage.unreported == 0 {
                        Text("Belum ada data usage dari server untuk "
                            + "chat ini (sesi lama atau belum ada "
                            + "request).")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    } else {
                        rows(usage)
                    }
                }
                Section(header: MJRSectionHeader(title: "Semua chat", systemName: "tray.full", accent: MJRAccent.indigo)) {
                    rows(all)
                }
                Section {
                    Text("Angka hanya dari field usage resmi server "
                        + "per request, diakumulasi per chat. Request "
                        + "yang tidak dilaporkan server tokennya "
                        + "tidak dihitung dan tidak diestimasi lokal.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Token Usage")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Tutup") { dismiss() }
                }
            }
        }
    }

    @ViewBuilder
    private func rows(_ u: AITokenUsage) -> some View {
        row("Total", aiFullNumber(u.total))
        row("Input", aiFullNumber(u.input))
        row("Cached Input", aiFullNumber(u.cached))
        row("Output", aiFullNumber(u.output))
        row("Requests", "\(u.requests)")
        row("Konteks terakhir", aiFullNumber(u.context))
        if u.unreported > 0 {
            row("Tidak dilaporkan server", "\(u.unreported) request")
        }
    }

    private func usageIcon(_ label: String) -> String {
        switch label {
        case "Total": return "sum"
        case "Input": return "arrow.down.circle"
        case "Cached Input": return "internaldrive"
        case "Output": return "arrow.up.circle"
        case "Requests": return "arrow.left.arrow.right"
        case "Konteks terakhir": return "text.alignleft"
        default: return "questionmark.circle"
        }
    }

    private func row(_ label: String, _ value: String) -> some View {
        HStack(spacing: 10) {
            MJRPlainIcon(systemName: usageIcon(label),
                         accent: MJRAccent.purple, size: 20)
            Text(label)
            Spacer()
            Text(value).foregroundStyle(.secondary)
                .monospacedDigit()
        }
    }
}


// Foto dikompres JPEG maks sisi 1568 supaya upload + data URL ke
// model tidak meledakkan payload.
func aiJPEGData(_ image: UIImage) -> Data? {
    let maxSide: CGFloat = 1568
    let size = image.size
    let scale = min(1, maxSide / max(size.width, size.height))
    if scale >= 1 { return image.jpegData(compressionQuality: 0.82) }
    let target = CGSize(width: size.width * scale,
                        height: size.height * scale)
    let renderer = UIGraphicsImageRenderer(size: target)
    let resized = renderer.image { _ in
        image.draw(in: CGRect(origin: .zero, size: target))
    }
    return resized.jpegData(compressionQuality: 0.82)
}

struct AICameraPicker: UIViewControllerRepresentable {
    let onPick: (AIAttachment?) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onPick: onPick) }

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.mediaTypes = [UTType.image.identifier,
                             UTType.movie.identifier]
        picker.videoQuality = .typeMedium
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ controller: UIImagePickerController,
                                context: Context) {}

    final class Coordinator: NSObject, UIImagePickerControllerDelegate,
                             UINavigationControllerDelegate {
        let onPick: (AIAttachment?) -> Void
        init(onPick: @escaping (AIAttachment?) -> Void) {
            self.onPick = onPick
        }
        func imagePickerController(
            _ picker: UIImagePickerController,
            didFinishPickingMediaWithInfo info:
                [UIImagePickerController.InfoKey: Any]
        ) {
            let stamp = Int(Date().timeIntervalSince1970)
            if let image = info[.originalImage] as? UIImage,
               let jpeg = aiJPEGData(image) {
                onPick(AIAttachment(name: "camera-\(stamp).jpg",
                                    kind: "photo", mime: "image/jpeg",
                                    data: jpeg))
            } else if let url = info[.mediaURL] as? URL,
                      let data = try? Data(contentsOf: url) {
                onPick(AIAttachment(
                    name: "camera-\(stamp).\(url.pathExtension)",
                    kind: "video", mime: "video/quicktime", data: data))
            } else {
                onPick(nil)
            }
        }
        func imagePickerControllerDidCancel(
            _ picker: UIImagePickerController
        ) {
            onPick(nil)
        }
    }
}
