import SwiftUI
import Foundation

// MARK: - Shim AIStore untuk target macOS native
//
// Di iOS, AIStore + AIProviderPreset tinggal di AIChatViews.swift
// (UI iOS, tidak ikut target Mac), sedangkan AIProviders.swift
// (engine bersama) membaca AIStore.provider / .preset.name /
// .baseURL / .model / .apiKey. Shim ini menyediakan persis
// anggota itu + setter untuk Settings UI Mac, dengan kunci
// UserDefaults/Keychain dan default preset yang SAMA seperti
// iOS (AIChatViews.swift baris 436-560 + apiKey), supaya
// pengaturan yang sudah tersimpan terbawa apa adanya:
// - ai_provider
// - ai_base_url / ai_base_url_<id>   (arxpays = kunci legacy)
// - ai_model / ai_model_<id>         (arxpays = kunci legacy)
// - Keychain ai_api_key / ai_api_key_<id>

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

    static func baseURL(for id: String) -> String {
        defaults.string(forKey: scoped("base_url", for: id))
            ?? preset(for: id).defaultBase
    }
    static func model(for id: String) -> String {
        defaults.string(forKey: scoped("model", for: id))
            ?? preset(for: id).defaultModel
    }
    static func apiKey(for id: String) -> String {
        let key = id == "arxpays" ? "ai_api_key" : "ai_api_key_\(id)"
        guard let data = Keychain.read(key) else { return "" }
        return String(data: data, encoding: .utf8) ?? ""
    }

    static var baseURL: String {
        get { baseURL(for: provider) }
        set { defaults.set(newValue, forKey: scoped("base_url")) }
    }
    static var model: String {
        get { model(for: provider) }
        set { defaults.set(newValue, forKey: scoped("model")) }
    }
    // Persetujuan tool AI: kunci + default sama persis iOS
    // (AIChatViews AIStore). approvalMode "ask" (default,
    // tanya tiap tool) | "auto" (semua tool jalan tanpa
    // tanya). alwaysAllowedTools = tool yang dipilih
    // "Selalu izinkan tool ini"; dicabut di Settings.
    static var approvalMode: String {
        get { defaults.string(forKey: "ai_approval_mode") ?? "ask" }
        set { defaults.set(newValue, forKey: "ai_approval_mode") }
    }
    static var alwaysAllowedTools: [String] {
        get {
            defaults.stringArray(
                forKey: "ai_always_allowed_tools") ?? []
        }
        set {
            defaults.set(newValue,
                         forKey: "ai_always_allowed_tools")
        }
    }
    // Batas langkah tool per loop: 0 = tanpa batas
    // (default iOS), atau 25/50/100.
    static var toolStepLimit: Int {
        get {
            guard defaults.object(
                forKey: "ai_tool_step_limit") != nil
            else { return 0 }
            let v = defaults.integer(
                forKey: "ai_tool_step_limit")
            return [0, 25, 50, 100].contains(v) ? v : 0
        }
        set { defaults.set(newValue, forKey: "ai_tool_step_limit") }
    }
    // Pilihan target terakhir untuk chat baru, kunci +
    // nilai sama iOS: "none" | "native" | "server" |
    // "agent:<deviceId>"; Mac menambah "local-mac"
    // (Local Mac, lihat MacAITargets). Kosong = belum
    // pernah memilih.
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
    // Cap salinan output tool ke model (head+tail),
    // kunci + pilihan + default sama iOS: kartu di layar
    // tetap utuh (cap tampilan 512.000, MacOutputCap).
    static var toolOutputLimit: Int {
        get {
            let v = defaults.integer(
                forKey: "ai_tool_output_limit")
            return [2000, 4000, 12000, 30000].contains(v)
                ? v : 4000
        }
        set {
            defaults.set(newValue,
                         forKey: "ai_tool_output_limit")
        }
    }

    // Multi Agent: konfigurasi request satu peran.
    // provider kosong = ikut provider+model chat saat
    // ini; model kosong = model tersimpan provider
    // peran itu. Tanpa mengubah provider aktif chat
    // (sama seperti AIStore.providerConfig iOS).
    static func providerConfig(for role: MacAIRoleConfig)
        -> AIProviderConfig {
        if role.provider.isEmpty {
            return AIProviderConfig(
                providerId: provider,
                providerName: preset.name,
                baseURL: baseURL, model: model,
                apiKey: apiKey)
        }
        let p = preset(for: role.provider)
        return AIProviderConfig(
            providerId: p.id, providerName: p.name,
            baseURL: baseURL(for: p.id),
            model: role.model.isEmpty ? model(for: p.id)
                : role.model,
            apiKey: apiKey(for: p.id))
    }
    // Template Multi Agent terakhir yang diatur user
    // (Settings / toggle per chat): chat baru mengikuti
    // ini (enable default + peran + batas putaran).
    // Kunci sama dengan iOS; nil = belum pernah diatur
    // = OFF, peran ikut chat saat ini.
    static var multiAgentTemplate: MacAIMultiConfig? {
        get {
            guard let data = defaults.data(
                    forKey: "ai_multi_agent_template_v1"),
                  let decoded = try? JSONDecoder().decode(
                    MacAIMultiConfig.self, from: data)
            else { return nil }
            return decoded
        }
        set {
            if let newValue,
               let data = try? JSONEncoder()
                    .encode(newValue) {
                defaults.set(
                    data,
                    forKey: "ai_multi_agent_template_v1")
            } else if newValue == nil {
                defaults.removeObject(
                    forKey: "ai_multi_agent_template_v1")
            }
        }
    }

    static var apiKey: String {
        get { apiKey(for: provider) }
        set {
            let key = provider == "arxpays"
                ? "ai_api_key" : "ai_api_key_\(provider)"
            Keychain.write(key, Data(newValue.utf8))
        }
    }
}

