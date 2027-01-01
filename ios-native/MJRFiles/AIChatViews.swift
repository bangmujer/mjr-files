import SwiftUI
import UIKit
import AVFoundation
import PhotosUI
import UniformTypeIdentifiers
import WebKit
import QuickLook

// MARK: - AI Chat bawaan (gaya NeoServer)
//
// Agen OpenAI-compatible dengan alat run_script (dieksekusi
// lewat Remote(profile target) yang sudah ada (SSH untuk SFTP/VPS,
// /api/exec untuk Backend), atau target lokal di HP sendiri:
// Local Native (shell Darwin/Safe via AILocalRunner), atau
// MJR Agent Desktop (Mac/Windows via relay, AgentDesktop.swift).
// API key hanya di
// Keychain, tidak pernah ditampilkan ulang penuh atau di-log.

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
    // Checkpoint/retry kartu tool: callId mengikat kartu ke entri
    // hasil tool di history API (retry mengganti entri itu, bukan
    // menambah hasil kedua). argsJSON = argumen persis tool itu.
    var callId: String? = nil
    var argsJSON: String? = nil
    var retryCount: Int? = nil
    var failureKind: String? = nil  // exit | network | error
    // Exit code asli perintah yang SELESAI jalan (run_script).
    // Nonzero bukan kegagalan transport: chip amber "selesai ·
    // exit N", bukan X merah. Opsional supaya kartu sesi lama
    // tetap terbaca (chip lama mem-parse marker [exit N]).
    var exitCode: Int? = nil
    // Waktu tool mulai jalan (epoch) untuk durasi berjalan di
    // chip live. Opsional, sesi lama nil.
    var startedAt: Double? = nil
    // save_file: path relatif Documents, mis. MJR Files/AI/tes.md
    var savedPath: String? = nil
    // save_script: id script di menu Script untuk Buka/Run.
    var savedScriptId: String? = nil
    // Multi Agent: label segmen "Perencana · model" /
    // "Eksekutor · model" / "Reviewer · model". Opsional
    // supaya sesi lama tetap terbaca; nil = chat satu model.
    var roleLabel: String? = nil
    // Environment run_script yang benar-benar menjalankan
    // kartu ini: nama server, "Local Native · /bin/sh",
    // "Local Native · Safe", "Local Native · ROOT · …".
    // Opsional supaya kartu sesi lama
    // tetap terbaca; Retry kembali ke environment asal ini.
    var environment: String? = nil
    // run_script MJR Agent Desktop: device+shell asal kartu
    // ini, supaya Retry kembali ke device yang sama persis
    // (bukan device/shell yang sedang dipilih sekarang).
    // Opsional supaya kartu sesi lama tetap terbaca.
    var agentDeviceId: String? = nil
    var agentShell: String? = nil
}

// Nama tampil target lokal AI ("native"), nil untuk
// server/nilai tidak dikenal. Nilai lokal lama yang sudah
// tidak tersedia TIDAK dianggap server: pemanggil wajib
// meminta user memilih target lagi (lihat
// hasLegacyLocalTarget di engine).
func aiLocalTargetName(_ localTarget: String?) -> String? {
    switch localTarget {
    case "native": return "Local Native"
    default: return nil
    }
}

// Satu peran Multi Agent. provider kosong = ikut provider+
// model chat saat ini (default semua peran); provider terisi =
// provider tersimpan itu dengan model-nya sendiri (model
// kosong = model tersimpan provider tersebut). Key tetap per
// provider di Keychain, tidak pernah ditampilkan.
struct AIRoleConfig: Codable, Equatable {
    var provider: String = ""
    var model: String = ""
    var enabled: Bool = true

    enum CodingKeys: String, CodingKey {
        case provider, model, enabled
    }
}

extension AIRoleConfig {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        provider = try c.decodeIfPresent(String.self,
                                         forKey: .provider) ?? ""
        model = try c.decodeIfPresent(String.self,
                                      forKey: .model) ?? ""
        enabled = try c.decodeIfPresent(Bool.self,
                                        forKey: .enabled) ?? true
    }
}

// Konfigurasi Multi Agent per chat. Eksekutor wajib aktif
// (enabled-nya diabaikan/dipaksa true saat disimpan).
struct AIMultiAgentConfig: Codable, Equatable {
    var enabled: Bool = false
    var planner = AIRoleConfig()
    var executor = AIRoleConfig()
    var reviewer = AIRoleConfig()

    enum CodingKeys: String, CodingKey {
        case enabled, planner, executor, reviewer
    }
}

extension AIMultiAgentConfig {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        enabled = try c.decodeIfPresent(Bool.self,
                                        forKey: .enabled) ?? false
        planner = try c.decodeIfPresent(AIRoleConfig.self,
                                        forKey: .planner)
            ?? AIRoleConfig()
        executor = try c.decodeIfPresent(AIRoleConfig.self,
                                         forKey: .executor)
            ?? AIRoleConfig()
        reviewer = try c.decodeIfPresent(AIRoleConfig.self,
                                         forKey: .reviewer)
            ?? AIRoleConfig()
    }
}

// Usage server per peran+provider+model (Multi Agent).
// Hanya angka usage resmi server; request tanpa usage masuk
// unreported, token tidak ditebak.
struct AIRoleUsage: Codable, Equatable, Identifiable {
    var role: String = ""       // Perencana | Eksekutor | Reviewer
    var provider: String = ""   // nama provider tampil
    var model: String = ""
    var total: Int = 0
    var input: Int = 0
    var cached: Int = 0
    var output: Int = 0
    var requests: Int = 0
    var unreported: Int = 0

    var id: String { role + "|" + provider + "|" + model }

    enum CodingKeys: String, CodingKey {
        case role, provider, model, total, input, cached
        case output, requests, unreported
    }
}

extension AIRoleUsage {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        role = try c.decodeIfPresent(String.self, forKey: .role) ?? ""
        provider = try c.decodeIfPresent(String.self,
                                         forKey: .provider) ?? ""
        model = try c.decodeIfPresent(String.self,
                                      forKey: .model) ?? ""
        total = try c.decodeIfPresent(Int.self, forKey: .total) ?? 0
        input = try c.decodeIfPresent(Int.self, forKey: .input) ?? 0
        cached = try c.decodeIfPresent(Int.self,
                                       forKey: .cached) ?? 0
        output = try c.decodeIfPresent(Int.self,
                                       forKey: .output) ?? 0
        requests = try c.decodeIfPresent(Int.self,
                                         forKey: .requests) ?? 0
        unreported = try c.decodeIfPresent(Int.self,
                                           forKey: .unreported) ?? 0
    }
}

// Tool yang sudah diminta model tapi hasil akhirnya belum masuk
// history. state: pending (belum jalan) | running (sedang jalan
// saat checkpoint ditulis) | unknown (app mati/suspend di tengah,
// hasil tidak diketahui).
struct AIPendingTool: Codable, Equatable {
    var callId: String
    var tool: String
    var detail: String
    var argsJSON: String
    var state: String = "pending"
    var mutating: Bool = true
    // Environment run_script saat tool diminta model, supaya
    // resume checkpoint kembali ke target asal walau user
    // sempat ganti target. Opsional: checkpoint lama nil =
    // ikut target sesi saat ini.
    var environment: String? = nil
    // run_script MJR Agent Desktop: device+shell asal tool
    // ini, supaya resume checkpoint kembali ke device yang
    // sama. Opsional: checkpoint lama nil.
    var agentDeviceId: String? = nil
    var agentShell: String? = nil
}

// Checkpoint loop AI, ditulis persisten tiap langkah: sesudah
// respons model, sesudah tiap tool selesai, dan sebelum tool
// jalan. App dibunuh/suspend/network putus -> buka lagi chat
// menampilkan status terputus + Lanjutkan dari langkah terakhir,
// tool yang sudah selesai tidak dijalankan ulang.
struct AICheckpoint: Codable, Equatable {
    var status: String = "running"  // running | interrupted
    var step: Int = 0               // request model ke-N
    var phase: String = "model"     // model | tool
    var pendingTools: [AIPendingTool] = []
    var lastError: String = ""
    var updatedAt: Double = Date().timeIntervalSince1970
    // Multi Agent: peran yang sedang/akan jalan
    // ("" = satu model | planner | executor | reviewer),
    // putaran review ke-N, rencana Perencana, catatan
    // Reviewer untuk putaran perbaikan, dan ringkasan hasil
    // Eksekutor untuk Reviewer. Resume melanjutkan peran ini,
    // bukan mengulang Perencana. Decode lama aman lewat
    // init(from:) di bawah (decodeIfPresent + default).
    var multiRole: String = ""
    var reviewRound: Int = 0
    var planText: String = ""
    var reviewNote: String = ""
    var executorSummary: String = ""

    enum CodingKeys: String, CodingKey {
        case status, step, phase, pendingTools, lastError
        case updatedAt, multiRole, reviewRound, planText
        case reviewNote, executorSummary
    }
}

extension AICheckpoint {
    // Checkpoint sesi lama (sebelum Multi Agent) tidak punya
    // field baru; semuanya default aman, sesi tidak hilang.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        status = try c.decodeIfPresent(String.self,
                                       forKey: .status) ?? "running"
        step = try c.decodeIfPresent(Int.self, forKey: .step) ?? 0
        phase = try c.decodeIfPresent(String.self,
                                      forKey: .phase) ?? "model"
        pendingTools = try c.decodeIfPresent(
            [AIPendingTool].self, forKey: .pendingTools) ?? []
        lastError = try c.decodeIfPresent(String.self,
                                          forKey: .lastError) ?? ""
        updatedAt = try c.decodeIfPresent(Double.self,
                                          forKey: .updatedAt)
            ?? Date().timeIntervalSince1970
        multiRole = try c.decodeIfPresent(String.self,
                                          forKey: .multiRole) ?? ""
        reviewRound = try c.decodeIfPresent(Int.self,
                                            forKey: .reviewRound) ?? 0
        planText = try c.decodeIfPresent(String.self,
                                         forKey: .planText) ?? ""
        reviewNote = try c.decodeIfPresent(String.self,
                                           forKey: .reviewNote) ?? ""
        executorSummary = try c.decodeIfPresent(
            String.self, forKey: .executorSummary) ?? ""
    }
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
    var checkpoint: AICheckpoint? = nil
    // Multi Agent khusus chat ini; nil = sesi lama / belum
    // pernah diatur = OFF (satu model persis seperti dulu).
    // Chat baru diisi template default terakhir (AIStore).
    var multiAgent: AIMultiAgentConfig? = nil
    // Sidebar riwayat: disematkan user + waktu aktivitas
    // terakhir (pengelompokan Hari ini/Kemarin/Lebih lama).
    // Opsional supaya sesi lama tetap terbaca; updatedAt nil
    // = pakai created.
    var pinned: Bool? = nil
    var updatedAt: Double? = nil
    // Target run_script chat ini: nil = server (sesi lama /
    // belum pernah memilih lokal), "native" = Local Native,
    // "none" = Tanpa Target (Chat Saja: tanpa server/shell,
    // browser/web/save tetap jalan),
    // "agent:<deviceId>" = MJR Agent Desktop (Mac/Windows
    // via relay; shell pilihan di agentShell),
    // Nilai lokal lain dari versi lama = target sudah
    // tidak tersedia, user wajib memilih target lagi.
    // Persisten per chat; memilih
    // lokal mengabaikan serverId/serverName untuk
    // run_script (disimpan supaya kembali ke server
    // memulihkan pilihan lama), memilih server mengosongkan
    // field ini lagi. AI Root TIDAK di sini: state engine
    // non-persisten, reset ganti target/chat/restart app.
    var localTarget: String? = nil
    // Shell MJR Agent Desktop pilihan chat ini (id shell
    // device, mis. zsh/powershell/wsl:Ubuntu). nil/kosong =
    // shell pertama device. Persisten per chat; opsional
    // supaya sesi lama tetap terbaca.
    var agentShell: String? = nil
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
    // Rincian Multi Agent per peran+provider+model. Total di
    // atas tetap satu-satunya total (tidak dobel): byRole
    // hanya rincian dari request peran yang sama.
    var byRole: [AIRoleUsage] = []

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

    // Catat usage server satu request peran ke rincian.
    // Dipanggil bersamaan dengan addServerUsage (total), jadi
    // angka yang sama dirinci, bukan ditambah dua kali.
    mutating func addRoleUsage(role: String, provider: String,
                               model: String, input: Int,
                               output: Int, cached: Int,
                               total: Int) {
        if let i = byRole.firstIndex(where: {
            $0.role == role && $0.provider == provider
                && $0.model == model
        }) {
            byRole[i].input += input
            byRole[i].output += output
            byRole[i].cached += cached
            byRole[i].total += total
            byRole[i].requests += 1
        } else {
            byRole.append(AIRoleUsage(
                role: role, provider: provider, model: model,
                total: total, input: input, cached: cached,
                output: output, requests: 1, unreported: 0))
        }
    }

    mutating func addRoleUnreported(role: String,
                                    provider: String,
                                    model: String) {
        if let i = byRole.firstIndex(where: {
            $0.role == role && $0.provider == provider
                && $0.model == model
        }) {
            byRole[i].unreported += 1
        } else {
            byRole.append(AIRoleUsage(
                role: role, provider: provider, model: model,
                unreported: 1))
        }
    }

    enum CodingKeys: String, CodingKey {
        case total, input, cached, output, requests, context
        case unreported, byRole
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
        byRole = try c.decodeIfPresent([AIRoleUsage].self,
                                       forKey: .byRole) ?? []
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
    static var preset: AIProviderPreset { preset(for: provider) }
    static func preset(for id: String) -> AIProviderPreset {
        providers.first { $0.id == id } ?? providers[0]
    }
    static var isClaude: Bool { provider == "claude" }
    private static func scoped(_ field: String) -> String {
        scoped(field, for: provider)
    }
    private static func scoped(_ field: String,
                               for id: String) -> String {
        // ArxPays memakai kunci legacy supaya pengaturan lama utuh.
        id == "arxpays" ? "ai_\(field)" : "ai_\(field)_\(id)"
    }
    // Bacaan per provider tersimpan (Multi Agent: tiap peran
    // bisa provider/model beda tanpa mengubah provider aktif
    // chat). Setter tetap hanya untuk provider aktif di atas.
    static func baseURL(for id: String) -> String {
        defaults.string(forKey: scoped("base_url", for: id))
            ?? preset(for: id).defaultBase
    }
    static func model(for id: String) -> String {
        defaults.string(forKey: scoped("model", for: id))
            ?? preset(for: id).defaultModel
    }
    static func models(for id: String) -> [String] {
        defaults.stringArray(forKey: scoped("models", for: id))
            ?? preset(for: id).defaultModels
    }
    static func apiKey(for id: String) -> String {
        let key = id == "arxpays" ? "ai_api_key" : "ai_api_key_\(id)"
        guard let data = Keychain.read(key) else { return "" }
        return String(data: data, encoding: .utf8) ?? ""
    }
    // Konfigurasi request satu peran: provider kosong = ikut
    // provider+model chat saat ini; model kosong = model
    // tersimpan provider peran itu.
    static func providerConfig(for role: AIRoleConfig)
        -> AIProviderConfig {
        if role.provider.isEmpty {
            return AIProviderConfig(
                providerId: provider, providerName: preset.name,
                baseURL: baseURL, model: model, apiKey: apiKey)
        }
        let p = preset(for: role.provider)
        return AIProviderConfig(
            providerId: p.id, providerName: p.name,
            baseURL: baseURL(for: p.id),
            model: role.model.isEmpty ? model(for: p.id)
                : role.model,
            apiKey: apiKey(for: p.id))
    }
    // Template Multi Agent terakhir yang diatur user: chat
    // baru mengikuti ini (toggle + peran). nil = belum pernah
    // diatur = OFF, peran ikut chat saat ini.
    static var multiAgentTemplate: AIMultiAgentConfig? {
        get {
            guard let data = defaults.data(
                    forKey: "ai_multi_agent_template_v1"),
                  let decoded = try? JSONDecoder().decode(
                    AIMultiAgentConfig.self, from: data)
            else { return nil }
            return decoded
        }
        set {
            if let newValue,
               let data = try? JSONEncoder().encode(newValue) {
                defaults.set(data,
                             forKey: "ai_multi_agent_template_v1")
            } else if newValue == nil {
                defaults.removeObject(
                    forKey: "ai_multi_agent_template_v1")
            }
        }
    }
    // Pilihan target terakhir user untuk chat baru:
    // "none" (Tanpa Target) | "native" | "server" |
    // "agent:<deviceId>" (MJR Agent Desktop).
    // Kosong = belum pernah memilih (ikuti chat saat ini).
    // Chat lama tetap targetnya sendiri, tidak diubah ini.
    static var lastTargetChoice: String {
        get {
            defaults.string(forKey: "ai_last_target_choice_v1")
                ?? ""
        }
        set {
            defaults.set(newValue,
                         forKey: "ai_last_target_choice_v1")
        }
    }
    static var baseURL: String {
        get { baseURL(for: provider) }
        set { defaults.set(newValue, forKey: scoped("base_url")) }
    }
    static var model: String {
        get { model(for: provider) }
        set { defaults.set(newValue, forKey: scoped("model")) }
    }
    static var models: [String] {
        get { models(for: provider) }
        set { defaults.set(newValue, forKey: scoped("models")) }
    }
    static var approvalMode: String {
        get { defaults.string(forKey: "ai_approval_mode") ?? "ask" }
        set { defaults.set(newValue, forKey: "ai_approval_mode") }
    }
    // Hemat Token (Chat Settings > Hemat Token). Default hemat
    // berlaku juga untuk user lama yang belum pernah mengatur:
    // output tool ke model maks 4.000 karakter, perintah hemat
    // output ON, history terkirim terakhir 20 pesan.
    static var toolOutputLimit: Int {
        get {
            let v = defaults.integer(forKey: "ai_tool_output_limit")
            return [2000, 4000, 12000, 30000].contains(v) ? v : 4000
        }
        set { defaults.set(newValue, forKey: "ai_tool_output_limit") }
    }
    static var frugalCommands: Bool {
        get {
            defaults.object(forKey: "ai_frugal_commands") == nil
                ? true
                : defaults.bool(forKey: "ai_frugal_commands")
        }
        set { defaults.set(newValue, forKey: "ai_frugal_commands") }
    }
    // 0 = semua pesan dikirim.
    static var historyLimit: Int {
        get {
            guard defaults.object(forKey: "ai_history_limit") != nil
            else { return 20 }
            let v = defaults.integer(forKey: "ai_history_limit")
            return [0, 10, 20, 40].contains(v) ? v : 20
        }
        set { defaults.set(newValue, forKey: "ai_history_limit") }
    }
    // Batas langkah tool per loop (Chat Settings > Hemat
    // Token). 0 = Tanpa batas (default, termasuk user lama
    // yang belum pernah mengatur): loop jalan sampai jawaban
    // akhir / LOLOS / user Stop. 25/50/100 = batas finite,
    // banner hanya muncul bila batas pilihan itu tercapai.
    static var toolStepLimit: Int {
        get {
            guard defaults.object(
                forKey: "ai_tool_step_limit") != nil
            else { return 0 }
            let v = defaults.integer(forKey: "ai_tool_step_limit")
            return [0, 25, 50, 100].contains(v) ? v : 0
        }
        set { defaults.set(newValue, forKey: "ai_tool_step_limit") }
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
            apiKey(for: provider)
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

// Nama tampil peran Multi Agent dari kunci checkpoint.
func aiRoleDisplayName(_ role: String) -> String {
    switch role {
    case "planner": return "Perencana"
    case "executor": return "Eksekutor"
    case "reviewer": return "Reviewer"
    default: return ""
    }
}

// Peringatan tool calling untuk Eksekutor (heuristik nama
// model yang dikenal): model teks/embedding/gambar dan
// reasoning murni yang API-nya dikenal tidak mendukung tool
// call, plus varian uncensored/abliterated yang dukungannya
// tidak terjamin di gateway. Ini peringatan saja, tidak
// memblokir: bila model ternyata bisa, tetap jalan; bila
// tidak, Eksekutor hanya menjawab teks tanpa menjalankan
// tool dan itu terlihat di segmen + catatan Reviewer.
func aiToolCallingWarning(providerId: String,
                          model: String) -> String? {
    let m = model.lowercased()
        .trimmingCharacters(in: .whitespaces)
    if m.isEmpty {
        return "Model Eksekutor kosong. Pilih/isi model dulu; "
            + "tanpa model request Eksekutor pasti gagal."
    }
    let noTool = ["embedding", "whisper", "tts", "dall-e",
                  "moderation", "rerank", "imagen", "veo-",
                  "deepseek-r1", "deepseek-reasoner",
                  "o1-preview", "o1-mini", "llama-2", "llama2",
                  "gemma-2", "gemma2", "gemma-3", "gemma3",
                  "phi-3-mini", "phi-3-medium"]
    if noTool.contains(where: { m.contains($0) })
        || m.hasSuffix("-r1") || m.contains("-r1-")
        || m.contains("image-generation") {
        return "Model ini dikenal tidak mendukung tool "
            + "calling. Sebagai Eksekutor ia kemungkinan hanya "
            + "menjawab teks dan tidak menjalankan tool apa "
            + "pun. Pakai model dengan tool/function calling "
            + "untuk Eksekutor; model ini tetap boleh jadi "
            + "Perencana/Reviewer."
    }
    if m.contains("uncensored") || m.contains("abliterated") {
        return "Varian uncensored/abliterated: dukungan tool "
            + "calling di gateway tidak terjamin. Boleh dicoba "
            + "sebagai Eksekutor, tapi perhatikan segmen "
            + "Eksekutor: bila ia hanya menjawab teks tanpa "
            + "kartu tool, ganti model Eksekutor yang mendukung "
            + "tool calling."
    }
    if providerId == "custom" {
        return "Provider Custom: dukungan tool calling "
            + "tergantung server/modelnya dan tidak bisa "
            + "dipastikan dari sini. Bila Eksekutor hanya "
            + "menjawab teks tanpa kartu tool, model/server "
            + "itu tidak meneruskan tool call."
    }
    return nil
}

// MARK: - Hemat Token
//
// Kartu tool di layar selalu output utuh. Yang dipotong hanya
// salinan yang dikirim ke model: head+tail (awal+akhir, tengah
// dibuang) dengan penanda jelas supaya model minta potongan
// spesifik (head/tail/grep/sed rentang), bukan dump ulang.
func aiHeadTailTruncate(_ text: String, limit: Int) -> String {
    guard limit > 0, text.count > limit else { return text }
    let marker = "\n[output dipotong: \(limit) dari "
        + "\(text.count) karakter, pakai head/tail/grep "
        + "untuk bagian lain]\n"
    let keep = max(0, limit - marker.count)
    let headCount = keep * 2 / 3
    let tailCount = keep - headCount
    return String(text.prefix(headCount)) + marker
        + String(text.suffix(tailCount))
}

func aiGroupedNumber(_ value: Int) -> String {
    let digits = String(abs(value))
    var out = ""
    for (i, ch) in digits.enumerated() {
        if i > 0 && (digits.count - i) % 3 == 0 { out += "." }
        out.append(ch)
    }
    return (value < 0 ? "-" : "") + out
}

// Teks polos satu pesan history untuk ringkasan/perkiraan.
// Gambar lampiran tidak dihitung dari base64-nya.
private func aiHistoryPlainText(_ message: [String: Any]) -> String {
    if let s = message["content"] as? String { return s }
    if let parts = message["content"] as? [[String: Any]] {
        return parts.compactMap { $0["text"] as? String }
            .joined(separator: " ")
    }
    return ""
}

private func aiFlatShort(_ text: String, _ max: Int) -> String {
    let flat = text.split(whereSeparator: { $0.isWhitespace })
        .joined(separator: " ")
    return flat.count <= max ? flat
        : String(flat.prefix(max)) + "…"
}

// Ringkasan mekanis lokal pesan lama yang tidak dikirim:
// daftar tool yang sudah dijalankan + hasil akhirnya pendek,
// supaya model tidak mengulang tool. TIDAK memanggil model
// (itu bakar token); ini perkiraan lokal, disebut apa adanya.
private func aiLocalHistorySummary(
    _ dropped: [[String: Any]]) -> String {
    var lines: [String] = []
    for message in dropped {
        let role = (message["role"] as? String) ?? ""
        switch role {
        case "user":
            let text = aiFlatShort(aiHistoryPlainText(message), 140)
            if !text.isEmpty { lines.append("- User: " + text) }
        case "assistant":
            if let calls = message["tool_calls"]
                as? [[String: Any]], !calls.isEmpty {
                for call in calls {
                    let fn = call["function"] as? [String: Any]
                    let name = (fn?["name"] as? String) ?? "tool"
                    let args = (fn?["arguments"] as? String) ?? ""
                    lines.append("- Tool " + name + ": "
                        + aiFlatShort(args, 140))
                }
            } else {
                let text = aiFlatShort(
                    aiHistoryPlainText(message), 140)
                if !text.isEmpty { lines.append("- AI: " + text) }
            }
        case "tool":
            let text = aiFlatShort(aiHistoryPlainText(message), 180)
            if !text.isEmpty {
                lines.append("- Hasil tool: " + text)
            }
        default:
            break
        }
    }
    // Ambil yang paling baru, total dibatasi supaya ringkasan
    // sendiri tidak jadi beban token.
    var kept: [String] = []
    var total = 0
    for line in lines.suffix(30).reversed() {
        if total + line.count > 3000 { break }
        kept.insert(line, at: 0)
        total += line.count
    }
    return "[Ringkasan lokal otomatis \(dropped.count) pesan lama "
        + "yang tidak dikirim demi hemat token. Ini ringkasan "
        + "mekanis lokal (perkiraan), bukan dari model. Tool "
        + "berikut sudah dijalankan, jangan ulangi tanpa alasan "
        + "baru; minta potongan spesifik bila perlu detail:]\n"
        + kept.joined(separator: "\n")
}

// History yang benar-benar dikirim ke model request ini:
// terakhir N pesan (batas aman: tidak mulai dari pesan tool
// yatim tanpa tool_calls pasangannya, provider menolak itu),
// pesan lama diganti ringkasan lokal, output tool lama
// dipotong maks 1.000 karakter kecuali tool terakhir yang
// mengikuti batas output tool. Argumen besar tool lama
// (content/code save_file/save_script) juga dipotong supaya
// tidak terkirim ulang utuh tiap request.
func aiHistoryForModel(_ historyJSON: [String],
                       toolLimit: Int = AIStore.toolOutputLimit,
                       historyLimit: Int = AIStore.historyLimit)
    -> [[String: Any]] {
    var all: [[String: Any]] = []
    for raw in historyJSON {
        if let obj = try? JSONSerialization.jsonObject(
            with: Data(raw.utf8)) as? [String: Any] {
            all.append(obj)
        }
    }
    let limit = historyLimit
    var start = 0
    if limit > 0 && all.count > limit {
        start = all.count - limit
        while start < all.count
            && (all[start]["role"] as? String) == "tool" {
            start += 1
        }
    }
    var out: [[String: Any]] = []
    if start > 0 {
        out.append(["role": "user",
                    "content": aiLocalHistorySummary(
                        Array(all[..<start]))])
    }
    let kept = Array(all[start...])
    let lastToolIndex = kept.lastIndex(
        where: { ($0["role"] as? String) == "tool" })
    let lastAssistantIndex = kept.lastIndex(
        where: { ($0["role"] as? String) == "assistant" })
    for (index, message) in kept.enumerated() {
        var msg = message
        let role = (msg["role"] as? String) ?? ""
        if role == "tool", let content = msg["content"] as? String {
            let cap = index == lastToolIndex
                ? toolLimit : 1000
            msg["content"] = aiHeadTailTruncate(content, limit: cap)
        }
        if role == "assistant", index != lastAssistantIndex,
           var calls = msg["tool_calls"] as? [[String: Any]] {
            for i in calls.indices {
                guard var fn = calls[i]["function"]
                        as? [String: Any],
                      let argsText = fn["arguments"] as? String,
                      argsText.count > 1000,
                      var args = (try? JSONSerialization.jsonObject(
                        with: Data(argsText.utf8)))
                        as? [String: Any]
                else { continue }
                for key in ["content", "code", "script"] {
                    if let value = args[key] as? String,
                       value.count > 1000 {
                        args[key] = aiHeadTailTruncate(
                            value, limit: 1000)
                    }
                }
                if let data = try? JSONSerialization.data(
                    withJSONObject: args),
                   let raw = String(data: data, encoding: .utf8) {
                    fn["arguments"] = raw
                    calls[i]["function"] = fn
                }
            }
            msg["tool_calls"] = calls
        }
        out.append(msg)
    }
    return out
}

// Perkiraan kasar ukuran request berikutnya (karakter history
// terkirim + system prompt). Labelnya perkiraan lokal di UI;
// usage resmi tetap hanya angka server.
func aiNextRequestChars(historyJSON: [String],
                        systemChars: Int,
                        toolLimit: Int = AIStore.toolOutputLimit,
                        historyLimit: Int = AIStore.historyLimit) -> Int {
    var total = systemChars
    for message in aiHistoryForModel(
        historyJSON, toolLimit: toolLimit,
        historyLimit: historyLimit) {
        if let data = try? JSONSerialization.data(
            withJSONObject: message) {
            total += data.count
        }
    }
    return total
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


// MARK: - save_file ke Files (Documents/MJR Files/AI)
//
// UIFileSharingEnabled + LSSupportsOpeningDocumentsInPlace di
// Info.plist (project.yml) membuat Documents tampil di
// Files > On My iPhone > MJR Files. File yang sudah ada TIDAK
// ditimpa diam-diam: diberi suffix " (2)", " (3)", dst, dan nama
// finalnya disebut di kartu + hasil tool ke model.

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
// Documents untuk kartu, ukuran byte).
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

// Picker Files mode export: user memilih folder tujuan sendiri
// (iCloud Drive / On My iPhone). File temp disalin ke sana.
struct AIExportPicker: UIViewControllerRepresentable {
    let url: URL
    @Environment(\.dismiss) var dismiss
    func makeCoordinator() -> Coordinator {
        Coordinator(dismiss: dismiss)
    }
    func makeUIViewController(context: Context)
        -> UIDocumentPickerViewController {
        let picker = UIDocumentPickerViewController(
            forExporting: [url], asCopy: true)
        picker.delegate = context.coordinator
        return picker
    }
    func updateUIViewController(
        _ vc: UIDocumentPickerViewController, context: Context) {}
    final class Coordinator: NSObject,
        UIDocumentPickerDelegate {
        let dismiss: DismissAction
        init(dismiss: DismissAction) { self.dismiss = dismiss }
        func documentPicker(
            _ controller: UIDocumentPickerViewController,
            didPickDocumentsAt urls: [URL]) { dismiss() }
        func documentPickerWasCancelled(
            _ controller: UIDocumentPickerViewController) {
            dismiss()
        }
    }
}

// Preview file tersimpan (tombol Buka di kartu save_file).
struct AIFilePreview: UIViewControllerRepresentable {
    let url: URL
    func makeCoordinator() -> Coordinator { Coordinator(url: url) }
    func makeUIViewController(context: Context)
        -> QLPreviewController {
        let vc = QLPreviewController()
        vc.dataSource = context.coordinator
        return vc
    }
    func updateUIViewController(_ vc: QLPreviewController,
                                context: Context) {}
    final class Coordinator: NSObject, QLPreviewControllerDataSource {
        let url: URL
        init(url: URL) { self.url = url }
        func numberOfPreviewItems(
            in controller: QLPreviewController) -> Int { 1 }
        func previewController(
            _ controller: QLPreviewController,
            previewItemAt index: Int) -> QLPreviewItem {
            url as NSURL
        }
    }
}

// File temp untuk picker export dengan nama usulan.
func aiTempExportURL(name: String, content: String) -> URL? {
    let safe = (try? aiSanitizeFileComponent(name)) ?? "file.txt"
    let url = FileManager.default.temporaryDirectory
        .appendingPathComponent(safe)
    do {
        try Data(content.utf8).write(to: url, options: .atomic)
        return url
    } catch { return nil }
}

// Konteks satu peran Multi Agent saat request jalan:
// kunci peran checkpoint + provider/model teresolusi.
struct AIRoleContext {
    let role: String  // planner | executor | reviewer
    let config: AIProviderConfig
    var display: String { aiRoleDisplayName(role) }
    var label: String { display + " · " + config.model }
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
    // Konfirmasi menjalankan ulang tool mutasi yang terputus di
    // tengah (hasilnya tidak diketahui) saat Lanjutkan.
    @Published var pendingRerun: AIPendingApproval?
    // Assertion background iOS habis di tengah jalan: checkpoint
    // sudah tersimpan, banner menjelaskan batasnya.
    @Published var backgroundExpired = false
    // Label peran Multi Agent yang sedang jalan
    // ("Perencana · model"); kosong di mode satu model.
    @Published var activeRoleLabel: String = ""
    // AI Root Native: hanya target Local Native, default
    // OFF, TIDAK persisten (tidak masuk AISession).
    // Menyalakan wajib konfirmasi keras UI per chat/sesi;
    // ganti target/chat baru/restart app reset OFF
    // (loadSession/setLocalTarget/setServerTarget).
    // Approval tool tetap berlaku walau root aktif.
    @Published var aiRootEnabled = false

    // Engine bersama, TIDAK terikat lifecycle view: pindah tab,
    // keluar layar chat, atau masuk background tidak membatalkan
    // Task/URLSession/SSH yang sedang jalan.
    static let shared = AIChatEngine(
        session: AIStore.sessions.first
            ?? AISession(multiAgent: AIStore.multiAgentTemplate))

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

    // Multi Agent chat ini. Sesi lama (nil) = OFF. Mengubah
    // di tengah chat/checkpoint tidak mengganggu loop yang
    // sedang jalan: dispatcher membaca konfigurasi saat loop
    // dimulai, checkpoint Multi Agent yang terputus
    // diselesaikan sebagai Multi Agent, toggle baru berlaku
    // pesan/loop berikutnya. Setiap perubahan juga jadi
    // template default chat baru.
    var multiAgent: AIMultiAgentConfig {
        session.multiAgent ?? AIMultiAgentConfig()
    }
    func setMultiAgent(_ config: AIMultiAgentConfig) {
        var config = config
        config.executor.enabled = true  // Eksekutor wajib
        session.multiAgent = config
        AIStore.multiAgentTemplate = config
        persist()
    }
    func setMultiAgentEnabled(_ on: Bool) {
        var config = multiAgent
        config.enabled = on
        setMultiAgent(config)
    }

    // Target efektif run_script sesi ini dari
    // session.localTarget (nil/server lama = server).
    var localTargetName: String? {
        aiLocalTargetName(session.localTarget)
    }
    var isLocalTarget: Bool { localTargetName != nil }
    // Tanpa Target (Chat Saja): bukan server, bukan lokal.
    // run_script + panel wajib error jujur, tidak reroute.
    var isNoTarget: Bool { session.localTarget == "none" }
    // MJR Agent Desktop: "agent:<deviceId>" (Mac/Windows
    // via relay). Bukan server, bukan lokal HP.
    var agentDeviceId: String? {
        aiAgentDeviceId(session.localTarget)
    }
    var isAgentTarget: Bool { agentDeviceId != nil }
    var agentDevice: AgentDevice? {
        guard let agentDeviceId else { return nil }
        return AgentDesktopStore.shared.device(id: agentDeviceId)
    }
    // Shell efektif chat ini: pilihan tersimpan bila masih
    // ada di device, selain itu shell pertama device.
    // Kosong = device belum dikenal/tidak punya shell;
    // run_script error jujur, tidak menebak shell lain.
    var agentShell: String {
        if let chosen = session.agentShell, !chosen.isEmpty {
            if let device = agentDevice,
               !device.shells.isEmpty,
               !device.shells.contains(
                   where: { $0.id == chosen }) {
                return device.shells.first?.id ?? chosen
            }
            return chosen
        }
        return agentDevice?.shells.first?.id ?? ""
    }
    var agentShellLabel: String {
        let shell = agentShell
        return agentDevice?.shells
            .first { $0.id == shell }?.label ?? shell
    }
    // Target lokal tersimpan dari versi lama yang sudah
    // dihapus: bukan server, bukan Local Native. Semua
    // jalur wajib berhenti dan meminta user memilih lagi.
    var hasLegacyLocalTarget: Bool {
        session.localTarget != nil
            && session.localTarget != "native"
            && session.localTarget != "none"
            && !isAgentTarget
    }

    // Label environment run_script saat ini untuk kartu +
    // approval + checkpoint.
    func environmentLabel(server: HostProfile?) -> String {
        if isAgentTarget {
            let name = agentDevice?.name
                ?? agentDeviceId ?? "Agent"
            let shell = agentShellLabel
            let path = AgentDesktopStore.shared
                .pathLabel(for: agentDeviceId ?? "")
            let base = shell.isEmpty
                ? "\(name) · Agent"
                : "\(name) · Agent · \(shell)"
            return path.isEmpty ? base : base + " · " + path
        }
        switch session.localTarget {
        case "none":
            return "Tanpa Target"
        case "native":
            return aiRootEnabled
                ? "Local Native · ROOT" : "Local Native"
        default:
            if hasLegacyLocalTarget {
                return "Target lokal lama (tidak tersedia)"
            }
            return server?.name ?? session.serverName
        }
    }

    // Pilih target lokal ("native") atau kembali
    // server (nil). Ganti target selalu mematikan AI Root.
    func setLocalTarget(_ target: String?) {
        if session.localTarget != target {
            aiRootEnabled = false
        }
        session.localTarget = target
        AIStore.lastTargetChoice = target ?? "server"
        persist()
    }

    // Pilih server dari picker: kembali target server,
    // AI Root reset OFF.
    func setServerTarget(_ profile: HostProfile) {
        aiRootEnabled = false
        session.localTarget = nil
        AIStore.lastTargetChoice = "server"
        session.serverId = profile.id
        session.serverName = profile.name
        persist()
    }

    // Pilih device MJR Agent Desktop dari picker: persisten
    // per chat + pilihan terakhir untuk chat baru. Shell
    // lama dipertahankan hanya bila device sama punya shell
    // itu; selain itu shell pertama device (default).
    func setAgentTarget(_ device: AgentDevice) {
        aiRootEnabled = false
        session.localTarget = "agent:\(device.id)"
        if let chosen = session.agentShell,
           !device.shells.contains(
               where: { $0.id == chosen }) {
            session.agentShell = device.shells.first?.id
        } else if session.agentShell == nil {
            session.agentShell = device.shells.first?.id
        }
        AIStore.lastTargetChoice = "agent:\(device.id)"
        persist()
    }

    // Shell MJR Agent Desktop chat ini (persisten).
    func setAgentShell(_ shell: String) {
        session.agentShell = shell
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
        session.checkpoint = nil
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
        startLoop(server: server)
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
        session.checkpoint = nil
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
        startLoop(server: server)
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
        guard !isRunning else { return }
        // Ada checkpoint: Lanjutkan hanya mengulang request model
        // terakhir / tool yang belum selesai. History + hasil
        // tool yang sudah selesai dipakai apa adanya, prompt user
        // TIDAK dikirim ulang dari awal (itu yang membakar token).
        if session.checkpoint != nil {
            resume(server: server)
            return
        }
        guard let e = session.items.firstIndex(
                where: { $0.id == id && $0.kind == "error" }),
              let u = session.items[..<e].lastIndex(
                where: { $0.kind == "user" })
        else { return }
        rerunFromUser(itemIndex: u, editedText: nil,
                      server: server)
    }

    // Lanjutkan dari checkpoint sesudah terputus (network lost,
    // app dibunuh/suspend, Stop). Bubble error terakhir dibuang
    // supaya tidak menumpuk; history tidak dipotong.
    func resume(server: HostProfile?) {
        guard !isRunning, session.checkpoint != nil else { return }
        if let last = session.items.last, last.kind == "error" {
            session.items.removeLast()
        }
        persist()
        startLoop(server: server)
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
    private var rerunContinuation: CheckedContinuation<Bool, Never>?
    private var bgTask: UIBackgroundTaskIdentifier = .invalid

    init(session: AISession) {
        self.session = session
        normalizeCheckpointOnLoad()
    }

    var isRunning: Bool { thinking || liveTool != nil }

    // Ganti sesi (history/new chat) hanya saat tidak berjalan,
    // supaya loop yang jalan tidak kehilangan sesinya.
    func loadSession(_ picked: AISession) {
        guard !isRunning else { return }
        // Ganti chat (termasuk chat baru): AI Root reset OFF,
        // konfirmasi keras berlaku lagi per chat/sesi.
        aiRootEnabled = false
        session = picked
        streamingText = ""
        streamingReasoning = ""
        normalizeCheckpointOnLoad()
        persist()
    }

    // Aksi sidebar riwayat. Sesi aktif ikut diperbarui di
    // memori supaya persist() berikutnya tidak menimpa
    // rename/pin dari sidebar dengan salinan lama.
    func renameSession(id: String, title: String) {
        let name = title.trimmingCharacters(
            in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        var all = AIStore.sessions
        if let i = all.firstIndex(where: { $0.id == id }) {
            all[i].title = name
            AIStore.sessions = all
        }
        if session.id == id {
            session.title = name
            persist()
        }
    }

    func setSessionPinned(id: String, pinned: Bool) {
        var all = AIStore.sessions
        if let i = all.firstIndex(where: { $0.id == id }) {
            all[i].pinned = pinned
            AIStore.sessions = all
        }
        if session.id == id {
            session.pinned = pinned
            persist()
        }
    }

    // Hapus sesi dari sidebar. Sesi aktif yang dihapus
    // diganti chat baru kosong (tidak di-resurrect persist);
    // saat loop berjalan penghapusan sesi aktif ditolak.
    func deleteSession(id: String) {
        if id == session.id {
            guard !isRunning else { return }
            AIStore.sessions = AIStore.sessions
                .filter { $0.id != id }
            aiRootEnabled = false
            session = AISession(
                serverId: session.serverId,
                serverName: session.serverName,
                model: AIStore.model,
                multiAgent: AIStore.multiAgentTemplate,
                localTarget: session.localTarget,
                agentShell: session.agentShell)
            streamingText = ""
            streamingReasoning = ""
            persist()
            return
        }
        AIStore.sessions = AIStore.sessions
            .filter { $0.id != id }
    }

    // Checkpoint "running" saat app dibuka lagi = proses lama
    // mati di tengah: tandai terputus, tool yang sedang jalan
    // jadi unknown dan dimaterialkan jadi kartu gagal supaya
    // bisa di-retry per kartu.
    private func normalizeCheckpointOnLoad() {
        guard var cp = session.checkpoint,
              cp.status == "running" else { return }
        cp.status = "interrupted"
        for i in cp.pendingTools.indices
        where cp.pendingTools[i].state == "running" {
            cp.pendingTools[i].state = "unknown"
        }
        if cp.lastError.isEmpty {
            let role = aiRoleDisplayName(cp.multiRole)
            cp.lastError = role.isEmpty
                ? "Terputus di langkah \(cp.step). Hasil tool "
                    + "yang sudah selesai tersimpan."
                : "Terputus saat peran \(role) di langkah "
                    + "\(cp.step). Checkpoint + hasil tool "
                    + "tersimpan; Lanjutkan melanjutkan peran "
                    + "\(role), bukan dari awal."
        }
        session.checkpoint = cp
        for pending in cp.pendingTools
        where pending.state == "unknown"
            && !session.items.contains(
                where: { $0.callId == pending.callId }) {
            session.items.append(AIItem(
                kind: "tool", tool: pending.tool,
                script: pending.detail,
                output: "Terputus di tengah jalan (app keluar/"
                    + "dibunuh). Hasil tool ini tidak diketahui; "
                    + "ketuk Retry untuk menjalankan ulang, atau "
                    + "Lanjutkan untuk konfirmasi dulu.",
                state: "failed", callId: pending.callId,
                argsJSON: pending.argsJSON,
                failureKind: "network",
                environment: pending.environment,
                agentDeviceId: pending.agentDeviceId,
                agentShell: pending.agentShell))
        }
        persist()
    }

    func stop() {
        // Job MJR Agent Desktop yang sedang jalan di
        // desktop ikut di-kill lewat relay, bukan cuma
        // polling lokalnya yang berhenti.
        AgentDesktopStore.shared.killActiveJob()
        task?.cancel()
        AIBrowserSession.shared.cancel()
        BrowserStore.shared.requestAIStop()
        resolveApproval(false)
        resolveRerun(false)
        if var cp = session.checkpoint {
            cp.status = "interrupted"
            for i in cp.pendingTools.indices
            where cp.pendingTools[i].state == "running" {
                cp.pendingTools[i].state = "unknown"
            }
            if cp.lastError.isEmpty {
                let role = aiRoleDisplayName(cp.multiRole)
                cp.lastError = role.isEmpty
                    ? "Dihentikan di langkah \(cp.step). "
                        + "Checkpoint tersimpan."
                    : "Dihentikan saat peran \(role). "
                        + "Checkpoint tersimpan; Lanjutkan "
                        + "melanjutkan peran \(role)."
            }
            session.checkpoint = cp
            persist()
        }
        BackgroundKeepAlive.shared.release("ai")
        endBackgroundAssertion()
    }

    func resolveRerun(_ ok: Bool) {
        pendingRerun = nil
        rerunContinuation?.resume(returning: ok)
        rerunContinuation = nil
    }

    // Assertion background selama generasi + tool loop. iOS
    // memberi waktu terbatas (umumnya ±30 detik, bisa sampai
    // ±3 menit), BUKAN selamanya: saat mau habis checkpoint
    // ditandai terputus dan assertion dilepas bersih. Kembali
    // foreground memperbarui assertion lewat renew di view.
    private func beginBackgroundAssertion() {
        guard bgTask == .invalid else { return }
        backgroundExpired = false
        bgTask = UIApplication.shared.beginBackgroundTask(
            withName: "MJRFilesAIChat") { [weak self] in
            DispatchQueue.main.async {
                self?.backgroundAssertionExpired()
            }
        }
    }

    func renewBackgroundAssertionIfRunning() {
        if isRunning { beginBackgroundAssertion() }
    }

    private func backgroundAssertionExpired() {
        #if targetEnvironment(macCatalyst)
        // Mac tidak men-suspend app seperti iOS; assertion
        // habis bukan berarti generasi terputus. Cukup
        // lepas assertion, jangan tandai checkpoint
        // interrupted. (beginBackgroundTask sendiri
        // tersedia di Catalyst, tidak perlu guard compile.)
        endBackgroundAssertion()
        return
        #else
        // Audio senyap keep-alive aktif: app tidak di-suspend
        // walau assertion habis, generasi lanjut terus dan
        // checkpoint tetap ditulis tiap langkah. Cukup lepas
        // assertion-nya, jangan tandai terputus.
        if BackgroundKeepAlive.shared.isActive {
            endBackgroundAssertion()
            return
        }
        backgroundExpired = true
        if var cp = session.checkpoint, cp.status == "running" {
            cp.status = "interrupted"
            let role = aiRoleDisplayName(cp.multiRole)
            cp.lastError = "Waktu background iOS habis"
                + (role.isEmpty ? " di langkah \(cp.step)"
                   : " saat peran \(role)")
                + ". Checkpoint + hasil tool tersimpan; buka "
                + "app lalu ketuk Lanjutkan."
            cp.updatedAt = Date().timeIntervalSince1970
            session.checkpoint = cp
            persist()
        }
        endBackgroundAssertion()
        #endif
    }

    private func endBackgroundAssertion() {
        guard bgTask != .invalid else { return }
        UIApplication.shared.endBackgroundTask(bgTask)
        bgTask = .invalid
    }

    private func startLoop(server: HostProfile?) {
        guard !isRunning, task == nil else { return }
        thinking = true
        beginBackgroundAssertion()
        // Audio senyap selama generasi + tool loop berjalan
        // (toggle Jaga Background; OFF = assertion saja).
        BackgroundKeepAlive.shared.acquire("ai")
        task = Task { [weak self] in
            guard let self else { return }
            await self.runLoop(server: server)
            self.task = nil
            BackgroundKeepAlive.shared.release("ai")
            self.endBackgroundAssertion()
        }
    }

    private func updateCheckpoint(
        _ mutate: (inout AICheckpoint) -> Void) {
        var cp = session.checkpoint ?? AICheckpoint()
        mutate(&cp)
        cp.updatedAt = Date().timeIntervalSince1970
        session.checkpoint = cp
        persist()
    }

    func resolveApproval(_ ok: Bool) {
        pendingApproval = nil
        approvalContinuation?.resume(returning: ok)
        approvalContinuation = nil
    }

    private func persist() {
        session.updatedAt = Date().timeIntervalSince1970
        var all = AIStore.sessions
        if let i = all.firstIndex(where: { $0.id == session.id }) {
            all[i] = session
        } else {
            all.insert(session, at: 0)
        }
        AIStore.sessions = all
    }

    private func systemPrompt(server: HostProfile?) -> String {
        if hasLegacyLocalTarget {
            return "Target lokal chat ini dari versi lama "
                + "sudah tidak tersedia di build ini. "
                + "Jangan menjalankan run_script dan jangan "
                + "mengarang environment pengganti; minta "
                + "user memilih Local Native atau server "
                + "dari chip target di bawah composer."
        }
        if isNoTarget {
            return noTargetSystemPrompt()
        }
        if isAgentTarget {
            return agentSystemPrompt()
        }
        if isLocalTarget {
            return localSystemPrompt()
        }
        var text = """
        Kamu asisten server di aplikasi MJR Files. Target server: \
        \(server?.name ?? "-") (\(server?.detail ?? "-")). Kamu punya \
        alat run_script untuk menjalankan perintah shell di server itu, \
        alat save_file untuk menulis file teks langsung ke Files di HP \
        user (folder MJR Files/AI, terlihat di Files > On My iPhone > \
        MJR Files; pakai ini bila user minta dibuatkan/disimkan file), \
        alat save_script untuk menyimpan script ke menu Script app \
        (kind shell/python/timpa; tidak auto-run, user yang menekan \
        Run), dan run_script hanya untuk menjalankan perintah di \
        server. Jangan campur ketiganya, \
        plus alat browser web_search (mencari web), web_fetch \
        (membuka URL di WebView ber-JavaScript dan membaca teks + \
        linknya), dan browser_action (navigasi sesi browser yang \
        sama: open/click/type/scroll/back/extract untuk halaman \
        JS/SPA langkah demi langkah) yang dijalankan dari HP untuk \
        info terkini, dokumentasi, atau halaman web. Browser \
        gabungan juga punya browser_open/list_tabs/close_tab/ \
        click/type/scroll/extract/screenshot (mode Lokal di HP \
        atau Remote VPS Chromium sesuai pengaturan Browser, \
        argumen mode lokal/remote menimpa) plus perekam HAR: \
        browser_har_start, browser_har_stop, browser_har_export, \
        dan browser_make_python_script (language python/php; \
        alias browser_make_php_script) untuk mengubah rekaman \
        HAR jadi script Python requests / PHP cURL di menu \
        Script (script \
        memuat header/cookie asli rekaman, peringatkan user \
        jangan membagikannya). Batas browser: \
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
        if AIStore.frugalCommands {
            text += "\n\nHemat token: selalu batasi output "
                + "perintah. Pakai head/tail/grep -n/wc -l/"
                + "sed -n rentang baris, cek ukuran/jumlah "
                + "baris dulu (wc -l, ls -la, du -sh) sebelum "
                + "membaca isi. Hindari cat file besar, "
                + "journalctl tanpa -n, find tanpa head, dan "
                + "dump direktori/log utuh. Bila output "
                + "ditandai dipotong, minta potongan spesifik "
                + "berikutnya, jangan ulangi dump yang sama."
        }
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

    // System prompt Tanpa Target: chat umum, tanpa
    // server/shell sama sekali. run_script + panel akan
    // error jujur bila tetap dipanggil; browser/web/save
    // tetap jalan penuh.
    private func noTargetSystemPrompt() -> String {
        var text = "Kamu asisten umum di aplikasi MJR Files. "
            + "Chat ini Tanpa Target (Chat Saja): tidak ada "
            + "server target dan tidak ada shell lokal. "
            + "JANGAN memakai run_script dan JANGAN memakai "
            + "alat panel (cpanel/directadmin/plesk/"
            + "cloudflare) — alat itu akan ditolak dengan "
            + "error, dan tidak dialihkan ke target lain. "
            + "Yang tetap bisa kamu pakai: browser gabungan "
            + "browser_open/list_tabs/close_tab/click/type/"
            + "scroll/extract/screenshot (mode Lokal di HP "
            + "atau Remote VPS), perekam HAR "
            + "browser_har_start/browser_har_stop/"
            + "browser_har_export/"
            + "browser_make_python_script language "
            + "python/php atau browser_make_php_script "
            + "(mengubah rekaman HAR jadi script Python "
            + "requests / PHP cURL di menu "
            + "Script; script memuat header/cookie asli "
            + "rekaman, peringatkan user jangan "
            + "membagikannya), web_search, web_fetch, "
            + "save_file ke Files di HP (folder MJR "
            + "Files/AI), dan save_script ke menu Script "
            + "(tidak auto-run). Batas browser: tidak ada "
            + "login otomatis, captcha/OTP diselesaikan user "
            + "sendiri, jangan pernah memasukkan kredensial, "
            + "password, kartu, atau kode OTP. Lampiran user "
            + "ada di Documents/MJR Files/AI/attachments/. "
            + "Jawab dalam bahasa yang dipakai user, ringkas "
            + "dan jelas. Jangan menulis reasoning/monolog "
            + "internal di jawaban akhir."
        if AIStore.frugalCommands {
            text += "\n\nHemat token: batasi output tool, "
                + "hindari dump halaman/log utuh."
        }
        let active = activeSkills
        if !active.isEmpty {
            text += "\n\nSkills aktif:\n" + active
                .map { "- \($0.name): \($0.instruction)" }
                .joined(separator: "\n")
        }
        if planMode {
            text += "\n\nMode Plan: susun rencana langkah "
                + "saja, jangan menjalankan alat apa pun."
        }
        return text
    }

    // System prompt MJR Agent Desktop: device + shell
    // disebut apa adanya supaya model memakai sintaks
    // shell yang benar (PowerShell vs zsh/bash/cmd/WSL)
    // dan tidak mengarang kemampuan server/panel.
    private func agentSystemPrompt() -> String {
        let device = agentDevice
        let name = device?.name ?? agentDeviceId ?? "desktop"
        let detail = device?.detailText ?? ""
        let shell = agentShellLabel.isEmpty
            ? "shell pertama device" : agentShellLabel
        let pathNote = device?.pathLabel ?? ""
        let onlineNote = device?.online == true
            ? "Device terdeteksi online saat terakhir "
                + "dicek"
                + (pathNote.isEmpty
                   ? "." : " via " + pathNote + ".")
            : "Status online device belum terkonfirmasi; "
                + "bila offline run_script akan error apa "
                + "adanya dan tidak dialihkan ke target lain."
        var text = "Kamu asisten di aplikasi MJR Files. "
            + "Target run_script: MJR Agent Desktop di "
            + "komputer user \"\(name)\""
            + (detail.isEmpty ? "" : " (\(detail))")
            + ", shell \(shell). Agent di desktop "
            + "terhubung via relay VPS atau langsung "
            + "LAN/Tailscale sesuai mode device; perintah "
            + "jalan sebagai "
            + "user desktop itu dengan akses penuh level user "
            + "(path mana pun yang bisa diakses user "
            + "itu, tanpa batas folder; tanpa elevasi "
            + "root/admin otomatis — jangan sudo/UAC "
            + "interaktif), non-interaktif, stdin "
            + "tertutup, batas 300 detik, tiap run_script "
            + "one-shot (cd/env tidak persisten antar "
            + "perintah). Pakai sintaks \(shell) yang "
            + "benar untuk OS itu; jangan perintah yang "
            + "menunggu input/password/editor/pager/GUI. "
            + onlineNote + " "
            + "Kamu punya alat run_script untuk perintah "
            + "di desktop itu (termasuk membaca/menulis "
            + "file desktop lewat perintah shell), alat "
            + "save_file untuk menulis file teks ke Files "
            + "di HP user (folder MJR Files/AI, BUKAN ke "
            + "desktop), alat save_script untuk menu "
            + "Script app (tidak auto-run), plus alat "
            + "browser web_search/web_fetch/browser_action "
            + "dan browser gabungan browser_open/list_tabs/"
            + "close_tab/click/type/scroll/extract/"
            + "screenshot (Lokal/Remote VPS) plus perekam "
            + "HAR browser_har_start/browser_har_stop/"
            + "browser_har_export/"
            + "browser_make_python_script language "
            + "python/php dari HP untuk info terkini. "
            + "Alat panel server (cpanel/directadmin/"
            + "plesk/cloudflare) TIDAK jalan di target "
            + "agent. Lampiran user ada di HP "
            + "(Documents/MJR Files/AI/attachments/), "
            + "BUKAN di desktop: jangan klaim bisa "
            + "membacanya lewat run_script desktop. "
            + "Pakai alat untuk memeriksa dan mengerjakan "
            + "permintaan user, jangan mengarang isi file "
            + "atau hasil perintah. Jawab dalam bahasa "
            + "yang dipakai user, ringkas dan jelas. "
            + "Jangan menulis reasoning/monolog internal "
            + "di jawaban akhir."
        if AIStore.frugalCommands {
            text += "\n\nHemat token: selalu batasi output "
                + "perintah. Pakai head/tail/grep -n/wc -l/"
                + "sed -n rentang baris (atau Select-Object "
                + "-First/-Last di PowerShell), cek ukuran/"
                + "jumlah baris dulu sebelum membaca isi. "
                + "Hindari cat file besar dan dump "
                + "direktori utuh. Bila output ditandai "
                + "dipotong, minta potongan spesifik "
                + "berikutnya."
        }
        let active = activeSkills
        if !active.isEmpty {
            text += "\n\nSkills aktif:\n" + active
                .map { "- \($0.name): \($0.instruction)" }
                .joined(separator: "\n")
        }
        if planMode {
            text += "\n\nMode Plan: susun rencana langkah "
                + "saja, jangan menjalankan alat apa pun."
        }
        return text
    }

    // System prompt target lokal: environment disebut apa
    // adanya supaya model tidak mengarang kemampuan server.
    private func localSystemPrompt() -> String {
        let environment: String
        #if targetEnvironment(macCatalyst)
        // Mac: shell asli macOS sebagai user sendiri.
        // AI Root tidak ada di Mac (toggle dimatikan +
        // runner menolak root), jadi tidak ada cabang root.
        environment = "Local Native macOS: shell asli Mac "
            + "user (kandidat /bin/zsh, /bin/bash, /bin/sh) "
            + "sebagai user Mac sendiri, cwd awal "
            + "Documents/MJR Files, tiap run_script "
            + "one-shot (cd/env tidak persisten). Bila spawn "
            + "shell ditolak sandbox, run_script jatuh ke "
            + "Safe interpreter in-process yang dikurung di "
            + "Documents/MJR Files (dilabeli Safe di output) "
            + "— baca label environment hasil tool sebelum "
            + "menyimpulkan kemampuan. Root TIDAK tersedia "
            + "di macOS untuk AI: jangan klaim root, jangan "
            + "sudo (password interaktif tidak dipakai "
            + "untuk AI). Lampiran user ada di "
            + "Documents/MJR Files/AI/attachments/."
        #else
        if aiRootEnabled {
            environment = "Local Native dengan AI ROOT AKTIF: "
                + "shell Darwin iOS di HP user jalan sebagai "
                + "root (uid 0 terverifikasi persona-mgmt) "
                + "karena user menyalakan AI Root untuk chat "
                + "ini. Root bisa menghapus/merusak sistem: "
                + "hati-hati ekstra, jangan perintah destruktif "
                + "tanpa diminta eksplisit. cwd awal "
                + "Documents/MJR Files, tiap run_script "
                + "one-shot (cd/env tidak persisten). Lampiran "
                + "user ada di Documents/MJR Files/AI/"
                + "attachments/."
        } else {
            environment = "Local Native: shell Darwin iOS di "
                + "HP user hasil probe runtime (kandidat "
                + "/var/jb/bin/sh, /bin/sh, /bin/zsh) sebagai "
                + "user mobile, cwd Documents/MJR Files, tiap "
                + "run_script one-shot (cd/env tidak "
                + "persisten). Bila spawn shell ditolak "
                + "sandbox, run_script jatuh ke Safe interpreter "
                + "in-process yang dikurung di Documents/MJR "
                + "Files (perintah dasar ls/cat/grep/pipe/"
                + "redirect, dilabeli Safe di output) — baca "
                + "label environment hasil tool sebelum "
                + "menyimpulkan kemampuan. Root HANYA bila AI "
                + "Root aktif (sekarang OFF); jangan klaim root, "
                + "jangan sudo (password interaktif tidak "
                + "dipakai untuk AI). Lampiran user ada di "
                + "Documents/MJR Files/AI/attachments/."
        }
        #endif
        var text = "Kamu asisten di aplikasi MJR Files. "
            + "Target run_script: " + environment + " "
            + "Kamu punya alat run_script untuk menjalankan "
            + "perintah shell non-interaktif di environment "
            + "itu (stdin tertutup, batas 300 detik; jangan "
            + "perintah yang menunggu input/password/editor/"
            + "pager, jangan exit), alat save_file untuk "
            + "menulis file teks ke Files di HP user (folder "
            + "MJR Files/AI), alat save_script untuk menyimpan "
            + "script ke menu Script app (tidak auto-run), "
            + "plus alat browser web_search/web_fetch/"
            + "browser_action dan browser gabungan "
            + "browser_open/list_tabs/close_tab/click/type/"
            + "scroll/extract/screenshot (Lokal/Remote VPS) "
            + "plus perekam HAR browser_har_start/"
            + "browser_har_stop/browser_har_export/"
            + "browser_make_python_script language "
            + "python/php (HAR jadi script Python requests / "
            + "PHP cURL di menu Script; script memuat "
            + "header/cookie asli, jangan dibagikan) dari HP "
            + "untuk info terkini. "
            + "Alat panel server (cpanel/directadmin/plesk/"
            + "cloudflare) TIDAK jalan di target lokal. Pakai "
            + "alat untuk memeriksa dan mengerjakan "
            + "permintaan user, jangan mengarang isi file "
            + "atau hasil perintah. Jawab dalam bahasa yang "
            + "dipakai user, ringkas dan jelas. Jangan "
            + "menulis reasoning/monolog internal di jawaban "
            + "akhir."
        if AIStore.frugalCommands {
            text += "\n\nHemat token: selalu batasi output "
                + "perintah. Pakai head/tail/grep -n/wc -l/"
                + "sed -n rentang baris, cek ukuran/jumlah "
                + "baris dulu sebelum membaca isi. Hindari cat "
                + "file besar dan dump direktori utuh. Bila "
                + "output ditandai dipotong, minta potongan "
                + "spesifik berikutnya."
        }
        let active = activeSkills
        if !active.isEmpty {
            text += "\n\nSkills aktif:\n" + active
                .map { "- \($0.name): \($0.instruction)" }
                .joined(separator: "\n")
        }
        if planMode {
            text += "\n\nMode Plan: susun rencana langkah "
                + "saja, jangan menjalankan alat apa pun."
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
        // Target lokal: server diabaikan untuk run_script,
        // pilihan server lama disimpan apa adanya supaya
        // kembali ke server memulihkannya.
        if !isLocalTarget && !isNoTarget && !isAgentTarget
            && !hasLegacyLocalTarget {
            session.serverId = server?.id ?? ""
            session.serverName = server?.name ?? ""
        }
        session.model = AIStore.model
        var display = text
        if !attachments.isEmpty {
            display += isLocalTarget || isNoTarget
                    || isAgentTarget
                ? "\n\nLampiran lokal:"
                : "\n\nLampiran di AI workdir:"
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
        startLoop(server: server)
    }

    private func appendHistory(_ message: [String: Any]) {
        if let data = try? JSONSerialization.data(withJSONObject: message),
           let s = String(data: data, encoding: .utf8) {
            session.historyJSON.append(s)
        }
    }

    // Tool baca-saja boleh diulang otomatis sesudah terputus;
    // sisanya (run_script, save_file, aksi panel/browser yang
    // mengubah) dianggap mutasi: hasil unknown wajib konfirmasi
    // user sebelum rerun, tidak ada auto-retry.
    private func toolIsMutating(_ tool: String,
                                args: [String: Any]) -> Bool {
        switch tool {
        case "web_search", "web_fetch":
            return false
        case "browser_action":
            let action = (args["action"] as? String) ?? ""
            return !["open", "scroll", "back", "extract"]
                .contains(action)
        case "browser_open", "browser_list_tabs",
             "browser_scroll", "browser_extract",
             "browser_screenshot":
            return false
        case "browser_close_tab", "browser_click",
             "browser_type", "browser_har_start",
             "browser_har_stop", "browser_har_export",
             "browser_make_python_script",
             "browser_make_php_script":
            return true
        case "cloudflare_action", "plesk_action":
            return ((args["method"] as? String) ?? "GET")
                .uppercased() != "GET"
        case "cpanel_action":
            let fn = ((args["function"] as? String) ?? "")
                .lowercased()
            return !(fn.hasPrefix("list") || fn.hasPrefix("get"))
        case "directadmin_action":
            let cmd = ((args["command"] as? String) ?? "")
                .lowercased()
            return !(cmd.contains("list") || cmd.contains("show"))
        default:
            return true
        }
    }

    private func toolDetail(_ tool: String,
                            args: [String: Any]) -> String {
        switch tool {
        case "web_search":
            return (args["query"] as? String) ?? ""
        case "web_fetch":
            return (args["url"] as? String) ?? ""
        case "browser_action":
            return aiBrowserActionDetail(args)
        case "browser_open", "browser_list_tabs",
             "browser_close_tab", "browser_click",
             "browser_type", "browser_scroll",
             "browser_extract", "browser_screenshot",
             "browser_har_start", "browser_har_stop",
             "browser_har_export",
             "browser_make_python_script",
             "browser_make_php_script":
            return browserToolDetail(tool: tool, args: args)
        case "cpanel_action", "directadmin_action",
             "plesk_action", "cloudflare_action":
            return aiPanelActionDetail(tool, args)
        case "save_file":
            let name = (args["name"] as? String) ?? "file.txt"
            let folder = (args["folder"] as? String) ?? ""
            let bytes = Data(((args["content"] as? String)
                ?? "").utf8).count
            var text = name + " · " + aiFileSizeText(bytes)
                + " · MJR Files/AI"
            if !folder.isEmpty { text += "/" + folder }
            if let url = try? aiSaveFileURL(name: name,
                                            folder: folder),
               FileManager.default.fileExists(atPath: url.path) {
                text += " (sudah ada, disimpan sebagai "
                    + aiUniqueFileURL(url).lastPathComponent + ")"
            }
            return text
        case "save_script":
            let name = (args["name"] as? String) ?? "Script"
            let kind = (args["kind"] as? String) ?? "shell"
            let group = (args["group"] as? String) ?? ""
            let code = (args["code"] as? String) ?? ""
            let preview = code.components(separatedBy: "\n")
                .prefix(6).joined(separator: "\n")
            var text = "\(name) · grup "
                + (group.isEmpty
                    ? (kind == "python" ? "Python" : "VM")
                    : group)
                + " · \(kind)"
            if (args["update_existing"] as? Bool) == true,
               loadSavedScripts().contains(
                where: { $0.name == name }) {
                text += " · TIMPA script lama"
            }
            return text + "\n" + preview
        default:
            return (args["script"] as? String) ?? ""
        }
    }

    private func parseArgs(_ argsJSON: String) -> [String: Any] {
        (try? JSONSerialization.jsonObject(
            with: Data(argsJSON.utf8))) as? [String: Any] ?? [:]
    }

    private func historyHasToolResult(_ callId: String) -> Bool {
        session.historyJSON.contains { raw in
            guard let obj = try? JSONSerialization.jsonObject(
                with: Data(raw.utf8)) as? [String: Any]
            else { return false }
            return (obj["role"] as? String) == "tool"
                && (obj["tool_call_id"] as? String) == callId
        }
    }

    // Hasil tool di history diganti satu entri terbaru (retry
    // kartu), hasil gagal lama tidak ikut terkirim dobel.
    private func upsertToolHistory(callId: String,
                                   output: String) {
        // Disimpan lebih longgar dari batas kirim supaya
        // menaikkan batas di setting berlaku untuk output
        // baru; pemotongan ke model terjadi di
        // aiHistoryForModel, kartu layar tetap utuh.
        let content = aiHeadTailTruncate(output, limit: 60000)
        for i in session.historyJSON.indices {
            guard let data = session.historyJSON[i]
                    .data(using: .utf8),
                  var obj = try? JSONSerialization.jsonObject(
                    with: data) as? [String: Any],
                  (obj["role"] as? String) == "tool",
                  (obj["tool_call_id"] as? String) == callId
            else { continue }
            obj["content"] = content
            if let out = try? JSONSerialization.data(
                withJSONObject: obj),
               let raw = String(data: out, encoding: .utf8) {
                session.historyJSON[i] = raw
            }
            return
        }
        appendHistory(["role": "tool", "tool_call_id": callId,
                       "content": content])
    }

    private func isNetworkError(_ error: Error) -> Bool {
        if let urlError = error as? URLError {
            return [.networkConnectionLost, .notConnectedToInternet,
                    .timedOut, .cannotConnectToHost,
                    .cannotFindHost, .dnsLookupFailed,
                    .dataNotAllowed, .internationalRoamingOff]
                .contains(urlError.code)
        }
        let text = error.localizedDescription.lowercased()
        return text.contains("network connection was lost")
            || text.contains("koneksi")
            || text.contains("connection refused")
            || text.contains("timed out")
    }

    // Request model dengan backoff terbatas khusus network lost
    // (3x: 2/5/10 detik). Tool TIDAK pernah di-retry otomatis di
    // sini. Usage hanya dicatat callModel sesudah respons sukses,
    // jadi resume/retry tidak dobel hitung.
    private func callModelWithRetry(
        server: HostProfile?, key: String,
        config: AIProviderConfig? = nil,
        roleCtx: AIRoleContext? = nil,
        ephemeral: String = "")
        async throws -> [String: Any] {
        var attempt = 0
        while true {
            do {
                return try await callModel(
                    server: server, key: key, config: config,
                    roleCtx: roleCtx, ephemeral: ephemeral)
            } catch {
                if Task.isCancelled { throw CancellationError() }
                attempt += 1
                guard isNetworkError(error), attempt <= 3 else {
                    throw error
                }
                updateCheckpoint {
                    $0.lastError = "Koneksi terputus, mencoba lagi "
                        + "request "
                        + (roleCtx.map { $0.display + " " } ?? "")
                        + "model (\(attempt)/3)… hasil tool "
                        + "sebelumnya tersimpan."
                }
                try await Task.sleep(
                    nanoseconds: UInt64([2, 5, 10][attempt - 1])
                        * 1_000_000_000)
            }
        }
    }

    // Jalankan tool yang masih pending di checkpoint (resume).
    // Mengembalikan false bila dibatalkan/di-stop di tengah.
    private func runPendingTools(server: HostProfile?) async -> Bool {
        while let pending = session.checkpoint?.pendingTools.first {
            if Task.isCancelled { return false }
            if historyHasToolResult(pending.callId) {
                updateCheckpoint {
                    $0.pendingTools.removeAll {
                        $0.callId == pending.callId
                    }
                }
                continue
            }
            let args = parseArgs(pending.argsJSON)
            if pending.state == "unknown" && pending.mutating {
                // Hasil tidak diketahui + bisa mengubah server:
                // konfirmasi dulu, jangan rerun diam-diam.
                pendingRerun = AIPendingApproval(
                    tool: pending.tool, script: pending.detail,
                    serverName: pending.tool == "save_file"
                        ? "Files (di HP)"
                        : (pending.environment
                            ?? environmentLabel(server: server)))
                let ok = await withCheckedContinuation { cont in
                    rerunContinuation = cont
                }
                if Task.isCancelled { return false }
                if !ok {
                    upsertToolHistory(
                        callId: pending.callId,
                        output: "Tool terputus di tengah dan user "
                            + "memilih tidak menjalankan ulang. "
                            + "Hasilnya tidak diketahui; jangan "
                            + "anggap berhasil.")
                    updateCheckpoint {
                        $0.pendingTools.removeAll {
                            $0.callId == pending.callId
                        }
                    }
                    continue
                }
            }
            updateCheckpoint {
                $0.phase = "tool"
                if let i = $0.pendingTools.firstIndex(
                    where: { $0.callId == pending.callId }) {
                    $0.pendingTools[i].state = "running"
                }
            }
            let item = await execute(
                tool: pending.tool, script: pending.detail,
                args: args, server: server,
                callId: pending.callId,
                argsJSON: pending.argsJSON,
                bypassApproval: pending.state != "pending",
                originEnvironment: pending.environment,
                originAgentDeviceId: pending.agentDeviceId,
                originAgentShell: pending.agentShell)
            if Task.isCancelled {
                // Stop di tengah tool: kartu + pending unknown
                // disimpan, Lanjutkan akan minta konfirmasi.
                if !session.items.contains(
                    where: { $0.callId == pending.callId }) {
                    var stopped = item
                    stopped.state = "failed"
                    stopped.failureKind = "network"
                    stopped.output = "Dihentikan di tengah jalan. "
                        + "Hasil tool tidak diketahui."
                    session.items.append(stopped)
                }
                updateCheckpoint {
                    $0.status = "interrupted"
                    if let i = $0.pendingTools.firstIndex(
                        where: { $0.callId == pending.callId }) {
                        $0.pendingTools[i].state = "unknown"
                    }
                }
                return false
            }
            upsertToolHistory(callId: pending.callId,
                              output: item.output.isEmpty
                                ? "(tidak ada output)"
                                : item.output)
            updateCheckpoint {
                $0.pendingTools.removeAll {
                    $0.callId == pending.callId
                }
            }
        }
        return true
    }

    // Dispatcher loop: Multi Agent ON (atau checkpoint Multi
    // Agent yang terputus, yang diselesaikan sebagai Multi
    // Agent walau toggle baru saja dimatikan) -> alur peran.
    // Selain itu jalur satu model lama persis seperti dulu.
    // Toggle di tengah chat karena itu berlaku pesan/loop
    // berikutnya, checkpoint + history utuh.
    private func runLoop(server: HostProfile?) async {
        let checkpointRole = session.checkpoint?.multiRole ?? ""
        if multiAgent.enabled || !checkpointRole.isEmpty {
            await runMultiLoop(server: server)
        } else {
            _ = await runModelLoop(server: server)
        }
    }

    // Loop model+tool yang sudah ada. roleCtx nil = satu
    // model (perilaku lama persis, checkpoint dibersihkan
    // saat jawaban akhir). roleCtx terisi = Eksekutor Multi
    // Agent: provider/model peran itu, segmen berlabel,
    // konteks ephemeral rencana/catatan Reviewer, dan saat
    // jawaban akhir checkpoint diteruskan ke Reviewer
    // (multiRole=reviewer + ringkasan hasil) alih-alih
    // dibersihkan. Mengembalikan teks jawaban akhir, atau
    // nil bila terputus/gagal/kosong (checkpoint + bubble
    // error sudah ditulis di sini, peran+provider disebut).
    private func runModelLoop(
        server: HostProfile?,
        config: AIProviderConfig? = nil,
        roleCtx: AIRoleContext? = nil,
        ephemeral: String = "") async -> String? {
        defer {
            thinking = false
            streamingText = ""
            streamingReasoning = ""
            liveTool = nil
            liveToolState = ""
            persist()
        }
        let key = (config?.apiKey ?? AIStore.apiKey)
            .trimmingCharacters(in: .whitespaces)
        let modelName = (config?.model ?? AIStore.model)
            .trimmingCharacters(in: .whitespaces)
        updateCheckpoint {
            $0.status = "running"
            if $0.pendingTools.isEmpty { $0.phase = "model" }
            if let roleCtx { $0.multiRole = roleCtx.role }
        }
        guard !key.isEmpty, !modelName.isEmpty else {
            let message: String
            if let roleCtx {
                message = "\(roleCtx.display) "
                    + "(\(roleCtx.config.label)) belum bisa jalan: "
                    + (key.isEmpty
                        ? "API Key provider \(roleCtx.config.providerName) belum diisi. Buka menu … → Model Settings, pilih provider itu, isi API Key"
                        : "model peran ini kosong. Pilih model di Chat Settings → Multi Agent")
                    + ", lalu ketuk Lanjutkan. Hanya peran "
                    + "\(roleCtx.display) yang diulang; checkpoint "
                    + "dan hasil tool tersimpan."
            } else if key.isEmpty {
                message = "API Key belum diisi. Buka menu … → "
                    + "Model Settings, isi Base URL + API Key, "
                    + "lalu ketuk Lanjutkan."
            } else {
                message = "Model belum dipilih. Buka menu … → "
                    + "Model Settings, pilih/isi model, lalu "
                    + "ketuk Lanjutkan."
            }
            updateCheckpoint {
                $0.status = "interrupted"
                $0.phase = "model"
                if let roleCtx { $0.multiRole = roleCtx.role }
                $0.lastError = message
            }
            session.items.append(AIItem(kind: "error",
                                        text: message))
            return nil
        }
        // Resume: selesaikan dulu tool pending dari checkpoint,
        // baru request model. Tool selesai tidak diulang.
        if !(session.checkpoint?.pendingTools.isEmpty ?? true) {
            guard await runPendingTools(server: server) else {
                return nil
            }
        }
        // Batas langkah tool dari Chat Settings: 0 = tanpa
        // batas (default) — loop hanya berhenti di jawaban
        // akhir, Stop user, atau error terputus (checkpoint).
        // Finite (25/50/100): banner sesudah loop hanya bila
        // batas pilihan user itu yang tercapai. Checkpoint
        // ditulis tiap langkah model + tiap tool seperti
        // sebelumnya, Stop dicek tiap langkah.
        var stepLimit = AIStore.toolStepLimit
        var stepsThisRun = 0
        // Anti-loop identik: batch tool+argumen yang sama
        // persis berturut-turut tidak dihentikan paksa;
        // model dikirimi catatan ephemeral (tidak masuk
        // history) supaya mengubah pendekatan.
        var lastToolSignature = ""
        var identicalRepeats = 0
        var loopNote = ""
        while true {
            if Task.isCancelled {
                updateCheckpoint {
                    $0.status = "interrupted"
                    $0.phase = "model"
                    if let roleCtx {
                        $0.multiRole = roleCtx.role
                        $0.lastError = "Dihentikan saat peran "
                            + "\(roleCtx.display). Checkpoint "
                            + "tersimpan; Lanjutkan melanjutkan "
                            + "peran \(roleCtx.display)."
                    }
                }
                return nil
            }
            stepLimit = AIStore.toolStepLimit
            if stepLimit > 0 && stepsThisRun >= stepLimit {
                break
            }
            stepsThisRun += 1
            thinking = true
            updateCheckpoint {
                $0.status = "running"
                $0.phase = "model"
                $0.step += 1
                if let roleCtx { $0.multiRole = roleCtx.role }
            }
            let step = session.checkpoint?.step ?? 1
            let reply: [String: Any]
            let requestEphemeral = loopNote.isEmpty
                ? ephemeral
                : (ephemeral.isEmpty
                    ? loopNote : ephemeral + "\n\n" + loopNote)
            do {
                reply = try await callModelWithRetry(
                    server: server, key: key, config: config,
                    roleCtx: roleCtx,
                    ephemeral: requestEphemeral)
            } catch {
                if Task.isCancelled || error is CancellationError {
                    updateCheckpoint {
                        $0.status = "interrupted"
                        $0.phase = "model"
                        if let roleCtx {
                            $0.multiRole = roleCtx.role
                            $0.lastError = "Dihentikan saat peran "
                                + "\(roleCtx.display) di langkah "
                                + "\(step). Checkpoint tersimpan; "
                                + "Lanjutkan melanjutkan peran "
                                + "\(roleCtx.display)."
                        } else {
                            $0.lastError = "Dihentikan di langkah "
                                + "\(step). Checkpoint tersimpan."
                        }
                    }
                    return nil
                }
                // Request gagal tanpa usage server: dicatat tidak
                // dilaporkan sekali, token tidak ditebak.
                recordUnreported(roleCtx: roleCtx)
                let network = isNetworkError(error)
                let message: String
                if let roleCtx {
                    message = "\(roleCtx.display) "
                        + "(\(roleCtx.config.label)) "
                        + (network
                            ? "koneksi terputus di langkah \(step)."
                            : "gagal di langkah \(step): "
                                + error.localizedDescription)
                        + " Hasil tool sebelumnya tersimpan dan "
                        + "tidak dijalankan ulang. Ganti model "
                        + "\(roleCtx.display) di Chat Settings "
                        + "bila perlu, lalu ketuk Lanjutkan — "
                        + "hanya peran \(roleCtx.display) yang "
                        + "diulang."
                } else {
                    message = network
                        ? "Koneksi terputus di langkah \(step). Hasil "
                            + "tool sebelumnya tersimpan dan tidak "
                            + "dijalankan ulang. Ketuk Lanjutkan untuk "
                            + "mengulang request model terakhir saja."
                        : "Request model gagal di langkah \(step): "
                            + "\(error.localizedDescription) Hasil tool "
                            + "sebelumnya tersimpan. Ketuk Lanjutkan "
                            + "untuk mengulang request model terakhir "
                            + "saja."
                }
                updateCheckpoint {
                    $0.status = "interrupted"
                    $0.phase = "model"
                    if let roleCtx { $0.multiRole = roleCtx.role }
                    $0.lastError = message
                }
                session.items.append(AIItem(kind: "error",
                                            text: message))
                return nil
            }
            thinking = false
            loopNote = ""
            guard let choices = reply["choices"] as? [[String: Any]],
                  var message = choices.first?["message"] as? [String: Any]
            else {
                let message = (roleCtx.map {
                        "\($0.display) (\($0.config.label)): "
                    } ?? "")
                    + "Respons API tidak berisi choices/message "
                    + "di langkah \(step). Cek Base URL dan nama "
                    + "model, lalu ketuk Lanjutkan."
                updateCheckpoint {
                    $0.status = "interrupted"
                    $0.phase = "model"
                    if let roleCtx { $0.multiRole = roleCtx.role }
                    $0.lastError = message
                }
                session.items.append(AIItem(kind: "error",
                                            text: message))
                return nil
            }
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
                    session.items.append(AIItem(
                        kind: "assistant", text: content,
                        roleLabel: roleCtx?.label))
                    if let roleCtx {
                        // Serahkan ke Reviewer; app mati di sini
                        // -> resume langsung Reviewer dengan
                        // ringkasan ini, Eksekutor tidak diulang.
                        updateCheckpoint {
                            $0.status = "running"
                            $0.phase = "model"
                            $0.multiRole = "reviewer"
                            $0.executorSummary = String(
                                content.prefix(6000))
                            $0.pendingTools = []
                            $0.lastError = ""
                        }
                    } else {
                        session.checkpoint = nil
                    }
                    persist()
                    return content
                } else if toolCalls.isEmpty {
                    let message = (roleCtx.map {
                            "\($0.display) (\($0.config.label)) "
                                + "menjawab kosong"
                        } ?? "Model menjawab kosong")
                        + " di langkah \(step). Ketuk Lanjutkan "
                        + "untuk mengulang request "
                        + (roleCtx?.display ?? "model")
                        + " terakhir, atau ganti model"
                        + (roleCtx == nil
                            ? "."
                            : " peran itu di Chat Settings.")
                    updateCheckpoint {
                        $0.status = "interrupted"
                        $0.phase = "model"
                        if let roleCtx {
                            $0.multiRole = roleCtx.role
                        }
                        $0.lastError = message
                    }
                    session.items.append(AIItem(kind: "error",
                                                text: message))
                } else if let roleCtx {
                    // Mode Plan + model tetap minta tool tanpa
                    // teks: jangan diam-diam selesai di Multi.
                    let message = "\(roleCtx.display) "
                        + "(\(roleCtx.config.label)) meminta tool "
                        + "padahal Mode Plan aktif dan tidak "
                        + "memberi teks jawaban. Matikan Mode "
                        + "Plan, lalu ketuk Lanjutkan."
                    updateCheckpoint {
                        $0.status = "interrupted"
                        $0.phase = "model"
                        $0.multiRole = roleCtx.role
                        $0.lastError = message
                    }
                    session.items.append(AIItem(kind: "error",
                                                text: message))
                } else {
                    session.checkpoint = nil
                }
                persist()
                return nil
            }
            if !content.isEmpty {
                session.items.append(AIItem(
                    kind: "assistant", text: content,
                    roleLabel: roleCtx?.label))
            }
            // Checkpoint pending SEBELUM tool pertama jalan:
            // app mati di tengah batch -> resume tahu persis
            // tool mana yang belum/sedang jalan.
            let pending: [AIPendingTool] = toolCalls.map { call in
                let callId = (call["id"] as? String)
                    ?? UUID().uuidString
                let fn = (call["function"] as? [String: Any]) ?? [:]
                let argsText = (fn["arguments"] as? String) ?? "{}"
                let args = parseArgs(argsText)
                let toolName = (fn["name"] as? String)
                    ?? "run_script"
                return AIPendingTool(
                    callId: callId, tool: toolName,
                    detail: toolDetail(toolName, args: args),
                    argsJSON: argsText, state: "pending",
                    mutating: toolIsMutating(toolName, args: args),
                    environment: toolName == "run_script"
                        ? environmentLabel(server: server)
                        : nil,
                    agentDeviceId: toolName == "run_script"
                        ? agentDeviceId : nil,
                    agentShell: toolName == "run_script"
                        && isAgentTarget
                        ? agentShell : nil)
            }
            let signature = pending
                .map { $0.tool + "|" + $0.argsJSON }
                .joined(separator: "\n")
            if signature == lastToolSignature
                && !signature.isEmpty {
                identicalRepeats += 1
                loopNote = "[Catatan sistem anti-loop: batch "
                    + "tool yang baru kamu minta identik persis "
                    + "dengan batch sebelumnya (ke-"
                    + "\(identicalRepeats + 1) berturut-turut) "
                    + "dan hasilnya sudah ada di history. "
                    + "Jangan ulangi tool+argumen yang sama "
                    + "tanpa perubahan: periksa hasil "
                    + "sebelumnya, ubah pendekatan/argumen, "
                    + "verifikasi dengan cara lain, atau "
                    + "simpulkan jawaban akhir bila tugas "
                    + "sudah selesai. Loop tidak dihentikan "
                    + "paksa; keputusan lanjut ada padamu.]"
            } else {
                lastToolSignature = signature
                identicalRepeats = 0
            }
            updateCheckpoint {
                $0.phase = "tool"
                $0.pendingTools = pending
                $0.lastError = ""
                if let roleCtx { $0.multiRole = roleCtx.role }
            }
            guard await runPendingTools(server: server) else {
                return nil
            }
        }
        let message = (roleCtx.map {
                "Berhenti: \($0.display) (\($0.config.label)) "
                    + "mencapai batas \(stepLimit) langkah "
                    + "alat pilihanmu di Chat Settings. "
            } ?? "Berhenti: batas \(stepLimit) langkah alat "
                + "pilihanmu di Chat Settings tercapai. ")
            + "Hasil tool tersimpan; ketuk Lanjutkan untuk "
            + "meneruskan dari langkah terakhir, atau ubah "
            + "Batas Langkah Tool jadi Tanpa batas."
        updateCheckpoint {
            $0.status = "interrupted"
            $0.phase = "model"
            if let roleCtx { $0.multiRole = roleCtx.role }
            $0.lastError = message
        }
        session.items.append(AIItem(kind: "error", text: message))
        return nil
    }

    // MARK: Multi Agent (Perencana -> Eksekutor -> Reviewer)
    //
    // Per pesan user: Perencana (bila aktif) satu request
    // TANPA tool sama sekali, rencana bernomor tampil sebagai
    // segmen berlabel dan TIDAK masuk historyJSON (history
    // tidak dobel; rencana diteruskan ke Eksekutor sebagai
    // konteks ephemeral + tersimpan di checkpoint). Eksekutor
    // memakai loop tool yang sama dengan provider/model
    // perannya dan history hemat token yang ada. Reviewer
    // (bila aktif) satu request tanpa tool atas ringkasan
    // hasil + output tool terakhir; PERLU PERBAIKAN kembali
    // ke Eksekutor dengan catatannya. Mode Tanpa batas:
    // putaran review lanjut sampai LOLOS/jawaban akhir/Stop
    // user, tanpa hard-stop 2 putaran. Mode finite: maks 2
    // putaran review, sesudah itu berhenti dan laporkan apa
    // adanya. Jawaban
    // akhir Eksekutor tetap jawaban utama. Checkpoint
    // mencatat peran+putaran+rencana/catatan/ringkasan, jadi
    // resume melanjutkan peran itu saja dan tool yang sudah
    // selesai tidak diulang. Konfigurasi peran dibaca segar
    // tiap fase: ganti model peran di Chat Settings lalu
    // Lanjutkan memakai model baru tanpa kehilangan
    // checkpoint.

    private func roleContext(_ role: String) -> AIRoleContext {
        let cfg = multiAgent
        let roleConfig = role == "planner" ? cfg.planner
            : role == "reviewer" ? cfg.reviewer : cfg.executor
        return AIRoleContext(
            role: role,
            config: AIStore.providerConfig(for: roleConfig))
    }

    private func lastUserTaskText() -> String {
        session.items.last(where: { $0.kind == "user" })?.text
            ?? ""
    }

    // Konteks teks datar hemat token untuk Perencana/
    // Reviewer: dari aiHistoryForModel (sudah dibatasi
    // setting history + output tool), diratakan jadi teks
    // supaya tidak ada pesan tool/tool_calls yang dikirim ke
    // request tanpa tool (sebagian provider menolak itu).
    private func flattenedRoleContext() -> String {
        var lines: [String] = []
        for message in aiHistoryForModel(session.historyJSON) {
            let role = (message["role"] as? String) ?? ""
            switch role {
            case "user":
                let text = aiHistoryPlainText(message)
                if !text.isEmpty {
                    lines.append("User: " + aiHeadTailTruncate(
                        text, limit: 1500))
                }
            case "assistant":
                let text = aiHistoryPlainText(message)
                if !text.isEmpty {
                    lines.append("AI: " + aiHeadTailTruncate(
                        text, limit: 1000))
                }
                for call in (message["tool_calls"]
                    as? [[String: Any]]) ?? [] {
                    let fn = call["function"] as? [String: Any]
                    let name = (fn?["name"] as? String) ?? "tool"
                    let args = (fn?["arguments"] as? String) ?? ""
                    lines.append("[tool " + name + " "
                        + aiFlatShort(args, 200) + "]")
                }
            case "tool":
                let text = aiHistoryPlainText(message)
                if !text.isEmpty {
                    lines.append("Hasil tool: "
                        + aiHeadTailTruncate(text, limit: 1000))
                }
            default:
                break
            }
        }
        let joined = lines.joined(separator: "\n")
        let cap = max(6000, AIStore.toolOutputLimit * 3)
        if joined.count > cap {
            return "[konteks awal dipotong demi hemat token]\n"
                + String(joined.suffix(cap))
        }
        return joined
    }

    // Output tool terakhir sesudah pesan user terakhir, untuk
    // bahan Reviewer (dibatasi setting output tool).
    private func lastToolOutputsText() -> String {
        let items = session.items
        let start = items.lastIndex(where: { $0.kind == "user" })
            .map { $0 + 1 } ?? 0
        let tools = items[start...].filter { $0.kind == "tool" }
        if tools.isEmpty { return "(tidak ada tool dijalankan)" }
        let cap = min(AIStore.toolOutputLimit, 2000)
        return tools.suffix(3).map { item in
            "[" + (item.tool ?? "tool") + " · " + item.state
                + "] " + aiHeadTailTruncate(
                    item.output.isEmpty ? "(tidak ada output)"
                        : item.output, limit: cap)
        }.joined(separator: "\n---\n")
    }

    private func plannerTargetText(server: HostProfile?)
        -> String {
        if isNoTarget {
            return "Tanpa Target (Chat Saja): tidak ada "
                + "server/shell, run_script dan panel "
                + "ditolak. Eksekutor hanya punya browser/"
                + "web/save_file/save_script. "
        }
        if isAgentTarget {
            let name = agentDevice?.name
                ?? agentDeviceId ?? "desktop"
            let shell = agentShellLabel.isEmpty
                ? "shell pertama device" : agentShellLabel
            return "Target run_script: MJR Agent Desktop "
                + "\"\(name)\""
                + ((agentDevice?.detailText ?? "").isEmpty
                   ? ""
                   : " (\(agentDevice?.detailText ?? ""))")
                + ", shell \(shell), non-interaktif, "
                + "one-shot. Panel server tidak jalan di "
                + "target ini. "
        }
        guard let name = localTargetName else {
            if hasLegacyLocalTarget {
                return "Target lokal lama sudah tidak "
                    + "tersedia; user wajib memilih Local "
                    + "Native atau server dulu. "
            }
            return "Target server: \(server?.name ?? "-") "
                + "(\(server?.detail ?? "-")). "
        }
        #if targetEnvironment(macCatalyst)
        var text = "Target run_script: " + name
            + " di Mac user (shell macOS asli/Safe dikurung "
            + "Documents/MJR Files bila sandbox; root tidak "
            + "tersedia untuk AI di macOS)"
        return text + ", non-interaktif. "
        #else
        var text = "Target run_script: " + name + " di HP user"
        if session.localTarget == "native" && aiRootEnabled {
            text += " dengan AI ROOT AKTIF (uid 0)"
        }
        text += " (shell Darwin/Safe dikurung "
            + "Documents/MJR Files bila sandbox)"
        return text + ", non-interaktif. "
        #endif
    }

    private func plannerSystemPrompt(server: HostProfile?)
        -> String {
        "Kamu Perencana dalam mode Multi Agent MJR Files. "
            + plannerTargetText(server: server)
            + "Tugasmu HANYA menyusun "
            + "rencana langkah bernomor yang ringkas (maks 8 "
            + "langkah) untuk Eksekutor yang punya tool "
            + "run_script, save_file, save_script, web_search, "
            + "web_fetch, browser_action, browser gabungan "
            + "(browser_open/click/type/scroll/extract/"
            + "screenshot + HAR browser_har_start/stop/"
            + "export/make_python_script/make_php_script), "
            + "dan aksi panel "
            + "(cpanel/directadmin/plesk/cloudflare). Kamu tidak "
            + "punya tool dan tidak mengeksekusi apa pun: jangan "
            + "klaim sudah menjalankan/memeriksa sesuatu. Sebut "
            + "langkah verifikasi hasil di akhir. Tool yang "
            + "sudah dijalankan di konteks jangan direncanakan "
            + "ulang tanpa alasan baru. Bila tugas sederhana/"
            + "pertanyaan biasa, rencana cukup 1-2 langkah "
            + "jawab langsung tanpa tool. Jawab dalam bahasa "
            + "user, hanya daftar bernomor + catatan risiko "
            + "singkat bila ada."
    }

    private func reviewerSystemPrompt() -> String {
        "Kamu Reviewer dalam mode Multi Agent MJR Files. "
            + "Kamu tidak punya tool. Periksa apakah hasil "
            + "Eksekutor benar-benar menyelesaikan tugas user "
            + "berdasarkan rencana, jawaban akhir Eksekutor, dan "
            + "output tool terakhir yang diberikan. Jangan "
            + "mengarang bukti yang tidak ada di bahan itu. "
            + "Format keluaran WAJIB: baris pertama persis "
            + "LOLOS atau PERLU PERBAIKAN, lalu alasan singkat "
            + "berpoin dalam bahasa user. PERLU PERBAIKAN hanya "
            + "bila ada kekurangan nyata yang bisa diperbaiki "
            + "Eksekutor (tugas belum selesai, error tool belum "
            + "ditangani, klaim tanpa bukti output, langkah "
            + "rencana penting terlewat); sebut persis apa yang "
            + "harus diperbaiki. Bila hasil sudah cukup, LOLOS "
            + "walau gaya jawaban bisa lebih bagus."
    }

    // Satu request teks tanpa tool untuk Perencana/Reviewer
    // lewat provider/model peran itu. Usage server dicatat
    // per peran di sini sekali; kegagalan request dicatat
    // tidak dilaporkan oleh pemanggil sekali. Mengembalikan
    // teks + catatan bila teks kosong (mis. model malah
    // mengembalikan tool call) supaya tidak gagal diam-diam.
    private func callRoleText(ctx: AIRoleContext,
                              system: String,
                              userText: String)
        async throws -> (text: String, emptyNote: String) {
        streamingText = ""
        streamingReasoning = ""
        let callStart = Date()
        let reply = try await aiCallProvider(
            system: system,
            history: [["role": "user", "content": userText]],
            tools: nil, key: ctx.config.apiKey,
            config: ctx.config,
            onText: { [weak self] text in
                Task { @MainActor in self?.streamingText = text }
            },
            onReasoning: { [weak self] text in
                Task { @MainActor in
                    self?.streamingReasoning = text
                }
            })
        recordUsage(reply.usage, roleCtx: ctx)
        let reasoning = reply.reasoning.trimmingCharacters(
            in: .whitespacesAndNewlines)
        if !reasoning.isEmpty {
            session.items.append(AIItem(
                kind: "reasoning", text: reasoning,
                duration: Date().timeIntervalSince(callStart)))
        }
        streamingText = ""
        streamingReasoning = ""
        let text = aiMessageContentText(reply.message)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let toolCalls = (reply.message["tool_calls"]
            as? [[String: Any]]) ?? []
        if text.isEmpty && !toolCalls.isEmpty {
            return ("", "model mengembalikan tool call padahal "
                + "peran \(ctx.display) berjalan tanpa tool")
        }
        return (text, "")
    }

    // Backoff network terbatas yang sama seperti Eksekutor
    // (3x: 2/5/10 detik), khusus request peran tanpa tool.
    private func callRoleTextWithRetry(ctx: AIRoleContext,
                                       system: String,
                                       userText: String)
        async throws -> (text: String, emptyNote: String) {
        var attempt = 0
        while true {
            do {
                return try await callRoleText(
                    ctx: ctx, system: system, userText: userText)
            } catch {
                if Task.isCancelled { throw CancellationError() }
                attempt += 1
                guard isNetworkError(error), attempt <= 3 else {
                    throw error
                }
                updateCheckpoint {
                    $0.multiRole = ctx.role
                    $0.lastError = "Koneksi terputus, mencoba "
                        + "lagi request \(ctx.display) "
                        + "(\(attempt)/3)… checkpoint tersimpan."
                }
                try await Task.sleep(
                    nanoseconds: UInt64([2, 5, 10][attempt - 1])
                        * 1_000_000_000)
            }
        }
    }

    // Kegagalan satu peran: checkpoint menyebut peran+
    // provider, Lanjutkan mengulang peran itu saja.
    private func failRole(ctx: AIRoleContext, detail: String,
                          reviewRound: Int, planText: String,
                          reviewNote: String,
                          executorSummary: String) {
        let message = "\(ctx.display) (\(ctx.config.label)) "
            + "gagal: \(detail) Checkpoint tersimpan; ganti "
            + "model \(ctx.display) di Chat Settings → Multi "
            + "Agent bila perlu, lalu ketuk Lanjutkan — hanya "
            + "peran \(ctx.display) yang diulang, tool yang "
            + "sudah selesai tidak dijalankan ulang."
        updateCheckpoint {
            $0.status = "interrupted"
            $0.phase = "model"
            $0.multiRole = ctx.role
            $0.reviewRound = reviewRound
            $0.planText = planText
            $0.reviewNote = reviewNote
            $0.executorSummary = executorSummary
            $0.lastError = message
        }
        session.items.append(AIItem(kind: "error", text: message))
        thinking = false
        streamingText = ""
        streamingReasoning = ""
        persist()
    }

    private func interruptRole(ctx: AIRoleContext,
                               reviewRound: Int,
                               planText: String,
                               reviewNote: String,
                               executorSummary: String) {
        updateCheckpoint {
            $0.status = "interrupted"
            $0.phase = "model"
            $0.multiRole = ctx.role
            $0.reviewRound = reviewRound
            $0.planText = planText
            $0.reviewNote = reviewNote
            $0.executorSummary = executorSummary
            $0.lastError = "Dihentikan saat peran "
                + "\(ctx.display) (\(ctx.config.label)). "
                + "Checkpoint tersimpan; Lanjutkan melanjutkan "
                + "peran \(ctx.display), bukan dari awal."
        }
        thinking = false
        streamingText = ""
        streamingReasoning = ""
        persist()
    }

    // Cek key/model peran sebelum request; gagal = banner
    // peran itu, tanpa request (tanpa usage ditebak).
    private func roleReady(ctx: AIRoleContext,
                           reviewRound: Int, planText: String,
                           reviewNote: String,
                           executorSummary: String) -> Bool {
        let key = ctx.config.apiKey
            .trimmingCharacters(in: .whitespaces)
        let model = ctx.config.model
            .trimmingCharacters(in: .whitespaces)
        guard !key.isEmpty, !model.isEmpty else {
            failRole(
                ctx: ctx,
                detail: key.isEmpty
                    ? "API Key provider \(ctx.config.providerName) belum diisi. Buka menu … → Model Settings, pilih provider itu, isi API Key."
                    : "model peran ini kosong. Pilih model di Chat Settings → Multi Agent.",
                reviewRound: reviewRound, planText: planText,
                reviewNote: reviewNote,
                executorSummary: executorSummary)
            return false
        }
        return true
    }

    private func executorEphemeral(planText: String,
                                   reviewNote: String,
                                   reviewRound: Int) -> String {
        var text = "[Multi Agent — kamu Eksekutor. Kerjakan "
            + "tugas user terakhir memakai tool bila perlu, "
            + "verifikasi hasilnya, lalu jawaban akhir ringkas "
            + "berisi hasil + bukti verifikasi. Hasil tool yang "
            + "sudah ada di history jangan dijalankan ulang "
            + "tanpa alasan baru.]"
        if !planText.isEmpty {
            text += "\n\nRencana Perencana:\n"
                + aiHeadTailTruncate(planText, limit: 2500)
                + "\nIkuti rencana itu; sesuaikan hanya bila "
                + "hasil tool menunjukkan rencana keliru, dan "
                + "sebut penyesuaiannya di jawaban akhir."
        }
        if !reviewNote.isEmpty {
            text += "\n\nCatatan Reviewer (putaran "
                + "\(max(reviewRound, 1))):\n"
                + aiHeadTailTruncate(reviewNote, limit: 2000)
                + "\nPerbaiki hanya yang disebut Reviewer, "
                + "jangan ulangi tool yang sudah selesai dan "
                + "tidak terkait perbaikan."
        }
        return text
    }

    private func runMultiLoop(server: HostProfile?) async {
        defer {
            activeRoleLabel = ""
            thinking = false
            streamingText = ""
            streamingReasoning = ""
            persist()
        }
        let checkpoint = session.checkpoint
        let checkpointRole = checkpoint?.multiRole ?? ""
        let hasPendingTools =
            !(checkpoint?.pendingTools.isEmpty ?? true)
        var reviewRound = checkpoint?.reviewRound ?? 0
        var planText = checkpoint?.planText ?? ""
        var reviewNote = checkpoint?.reviewNote ?? ""
        var executorSummary = checkpoint?.executorSummary ?? ""
        if planText.isEmpty {
            planText = session.items.last(where: {
                ($0.roleLabel ?? "").hasPrefix("Perencana")
            })?.text ?? ""
        }
        if executorSummary.isEmpty {
            executorSummary = String((session.items.last(where: {
                $0.kind == "assistant"
                    && ($0.roleLabel ?? "")
                        .hasPrefix("Eksekutor")
            })?.text ?? "").prefix(6000))
        }
        // Fase awal: resume peran checkpoint; tool pending
        // selalu diselesaikan Eksekutor dulu (Perencana tidak
        // mengulang rencana di atas tool yang belum selesai);
        // pesan baru mulai dari Perencana bila aktif.
        var phase: String
        if hasPendingTools {
            phase = "executor"
        } else if ["planner", "executor", "reviewer"]
            .contains(checkpointRole) {
            phase = checkpointRole
        } else {
            // Tugas baru: putaran/catatan lama tidak dibawa.
            reviewRound = 0
            planText = ""
            reviewNote = ""
            executorSummary = ""
            phase = multiAgent.planner.enabled
                ? "planner" : "executor"
        }
        // Catatan Reviewer terakhir untuk deteksi putaran
        // identik tanpa perubahan (anti-loop, bukan stop).
        var lastReviewText = reviewNote
        var phaseCount = 0
        while true {
            phaseCount += 1
            // Cap fase hanya pengaman mode finite; mode Tanpa
            // batas berhenti hanya di LOLOS/final/Stop/error.
            if (AIStore.toolStepLimit > 0 && phaseCount > 12)
                || Task.isCancelled {
                let ctx = roleContext(
                    ["planner", "executor", "reviewer"]
                        .contains(phase) ? phase : "executor")
                interruptRole(ctx: ctx,
                              reviewRound: reviewRound,
                              planText: planText,
                              reviewNote: reviewNote,
                              executorSummary: executorSummary)
                return
            }
            switch phase {
            case "planner":
                if !multiAgent.planner.enabled {
                    phase = "executor"
                    continue
                }
                let ctx = roleContext("planner")
                activeRoleLabel = ctx.label
                thinking = true
                updateCheckpoint {
                    $0.status = "running"
                    $0.phase = "model"
                    $0.multiRole = "planner"
                    $0.reviewRound = reviewRound
                    $0.planText = planText
                    $0.reviewNote = reviewNote
                    $0.executorSummary = executorSummary
                    $0.lastError = ""
                }
                guard roleReady(ctx: ctx,
                                reviewRound: reviewRound,
                                planText: planText,
                                reviewNote: reviewNote,
                                executorSummary: executorSummary)
                else { return }
                let userText = "Tugas user terakhir:\n"
                    + aiHeadTailTruncate(lastUserTaskText(),
                                         limit: 3000)
                    + "\n\nKonteks percakapan (ringkasan hemat "
                    + "token; tool berikut sudah dijalankan, "
                    + "jangan direncanakan ulang tanpa alasan "
                    + "baru):\n" + flattenedRoleContext()
                    + "\n\nSusun rencana langkah bernomor untuk "
                    + "Eksekutor."
                do {
                    let result = try await callRoleTextWithRetry(
                        ctx: ctx,
                        system: plannerSystemPrompt(server: server),
                        userText: userText)
                    thinking = false
                    guard !result.text.isEmpty else {
                        failRole(
                            ctx: ctx,
                            detail: result.emptyNote.isEmpty
                                ? "menjawab kosong."
                                : result.emptyNote + ".",
                            reviewRound: reviewRound,
                            planText: planText,
                            reviewNote: reviewNote,
                            executorSummary: executorSummary)
                        return
                    }
                    planText = result.text
                    session.items.append(AIItem(
                        kind: "assistant", text: result.text,
                        roleLabel: ctx.label))
                    updateCheckpoint {
                        $0.status = "running"
                        $0.phase = "model"
                        $0.multiRole = "executor"
                        $0.reviewRound = reviewRound
                        $0.planText = planText
                        $0.reviewNote = reviewNote
                        $0.lastError = ""
                    }
                    persist()
                    phase = "executor"
                } catch {
                    if Task.isCancelled
                        || error is CancellationError {
                        interruptRole(
                            ctx: ctx, reviewRound: reviewRound,
                            planText: planText,
                            reviewNote: reviewNote,
                            executorSummary: executorSummary)
                    } else {
                        recordUnreported(roleCtx: ctx)
                        failRole(
                            ctx: ctx,
                            detail: error.localizedDescription,
                            reviewRound: reviewRound,
                            planText: planText,
                            reviewNote: reviewNote,
                            executorSummary: executorSummary)
                    }
                    return
                }
            case "reviewer":
                if !multiAgent.reviewer.enabled {
                    // Reviewer dimatikan user: tugas selesai,
                    // jawaban Eksekutor tetap jawaban utama.
                    session.checkpoint = nil
                    persist()
                    return
                }
                let ctx = roleContext("reviewer")
                activeRoleLabel = ctx.label
                thinking = true
                updateCheckpoint {
                    $0.status = "running"
                    $0.phase = "model"
                    $0.multiRole = "reviewer"
                    $0.reviewRound = reviewRound
                    $0.planText = planText
                    $0.reviewNote = reviewNote
                    $0.executorSummary = executorSummary
                    $0.lastError = ""
                }
                guard roleReady(ctx: ctx,
                                reviewRound: reviewRound,
                                planText: planText,
                                reviewNote: reviewNote,
                                executorSummary: executorSummary)
                else { return }
                let userText = "Tugas user terakhir:\n"
                    + aiHeadTailTruncate(lastUserTaskText(),
                                         limit: 3000)
                    + (planText.isEmpty ? ""
                        : "\n\nRencana Perencana:\n"
                            + aiHeadTailTruncate(planText,
                                                 limit: 2500))
                    + "\n\nJawaban akhir Eksekutor:\n"
                    + aiHeadTailTruncate(
                        executorSummary.isEmpty
                            ? "(Eksekutor tidak memberi jawaban akhir)"
                            : executorSummary,
                        limit: max(3000,
                                   AIStore.toolOutputLimit))
                    + "\n\nOutput tool terakhir:\n"
                    + lastToolOutputsText()
                    + "\n\nNilai dengan format wajib: baris "
                    + "pertama LOLOS atau PERLU PERBAIKAN, lalu "
                    + "alasan singkat."
                do {
                    let result = try await callRoleTextWithRetry(
                        ctx: ctx,
                        system: reviewerSystemPrompt(),
                        userText: userText)
                    thinking = false
                    guard !result.text.isEmpty else {
                        failRole(
                            ctx: ctx,
                            detail: result.emptyNote.isEmpty
                                ? "menjawab kosong."
                                : result.emptyNote + ".",
                            reviewRound: reviewRound,
                            planText: planText,
                            reviewNote: reviewNote,
                            executorSummary: executorSummary)
                        return
                    }
                    reviewRound += 1
                    let firstLine = result.text
                        .components(separatedBy: "\n")
                        .map { $0.trimmingCharacters(
                            in: .whitespaces) }
                        .first(where: { !$0.isEmpty })?
                        .uppercased() ?? ""
                    let needsFix = firstLine
                        .contains("PERLU PERBAIKAN")
                    let passed = !needsFix
                        && firstLine.contains("LOLOS")
                    // Finite: maks 2 putaran review. Tanpa
                    // batas: tidak ada hard-stop putaran.
                    let reviewCap = AIStore.toolStepLimit > 0
                        ? 2 : Int.max
                    var segment = result.text
                    if needsFix && reviewRound >= reviewCap {
                        segment += "\n\n— Batas \(reviewCap) "
                            + "putaran review tercapai; berhenti "
                            + "di sini dan laporkan apa adanya. "
                            + "Jawaban Eksekutor di atas tetap "
                            + "jawaban utama, catatan Reviewer "
                            + "ini belum terpenuhi."
                    } else if !needsFix && !passed {
                        segment += "\n\n— Format Reviewer tidak "
                            + "jelas (baris pertama bukan LOLOS/"
                            + "PERLU PERBAIKAN), jadi tidak ada "
                            + "putaran perbaikan otomatis; "
                            + "jawaban Eksekutor tetap jawaban "
                            + "utama."
                    }
                    session.items.append(AIItem(
                        kind: "assistant", text: segment,
                        roleLabel: ctx.label))
                    if needsFix && reviewRound < reviewCap {
                        // Catatan identik persis dengan putaran
                        // sebelumnya: kirim catatan anti-loop
                        // ke Eksekutor, jangan hard-stop.
                        let repeatedReview =
                            !lastReviewText.isEmpty
                            && result.text == lastReviewText
                        lastReviewText = result.text
                        reviewNote = result.text
                            + (repeatedReview
                                ? "\n\n[Catatan sistem anti-loop: "
                                    + "catatan Reviewer ini identik "
                                    + "persis dengan putaran "
                                    + "sebelumnya. Jangan ulangi "
                                    + "tool+argumen yang sama tanpa "
                                    + "perubahan; ubah pendekatan, "
                                    + "periksa bukti hasil tool "
                                    + "sebelumnya, atau jelaskan di "
                                    + "jawaban akhir kenapa hasil "
                                    + "sudah benar.]"
                                : "")
                        updateCheckpoint {
                            $0.status = "running"
                            $0.phase = "model"
                            $0.multiRole = "executor"
                            $0.reviewRound = reviewRound
                            $0.planText = planText
                            $0.reviewNote = reviewNote
                            $0.executorSummary = executorSummary
                            $0.lastError = ""
                        }
                        persist()
                        phase = "executor"
                    } else {
                        session.checkpoint = nil
                        persist()
                        return
                    }
                } catch {
                    if Task.isCancelled
                        || error is CancellationError {
                        interruptRole(
                            ctx: ctx, reviewRound: reviewRound,
                            planText: planText,
                            reviewNote: reviewNote,
                            executorSummary: executorSummary)
                    } else {
                        recordUnreported(roleCtx: ctx)
                        failRole(
                            ctx: ctx,
                            detail: error.localizedDescription,
                            reviewRound: reviewRound,
                            planText: planText,
                            reviewNote: reviewNote,
                            executorSummary: executorSummary)
                    }
                    return
                }
            default:  // executor (wajib, tidak bisa dimatikan)
                let ctx = roleContext("executor")
                activeRoleLabel = ctx.label
                updateCheckpoint {
                    $0.status = "running"
                    $0.multiRole = "executor"
                    $0.reviewRound = reviewRound
                    $0.planText = planText
                    $0.reviewNote = reviewNote
                    $0.executorSummary = executorSummary
                }
                let outcome = await runModelLoop(
                    server: server, config: ctx.config,
                    roleCtx: ctx,
                    ephemeral: executorEphemeral(
                        planText: planText,
                        reviewNote: reviewNote,
                        reviewRound: reviewRound))
                guard let outcome else { return }
                executorSummary = String(outcome.prefix(6000))
                reviewNote = ""
                if !multiAgent.reviewer.enabled {
                    session.checkpoint = nil
                    persist()
                    return
                }
                phase = "reviewer"
            }
        }
    }

    // Retry per kartu tool gagal/terputus: tool + argumen persis
    // sama, TANPA request model (nol token model). Hasil
    // menggantikan output kartu + entri history tool itu.
    // Loop terputus menunggu tool ini -> sesudah retry berhasil
    // loop lanjut otomatis. Chat sudah selesai -> kartu saja
    // diperbarui + banner Lanjutkan, model tidak dikirimi
    // diam-diam. Ketuk Retry manual = konfirmasi user untuk
    // run_script mutasi; tidak ada auto-retry tool mutasi.
    func retryTool(itemId: String, server: HostProfile?) {
        guard !isRunning, task == nil,
              let index = session.items.firstIndex(
                where: { $0.id == itemId && $0.kind == "tool" }),
              session.items[index].state == "failed"
                || session.items[index].state == "cancelled"
        else { return }
        var item = session.items[index]
        let tool = item.tool ?? "run_script"
        let argsJSON = item.argsJSON ?? "{}"
        let args = parseArgs(argsJSON)
        let detail = tool == "save_file"
            ? toolDetail(tool, args: args) : item.script
        let callId = item.callId ?? UUID().uuidString
        item.callId = callId
        item.retryCount = (item.retryCount ?? 0) + 1
        session.items[index] = item
        persist()
        thinking = true
        beginBackgroundAssertion()
        task = Task { [weak self] in
            guard let self else { return }
            let wasWaitingTool =
                self.session.checkpoint?.status == "interrupted"
                && self.session.checkpoint?.phase == "tool"
            let result = await self.execute(
                tool: tool, script: detail, args: args,
                server: server, callId: callId,
                argsJSON: argsJSON, bypassApproval: true,
                existingItem: item,
                originEnvironment: item.environment,
                originAgentDeviceId: item.agentDeviceId,
                originAgentShell: item.agentShell)
            if let i = self.session.items.firstIndex(
                where: { $0.id == itemId }) {
                self.session.items[i] = result
            }
            self.upsertToolHistory(
                callId: callId,
                output: result.output.isEmpty
                    ? "(tidak ada output)" : result.output)
            self.updateCheckpoint {
                $0.pendingTools.removeAll { $0.callId == callId }
            }
            self.thinking = false
            if result.state == "done" && wasWaitingTool
                && (self.session.checkpoint?.pendingTools
                    .isEmpty ?? true) {
                // Loop memang berhenti menunggu tool ini: lanjut
                // otomatis dari checkpoint dengan hasil baru.
                await self.runLoop(server: server)
            } else if result.state == "done" {
                self.updateCheckpoint {
                    $0.status = "interrupted"
                    $0.phase = $0.pendingTools.isEmpty
                        ? "model" : "tool"
                    $0.lastError = "Hasil tool diperbarui "
                        + "(retry \(result.retryCount ?? 1)). "
                        + "Ketuk Lanjutkan untuk mengirim hasil "
                        + "terbaru ke model."
                }
            } else {
                self.updateCheckpoint {
                    $0.status = "interrupted"
                    $0.phase = "tool"
                    $0.lastError = "Retry tool gagal lagi. Ketuk "
                        + "Retry di kartu untuk mencoba lagi tanpa "
                        + "token model, atau Lanjutkan untuk "
                        + "mengirim hasil gagal ini ke model."
                }
            }
            self.task = nil
            self.endBackgroundAssertion()
            self.persist()
        }
    }

    private func requireServerTarget(_ tool: String) throws {
        if isNoTarget {
            throw RemoteError.message(
                "Alat \(tool) hanya untuk target server; "
                + "chat ini Tanpa Target (Chat Saja). "
                + "Tidak dialihkan ke target lain — pilih "
                + "server dari chip composer bila mau "
                + "mengelola panel.")
        }
        if let name = localTargetName {
            throw RemoteError.message(
                "Alat \(tool) hanya untuk target server; "
                + "target chat ini \(name) di HP. Ganti target "
                + "ke server dari chip composer bila mau "
                + "mengelola panel.")
        }
        if isAgentTarget {
            throw RemoteError.message(
                "Alat \(tool) hanya untuk target server; "
                + "target chat ini "
                + "\(agentDevice?.name ?? agentDeviceId ?? "Agent")"
                + " · Agent (desktop). Ganti target ke "
                + "server dari chip composer bila mau "
                + "mengelola panel.")
        }
    }

    // Hasil run_script seragam server/lokal.
    private struct ScriptCapture {
        var displayText: String
        var exitCode: Int?
        var environment: String?
    }

    // run_script MJR Agent Desktop: fetch device segar
    // dulu (cache tidak membuktikan online), error jujur
    // bila belum terkonfigurasi / device tidak dikenal /
    // offline / shell tidak ada — tidak pernah dialihkan
    // ke server/Local Native/device lain. Chunk output
    // diteruskan ke kartu tool live lewat onChunk.
    private func runAgentCaptured(
        deviceId: String, shell: String, script: String,
        onChunk: (@MainActor (String) -> Void)?)
        async throws -> ScriptCapture {
        let store = AgentDesktopStore.shared
        guard store.configured else {
            throw RemoteError.message(
                "MJR Agent Desktop belum dikonfigurasi: "
                + "token kosong, atau belum ada endpoint "
                + "relay (VPS, opsional) maupun endpoint "
                + "langsung/device manual. Isi di menu "
                + "Agent atau Chat Settings > MJR Agent "
                + "Desktop. Perintah tidak dialihkan ke "
                + "server/Local Native.")
        }
        let devices = try await store.fetchDevices()
        guard let device = devices.first(
                where: { $0.id == deviceId }) else {
            throw RemoteError.message(
                "Device Agent \(deviceId) tidak dikenal "
                + "(tidak ada di daftar relay maupun "
                + "device manual langsung; belum pairing, "
                + "atau relay baru restart dan agent "
                + "belum connect lagi). Perintah tidak "
                + "dialihkan ke device/target lain.")
        }
        guard device.online else {
            throw RemoteError.message(
                "Device \(device.name) · Agent sedang "
                + "offline (mode "
                + store.mode(for: device.id).label
                + ", terakhir \(device.lastSeenText)). "
                + "Nyalakan agent di desktop itu — mode "
                + "Langsung cukup LAN/Tailscale tanpa "
                + "VPS; perintah tidak dialihkan ke "
                + "target lain.")
        }
        let chosenShell = shell.isEmpty
            ? (device.shells.first?.id ?? "") : shell
        guard !chosenShell.isEmpty else {
            throw RemoteError.message(
                "Device \(device.name) tidak melaporkan "
                + "shell apa pun; run_script tidak jalan.")
        }
        guard device.shells.isEmpty
                || device.shells.contains(
                    where: { $0.id == chosenShell }) else {
            throw RemoteError.message(
                "Shell \(chosenShell) tidak tersedia di "
                + "\(device.name) (tersedia: "
                + device.shells.map { $0.label }
                    .joined(separator: ", ")
                + "). Pilih shell lain dari chip target; "
                + "perintah tidak dijalankan di shell lain "
                + "diam-diam.")
        }
        let result = try await store.run(
            deviceId: device.id, shell: chosenShell,
            command: script, timeout: 300, onChunk: onChunk)
        var display = result.output
        if result.killed {
            display += (display.isEmpty ? "" : "\n")
                + "[dihentikan: job di-kill di desktop]"
        } else if result.timedOut {
            display += (display.isEmpty ? "" : "\n")
                + "[timeout di desktop]"
        }
        if let code = result.exitCode {
            display += (display.isEmpty ? "" : "\n")
                + "[exit \(code)]"
        }
        let shellLabel = device.shells
            .first { $0.id == chosenShell }?.label
            ?? chosenShell
        return ScriptCapture(
            displayText: display,
            exitCode: result.exitCode,
            environment: "\(device.name) · Agent · "
                + shellLabel
                + (result.pathLabel.isEmpty
                   ? ""
                   : " · " + result.pathLabel))
    }

    // Routing run_script. originEnvironment (kartu retry /
    // checkpoint) menang atas target sesi saat ini supaya
    // retry kembali ke environment asal; nil = target
    // efektif sesi. Root asal tapi AI Root sekarang OFF =
    // error jujur, tidak jalan mobile diam-diam. Asal Agent
    // (originAgentDeviceId) kembali ke device+shell asal
    // persis, walau target sesi sudah diganti.
    private func runScriptCaptured(
        script: String, server: HostProfile?,
        originEnvironment: String?,
        originAgentDeviceId: String? = nil,
        originAgentShell: String? = nil,
        onChunk: (@MainActor (String) -> Void)? = nil)
        async throws -> ScriptCapture {
        if let originDeviceId = originAgentDeviceId,
           !originDeviceId.isEmpty {
            return try await runAgentCaptured(
                deviceId: originDeviceId,
                shell: originAgentShell ?? "",
                script: script, onChunk: onChunk)
        }
        if let origin = originEnvironment, !origin.isEmpty {
            if origin == "Tanpa Target" {
                throw RemoteError.message(
                    "Chat ini Tanpa Target (Chat Saja): "
                    + "run_script tidak jalan dan tidak "
                    + "dialihkan ke server/lokal. Pilih "
                    + "target dari chip composer dulu.")
            }
            if origin.hasPrefix("Local ")
                && !origin.hasPrefix("Local Native") {
                throw RemoteError.message(
                    "Kartu ini asalnya jalan di target "
                    + "lokal lama yang sudah tidak "
                    + "tersedia di build ini. Script tidak "
                    + "dijalankan di environment lain; "
                    + "pilih Local Native atau server "
                    + "dari chip composer lalu jalankan "
                    + "sebagai perintah baru.")
            }
            if origin.hasPrefix("Local Native") {
                let wantsRoot = origin.contains("ROOT")
                if wantsRoot && !aiRootEnabled {
                    throw RemoteError.message(
                        "Kartu ini asalnya jalan dengan AI ROOT, "
                        + "tapi AI Root sekarang OFF (reset ganti "
                        + "target/chat/restart). Aktifkan AI Root "
                        + "lagi dari picker target (konfirmasi "
                        + "keras) untuk retry sebagai root; "
                        + "script tidak dijalankan sebagai "
                        + "mobile diam-diam.")
                }
                let result = try await AILocalRunner.runNative(
                    script: script, root: wantsRoot)
                return ScriptCapture(
                    displayText: result.displayText,
                    exitCode: result.exitCode,
                    environment: result.environment)
            }
            if origin.contains(" · Agent") {
                throw RemoteError.message(
                    "Kartu ini asalnya jalan di MJR Agent "
                    + "Desktop (\(origin)) tapi id device "
                    + "asalnya tidak tersimpan. Script tidak "
                    + "dijalankan di target lain; pilih "
                    + "device dari chip composer lalu "
                    + "jalankan sebagai perintah baru.")
            }
            // Environment asal = nama server.
            guard let server, server.name == origin else {
                throw RemoteError.message(
                    "Kartu ini asalnya jalan di server "
                    + "\(origin), tapi server target saat ini "
                    + "\(server?.name ?? "belum dipilih"). Pilih "
                    + "server \(origin) dari chip composer "
                    + "untuk retry ke environment asal.")
            }
            let captured = try await Remote(profile: server)
                .execRemoteCaptured(script)
            return ScriptCapture(
                displayText: captured.displayText,
                exitCode: captured.exitCode,
                environment: server.name)
        }
        switch session.localTarget {
        case "none":
            throw RemoteError.message(
                "Chat ini Tanpa Target (Chat Saja): "
                + "run_script tidak jalan dan tidak "
                + "dialihkan ke server/lokal. Pilih target "
                + "dari chip composer dulu.")
        case "native":
            let result = try await AILocalRunner.runNative(
                script: script, root: aiRootEnabled)
            return ScriptCapture(
                displayText: result.displayText,
                exitCode: result.exitCode,
                environment: result.environment)
        default:
            if let deviceId = agentDeviceId {
                return try await runAgentCaptured(
                    deviceId: deviceId, shell: agentShell,
                    script: script, onChunk: onChunk)
            }
            if hasLegacyLocalTarget {
                throw RemoteError.message(
                    "Target lokal chat ini dari versi "
                    + "lama sudah tidak tersedia. Pilih "
                    + "Local Native atau server dari chip "
                    + "di bawah composer; script tidak "
                    + "dijalankan di target lain diam-diam.")
            }
            guard let server else {
                throw RemoteError.message(
                    "Belum ada server target. Pilih server "
                    + "atau Local Native dari "
                    + "chip di bawah composer.")
            }
            let captured = try await Remote(profile: server)
                .execRemoteCaptured(script)
            return ScriptCapture(
                displayText: captured.displayText,
                exitCode: captured.exitCode,
                environment: server.name)
        }
    }

    private func execute(tool: String, script: String,
                         args: [String: Any] = [:],
                         server: HostProfile?,
                         callId: String = "",
                         argsJSON: String = "{}",
                         bypassApproval: Bool = false,
                         existingItem: AIItem? = nil,
                         originEnvironment: String? = nil,
                         originAgentDeviceId: String? = nil,
                         originAgentShell: String? = nil)
        async -> AIItem {
        var item = existingItem ?? AIItem(
            kind: "tool", tool: tool, script: script,
            callId: callId.isEmpty ? nil : callId,
            argsJSON: argsJSON)
        item.script = script
        // Retry memakai kartu lama: hasil lama (exit/durasi
        // mulai) tidak boleh bocor ke hasil baru.
        item.exitCode = nil
        item.startedAt = nil
        // Environment kartu/approval: run_script memakai
        // environment asal (retry/checkpoint) bila ada,
        // selain itu target efektif sesi saat ini.
        if tool == "run_script" {
            item.environment = originEnvironment
                ?? environmentLabel(server: server)
            item.agentDeviceId = originAgentDeviceId
                ?? agentDeviceId
            item.agentShell = originAgentShell
                ?? (originAgentDeviceId == nil
                        && isAgentTarget
                    ? agentShell : nil)
        }
        liveTool = item
        if !bypassApproval && AIStore.approvalMode != "auto"
            && !AIStore.alwaysAllowedTools.contains(tool) {
            liveToolState = "waiting"
            pendingApproval = AIPendingApproval(
                tool: tool, script: script,
                serverName: tool.hasPrefix("web_")
                        || tool.hasPrefix("browser_")
                    ? "Browser (Lokal/Remote VPS)"
                    : tool == "save_file" ? "Files (di HP)"
                    : tool == "save_script" ? "Menu Script"
                    : tool == "run_script"
                        ? (item.environment
                            ?? environmentLabel(server: server))
                        : (server?.name ?? "-"))
            let ok = await withCheckedContinuation { cont in
                approvalContinuation = cont
            }
            if !ok {
                item.state = "cancelled"
                item.output = "Dibatalkan user."
                item.failureKind = nil
                if existingItem == nil {
                    session.items.append(item)
                }
                liveTool = nil
                liveToolState = ""
                persist()
                return item
            }
        }
        liveToolState = "running"
        let start = Date()
        item.startedAt = start.timeIntervalSince1970
        // Kartu live run_script mulai kosong supaya chunk
        // streaming Agent Desktop tampil append apa adanya
        // (output lama retry tidak tercampur).
        if tool == "run_script" { item.output = "" }
        liveTool = item
        do {
            switch tool {
            case "web_search":
                item.output = try await aiWebSearch(script)
                item.state = "done"
            case "web_fetch":
                item.output = try await aiWebFetch(script)
                item.state = "done"
            case "browser_action", "browser_open",
                 "browser_list_tabs", "browser_close_tab",
                 "browser_click", "browser_type",
                 "browser_scroll", "browser_extract",
                 "browser_screenshot", "browser_har_start",
                 "browser_har_stop", "browser_har_export",
                 "browser_make_python_script",
                 "browser_make_php_script":
                item.output = try await browserToolPerform(
                    tool: tool, args: args)
                item.state = "done"
            case "cpanel_action":
                try requireServerTarget(tool)
                item.output = try await aiCPanelAction(
                    profile: server, args: args)
                item.state = "done"
            case "directadmin_action", "plesk_action",
                 "cloudflare_action":
                try requireServerTarget(tool)
                item.output = try await aiPanelAction(
                    tool: tool, profile: server, args: args)
                item.state = "done"
            case "save_file":
                let name = (args["name"] as? String) ?? ""
                let content = (args["content"] as? String) ?? ""
                let folder = (args["folder"] as? String) ?? ""
                let (path, bytes) = try aiSaveFileToDocuments(
                    name: name, content: content, folder: folder)
                item.savedPath = path
                // Isi file TIDAK dikirim balik ke model; hasil
                // tool hanya nama + ukuran + path.
                item.output = "Tersimpan: \(path) · "
                    + aiFileSizeText(bytes)
                    + " (Files > On My iPhone > \(path))"
                item.state = "done"
            case "save_script":
                let saved = try aiSaveScriptToLibrary(
                    name: (args["name"] as? String) ?? "",
                    code: (args["code"] as? String) ?? "",
                    group: (args["group"] as? String) ?? "",
                    kind: (args["kind"] as? String) ?? "shell",
                    updateExisting:
                        (args["update_existing"] as? Bool) ?? false)
                item.savedScriptId = saved.id
                // Code tidak dikirim balik ke model; hasil hanya
                // nama + grup + jenis + id.
                item.output = "Tersimpan di menu Script: "
                    + "\(saved.name) · grup \(saved.group) · "
                    + "\((args["kind"] as? String) ?? "shell")"
                    + " · id \(saved.id). Tidak dijalankan."
                item.state = "done"
            default:
                // run_script: routing per environment asal
                // (retry/checkpoint) atau target efektif sesi.
                // Server existing Remote; lokal AILocalRunner.
                let captured = try await runScriptCaptured(
                    script: script, server: server,
                    originEnvironment: originEnvironment,
                    originAgentDeviceId: originAgentDeviceId,
                    originAgentShell: originAgentShell,
                    onChunk: { [weak self] chunk in
                        // Streaming MJR Agent Desktop:
                        // chunk relay langsung append ke
                        // kartu tool live.
                        self?.liveTool?.output += chunk
                    })
                if let environment = captured.environment {
                    item.environment = environment
                }
                // Output + marker [exit N] ke model persis
                // seperti sebelumnya; exit code asli juga
                // disimpan terpisah untuk chip. Nonzero =
                // perintah SELESAI jalan (state failed +
                // failureKind exit dipertahankan supaya Retry
                // + history tidak berubah), chip-nya amber,
                // bukan X merah transport.
                item.output = captured.displayText
                item.exitCode = captured.exitCode
                if let code = captured.exitCode, code != 0 {
                    item.state = "failed"
                    item.failureKind = "exit"
                } else {
                    item.state = "done"
                    item.failureKind = nil
                }
            }
            if item.state == "done" { item.failureKind = nil }
        } catch {
            if Task.isCancelled {
                item.state = "failed"
                item.failureKind = "network"
                item.output = "Terputus di tengah jalan. Hasil "
                    + "tool tidak diketahui."
            } else {
                item.output = "GAGAL: \(error.localizedDescription)"
                item.state = "failed"
                item.failureKind = isNetworkError(error)
                    ? "network" : "error"
            }
        }
        item.duration = Date().timeIntervalSince(start)
        if existingItem == nil {
            // Kartu unknown hasil materialisasi checkpoint
            // diganti, bukan diduplikat.
            if let callId = item.callId,
               let i = session.items.firstIndex(
                where: { $0.callId == callId
                    && $0.kind == "tool" }) {
                item.id = session.items[i].id
                item.retryCount = session.items[i].retryCount
                session.items[i] = item
            } else {
                session.items.append(item)
            }
        }
        liveTool = nil
        liveToolState = ""
        persist()
        return item
    }

    // Perkiraan karakter request berikutnya untuk composer/
    // banner chat panjang (perkiraan lokal, bukan server).
    func systemPromptChars(server: HostProfile?) -> Int {
        systemPrompt(server: server).count
    }

    private var estimateCacheKey: String = ""
    private var estimateCacheValue: Int = 0
    func nextRequestChars(server: HostProfile?) -> Int {
        // Cache per bentuk history+setting: composer/banner
        // membaca ini tiap render, termasuk saat streaming.
        let key = "\(session.id)-\(session.historyJSON.count)-"
            + "\(session.historyJSON.last?.count ?? 0)-"
            + "\(AIStore.toolOutputLimit)-\(AIStore.historyLimit)-"
            + "\(AIStore.frugalCommands)-\(server?.id ?? "")"
            + "-\(session.localTarget ?? "server")"
            + "-\(session.agentShell ?? "")"
            + "-\(aiRootEnabled)"
        if key == estimateCacheKey { return estimateCacheValue }
        let value = aiNextRequestChars(
            historyJSON: session.historyJSON,
            systemChars: systemPrompt(server: server).count)
        estimateCacheKey = key
        estimateCacheValue = value
        return value
    }

    // Catat usage satu request selesai: total chat + global
    // sekali, plus rincian per peran bila Multi Agent (angka
    // yang sama dirinci, bukan dobel). Tanpa usage server =
    // tidak dilaporkan, token tidak ditebak.
    private func recordUsage(_ usage: [String: Any]?,
                             roleCtx: AIRoleContext?) {
        var sessionUsage = session.usage ?? AITokenUsage()
        var globalUsage = AIStore.usage
        if let u = usage, aiUsageHasServerData(u) {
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
            if let roleCtx {
                sessionUsage.addRoleUsage(
                    role: roleCtx.display,
                    provider: roleCtx.config.providerName,
                    model: roleCtx.config.model, input: input,
                    output: output, cached: cached, total: total)
                globalUsage.addRoleUsage(
                    role: roleCtx.display,
                    provider: roleCtx.config.providerName,
                    model: roleCtx.config.model, input: input,
                    output: output, cached: cached, total: total)
            }
        } else {
            sessionUsage.unreported += 1
            globalUsage.unreported += 1
            if let roleCtx {
                sessionUsage.addRoleUnreported(
                    role: roleCtx.display,
                    provider: roleCtx.config.providerName,
                    model: roleCtx.config.model)
                globalUsage.addRoleUnreported(
                    role: roleCtx.display,
                    provider: roleCtx.config.providerName,
                    model: roleCtx.config.model)
            }
        }
        session.usage = sessionUsage
        AIStore.usage = globalUsage
        persist()
    }

    // Request gagal sebelum ada usage server: dicatat tidak
    // dilaporkan sekali (total + rincian peran), tidak ditebak.
    private func recordUnreported(roleCtx: AIRoleContext?) {
        recordUsage(nil, roleCtx: roleCtx)
    }

    // Request Eksekutor / satu model: history hemat token
    // yang ada + konteks ephemeral Multi Agent (rencana/
    // catatan Reviewer) sebagai pesan user tambahan yang
    // TIDAK masuk historyJSON, jadi history tidak dobel dan
    // urutan pesan user untuk edit/retry tidak berubah.
    // config nil = provider chat saat ini (jalur lama persis).
    private func callModel(server: HostProfile?,
                           key: String,
                           config: AIProviderConfig? = nil,
                           roleCtx: AIRoleContext? = nil,
                           ephemeral: String = "")
        async throws -> [String: Any] {
        var history = aiHistoryForModel(session.historyJSON)
        if !ephemeral.isEmpty {
            history.append(["role": "user",
                            "content": ephemeral])
        }
        streamingText = ""
        streamingReasoning = ""
        let callStart = Date()
        let reply = try await aiCallProvider(
            system: systemPrompt(server: server), history: history,
            tools: planMode ? nil : aiToolDefinitions(), key: key,
            config: config,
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
        recordUsage(reply.usage, roleCtx: roleCtx)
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

// Posisi sentinel pesan terbawah di ruang koordinat
// scroll pesan (fallback iOS 17 untuk tombol lompat bawah).
struct AIBottomSentinelKey: PreferenceKey {
    static var defaultValue: CGFloat? = nil
    static func reduce(value: inout CGFloat?,
                       nextValue: () -> CGFloat?) {
        value = nextValue() ?? value
    }
}

// Jarak dari bawah isi scroll: iOS 18+ geometri scroll
// asli; iOS 17 sentinel preference di atas yang bekerja.
struct AIMessageScrollTracker: ViewModifier {
    let onDistance: (CGFloat) -> Void
    let onInteracting: (Bool) -> Void
    func body(content: Content) -> some View {
        if #available(iOS 18.0, *) {
            content
                .onScrollPhaseChange { _, phase in
                    onInteracting(phase == .interacting
                                  || phase == .decelerating)
                }
                .onScrollGeometryChange(
                    for: CGFloat.self) { geometry in
                    geometry.contentSize.height
                        - geometry.visibleRect.maxY
                } action: { _, distance in
                    onDistance(distance)
                }
        } else {
            content
        }
    }
}

struct AIChatView: View {
    @Environment(\.colorScheme) var colorScheme
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) var dismiss
    // Engine bersama: keluar layar/tab/background tidak
    // membatalkan generasi yang jalan.
    @ObservedObject var engine = AIChatEngine.shared
    @ObservedObject var agentStore = AgentDesktopStore.shared
    @State var showAgentSettings = false
    @ObservedObject var keepAlive = BackgroundKeepAlive.shared
    @ObservedObject var tabBarMinimize = TabBarMinimizeStore.shared
    @Environment(\.accessibilityReduceMotion) var reduceMotion
    @Environment(\.scenePhase) var scenePhase
    @State var serverId: String = ""
    @State var input: String = ""
    @State var showModelPopup = false
    @State var showHistory = false
    @State var showSent = false
    @State var showModelSettings = false
    @State var showChatSettings = false
    @State var showSkills = false
    @State var showBrowser = false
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
    // Banner chat panjang ditutup per sesi, tidak memaksa.
    @State var longBannerDismissedFor: String = ""
    // AI Root: konfirmasi keras per chat/sesi (id sesi yang
    // sudah konfirmasi di proses app ini).
    @State var showAIRootConfirm = false
    @State var aiRootConfirmedSessionId: String = ""
    // Tombol lompat ke bawah: posisi scroll + badge pesan
    // baru sejak meninggalkan bawah.
    @State var isNearBottom = false
    // Fase scroll user (iOS 18+): membedakan user scroll
    // naik dari konten yang tumbuh saat streaming, supaya
    // pertumbuhan konten tidak dianggap meninggalkan bawah.
    // Default true = fallback iOS 17 perilaku sentinel.
    @State var userScrolling = true
    @State var newBelowCount = 0
    @State var lastItemCount = 0

    init() {
        _serverId = State(
            initialValue: AIChatEngine.shared.session.serverId)
    }

    var server: HostProfile? {
        store.profiles.first { $0.id == serverId }
            ?? store.profiles.first
    }

    // Nama target efektif untuk header/chip/sidebar:
    // lokal menang atas server yang sedang diabaikan.
    private var targetName: String {
        if engine.hasLegacyLocalTarget {
            return "Pilih target lagi"
        }
        if engine.isNoTarget { return "Tanpa Target" }
        if engine.isAgentTarget {
            let name = engine.agentDevice?.name
                ?? engine.agentDeviceId ?? "Agent"
            return "\(name) · Agent"
        }
        return engine.localTargetName
            ?? server?.name ?? "Belum ada server"
    }
    private var targetIcon: String {
        if engine.isAgentTarget { return "desktopcomputer" }
        switch engine.session.localTarget {
        case "none": return "text.bubble"
        case "native":
            #if targetEnvironment(macCatalyst)
            return "desktopcomputer"
            #else
            return "iphone"
            #endif
        default: return "server.rack"
        }
    }
    private var localNativeLabel: String {
        #if targetEnvironment(macCatalyst)
        return "Local Native (di Mac)"
        #else
        return "Local Native (di HP)"
        #endif
    }
    private var localNativeIcon: String {
        #if targetEnvironment(macCatalyst)
        return "desktopcomputer"
        #else
        return "iphone"
        #endif
    }
    private var aiRootActive: Bool {
        engine.session.localTarget == "native"
            && engine.aiRootEnabled
    }

    // Toggle AI Root hanya target native; menyalakan wajib
    // konfirmasi keras sekali per chat/sesi.
    private var aiRootBinding: Binding<Bool> {
        Binding(
            get: { engine.aiRootEnabled },
            set: { on in
                #if targetEnvironment(macCatalyst)
                // AI Root dimatikan di Mac: menyalakan
                // diabaikan (toggle juga disabled di menu,
                // runner menolak root sebagai backstop).
                if !on { engine.aiRootEnabled = false }
                #else
                if on {
                    if aiRootConfirmedSessionId
                        == engine.session.id {
                        engine.aiRootEnabled = true
                    } else {
                        showAIRootConfirm = true
                    }
                } else {
                    engine.aiRootEnabled = false
                }
                #endif
            })
    }

    // Isi menu picker target (chip composer + popup header):
    // Local Native, server-server, dan toggle
    // AI Root hanya saat target native. Diekstrak supaya
    // closure Menu tidak kompleks.
    @ViewBuilder
    private var targetMenuItems: some View {
        Button {
            engine.setLocalTarget("none")
        } label: {
            Label("Tanpa Target (Chat Saja)",
                  systemImage: engine.session.localTarget
                      == "none" ? "checkmark" : "text.bubble")
        }
        Button {
            engine.setLocalTarget("native")
        } label: {
            Label(localNativeLabel,
                  systemImage: engine.session.localTarget
                      == "native" ? "checkmark" : localNativeIcon)
        }
        if engine.session.localTarget == "native" {
            #if targetEnvironment(macCatalyst)
            Toggle(isOn: aiRootBinding) {
                Label("AI Root (uid 0)",
                      systemImage: "exclamationmark.shield")
            }
            .disabled(true)
            Text("AI Root tidak tersedia di macOS: tidak ada "
                 + "persona-mgmt dan sudo otomatis tidak "
                 + "dipakai untuk AI. run_script jalan sebagai "
                 + "user Mac kamu sendiri.")
            #else
            Toggle(isOn: aiRootBinding) {
                Label("AI Root (uid 0)",
                      systemImage: "exclamationmark.shield")
            }
            Text("AI Root default OFF, tidak persisten, "
                 + "reset ganti target/chat/restart app. "
                 + "Approval tool tetap berlaku.")
            #endif
        }
        Divider()
        // MJR Agent Desktop: satu entri per device
        // (online/offline apa adanya), shell per chat
        // untuk device terpilih.
        if agentStore.devices.isEmpty {
            Button {
                // Tutup popup model dulu bila dari sana
                // (pola Model Settings); dari chip composer
                // ini no-op.
                showModelPopup = false
                showAgentSettings = true
            } label: {
                Label("MJR Agent Desktop…",
                      systemImage: "desktopcomputer")
            }
            Text(agentStore.configured
                 ? "Belum ada device Agent (relay/manual "
                    + "langsung)"
                 : "Agent belum dikonfigurasi")
        } else {
            ForEach(agentStore.devices) { device in
                Button {
                    engine.setAgentTarget(device)
                } label: {
                    Label(
                        device.name + " · Agent"
                            + (device.online
                               ? (device.pathLabel.isEmpty
                                  ? ""
                                  : " · " + device.pathLabel)
                               : " (offline)"),
                        systemImage:
                            engine.agentDeviceId == device.id
                            ? "checkmark"
                            : "desktopcomputer")
                }
            }
            if engine.isAgentTarget,
               let device = engine.agentDevice,
               !device.shells.isEmpty {
                Menu {
                    ForEach(device.shells) { shell in
                        Button {
                            engine.setAgentShell(shell.id)
                        } label: {
                            Label(
                                shell.label,
                                systemImage:
                                    engine.agentShell
                                        == shell.id
                                    ? "checkmark"
                                    : "terminal")
                        }
                    }
                } label: {
                    Label("Shell: "
                          + (engine.agentShellLabel.isEmpty
                             ? "bawaan device"
                             : engine.agentShellLabel),
                          systemImage: "terminal")
                }
            }
            Button {
                // Tutup popup model dulu bila dari sana
                // (pola Model Settings); dari chip composer
                // ini no-op.
                showModelPopup = false
                showAgentSettings = true
            } label: {
                Label("Pengaturan Agent…",
                      systemImage: "gearshape")
            }
        }
        Divider()
        ForEach(store.profiles) { profile in
            Button {
                serverId = profile.id
                engine.setServerTarget(profile)
            } label: {
                Label(
                    profile.name,
                    systemImage: engine.session.localTarget
                            == nil && profile.id == server?.id
                        ? "checkmark"
                        : mjrProfileIconSpec(profile.type)
                            .symbol)
            }
        }
        if store.profiles.isEmpty {
            Text("Belum ada profil server")
        }
    }

    private var sidebarAnimation: Animation? {
        reduceMotion ? nil
            : .spring(response: 0.32, dampingFraction: 0.86)
    }

    var body: some View {
        ZStack(alignment: .leading) {
            VStack(spacing: 0) {
                header
                messages
                longChatBanner
                checkpointBanner
                composer
            }
            // Ruang pill More saat tab bar menyusut supaya
            // composer tidak melompat turun menimpa pill.
            .padding(.bottom,
                     tabBarMinimize.minimized ? 58 : 0)
            .animation(.spring(response: 0.35,
                               dampingFraction: 0.85),
                       value: tabBarMinimize.minimized)
            if showHistory {
                historySidebarOverlay
            }
        }
        // Geser dari tepi kiri membuka sidebar, geser kiri
        // saat terbuka menutupnya. Simultaneous supaya scroll
        // pesan/tombol tidak terhalang.
        .simultaneousGesture(
            DragGesture(minimumDistance: 24,
                        coordinateSpace: .global)
                .onEnded { value in
                    let dx = value.translation.width
                    let dy = abs(value.translation.height)
                    if !showHistory,
                       value.startLocation.x < 28,
                       dx > 70, dy < 60 {
                        withAnimation(sidebarAnimation) {
                            showHistory = true
                        }
                    } else if showHistory, dx < -70, dy < 80 {
                        withAnimation(sidebarAnimation) {
                            showHistory = false
                        }
                    }
                })
        // Tab bar native disembunyikan hanya saat menyusut
        // (pill More di RootView); selain itu tampil penuh.
        .toolbar(tabBarMinimize.minimized ? .hidden : .visible,
                 for: .tabBar)
        .onChange(of: showHistory) { _, open in
            if open { tabBarMinimize.expand() }
        }
        .onDisappear { tabBarMinimize.expand() }
        .onChange(of: scenePhase) { phase in
            if phase == .active {
                engine.renewBackgroundAssertionIfRunning()
            }
        }
        .confirmationDialog(
            "Jalankan ulang tool yang terputus?",
            isPresented: Binding(
                get: { engine.pendingRerun != nil },
                set: { if !$0 { engine.resolveRerun(false) } }),
            titleVisibility: .visible,
            presenting: engine.pendingRerun) { pending in
            Button("Jalankan ulang") { engine.resolveRerun(true) }
            Button("Jangan jalankan ulang", role: .cancel) {
                engine.resolveRerun(false)
            }
        } message: { pending in
            Text("Tool ini terputus di tengah, hasilnya tidak "
                + "diketahui dan bisa mengubah server.\n\n"
                + pending.script)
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
        .alert("Aktifkan AI Root?", isPresented: $showAIRootConfirm) {
            Button("Batal", role: .cancel) {}
            Button("Aktifkan AI Root", role: .destructive) {
                aiRootConfirmedSessionId = engine.session.id
                engine.aiRootEnabled = true
            }
        } message: {
            Text("AI akan menjalankan run_script Local Native "
                 + "sebagai root (uid 0 terverifikasi persona) "
                 + "untuk chat ini. Root bisa menghapus dan "
                 + "merusak sistem, dan perintah yang sudah "
                 + "jalan tidak bisa dibatalkan. Approval tool "
                 + "tetap berlaku. AI Root tidak persisten: "
                 + "ganti target/chat atau restart app "
                 + "mematikannya. Sudo berpassword tidak "
                 + "dipakai; bila persona gagal, script root "
                 + "tidak jalan sebagai mobile.")
        }
        .sheet(isPresented: $showModelSettings) {
            AIModelSettingsView(modelName: $modelName)
        }
        .sheet(isPresented: $showChatSettings) {
            AIChatSettingsView(
                historyJSON: engine.session.historyJSON,
                systemChars: engine.systemPromptChars(
                    server: server),
                multiAgent: engine.multiAgent,
                usage: engine.usage,
                onMultiAgentChange: {
                    engine.setMultiAgent($0)
                })
        }
        .sheet(isPresented: $showSkills) {
            AISkillsView(
                activeIds: engine.session.skillIds
                    ?? AIStore.skills.filter { $0.enabled }.map { $0.id },
                onActiveChange: { engine.setSkillIds($0) })
        }
        .sheet(isPresented: $showBrowser) {
            BrowserSheetView()
        }
        .sheet(isPresented: $showAgentSettings) {
            NavigationStack { AgentDesktopView() }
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
                    : engine.pendingApproval?.tool
                            .hasPrefix("browser_") == true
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
                        ? "Cloudflare action?"
                        : engine.pendingApproval?.tool == "save_file"
                        ? "Simpan file ke Files?"
                        : engine.pendingApproval?.tool
                            == "save_script"
                        ? "Simpan ke menu Script?"
                        : "Run this command?",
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
            Text(approvalMessageText(pending))
        }
        .onAppear {
            modelName = AIStore.model
            if serverId.isEmpty { serverId = store.profiles.first?.id ?? "" }
            if agentStore.configured {
                Task { await agentStore.refreshDevices() }
            }
        }
    }

    private func approvalMessageText(
        _ pending: AIPendingApproval) -> String {
        let isBrowser = pending.tool.hasPrefix("browser_")
        let isWeb = pending.tool.hasPrefix("web_")
        if isWeb || isBrowser {
            var text = pending.script
            text += "\n\nBrowser Lokal di HP "
            text += "atau Remote VPS sesuai mode Browser, "
            text += "tanpa kredensial server."
            if isBrowser {
                text += " Tanpa login otomatis; captcha/OTP "
                text += "diselesaikan user, jangan masukkan "
                text += "kredensial."
                if pending.tool == "browser_make_python_script"
                    || pending.tool == "browser_make_php_script" {
                    text += " Script hasil memuat header/"
                    text += "cookie asli rekaman HAR."
                }
            }
            return text
        }
        return pending.serverName + "\n\n" + pending.script
    }

    // Sidebar riwayat gaya macOS: panel blur tembus cahaya
    // ramping dari kiri (74% layar, maks 300pt), backdrop
    // redup ketuk-untuk-tutup. Memilih chat menutup sidebar.
    private var historySidebarOverlay: some View {
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                Color.black.opacity(0.35)
                    .ignoresSafeArea()
                    .onTapGesture {
                        withAnimation(sidebarAnimation) {
                            showHistory = false
                        }
                    }
                    .transition(.opacity)
                AIHistorySidebar(
                    currentSessionId: engine.session.id,
                    onPick: { picked in
                        if !engine.isRunning {
                            engine.loadSession(picked)
                            serverId = picked.serverId
                            modelName = AIStore.model
                        }
                        withAnimation(sidebarAnimation) {
                            showHistory = false
                        }
                    },
                    onNewChat: {
                        newChat()
                        withAnimation(sidebarAnimation) {
                            showHistory = false
                        }
                    },
                    targetName: targetName,
                    onOpenSettings: {
                        withAnimation(sidebarAnimation) {
                            showHistory = false
                        }
                        showChatSettings = true
                    })
                .frame(width: min(300,
                                  geometry.size.width * 0.74))
                .transition(.move(edge: .leading))
            }
        }
    }

    // Header final: kembali, sidebar riwayat, judul model
    // satu baris + titik hijau target (tanpa ikon petir
    // provider oranye di samping model), Multi ikon orang
    // lingkaran, chat baru, ellipsis. Tidak ada tombol
    // riwayat jam terpisah; riwayat = sidebar kiri.
    private var header: some View {
        HStack(spacing: 8) {
            headerCircleButton(icon: "chevron.left",
                               label: "Kembali") { dismiss() }
            headerCircleButton(icon: "sidebar.left",
                               label: "Riwayat chat") {
                withAnimation(sidebarAnimation) {
                    showHistory = true
                }
            }
            headerTitleButton
            multiAgentButton
            headerCircleButton(icon: "square.and.pencil",
                               label: "Chat baru") { newChat() }
            headerMenu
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

    private func headerCircleButton(
        icon: String, label: String,
        action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.headline)
                .foregroundStyle(Color.primary)
                .frame(width: 40, height: 40)
                .background(Circle().fill(
                    Color(.secondarySystemBackground)
                        .opacity(0.9)))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    // Judul model mengambil sisa lebar semaksimal mungkin
    // supaya tidak terpotong: layoutPriority + frame penuh,
    // subjudul hanya titik hijau + nama target.
    private var headerTitleButton: some View {
        Button { showModelPopup = true } label: {
            VStack(alignment: .leading, spacing: 1) {
                Text(modelName)
                    .font(.subheadline.bold())
                    .foregroundStyle(Color.primary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .minimumScaleFactor(0.85)
                HStack(spacing: 4) {
                    Circle().fill(aiRootActive
                                  ? Color.red
                                  : engine.isNoTarget
                                      || (engine.isAgentTarget
                                          && engine.agentDevice?
                                              .online != true)
                                      ? Color.gray : Color.green)
                        .frame(width: 7, height: 7)
                    Text(targetName)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .minimumScaleFactor(0.85)
                    if aiRootActive {
                        Text("ROOT AI")
                            .font(.caption2.bold())
                            .foregroundStyle(.white)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1)
                            .background(Capsule()
                                .fill(Color.red))
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .layoutPriority(1)
        .accessibilityLabel(
            "Model \(modelName), target \(targetName)"
                + (aiRootActive ? ", AI Root aktif" : "")
                + ". Ketuk untuk ganti model/target.")
    }

    // Multi Agent: tombol lingkaran ikon orang saja (pill
    // teks "Multi" lama membungkus vertikal di lebar sempit).
    // Ungu = aktif, abu = nonaktif; penjelasan lengkap di
    // menu ellipsis + Chat Settings > Multi Agent.
    private var multiAgentButton: some View {
        let active = engine.multiAgent.enabled
        return Button {
            engine.setMultiAgentEnabled(!active)
        } label: {
            Image(systemName: "person.3.fill")
                .font(.subheadline)
                .foregroundStyle(active
                    ? Color.white : Color.secondary)
                .frame(width: 40, height: 40)
                .background(Circle().fill(active
                    ? MJRAccent.purple
                    : Color(.secondarySystemBackground)
                        .opacity(0.9)))
                .overlay(Circle().stroke(
                    Color.primary.opacity(0.12), lineWidth: 1))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(active
            ? "Multi Agent aktif (Perencana, Eksekutor, "
                + "Reviewer), ketuk untuk mematikan"
            : "Multi Agent nonaktif, ketuk untuk mengaktifkan "
                + "Perencana, Eksekutor, dan Reviewer")
    }

    private var headerMenu: some View {
        Menu {
            Button { newChat() } label: {
                Label("New Chat", systemImage: "plus.message")
            }
            Button {
                withAnimation(sidebarAnimation) {
                    showHistory = true
                }
            } label: {
                Label("Riwayat Chat", systemImage: "sidebar.left")
            }
            Button { showSent = true } label: {
                Label("Sent Messages", systemImage: "text.bubble")
            }
            Divider()
            Button {
                engine.setMultiAgentEnabled(
                    !engine.multiAgent.enabled)
            } label: {
                Label(engine.multiAgent.enabled
                        ? "Multi Agent: ON"
                        : "Multi Agent: OFF",
                      systemImage: engine.multiAgent.enabled
                        ? "checkmark.circle.fill" : "person.3")
            }
            Text("Tombol orang ungu di header = Multi Agent "
                + "aktif: Perencana → Eksekutor → Reviewer. "
                + "Atur provider/model tiap peran di Chat "
                + "Settings.")
            Button { showModelSettings = true } label: {
                Label("Model Settings", systemImage: "cpu")
            }
            Button { showChatSettings = true } label: {
                Label("Chat Settings",
                      systemImage: "slider.horizontal.3")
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
            Image(systemName: "ellipsis")
                .font(.headline)
                .foregroundStyle(Color.primary)
                .frame(width: 40, height: 40)
                .background(Circle().fill(
                    Color(.secondarySystemBackground)
                        .opacity(0.9)))
        }
        .accessibilityLabel("Menu AI Chat")
    }

    private func newChat() {
        engine.stop()
        // Chat baru mengikuti Multi Agent terakhir yang
        // diatur (toggle + peran); belum pernah diatur = OFF.
        // Chat baru mengikuti pilihan target terakhir user
        // (Tanpa Target/Local Native/server, persisten);
        // belum pernah memilih = target chat saat ini.
        // Chat lama tetap targetnya sendiri. AI Root
        // tetap reset OFF di loadSession.
        let lastChoice = AIStore.lastTargetChoice
        let newTarget: String? =
            lastChoice == "none" ? "none"
            : lastChoice == "native" ? "native"
            : lastChoice == "server" ? nil
            : aiAgentDeviceId(lastChoice) != nil
                ? lastChoice
                : engine.session.localTarget
        engine.loadSession(AISession(
            serverId: server?.id ?? "",
            serverName: server?.name ?? "",
            model: AIStore.model,
            multiAgent: AIStore.multiAgentTemplate,
            localTarget: newTarget,
            agentShell: aiAgentDeviceId(newTarget) != nil
                ? engine.session.agentShell : nil))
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
                          retryLabel: engine.session.checkpoint
                              != nil ? "Lanjutkan" : "Coba lagi",
                          onToolRetry: item.kind == "tool"
                              && !engine.isRunning
                              ? { engine.retryTool(
                                    itemId: item.id,
                                    server: server) }
                              : nil,
                          onEdit: edit,
                          showEditIcon: item.kind == "user"
                            && offset == lastUserIndex
                            && !engine.isRunning,
                          actionsEnabled: !engine.isRunning)
    }

    private var emptyStateMessage: String {
        if engine.hasLegacyLocalTarget {
            return "Target lokal chat ini dari versi lama "
                + "sudah tidak tersedia. Pilih Local "
                + "Native atau server dari chip target "
                + "di bawah composer."
        }
        if engine.isAgentTarget {
            let name = engine.agentDevice?.name
                ?? engine.agentDeviceId ?? "desktop"
            let shell = engine.agentShellLabel.isEmpty
                ? "shell bawaan" : engine.agentShellLabel
            return "Tanya apa saja tentang \(name) — AI "
                + "bisa menjalankan perintah \(shell) di "
                + "desktop itu lewat MJR Agent dengan "
                + "persetujuanmu."
                + (engine.agentDevice?.online == true
                   ? ""
                   : " Device belum terdeteksi online.")
        }
        switch engine.session.localTarget {
        case "none":
            return "Chat saja tanpa target — AI bisa "
                + "memakai browser, web, dan menyimpan "
                + "file/script, tanpa server atau shell."
        case "native":
            return "Tanya apa saja tentang HP ini — AI bisa "
                + "menjalankan perintah Local Native (shell "
                + "Darwin/Safe) dengan persetujuanmu."
        default:
            return "Tanya apa saja tentang "
                + "\(server?.name ?? "server") — AI bisa "
                + "menjalankan perintah lewat SFTP/Backend "
                + "dengan persetujuanmu."
        }
    }

    // Jarak sentinel bawah dari dasar viewport (iOS 17
    // fallback; iOS 18+ memakai onScrollGeometryChange).
    private func updateScrollDistance(_ distance: CGFloat) {
        // Histeresis: dekat bawah <=80pt dianggap di bawah
        // (badge reset), tombol muncul sesudah >160pt.
        if distance <= 80 {
            if !isNearBottom { isNearBottom = true }
            if newBelowCount != 0 { newBelowCount = 0 }
        } else if distance > 160, isNearBottom,
                  userScrolling || !engine.isRunning {
            isNearBottom = false
        }
    }

    private func scrollToBottom(_ proxy: ScrollViewProxy,
                                animated: Bool) {
        if animated && !reduceMotion {
            withAnimation(.easeInOut(duration: 0.3)) {
                proxy.scrollTo("ai-bottom", anchor: .bottom)
            }
        } else {
            proxy.scrollTo("ai-bottom", anchor: .bottom)
        }
    }

    // Tombol melayang lompat ke pesan terbawah: lingkaran
    // kaca konsisten header, di atas composer (overlay
    // area pesan, tidak menutup chip Hemat Token/kirim),
    // badge jumlah pesan baru sejak meninggalkan bawah.
    private func jumpToBottomButton(_ proxy: ScrollViewProxy)
        -> some View {
        Button {
            newBelowCount = 0
            isNearBottom = true
            scrollToBottom(proxy, animated: true)
        } label: {
            ZStack(alignment: .topTrailing) {
                Image(systemName: "arrow.down")
                    .font(.headline.weight(.semibold))
                    .foregroundStyle(Color.primary)
                    .frame(width: 44, height: 44)
                    .background(.ultraThinMaterial, in: Circle())
                    .overlay(Circle().stroke(
                        Color.primary.opacity(0.12), lineWidth: 1))
                    .shadow(color: Color.black.opacity(0.12),
                            radius: 10, x: 0, y: 4)
                if newBelowCount > 0 {
                    Text(newBelowCount > 99
                         ? "99+" : "\(newBelowCount)")
                        .font(.caption2.bold())
                        .foregroundStyle(.white)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(Color.red))
                        .offset(x: 6, y: -6)
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Ke pesan terbawah")
        .accessibilityValue(newBelowCount > 0
            ? "\(newBelowCount) pesan baru" : "")
        .transition(reduceMotion
            ? .opacity
            : .opacity.combined(
                with: .scale(scale: 0.85,
                             anchor: .bottomTrailing)))
    }

    private var messages: some View {
        GeometryReader { viewport in
            ScrollViewReader { proxy in
                ZStack(alignment: .bottomTrailing) {
                    messagesScroll(proxy: proxy,
                                   viewportHeight:
                                       viewport.size.height)
                    if !isNearBottom
                        && !engine.session.items.isEmpty {
                        jumpToBottomButton(proxy)
                            .padding(.trailing, 16)
                            .padding(.bottom, 12)
                    }
                }
                .animation(reduceMotion
                           ? nil
                           : .easeInOut(duration: 0.2),
                           value: isNearBottom)
            }
        }
    }

    private func messagesScroll(proxy: ScrollViewProxy,
                                viewportHeight: CGFloat)
        -> some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 10) {
                if engine.session.items.isEmpty
                    && !engine.isRunning {
                    MJREmptyState(
                        title: "Mulai chat",
                        systemName: "sparkles",
                        accent: MJRAccent.purple,
                        message: emptyStateMessage)
                }
                ForEach(Array(engine.session.items.enumerated()),
                        id: \.element.id) { pair in
                    itemRow(offset: pair.offset,
                            item: pair.element)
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
                    VStack(alignment: .leading, spacing: 6) {
                        if !engine.activeRoleLabel.isEmpty {
                            AIRoleLabelView(
                                label: engine.activeRoleLabel)
                        }
                        AIMarkdownView(
                            text: engine.streamingText)
                    }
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
                        Text(engine.activeRoleLabel.isEmpty
                            ? "Thinking..."
                            : engine.activeRoleLabel
                                + " berpikir...")
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 4)
                }
                Color.clear.frame(height: 1).id("ai-bottom")
                    .background(GeometryReader { geo in
                        Color.clear.preference(
                            key: AIBottomSentinelKey.self,
                            value: geo.frame(
                                in: .named("aiMessagesScroll"))
                                .minY)
                    })
            }
            .padding(14)
        }
        .coordinateSpace(name: "aiMessagesScroll")
        .modifier(AIMessageScrollTracker(
            onDistance: updateScrollDistance,
            onInteracting: { userScrolling = $0 }))
        .onPreferenceChange(AIBottomSentinelKey.self) { minY in
            if let minY {
                updateScrollDistance(minY - viewportHeight)
            }
        }
        .tabBarScrollReporter()
        .scrollDismissesKeyboard(.interactively)
        .dismissKeyboardOnEmptyTap()
        .onAppear {
            lastItemCount = engine.session.items.count
        }
        .onChange(of: engine.session.id) { _, _ in
            // Ganti chat: mulai dari pesan terbawah, badge
            // dan status scroll chat lama tidak terbawa.
            lastItemCount = engine.session.items.count
            newBelowCount = 0
            isNearBottom = true
            DispatchQueue.main.async {
                scrollToBottom(proxy, animated: false)
            }
        }
        .onChange(of: engine.session.items.count) {
            _, newCount in
            let delta = newCount - lastItemCount
            lastItemCount = newCount
            guard delta > 0 else {
                if isNearBottom {
                    scrollToBottom(proxy, animated: true)
                }
                return
            }
            // Pesan user sendiri selalu lompat bawah; pesan/
            // tool baru saat user membaca riwayat di atas
            // TIDAK memaksa scroll, hanya badge bertambah.
            // Auto-scroll hanya bila user memang di bawah.
            if engine.session.items.last?.kind == "user" {
                newBelowCount = 0
                isNearBottom = true
                scrollToBottom(proxy, animated: true)
            } else if isNearBottom {
                scrollToBottom(proxy, animated: true)
            } else {
                newBelowCount += delta
            }
        }
        .onChange(of: engine.thinking) { _, _ in
            if isNearBottom {
                scrollToBottom(proxy, animated: true)
            }
        }
        .onChange(of: engine.liveTool?.id) { _, _ in
            if isNearBottom {
                scrollToBottom(proxy, animated: true)
            }
        }
        .onChange(of: engine.streamingText) { _, _ in
            if isNearBottom {
                scrollToBottom(proxy, animated: false)
            }
        }
        .onChange(of: engine.streamingReasoning) { _, _ in
            if isNearBottom {
                scrollToBottom(proxy, animated: false)
            }
        }
    }

    // Perkiraan request berikutnya + pengingat chat panjang.
    private var nextChars: Int {
        engine.nextRequestChars(server: server)
    }

    @ViewBuilder
    private var longChatBanner: some View {
        if nextChars > 60000
            && longBannerDismissedFor != engine.session.id
            && !engine.isRunning {
            HStack(spacing: 10) {
                Image(systemName: "gauge")
                    .foregroundStyle(Color.orange)
                Text("Chat sudah panjang: request berikut "
                    + "±\(aiGroupedNumber(nextChars)) karakter. "
                    + "Pertimbangkan chat baru biar hemat token.")
                    .font(.caption)
                    .foregroundStyle(.primary)
                Spacer(minLength: 0)
                Button("Chat Baru") { newChat() }
                    .font(.subheadline.weight(.semibold))
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                Button {
                    longBannerDismissedFor = engine.session.id
                } label: {
                    Image(systemName: "xmark")
                        .font(.caption.bold())
                        .foregroundStyle(.secondary)
                }
                .accessibilityLabel("Tutup pengingat chat panjang")
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(Color.orange.opacity(0.12))
        }
    }

    // Teks banner berjalan dihitung di luar closure ViewBuilder:
    // rantai ternary + konkatenasi string panjang di dalam
    // Text(...) closure HStack memicu error type-checker
    // "'self' used in closure in a non-escaping context before
    // 'self' is available" (CI run #342, baris 4433).
    private var runningBannerText: String {
        var text = ""
        if !engine.activeRoleLabel.isEmpty {
            text += engine.activeRoleLabel + " · "
        }
        #if targetEnvironment(macCatalyst)
        // Mac: tidak ada suspend/audio senyap; proses tetap
        // jalan selama app tidak ditutup.
        text += "Berjalan — aman pindah jendela/tab selama "
            + "app tidak ditutup. Checkpoint tetap tersimpan "
            + "tiap langkah."
        #else
        if engine.backgroundExpired {
            text += "Waktu background iOS habis; checkpoint "
                + "tersimpan, hasil tool tidak hilang."
        } else if keepAlive.isActive {
            text += "Berjalan di background (audio senyap) "
                + "— aman keluar app. Checkpoint tetap "
                + "tersimpan tiap langkah."
        } else if keepAlive.failed {
            text += "Keep-alive audio senyap gagal; memakai "
                + "batas background iOS (±30 detik–3 "
                + "menit). Checkpoint tersimpan tiap "
                + "langkah."
        } else {
            text += "Berjalan di background — aman pindah "
                + "layar/tab. iOS memberi waktu terbatas "
                + "(±30 detik–3 menit); checkpoint "
                + "tersimpan tiap langkah."
        }
        #endif
        return text
    }

    // Status checkpoint: berjalan (aman pindah layar, batas
    // background iOS disebut jujur) atau terputus + Lanjutkan.
    @ViewBuilder
    private var checkpointBanner: some View {
        if engine.isRunning {
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text(runningBannerText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 7)
        } else if let cp = engine.session.checkpoint,
                  cp.status == "interrupted" {
            HStack(spacing: 10) {
                Image(systemName: "pause.circle.fill")
                    .foregroundStyle(Color.orange)
                Text(cp.lastError.isEmpty
                    ? "Terputus di langkah \(cp.step). Hasil tool "
                        + "tersimpan."
                    : cp.lastError)
                    .font(.caption)
                    .foregroundStyle(.primary)
                Spacer(minLength: 0)
                Button("Lanjutkan") {
                    engine.resume(server: server)
                }
                .font(.subheadline.weight(.semibold))
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(Color.orange.opacity(0.12))
        }
    }

    private var composer: some View {
        VStack(spacing: 8) {
            HStack(spacing: 6) {
                Text("Request berikut ±"
                    + "\(aiGroupedNumber(nextChars)) karakter · "
                    + "±\(aiGroupedNumber((nextChars + 3) / 4)) "
                    + "token (perkiraan lokal, bukan angka server)")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer(minLength: 0)
                Button("Hemat Token") { showChatSettings = true }
                    .font(.caption2.weight(.semibold))
            }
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
            TextField("Ask about \(targetName)...",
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
                    Button { showBrowser = true } label: {
                        chipLabel("Browser", icon: "safari")
                    }
                    .accessibilityLabel(
                        "Buka browser Lokal/Remote VPS")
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
                        targetMenuItems
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: targetIcon)
                            Text(targetName)
                                .lineLimit(1)
                            if aiRootActive {
                                Text("ROOT")
                                    .font(.caption2.bold())
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 5)
                                    .padding(.vertical, 1)
                                    .background(Capsule()
                                        .fill(Color.red))
                            }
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
                            aiRootActive
                                ? Color.red.opacity(0.55)
                                : Color.primary.opacity(0.18),
                            lineWidth: 1))
                    }
                    .accessibilityLabel(
                        "Target \(targetName)"
                        + (aiRootActive ? ", AI Root aktif" : "")
                        + ". Ketuk untuk ganti target.")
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
        if engine.isLocalTarget || engine.isNoTarget
            || engine.isAgentTarget {
            // Lampiran tetap di HP (bukan di desktop
            // agent); system prompt menyebut batas ini.
            submitLocalAttachments(text: text)
            return
        }
        if engine.hasLegacyLocalTarget {
            attachError = "Target lokal chat ini dari versi "
                + "lama sudah tidak tersedia. Pilih Local "
                + "Native atau server dari chip di bawah "
                + "composer dulu."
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

    // Lampiran target lokal disimpan di HP
    // (Documents/MJR Files/AI/attachments), bukan diupload
    // ke server yang sedang diabaikan. Path yang disebut ke
    // model: path relatif Documents/MJR Files.
    private func submitLocalAttachments(text: String) {
        let pending = attachments
        uploading = true
        Task {
            do {
                let dir = LocalTerminalPaths.root
                    .appendingPathComponent("AI", isDirectory: true)
                    .appendingPathComponent("attachments",
                                            isDirectory: true)
                try FileManager.default.createDirectory(
                    at: dir, withIntermediateDirectories: true)
                var uploaded: [AIUploadedAttachment] = []
                for att in pending {
                    let name = aiWorkdirName(att.name)
                    let target = aiUniqueFileURL(
                        dir.appendingPathComponent(name))
                    try att.data.write(to: target, options: .atomic)
                    let shownPath = "AI/attachments/"
                        + target.lastPathComponent
                    var dataURL: String? = nil
                    if att.kind == "photo" {
                        dataURL = "data:\(att.mime);base64,"
                            + att.data.base64EncodedString()
                    }
                    uploaded.append(AIUploadedAttachment(
                        name: target.lastPathComponent,
                        path: shownPath, kind: att.kind,
                        imageDataURL: dataURL))
                }
                attachments = []
                input = ""
                uploading = false
                engine.send(text, attachments: uploaded,
                            server: server)
            } catch {
                uploading = false
                attachError = "Simpan lampiran lokal gagal: "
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
                        targetMenuItems
                    } label: {
                        Label("Target: \(targetName)"
                              + (aiRootActive
                                  ? " · ROOT AI" : ""),
                              systemImage: targetIcon)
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

// Chip label segmen Multi Agent: "Perencana · model" /
// "Eksekutor · model" / "Reviewer · model".
struct AIRoleLabelView: View {
    let label: String
    private var icon: String {
        if label.hasPrefix("Perencana") {
            return "list.bullet.clipboard"
        }
        if label.hasPrefix("Reviewer") {
            return "checkmark.shield"
        }
        return "hammer"
    }
    private var accent: Color {
        if label.hasPrefix("Perencana") { return MJRAccent.indigo }
        if label.hasPrefix("Reviewer") { return MJRAccent.green }
        return MJRAccent.purple
    }
    var body: some View {
        HStack(spacing: 5) {
            MJRPlainIcon(systemName: icon, accent: accent,
                         size: 13)
            Text(label)
                .font(.caption.weight(.semibold))
                .lineLimit(1)
                .truncationMode(.middle)
        }
        .foregroundStyle(Color.primary)
        .padding(.horizontal, 9)
        .padding(.vertical, 4)
        .background(Capsule().fill(accent.opacity(0.14)))
        .overlay(Capsule().stroke(accent.opacity(0.35),
                                  lineWidth: 1))
        .accessibilityLabel("Segmen " + label)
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
    var retryLabel: String = "Coba lagi"
    var onToolRetry: (() -> Void)? = nil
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
         retryLabel: String = "Coba lagi",
         onToolRetry: (() -> Void)? = nil,
         onEdit: (() -> Void)? = nil,
         showEditIcon: Bool = false,
         actionsEnabled: Bool = true) {
        self.item = item
        self.initiallyExpanded = initiallyExpanded
        self.onFeedback = onFeedback
        self.onReaction = onReaction
        self.onRegenerate = onRegenerate
        self.onRetry = onRetry
        self.retryLabel = retryLabel
        self.onToolRetry = onToolRetry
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
            AIToolCard(item: item, liveState: "",
                       onRetry: onToolRetry)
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
                                Label(retryLabel,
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
                if let roleLabel = item.roleLabel,
                   !roleLabel.isEmpty {
                    AIRoleLabelView(label: roleLabel)
                }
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
// Nama usulan simpan jawaban: slug heading pertama, else
// jawaban-ai.md.
func aiAnswerFileName(_ text: String) -> String {
    for line in text.components(separatedBy: "\n") {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        guard trimmed.hasPrefix("#") else { continue }
        let title = trimmed.drop(while: { $0 == "#" || $0 == " " })
        let slug = title.lowercased()
            .components(separatedBy: CharacterSet.alphanumerics
                .inverted)
            .filter { !$0.isEmpty }
            .joined(separator: "-")
        if !slug.isEmpty {
            return String(slug.prefix(48)) + ".md"
        }
        break
    }
    return "jawaban-ai.md"
}

struct AIAssistantActionBar: View {
    let item: AIItem
    var onFeedback: (String?) -> Void
    var onReaction: (String?) -> Void
    var onRegenerate: (() -> Void)? = nil
    @State var copied = false
    @State var exportURL: URL? = nil
    @State var saveExportURL: URL? = nil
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
        .sheet(item: $saveExportURL) { url in
            AIExportPicker(url: url)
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
                    saveExportURL = aiTempExportURL(
                        name: aiAnswerFileName(item.text),
                        content: item.text)
                } label: {
                    Label("Simpan ke Files (.md)",
                          systemImage: "folder.badge.plus")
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
    var onRetry: (() -> Void)? = nil
    @State var showPreview = false
    @State var showShare = false
    @State var editingScript: SavedScript? = nil
    @State var runningScript: SavedScript? = nil
    @Environment(\.colorScheme) var colorScheme
    @Environment(\.accessibilityReduceMotion) var reduceMotion
    @State var expanded = false
    @State var copied = false
    @State var pulse = false

    // Perintah SELESAI jalan tapi exit nonzero: bukan
    // kegagalan transport. Chip amber peringatan, bukan X
    // merah. Merah hanya untuk transport/timeout/tool tidak
    // jalan (failureKind network/error); cancelled abu-abu.
    private var isExitNonzero: Bool {
        liveState.isEmpty && item.failureKind == "exit"
    }
    // Exit code asli tersimpan; kartu sesi lama (belum ada
    // field-nya) di-parse dari marker [exit N] di ujung
    // output yang memang sudah ada di sana.
    private var resolvedExitCode: Int? {
        if let code = item.exitCode { return code }
        guard isExitNonzero else { return nil }
        let tail = String(item.output.suffix(40))
        guard let open = tail.range(of: "[exit ",
                                    options: .backwards),
              let close = tail.range(
                of: "]", range: open.upperBound..<tail.endIndex)
        else { return nil }
        return Int(tail[open.upperBound..<close.lowerBound]
            .trimmingCharacters(in: .whitespaces))
    }
    private func elapsedText(_ seconds: Double) -> String {
        let total = max(0, Int(seconds))
        if total < 60 { return "\(total)s" }
        return String(format: "%d:%02d", total / 60, total % 60)
    }
    private func statusText(elapsed: Double?) -> String {
        if liveState == "waiting" { return "waiting" }
        if liveState == "running" {
            guard let elapsed else { return "running" }
            return "running · " + elapsedText(elapsed)
        }
        if item.state == "cancelled" { return "cancelled" }
        if isExitNonzero {
            var text = "selesai"
            if let code = resolvedExitCode {
                text += " · exit \(code)"
            }
            text += String(format: " · %.1fs", item.duration)
            if let n = item.retryCount, n > 0 {
                text += " · retry \(n)"
            }
            return text
        }
        if item.state == "failed" {
            let kind = item.failureKind == "network"
                ? "terputus" : "gagal"
            var text = String(format: "%@ · %.1fs", kind,
                              item.duration)
            if let n = item.retryCount, n > 0 {
                text += " · retry \(n)"
            }
            return text
        }
        if let n = item.retryCount, n > 0 {
            return String(format: "%.1fs · retry %d",
                          item.duration, n)
        }
        return String(format: "%.1fs", item.duration)
    }
    private var statusColor: Color {
        if liveState == "waiting" { return .yellow }
        if liveState == "running" { return .blue }
        if isExitNonzero {
            return Color(red: 0.98, green: 0.62, blue: 0.08)
        }
        if item.state == "done" { return .green }
        if item.state == "cancelled" { return .gray }
        return .red
    }
    // Chip status diekstrak dari header kartu (ekspresi
    // ViewBuilder kompleks + TimelineView durasi berjalan).
    // Animasi hanya di chip: titik + gear berdenyut halus,
    // opasitas teks ikut; Reduce Motion = statis.
    @ViewBuilder
    private var statusChip: some View {
        if liveState == "running", let started = item.startedAt {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                chipBody(elapsed: context.date
                    .timeIntervalSince1970 - started)
            }
        } else {
            chipBody(elapsed: nil)
        }
    }
    private func chipBody(elapsed: Double?) -> some View {
        let animating = liveState == "running" && !reduceMotion
        return HStack(spacing: 4) {
            if liveState == "running" {
                Circle()
                    .fill(statusColor)
                    .frame(width: 6, height: 6)
                    .opacity(animating && !pulse ? 0.3 : 1)
                    .scaleEffect(animating && pulse ? 1.25 : 1)
            }
            Image(systemName: statusIcon)
                .font(.caption2.weight(.bold))
                .rotationEffect(.degrees(
                    animating && pulse ? 40 : 0))
            Text(statusText(elapsed: elapsed))
                .font(.caption.monospacedDigit())
                .lineLimit(1)
                .opacity(animating && !pulse ? 0.6 : 1)
        }
        .foregroundStyle(statusColor)
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .background(Capsule().fill(statusColor.opacity(0.16)))
        .animation(animating
            ? .easeInOut(duration: 0.9)
                .repeatForever(autoreverses: true)
            : nil, value: pulse)
        .onAppear { if animating { pulse = true } }
        .onChange(of: liveState) { state in
            pulse = state == "running" && !reduceMotion
        }
        .accessibilityLabel(statusText(elapsed: elapsed))
    }
    private var toolName: String { item.tool ?? "run_script" }
    // Chip environment run_script (server/Local Native/
    // Safe/ROOT), diekstrak dari header kartu.
    @ViewBuilder
    private var environmentChip: some View {
        if toolName == "run_script",
           let environment = item.environment,
           !environment.isEmpty {
            let isRoot = environment.contains("ROOT")
            Text(environment)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(isRoot
                    ? Color.white
                    : Color.white.opacity(0.75))
                .lineLimit(1)
                .truncationMode(.middle)
                .padding(.horizontal, 7)
                .padding(.vertical, 2)
                .background(Capsule().fill(isRoot
                    ? Color.red
                    : Color.white.opacity(0.14)))
                .accessibilityLabel(
                    "Environment " + environment)
        }
    }
    private var title: String {
        switch toolName {
        case "web_search": return "Browser"
        case "web_fetch": return "Fetch URL"
        case "browser_action", "browser_open",
             "browser_list_tabs", "browser_close_tab",
             "browser_click", "browser_type",
             "browser_scroll", "browser_extract":
            return "Browser"
        case "browser_screenshot": return "Screenshot"
        case "browser_har_start", "browser_har_stop",
             "browser_har_export": return "HAR"
        case "browser_make_python_script":
            return "HAR ke Python/PHP"
        case "browser_make_php_script":
            return "HAR ke PHP"
        case "cpanel_action": return "cPanel"
        case "directadmin_action": return "DirectAdmin"
        case "plesk_action": return "Plesk"
        case "cloudflare_action": return "Cloudflare"
        case "save_file": return "Simpan file"
        case "save_script": return "Simpan script"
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
        case "browser_action", "browser_open",
             "browser_list_tabs", "browser_close_tab",
             "browser_click", "browser_type",
             "browser_scroll", "browser_extract",
             "browser_screenshot", "browser_har_start",
             "browser_har_stop", "browser_har_export",
             "browser_make_python_script",
             "browser_make_php_script",
             "cpanel_action", "directadmin_action",
             "plesk_action", "cloudflare_action": return "Aksi"
        case "save_file": return "File"
        case "save_script": return "Script"
        default: return "Script"
        }
    }
    private var statusIcon: String {
        if liveState == "waiting" { return "clock" }
        if liveState == "running" { return "gearshape" }
        if isExitNonzero { return "exclamationmark.triangle.fill" }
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
                    environmentChip
                    Spacer(minLength: 6)
                    statusChip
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
                if liveState.isEmpty,
                   item.state == "failed"
                    || item.state == "cancelled",
                   let onRetry {
                    Divider()
                        .frame(height: 16)
                        .overlay(Color.white.opacity(0.15))
                    Button(action: onRetry) {
                        HStack(spacing: 4) {
                            Image(systemName: "arrow.clockwise")
                            Text("Retry")
                        }
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Color.orange)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(
                        "Retry tool ini tanpa request model")
                }
                if liveState.isEmpty,
                   let scriptId = item.savedScriptId {
                    Divider()
                        .frame(height: 16)
                        .overlay(Color.white.opacity(0.15))
                    Button {
                        editingScript = loadSavedScripts()
                            .first { $0.id == scriptId }
                    } label: {
                        Text("Buka di Script")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(.white)
                    }
                    .buttonStyle(.plain)
                    Button {
                        // Run hanya membuka sheet Set & Run;
                        // tidak menjalankan diam-diam.
                        runningScript = loadSavedScripts()
                            .first { $0.id == scriptId }
                    } label: {
                        Text("Run")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(Color.green)
                    }
                    .buttonStyle(.plain)
                    .sheet(item: $editingScript) { script in
                        ScriptEditor(script: script) { saved in
                            var all = loadSavedScripts()
                            if let i = all.firstIndex(
                                where: { $0.id == saved.id }) {
                                all[i] = saved
                            } else {
                                all.append(saved)
                            }
                            persistSavedScripts(all)
                        }
                    }
                    .sheet(item: $runningScript) { script in
                        ScriptRunView(script: script)
                            .presentationDetents([.medium, .large])
                            .presentationDragIndicator(.visible)
                    }
                }
                if liveState.isEmpty, let saved = item.savedPath {
                    Divider()
                        .frame(height: 16)
                        .overlay(Color.white.opacity(0.15))
                    Button { showPreview = true } label: {
                        Text("Buka")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(.white)
                    }
                    .buttonStyle(.plain)
                    Button { showShare = true } label: {
                        Text("Bagikan")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(.white)
                    }
                    .buttonStyle(.plain)
                    .sheet(isPresented: $showPreview) {
                        AIFilePreview(
                            url: aiDocumentsURL()
                                .appendingPathComponent(saved))
                    }
                    .sheet(isPresented: $showShare) {
                        AIShareSheet(
                            url: aiDocumentsURL()
                                .appendingPathComponent(saved))
                    }
                }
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

// Sidebar riwayat gaya macOS (pengganti sheet Chat History
// lama): panel blur ramping, pencarian paling atas, grup
// Hari ini/Kemarin/Lebih lama, baris ikon chat + judul +
// model/waktu dengan titik biru dan sorotan biru muda untuk
// chat aktif, aksi sematkan/ganti nama/hapus (context menu
// + swipe), tombol Chat Baru biru besar di bawah, footer
// target aktif + gear Chat Settings. Memilih chat menutup
// sidebar (ditangani pemanggil).
struct AIHistorySidebar: View {
    let currentSessionId: String
    let onPick: (AISession) -> Void
    let onNewChat: () -> Void
    let targetName: String
    let onOpenSettings: () -> Void

    @ObservedObject var engine = AIChatEngine.shared
    @State var sessions: [AISession] = AIStore.sessions
    @State var query: String = ""
    @State var renameTarget: AISession? = nil
    @State var renameText: String = ""

    private func activityDate(_ session: AISession) -> Date {
        Date(timeIntervalSince1970:
            session.updatedAt ?? session.created)
    }

    private var visibleSessions: [AISession] {
        let needle = query.trimmingCharacters(
            in: .whitespacesAndNewlines).lowercased()
        let filtered = needle.isEmpty ? sessions
            : sessions.filter { session in
                session.title.lowercased().contains(needle)
                    || session.model.lowercased()
                        .contains(needle)
                    || session.serverName.lowercased()
                        .contains(needle)
                    || (aiLocalTargetName(session.localTarget)
                        ?? "").lowercased().contains(needle)
                    || (session.localTarget == "none"
                        && "tanpa target".contains(needle))
            }
        // Disematkan di atas dalam grupnya, lalu aktivitas
        // terakhir.
        return filtered.sorted { a, b in
            let pinA = a.pinned ?? false
            let pinB = b.pinned ?? false
            if pinA != pinB { return pinA }
            return activityDate(a) > activityDate(b)
        }
    }

    // Grup tanggal dari aktivitas terakhir; grup kosong
    // tidak ditampilkan.
    private var groups: [(String, [AISession])] {
        let calendar = Calendar.current
        var today: [AISession] = []
        var yesterday: [AISession] = []
        var older: [AISession] = []
        for session in visibleSessions {
            let date = activityDate(session)
            if calendar.isDateInToday(date) {
                today.append(session)
            } else if calendar.isDateInYesterday(date) {
                yesterday.append(session)
            } else {
                older.append(session)
            }
        }
        return [("Hari ini", today), ("Kemarin", yesterday),
                ("Lebih lama", older)]
            .filter { !$0.1.isEmpty }
    }

    private func timeText(_ session: AISession) -> String {
        let date = activityDate(session)
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "id_ID")
        if Calendar.current.isDateInToday(date)
            || Calendar.current.isDateInYesterday(date) {
            formatter.dateFormat = "HH:mm"
        } else if Calendar.current.component(.year, from: date)
            == Calendar.current.component(.year, from: Date()) {
            formatter.dateFormat = "d MMM"
        } else {
            formatter.dateFormat = "d MMM yyyy"
        }
        return formatter.string(from: date)
    }

    private func subtitleText(_ session: AISession) -> String {
        let model = session.model.isEmpty
            ? "Model belum dipilih" : session.model
        return model + " · " + timeText(session)
    }

    private func reload() {
        sessions = AIStore.sessions
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            searchField
            sessionList
            newChatButton
            sidebarFooter
        }
        .padding(.horizontal, 12)
        .padding(.top, 14)
        .padding(.bottom, 10)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(.ultraThinMaterial)
        .overlay(alignment: .trailing) {
            Rectangle()
                .fill(Color.primary.opacity(0.10))
                .frame(width: 1)
        }
        .shadow(color: Color.black.opacity(0.18),
                radius: 18, x: 6, y: 0)
        .onAppear { reload() }
        .alert("Ganti Nama Chat", isPresented: Binding(
            get: { renameTarget != nil },
            set: { if !$0 { renameTarget = nil } })) {
            TextField("Nama chat", text: $renameText)
            Button("Batal", role: .cancel) {
                renameTarget = nil
            }
            Button("Simpan") {
                if let target = renameTarget {
                    engine.renameSession(id: target.id,
                                         title: renameText)
                    reload()
                }
                renameTarget = nil
            }
        }
    }

    private var newChatButton: some View {
        Button(action: onNewChat) {
            HStack(spacing: 8) {
                Image(systemName: "plus")
                    .font(.subheadline.weight(.semibold))
                Text("Chat Baru")
                    .font(.subheadline.weight(.semibold))
            }
            .foregroundStyle(Color.white)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 13)
            .background(RoundedRectangle(cornerRadius: 14)
                .fill(MJRAccent.blue))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Mulai chat baru")
    }

    // Footer bukan profil palsu: target yang sedang aktif
    // dan gear yang benar-benar membuka Chat Settings.
    private var sidebarFooter: some View {
        VStack(spacing: 10) {
            Divider()
            HStack(spacing: 9) {
                ZStack {
                    Circle()
                        .fill(MJRAccent.blue.opacity(0.14))
                        .frame(width: 34, height: 34)
                    Image(systemName: "server.rack")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(MJRAccent.blue)
                }
                VStack(alignment: .leading, spacing: 1) {
                    Text("Target aktif")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Text(targetName)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color.primary)
                        .lineLimit(1)
                }
                Spacer(minLength: 4)
                Button(action: onOpenSettings) {
                    Image(systemName: "gearshape")
                        .font(.body)
                        .foregroundStyle(.secondary)
                        .frame(width: 34, height: 34)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Buka Chat Settings")
            }
        }
    }

    private var searchField: some View {
        HStack(spacing: 7) {
            Image(systemName: "magnifyingglass")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            TextField("Cari chat", text: $query)
                .textFieldStyle(.plain)
                .autocorrectionDisabled()
            if !query.isEmpty {
                Button { query = "" } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Hapus pencarian")
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(RoundedRectangle(cornerRadius: 12)
            .fill(Color.primary.opacity(0.07)))
    }

    @ViewBuilder
    private var sessionList: some View {
        if groups.isEmpty {
            VStack(spacing: 6) {
                Image(systemName: query.isEmpty
                    ? "sidebar.left" : "magnifyingglass")
                    .font(.title3)
                    .foregroundStyle(.secondary)
                Text(query.isEmpty
                    ? "Belum ada chat tersimpan. Chat yang "
                        + "kamu mulai akan muncul di sini."
                    : "Tidak ada chat yang cocok dengan "
                        + "pencarian.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
            .padding(.top, 28)
            Spacer(minLength: 0)
        } else {
            List {
                ForEach(groups, id: \.0) { group in
                    groupSection(title: group.0,
                                 sessions: group.1)
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .scrollDismissesKeyboard(.interactively)
        }
    }

    private func groupSection(title: String,
                              sessions: [AISession])
        -> some View {
        Section {
            ForEach(sessions) { session in
                sessionRow(session)
                    .listRowInsets(EdgeInsets(
                        top: 2, leading: 0, bottom: 2,
                        trailing: 0))
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            }
        } header: {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(Color.primary.opacity(0.78))
                .textCase(nil)
                .padding(.top, 6)
        }
    }

    private func sessionRow(_ session: AISession) -> some View {
        let selected = session.id == currentSessionId
        let pinned = session.pinned ?? false
        return Button { onPick(session) } label: {
            HStack(alignment: .center, spacing: 9) {
                ZStack {
                    Circle()
                        .fill(selected
                            ? Color.white.opacity(0.72)
                            : Color.primary.opacity(0.07))
                        .frame(width: 34, height: 34)
                    Image(systemName: "bubble.left")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(selected
                            ? MJRAccent.blue : Color.secondary)
                }
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 4) {
                        Text(session.title)
                            .font(.subheadline.weight(
                                selected ? .semibold : .regular))
                            .foregroundStyle(Color.primary)
                            .lineLimit(1)
                        if pinned {
                            Image(systemName: "pin.fill")
                                .font(.system(size: 8))
                                .foregroundStyle(Color.secondary
                                    .opacity(0.72))
                        }
                    }
                    Text(subtitleText(session))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                Spacer(minLength: 4)
                if selected {
                    Circle()
                        .fill(MJRAccent.blue)
                        .frame(width: 8, height: 8)
                }
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 8)
            .background(RoundedRectangle(cornerRadius: 14)
                .fill(selected
                    ? MJRAccent.blue.opacity(0.15)
                    : Color.clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(
            "\(session.title), \(subtitleText(session))"
                + (selected ? ", chat aktif" : "")
                + (pinned ? ", disematkan" : ""))
        .contextMenu {
            Button {
                engine.setSessionPinned(id: session.id,
                                        pinned: !pinned)
                reload()
            } label: {
                Label(pinned ? "Lepas Sematan" : "Sematkan",
                      systemImage: pinned ? "pin.slash" : "pin")
            }
            Button {
                renameText = session.title
                renameTarget = session
            } label: {
                Label("Ganti Nama", systemImage: "pencil")
            }
            Button(role: .destructive) {
                engine.deleteSession(id: session.id)
                reload()
            } label: {
                Label("Hapus Chat", systemImage: "trash")
            }
            .disabled(selected && engine.isRunning)
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            Button(role: .destructive) {
                engine.deleteSession(id: session.id)
                reload()
            } label: {
                Label("Hapus", systemImage: "trash")
            }
            .disabled(selected && engine.isRunning)
            Button {
                engine.setSessionPinned(id: session.id,
                                        pinned: !pinned)
                reload()
            } label: {
                Label(pinned ? "Lepas" : "Sematkan",
                      systemImage: pinned ? "pin.slash" : "pin")
            }
            .tint(MJRAccent.blue)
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
    var historyJSON: [String] = []
    var systemChars: Int = 0
    var usage: AITokenUsage = AITokenUsage()
    var onMultiAgentChange: (AIMultiAgentConfig) -> Void = { _ in }
    @State var multi: AIMultiAgentConfig

    init(historyJSON: [String] = [], systemChars: Int = 0,
         multiAgent: AIMultiAgentConfig = AIMultiAgentConfig(),
         usage: AITokenUsage = AITokenUsage(),
         onMultiAgentChange: @escaping (AIMultiAgentConfig)
            -> Void = { _ in }) {
        self.historyJSON = historyJSON
        self.systemChars = systemChars
        self.usage = usage
        self.onMultiAgentChange = onMultiAgentChange
        _multi = State(initialValue: multiAgent)
    }
    // Hidup mengikuti picker di layar ini, bukan nilai statis
    // saat sheet dibuka.
    private var nextRequestChars: Int {
        aiNextRequestChars(
            historyJSON: historyJSON, systemChars: systemChars,
            toolLimit: toolOutputLimit,
            historyLimit: historyLimit)
    }
    @State var approvalMode: String = AIStore.approvalMode
    @State var alwaysAllowed: [String] = AIStore.alwaysAllowedTools
    @State var toolOutputLimit: Int = AIStore.toolOutputLimit
    @State var frugalCommands: Bool = AIStore.frugalCommands
    @State var historyLimit: Int = AIStore.historyLimit
    @State var toolStepLimit: Int = AIStore.toolStepLimit

    var body: some View {
        NavigationStack {
            Form {
                multiAgentSection
                multiRoleSection(
                    title: "Perencana", icon: "list.bullet.clipboard",
                    accent: MJRAccent.indigo, role: $multi.planner,
                    canDisable: true, isExecutor: false)
                multiRoleSection(
                    title: "Eksekutor", icon: "hammer",
                    accent: MJRAccent.purple, role: $multi.executor,
                    canDisable: false, isExecutor: true)
                multiRoleSection(
                    title: "Reviewer", icon: "checkmark.shield",
                    accent: MJRAccent.green, role: $multi.reviewer,
                    canDisable: true, isExecutor: false)
                if !usage.byRole.isEmpty {
                    Section(header: MJRSectionHeader(title: "Usage per peran (chat ini)", systemName: "gauge", accent: MJRAccent.purple)) {
                        ForEach(usage.byRole) { entry in
                            aiRoleUsageRow(entry)
                        }
                        Text("Hanya angka usage resmi server per "
                            + "request peran. Request tanpa usage "
                            + "server ditandai tidak dilaporkan, "
                            + "tokennya tidak ditebak.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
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
                           + "web_fetch, browser_*, cpanel_action, "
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
                Section(header: MJRSectionHeader(title: "Hemat Token", systemName: "gauge", accent: MJRAccent.purple)) {
                    Picker("Batas output tool ke model",
                           selection: $toolOutputLimit) {
                        Text("2.000").tag(2000)
                        Text("4.000").tag(4000)
                        Text("12.000").tag(12000)
                        Text("30.000").tag(30000)
                    }
                    .pickerStyle(.segmented)
                    .onChange(of: toolOutputLimit) { value in
                        AIStore.toolOutputLimit = value
                    }
                    Text("Karakter per hasil tool yang dikirim ke "
                        + "model (run_script, web_fetch, panel, "
                        + "browser). Kartu di layar tetap output "
                        + "utuh; yang dikirim dipotong awal+akhir "
                        + "dengan penanda, model bisa minta "
                        + "potongan spesifik. Default hemat 4.000 "
                        + "berlaku juga bila belum pernah diatur.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    Toggle("Perintah hemat output",
                           isOn: $frugalCommands)
                        .onChange(of: frugalCommands) { value in
                            AIStore.frugalCommands = value
                        }
                    Text("System prompt menyuruh model selalu "
                        + "membatasi output perintah: head/tail/"
                        + "grep -n/wc -l/sed rentang, cek ukuran "
                        + "dulu, hindari cat file besar dan "
                        + "journalctl tanpa -n.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    Picker("History terkirim ke model",
                           selection: $historyLimit) {
                        Text("10 pesan").tag(10)
                        Text("20 pesan").tag(20)
                        Text("40 pesan").tag(40)
                        Text("Semua").tag(0)
                    }
                    .pickerStyle(.segmented)
                    .onChange(of: historyLimit) { value in
                        AIStore.historyLimit = value
                    }
                    Text("Pesan lebih lama tidak dikirim; "
                        + "diganti ringkasan mekanis lokal "
                        + "(perkiraan, dibuat di HP tanpa memanggil "
                        + "model) berisi tool yang sudah dijalankan "
                        + "+ hasil akhirnya pendek, supaya model "
                        + "tidak mengulang tool. Output tool lama "
                        + "yang masih terkirim dipotong maks 1.000 "
                        + "karakter kecuali tool terakhir. Default "
                        + "20 pesan.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    Picker("Batas Langkah Tool",
                           selection: $toolStepLimit) {
                        Text("Tanpa batas").tag(0)
                        Text("25 langkah").tag(25)
                        Text("50 langkah").tag(50)
                        Text("100 langkah").tag(100)
                    }
                    .onChange(of: toolStepLimit) { value in
                        AIStore.toolStepLimit = value
                    }
                    Text(toolStepLimit == 0
                        ? "Default Tanpa batas: loop tool jalan "
                            + "sampai jawaban akhir (Multi Agent: "
                            + "sampai Reviewer LOLOS) atau kamu "
                            + "menekan Stop. Checkpoint tersimpan "
                            + "tiap langkah; tool identik yang "
                            + "diulang tanpa perubahan dikirimi "
                            + "catatan anti-loop, bukan dihentikan "
                            + "paksa. Berlaku chat satu model + "
                            + "Eksekutor Multi Agent, request "
                            + "berikutnya tanpa restart."
                        : "Loop berhenti dengan banner sesudah "
                            + "\(toolStepLimit) langkah tool; "
                            + "hasil tool tersimpan dan Lanjutkan "
                            + "meneruskan dari langkah terakhir. "
                            + "Multi Agent maks 2 putaran review "
                            + "di mode finite ini. Berlaku chat "
                            + "satu model + Eksekutor, request "
                            + "berikutnya tanpa restart.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    if nextRequestChars > 0 {
                        Text("Perkiraan request berikutnya: ±"
                            + "\(aiGroupedNumber(nextRequestChars)) "
                            + "karakter · ±"
                            + "\(aiGroupedNumber((nextRequestChars + 3) / 4)) "
                            + "token. Ini perkiraan lokal kasar "
                            + "(karakter/4); usage resmi tetap "
                            + "hanya angka dari server.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    Text("Semua berlaku request berikutnya tanpa "
                        + "restart. Chat baru untuk topik baru "
                        + "tetap cara paling hemat; tombol Chat "
                        + "Baru ada di header dan banner chat "
                        + "panjang.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                AgentDesktopSettingsSection()
                Section(header: MJRSectionHeader(title: "Background", systemName: "speaker.wave.2", accent: MJRAccent.blue)) {
                    BackgroundKeepAliveToggleView()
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
            .onChange(of: multi) { value in
                onMultiAgentChange(value)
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

// Baris rincian usage satu peran (dipakai Chat Settings +
// sheet Token Usage).
@ViewBuilder
func aiRoleUsageRow(_ entry: AIRoleUsage) -> some View {
    HStack(spacing: 10) {
        MJRPlainIcon(
            systemName: entry.role == "Perencana"
                ? "list.bullet.clipboard"
                : entry.role == "Reviewer"
                    ? "checkmark.shield" : "hammer",
            accent: MJRAccent.purple, size: 20)
        VStack(alignment: .leading, spacing: 1) {
            Text(entry.role + " · " + entry.provider)
                .font(.subheadline)
            Text(entry.model)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.middle)
        }
        Spacer(minLength: 0)
        VStack(alignment: .trailing, spacing: 1) {
            Text(aiFullNumber(entry.total) + " token")
                .font(.subheadline)
                .monospacedDigit()
            Text("\(entry.requests) request"
                + (entry.unreported > 0
                    ? " · \(entry.unreported) tidak dilaporkan"
                    : ""))
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}

extension AIChatSettingsView {
    @ViewBuilder
    var multiAgentSection: some View {
        Section(header: MJRSectionHeader(
            title: "Multi Agent", systemName: "person.3",
            accent: MJRAccent.purple)) {
            Toggle("Multi Agent untuk chat ini", isOn: $multi.enabled)
            Text(multi.enabled
                ? "Per pesan: Perencana menyusun rencana tanpa "
                    + "tool, Eksekutor menjalankan tool, Reviewer "
                    + "memeriksa hasil "
                    + (toolStepLimit == 0
                        ? "(putaran perbaikan lanjut sampai "
                            + "LOLOS atau kamu Stop, tanpa "
                            + "batas 2 putaran). "
                        : "(maks 2 putaran perbaikan di mode "
                            + "finite). ")
                    + "Tiap peran bisa beda provider/model/API. "
                    + "Tombol orang ungu di header chat = aktif, "
                    + "abu = nonaktif. Berlaku pesan/loop "
                    + "berikutnya; checkpoint yang terputus "
                    + "diselesaikan dengan peran terakhirnya, "
                    + "tool selesai tidak diulang. Chat baru "
                    + "mengikuti pengaturan terakhir ini."
                : "OFF = satu model persis seperti biasa. ON = "
                    + "Perencana (tanpa tool) → Eksekutor (tool) "
                    + "→ Reviewer (tanpa tool), tiap peran bisa "
                    + "beda provider/model/API dari provider "
                    + "tersimpan. Nyalakan juga lewat tombol "
                    + "orang lingkaran di header chat (ungu = "
                    + "aktif, abu = nonaktif). Pengaturan ini "
                    + "khusus chat ini; chat baru mengikuti "
                    + "pengaturan terakhir.")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    func multiRoleSection(title: String, icon: String,
                          accent: Color,
                          role: Binding<AIRoleConfig>,
                          canDisable: Bool,
                          isExecutor: Bool) -> some View {
        let resolved = AIStore.providerConfig(
            for: role.wrappedValue)
        Section(header: MJRSectionHeader(
            title: title, systemName: icon, accent: accent)) {
            if canDisable {
                Toggle("\(title) aktif", isOn: role.enabled)
            } else {
                HStack(spacing: 10) {
                    MJRPlainIcon(systemName: "lock.fill",
                                 accent: accent, size: 18)
                    Text("Eksekutor wajib aktif (yang menjalankan "
                        + "tool dan memberi jawaban utama).")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            if !canDisable || role.wrappedValue.enabled {
                Picker("Provider \(title)",
                       selection: role.provider) {
                    Text("Ikut chat saat ini").tag("")
                    ForEach(AIStore.providers) { preset in
                        Text(preset.name).tag(preset.id)
                    }
                }
                .onChange(of: role.wrappedValue.provider) { id in
                    // Ganti provider peran: model mulai dari
                    // model tersimpan provider itu.
                    role.wrappedValue.model = id.isEmpty
                        ? "" : AIStore.model(for: id)
                }
                if role.wrappedValue.provider.isEmpty {
                    Text("Mengikuti chat saat ini: "
                        + "\(AIStore.preset.name) · "
                        + "\(AIStore.model). Ganti provider di "
                        + "atas untuk memakai API/model lain "
                        + "khusus peran ini.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                } else {
                    let providerId = role.wrappedValue.provider
                    let savedModels = AIStore.models(
                        for: providerId)
                    let currentModel = role.wrappedValue.model
                        .isEmpty
                        ? AIStore.model(for: providerId)
                        : role.wrappedValue.model
                    let modelOptions = savedModels.contains(
                        currentModel) || currentModel.isEmpty
                        ? savedModels
                        : [currentModel] + savedModels
                    if !modelOptions.isEmpty {
                        Picker("Model \(title)",
                               selection: Binding(
                                get: { currentModel },
                                set: { role.wrappedValue.model = $0 })) {
                            ForEach(modelOptions, id: \.self) { name in
                                Text(name).tag(name)
                            }
                        }
                    }
                    TextField("Atau ketik model \(title)",
                              text: role.model)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .font(.footnote.monospaced())
                    if AIStore.apiKey(for: providerId)
                        .trimmingCharacters(in: .whitespaces)
                        .isEmpty {
                        Label("API Key \(AIStore.preset(for: providerId).name) belum diisi. Isi di Model Settings dengan provider itu dipilih; peran ini gagal sampai key-nya ada. Key tidak ditampilkan di sini.",
                              systemImage: "key")
                            .font(.footnote)
                            .foregroundStyle(Color.orange)
                    }
                }
                if isExecutor,
                   let warning = aiToolCallingWarning(
                    providerId: resolved.providerId,
                    model: resolved.model) {
                    Label(warning,
                          systemImage: "exclamationmark.triangle")
                        .font(.footnote)
                        .foregroundStyle(Color.orange)
                }
                if !isExecutor {
                    Text(title == "Perencana"
                        ? "Satu request tanpa tool sama sekali; "
                            + "rencana bernomor tampil sebagai "
                            + "segmen berlabel. Model teks biasa "
                            + "boleh."
                        : "Satu request tanpa tool; baris "
                            + "pertama LOLOS atau PERLU "
                            + "PERBAIKAN. Perlu perbaikan kembali "
                            + "ke Eksekutor "
                            + (toolStepLimit == 0
                                ? "sampai LOLOS/Stop (Tanpa "
                                    + "batas). "
                                : "maks 2 putaran review "
                                    + "(finite). ")
                            + "Model teks biasa boleh.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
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
                if !usage.byRole.isEmpty {
                    Section(header: MJRSectionHeader(title: "Per peran Multi Agent (chat ini)", systemName: "person.3", accent: MJRAccent.purple)) {
                        ForEach(usage.byRole) { entry in
                            aiRoleUsageRow(entry)
                        }
                    }
                }
                if !all.byRole.isEmpty {
                    Section(header: MJRSectionHeader(title: "Per peran Multi Agent (semua chat)", systemName: "person.3.fill", accent: MJRAccent.indigo)) {
                        ForEach(all.byRole) { entry in
                            aiRoleUsageRow(entry)
                        }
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