// MARK: - Navigasi bersama

enum MacSection: String, CaseIterable, Identifiable {
    case metrics, terminal, sftp, container, aiChat, browser,
         script, forward, settings

    var id: String { rawValue }
    var title: String {
        switch self {
        case .metrics: return "Metrics"
        case .terminal: return "Terminal"
        case .sftp: return "SFTP"
        case .container: return "Container"
        case .aiChat: return "AI Chat"
        case .browser: return "Browser"
        case .script: return "Script"
        case .forward: return "Forward"
        case .settings: return "Settings"
        }
    }
    var systemImage: String {
        switch self {
        case .metrics: return "gauge.with.dots.needle.33percent"
        case .terminal: return "terminal"
        case .sftp: return "folder"
        case .container: return "shippingbox"
        case .aiChat: return "sparkles"
        case .browser: return "globe"
        case .script: return "scroll"
        case .forward: return "arrow.left.arrow.right"
        case .settings: return "gearshape"
        }
    }
}

// State jendela yang dibagi App (menu/keyboard shortcut),
// sidebar, kolom server, dan detail.
@MainActor
final class MacAppState: ObservableObject {
    @Published var section: MacSection = .metrics
    @Published var selectedProfileId: String?
    @Published var searchText: String = ""
    // Naik tiap Cmd-R / tombol Refresh; view detail yang peduli
    // mengamati perubahan ini lewat onChange.
    @Published var refreshToken: Int = 0
    @Published var showNewServer: Bool = false
    @Published var editingProfile: HostProfile?

    func refresh() { refreshToken += 1 }
}

// MARK: - Helper kecil

enum MacFormat {
    static func bytes(_ value: Double) -> String {
        let units = ["B", "KB", "MB", "GB", "TB"]
        var v = value
        var i = 0
        while v >= 1024 && i < units.count - 1 {
            v /= 1024
            i += 1
        }
        return i == 0
            ? String(format: "%.0f %@", v, units[i])
            : String(format: "%.1f %@", v, units[i])
    }
    static func bytes(_ value: Int64) -> String {
        bytes(Double(value))
    }
    static func rate(_ bytesPerSecond: Double) -> String {
        bytes(bytesPerSecond) + "/s"
    }
    static func uptime(_ seconds: Double) -> String {
        let s = Int(seconds)
        let d = s / 86400
        let h = (s % 86400) / 3600
        let m = (s % 3600) / 60
        if d > 0 { return "\(d)h \(h)j \(m)m" }
        if h > 0 { return "\(h)j \(m)m" }
        return "\(m)m"
    }
}

// Folder Application Support khusus UI Mac (script tersimpan,
// riwayat AI chat). Dibuat saat pertama dibutuhkan.
enum MacSupportDir {
    static func url() throws -> URL {
        let base = try FileManager.default.url(
            for: .applicationSupportDirectory, in: .userDomainMask,
            appropriateFor: nil, create: true)
        let folder = base.appendingPathComponent(
            "MJRFilesMac", isDirectory: true)
        try FileManager.default.createDirectory(
            at: folder, withIntermediateDirectories: true)
        return folder
    }
    static func file(_ name: String) -> URL? {
        try? url().appendingPathComponent(name)
    }
}

struct MacStatusDot: View {
    var color: Color
    var body: some View {
        Circle()
            .fill(color)
            .frame(width: 8, height: 8)
    }
}

struct MacEmptyState: View {
    var systemImage: String
    var title: String
    var message: String
    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: systemImage)
                .font(.system(size: 36, weight: .light))
                .foregroundStyle(.secondary)
            Text(title)
                .font(.title3.weight(.semibold))
            Text(message)
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 420)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(24)
    }
}

// Kotak error jujur: pesan asli, bukan angka/keadaan palsu.
struct MacErrorBox: View {
    var message: String
    var retry: (() -> Void)?
    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
            VStack(alignment: .leading, spacing: 6) {
                Text(message)
                    .font(.callout)
                    .textSelection(.enabled)
                if let retry {
                    Button("Coba Lagi", action: retry)
                }
            }
            Spacer()
        }
        .padding(12)
        .background(Color.orange.opacity(0.12),
                    in: RoundedRectangle(cornerRadius: 10))
    }
}

// Salinan persis AIChatViews iOS: dibutuhkan AIProviders bersama,
// file iOS-nya tidak ikut target Mac.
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
