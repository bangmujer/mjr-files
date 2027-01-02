import SwiftUI
import Foundation

// MARK: - Multi Agent Mac (Perencana -> Eksekutor -> Reviewer)
//
// Port semantik Multi Agent iOS (AIChatViews.swift:
// AIMultiAgentConfig/AIRoleConfig, runMultiLoop,
// callRoleText, checkpoint multiRole/reviewRound) ke chat
// Mac satu-sesi. Per pesan user bila toggle per chat ON
// dan Plan mode OFF:
// - Perencana (bila aktif): SATU request TANPA tool sama
//   sekali (tools: nil, field tools tidak dikirim),
//   rencana bernomor tampil sebagai segmen berlabel dan
//   TIDAK masuk history API; diteruskan ke Eksekutor
//   sebagai konteks ephemeral + tersimpan di checkpoint.
// - Eksekutor (wajib aktif): loop tool Mac yang sudah ada
//   (runExecutorLoop di MacAIChat.swift) dengan
//   provider/model perannya; persetujuan tool, Plan,
//   Stop, dan checkpoint tool persis jalur satu model.
//   Hanya Eksekutor yang bisa menjalankan tool.
// - Reviewer (bila aktif): SATU request tanpa tool atas
//   rencana + jawaban akhir Eksekutor + output tool
//   terakhir. Baris pertama LOLOS = selesai; PERLU
//   PERBAIKAN = kembali ke Eksekutor dengan catatannya,
//   berputar sampai LOLOS atau batas putaran review
//   (maxRounds; 0 = tanpa batas, hanya LOLOS/Stop/error
//   yang menghentikan, sama seperti mode Tanpa batas
//   iOS). Jawaban akhir Eksekutor tetap jawaban utama.
// Checkpoint Multi (MacMultiCheckpoint, persisten di
// ai-history.json) mencatat peran+putaran+rencana/
// catatan/ringkasan: app mati/Stop/error di tengah ->
// banner Lanjutkan melanjutkan PERAN ITU saja, tool yang
// sudah selesai tidak diulang (checkpoint tool Eksekutor
// tetap MacToolCheckpoint lama, kini distempel
// multiRole/reviewRound). Toggle OFF = jalur satu model
// persis seperti sebelum file ini ada.
// Usage: dicatat SEKALI per respons provider (total +
// rincian per peran dari angka yang sama, tidak dobel);
// request gagal = satu catatan "tidak dilaporkan",
// token tidak ditebak. Konfigurasi peran dibaca segar
// tiap fase, jadi ganti model peran di Settings lalu
// Lanjutkan memakai model baru tanpa kehilangan
// checkpoint.

// Satu peran Multi Agent. provider kosong = ikut
// provider+model chat saat ini (default semua peran);
// provider terisi = provider tersimpan itu dengan
// model-nya sendiri (model kosong = model tersimpan
// provider tersebut). Key tetap per provider di
// Keychain, tidak pernah ditampilkan. Bentuk Codable
// sama dengan AIRoleConfig iOS.
struct MacAIRoleConfig: Codable, Equatable {
    var provider: String = ""
    var model: String = ""
    var enabled: Bool = true

    enum CodingKeys: String, CodingKey {
        case provider, model, enabled
    }
}

extension MacAIRoleConfig {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        provider = try c.decodeIfPresent(
            String.self, forKey: .provider) ?? ""
        model = try c.decodeIfPresent(
            String.self, forKey: .model) ?? ""
        enabled = try c.decodeIfPresent(
            Bool.self, forKey: .enabled) ?? true
    }
}

// Konfigurasi Multi Agent per chat. Eksekutor wajib
// aktif (enabled-nya dipaksa true saat disimpan).
// maxRounds = batas putaran review (default 2, sama
// dengan mode finite iOS); 0 = tanpa batas. Field
// enabled/planner/executor/reviewer sama dengan
// AIMultiAgentConfig iOS supaya template tersimpan
// (ai_multi_agent_template_v1) terbaca dua arah;
// maxRounds ekstra diabaikan decoder iOS.
struct MacAIMultiConfig: Codable, Equatable {
    var enabled: Bool = false
    var planner = MacAIRoleConfig()
    var executor = MacAIRoleConfig()
    var reviewer = MacAIRoleConfig()
    var maxRounds: Int = 2

    enum CodingKeys: String, CodingKey {
        case enabled, planner, executor, reviewer, maxRounds
    }

    // Batas efektif: nilai tak dikenal -> default 2.
    var reviewCap: Int {
        [0, 1, 2, 3, 5].contains(maxRounds) ? maxRounds : 2
    }
}

extension MacAIMultiConfig {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        enabled = try c.decodeIfPresent(
            Bool.self, forKey: .enabled) ?? false
        planner = try c.decodeIfPresent(
            MacAIRoleConfig.self, forKey: .planner)
            ?? MacAIRoleConfig()
        executor = try c.decodeIfPresent(
            MacAIRoleConfig.self, forKey: .executor)
            ?? MacAIRoleConfig()
        reviewer = try c.decodeIfPresent(
            MacAIRoleConfig.self, forKey: .reviewer)
            ?? MacAIRoleConfig()
        maxRounds = try c.decodeIfPresent(
            Int.self, forKey: .maxRounds) ?? 2
    }
}

// Checkpoint Multi Agent: peran yang sedang/akan jalan
// (planner | executor | reviewer), putaran review ke-N,
// rencana Perencana, catatan Reviewer untuk putaran
// perbaikan, ringkasan hasil Eksekutor untuk Reviewer,
// dan target asal (profil/Tanpa Target) supaya resume
// tidak diam-diam pindah target.
struct MacMultiCheckpoint: Codable, Equatable {
    var role: String
    var reviewRound: Int = 0
    var planText: String = ""
    var reviewNote: String = ""
    var executorSummary: String = ""
    var status: String = "running"  // running | interrupted
    var lastError: String = ""
    var profileId: String?
    var withoutTarget: Bool = false
    var targetRaw: String? = nil
    var agentShell: String? = nil
}

// Usage server per peran (Multi Agent). Hanya angka
// usage resmi server; request tanpa usage/gagal masuk
// unreported, token tidak ditebak.
struct MacRoleUsage: Codable, Equatable, Identifiable {
    var role: String = ""  // Perencana | Eksekutor | Reviewer
    var total: Int = 0
    var requests: Int = 0
    var unreported: Int = 0
    var id: String { role }
}

// Konteks satu peran saat request jalan: kunci peran
// checkpoint + provider/model teresolusi.
struct MacAIRoleContext {
    let role: String  // planner | executor | reviewer
    let config: AIProviderConfig
    var display: String { macAIRoleDisplayName(role) }
    var label: String { display + " · " + config.model }
}

// Nama tampil peran dari kunci checkpoint.
func macAIRoleDisplayName(_ role: String) -> String {
    switch role {
    case "planner": return "Perencana"
    case "executor": return "Eksekutor"
    case "reviewer": return "Reviewer"
    default: return ""
    }
}

// Peringatan tool calling Eksekutor (heuristik nama
// model yang sama dengan iOS): peringatan saja, tidak
// memblokir. Model teks/embedding/reasoning murni
// dikenal tidak mendukung tool call; varian
// uncensored/abliterated dukungannya tidak terjamin.
func macAIToolCallingWarning(providerId: String,
                             model: String) -> String? {
    let m = model.lowercased()
        .trimmingCharacters(in: .whitespaces)
    if m.isEmpty {
        return "Model Eksekutor kosong. Pilih/isi model "
            + "dulu; tanpa model request Eksekutor pasti "
            + "gagal."
    }
    let noTool = ["embedding", "whisper", "tts", "dall-e",
                  "moderation", "rerank", "imagen", "veo-",
                  "deepseek-r1", "deepseek-reasoner",
                  "o1-preview", "o1-mini", "llama-2",
                  "llama2", "gemma-2", "gemma2", "gemma-3",
                  "gemma3", "phi-3-mini", "phi-3-medium"]
    if noTool.contains(where: { m.contains($0) })
        || m.hasSuffix("-r1") || m.contains("-r1-")
        || m.contains("image-generation") {
        return "Model ini dikenal tidak mendukung tool "
            + "calling. Sebagai Eksekutor ia kemungkinan "
            + "hanya menjawab teks dan tidak menjalankan "
            + "tool apa pun. Pakai model dengan "
            + "tool/function calling untuk Eksekutor; "
            + "model ini tetap boleh jadi "
            + "Perencana/Reviewer."
    }
    if m.contains("uncensored") || m.contains("abliterated") {
        return "Varian uncensored/abliterated: dukungan "
            + "tool calling di gateway tidak terjamin. "
            + "Boleh dicoba sebagai Eksekutor, tapi "
            + "perhatikan segmen Eksekutor: bila ia hanya "
            + "menjawab teks tanpa kartu tool, ganti model "
            + "Eksekutor yang mendukung tool calling."
    }
    if providerId == "custom" {
        return "Provider Custom: dukungan tool calling "
            + "tergantung server/modelnya dan tidak bisa "
            + "dipastikan dari sini. Bila Eksekutor hanya "
            + "menjawab teks tanpa kartu tool, model/"
            + "server itu tidak meneruskan tool call."
    }
    return nil
}

// Chip label segmen Multi Agent di transkrip:
// "Perencana · model" / "Eksekutor · model" /
// "Reviewer · model" (ikon+warna sama dengan iOS).
struct MacRoleBadge: View {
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
        if label.hasPrefix("Perencana") { return .indigo }
        if label.hasPrefix("Reviewer") { return .green }
        return .purple
    }
    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: icon)
                .font(.caption.weight(.semibold))
            Text(label)
                .font(.caption.weight(.semibold))
                .lineLimit(1)
                .truncationMode(.middle)
        }
        .foregroundStyle(accent)
        .padding(.horizontal, 9)
        .padding(.vertical, 4)
        .background(Capsule().fill(accent.opacity(0.14)))
        .overlay(Capsule().stroke(
            accent.opacity(0.35), lineWidth: 1))
        .accessibilityLabel("Segmen " + label)
    }
}

// Potong head+tail untuk konteks peran (hemat token):
// awal+akhir dipertahankan, tengah dibuang dengan
// penanda jelas. Sama seperti aiHeadTailTruncate iOS.
func macAIHeadTail(_ text: String, limit: Int) -> String {
    guard text.count > limit, limit > 80 else { return text }
    let head = limit * 2 / 3
    let tail = limit - head
    return String(text.prefix(head))
        + "\n[… tengah dipotong demi hemat token …]\n"
        + String(text.suffix(tail))
}

// Teks datar satu pesan history API (content string
// atau parts teks); pesan tool/tool_calls diratakan
// terpisah oleh pemanggil supaya request tanpa tool
// tidak pernah membawa pesan tool mentah.
func macAIHistoryPlainText(_ message: [String: Any])
    -> String {
    if let text = message["content"] as? String {
        return text
    }
    if let parts = message["content"] as? [[String: Any]] {
        return parts.compactMap {
            $0["text"] as? String
        }.joined(separator: "\n")
    }
    return ""
}

@MainActor
extension MacAIChatModel {

    // MARK: Konfigurasi per chat

    // Multi Agent aktif untuk tugas berikutnya: toggle
    // per chat ON dan Plan mode OFF (Plan = satu model
    // menyusun rencana tanpa eksekusi, perilaku lama).
    var multiActiveForNextTask: Bool {
        multiConfig.enabled && !planMode
    }

    func setMultiConfig(_ config: MacAIMultiConfig) {
        var config = config
        config.executor.enabled = true  // Eksekutor wajib
        multiConfig = config
        // Setiap perubahan jadi template default chat
        // baru (semantik iOS), termasuk dari Settings.
        AIStore.multiAgentTemplate = config
        persist()
    }

    func setMultiEnabled(_ on: Bool) {
        var config = multiConfig
        config.enabled = on
        setMultiConfig(config)
    }

    private func roleContext(_ role: String)
        -> MacAIRoleContext {
        let cfg = multiConfig
        let roleConfig = role == "planner" ? cfg.planner
            : role == "reviewer" ? cfg.reviewer : cfg.executor
        return MacAIRoleContext(
            role: role,
            config: AIStore.providerConfig(for: roleConfig))
    }

    // MARK: Usage (sekali per respons provider)

    // Satu-satunya tempat usage Multi dicatat: total
    // chat + rincian peran dari angka yang sama.
    // Dipanggil tepat sekali sesudah tiap respons
    // provider sukses (Eksekutor lewat runExecutorLoop,
    // Perencana/Reviewer lewat callRoleText).
    func recordMultiUsage(_ usage: [String: Any]?,
                          roleCtx: MacAIRoleContext) {
        if let total = usage?["total_tokens"] as? Int {
            usageTotal += total
            addRoleUsage(role: roleCtx.display, total: total,
                         unreported: false)
            usageText = multiUsageText(last: total)
        } else {
            addRoleUsage(role: roleCtx.display, total: 0,
                         unreported: true)
            usageText = multiUsageText(last: nil)
        }
        persist()
    }

    // Request peran gagal sebelum ada usage server:
    // satu catatan tidak dilaporkan, tidak ditebak.
    func recordMultiUnreported(roleCtx: MacAIRoleContext) {
        recordMultiUsage(nil, roleCtx: roleCtx)
    }

    private func addRoleUsage(role: String, total: Int,
                              unreported: Bool) {
        if let i = usageByRole.firstIndex(
            where: { $0.role == role }) {
            usageByRole[i].total += total
            if unreported {
                usageByRole[i].unreported += 1
            } else {
                usageByRole[i].requests += 1
            }
        } else {
            usageByRole.append(MacRoleUsage(
                role: role, total: total,
                requests: unreported ? 0 : 1,
                unreported: unreported ? 1 : 0))
        }
    }

    private func multiUsageText(last: Int?) -> String {
        var parts = ["Token chat ini: \(usageTotal)"]
        for entry in usageByRole {
            var text = "\(entry.role) \(entry.total)"
            if entry.unreported > 0 {
                text += " (+\(entry.unreported) tak "
                    + "dilaporkan)"
            }
            parts.append(text)
        }
        if let last {
            parts.append("terakhir \(last)")
        }
        return parts.joined(separator: " · ")
    }

    // MARK: Konteks peran

    private func lastUserTaskText() -> String {
        messages.last(where: { $0.role == "user" })?.text
            ?? ""
    }

    // Konteks teks datar hemat token untuk Perencana:
    // history API diratakan jadi teks supaya tidak ada
    // pesan tool/tool_calls yang dikirim ke request
    // tanpa tool (sebagian provider menolak itu).
    private func flattenedRoleContext() -> String {
        var lines: [String] = []
        for message in history {
            switch (message["role"] as? String) ?? "" {
            case "user":
                let text = macAIHistoryPlainText(message)
                if !text.isEmpty {
                    lines.append("User: " + macAIHeadTail(
                        text, limit: 1500))
                }
            case "assistant":
                let text = macAIHistoryPlainText(message)
                if !text.isEmpty {
                    lines.append("AI: " + macAIHeadTail(
                        text, limit: 1000))
                }
                for call in (message["tool_calls"]
                    as? [[String: Any]]) ?? [] {
                    let fn = call["function"]
                        as? [String: Any]
                    let name = (fn?["name"] as? String)
                        ?? "tool"
                    let args = (fn?["arguments"] as? String)
                        ?? ""
                    lines.append("[tool " + name + " "
                        + String(args.prefix(200)) + "]")
                }
            case "tool":
                let text = macAIHistoryPlainText(message)
                if !text.isEmpty {
                    lines.append("Hasil tool: "
                        + macAIHeadTail(text, limit: 1000))
                }
            default:
                break
            }
        }
        let joined = lines.joined(separator: "\n")
        let cap = 12000
        if joined.count > cap {
            return "[konteks awal dipotong demi hemat "
                + "token]\n" + String(joined.suffix(cap))
        }
        return joined
    }

    // Output tool terakhir sesudah pesan user terakhir,
    // bahan Reviewer (maks 3 kartu, dipotong per kartu).
    private func lastToolOutputsText() -> String {
        let start = messages.lastIndex(
            where: { $0.role == "user" })
            .map { $0 + 1 } ?? 0
        let tools = messages[start...].filter {
            $0.role == "tool"
        }
        if tools.isEmpty {
            return "(tidak ada tool dijalankan)"
        }
        return tools.suffix(3).map { item in
            "[" + (item.tool ?? "tool") + "] "
                + macAIHeadTail(
                    item.text.isEmpty
                        ? "(tidak ada output)" : item.text,
                    limit: 2000)
        }.joined(separator: "\n---\n")
    }

    private func plannerSystemPrompt(
        profile: HostProfile?) -> String {
        var target: String
        if self.target == .localMac {
            target = "Target Local Mac (zsh di Mac ini, "
                + "approval per perintah, tanpa sudo "
                + "otomatis). "
        } else if let deviceId = self.target.agentDeviceId {
            target = "Target Agent Desktop device "
                + "\(deviceId), shell "
                + "\(agentShell ?? "default"). "
        } else if withoutTarget || profile == nil {
            target = "Tanpa Target (Chat Saja): tidak "
                + "ada server/shell, run_script dan panel "
                + "ditolak. Eksekutor hanya punya "
                + "browser/web/save_file/save_script. "
        } else if let profile {
            target = "Target server: \(profile.name) "
                + "(\(profile.detail)), tipe "
                + "\(profile.type.rawValue). "
        } else {
            target = ""
        }
        return "Kamu Perencana dalam mode Multi Agent "
            + "MJR Files. " + target
            + "Tugasmu HANYA menyusun rencana langkah "
            + "bernomor yang ringkas (maks 8 langkah) "
            + "untuk Eksekutor yang punya tool sesuai "
            + "target di atas (run_script/panel bila "
            + "target mendukung, web_search, web_fetch, "
            + "browser_*, save_file, save_script). Kamu "
            + "tidak punya tool dan tidak mengeksekusi "
            + "apa pun: jangan klaim sudah menjalankan/"
            + "memeriksa sesuatu. Sebut langkah "
            + "verifikasi hasil di akhir. Tool yang "
            + "sudah dijalankan di konteks jangan "
            + "direncanakan ulang tanpa alasan baru. "
            + "Bila tugas sederhana/pertanyaan biasa, "
            + "rencana cukup 1-2 langkah jawab langsung "
            + "tanpa tool. Jawab dalam bahasa user, "
            + "hanya daftar bernomor + catatan risiko "
            + "singkat bila ada."
    }

    private func reviewerSystemPrompt() -> String {
        "Kamu Reviewer dalam mode Multi Agent MJR "
            + "Files. Kamu tidak punya tool. Periksa "
            + "apakah hasil Eksekutor benar-benar "
            + "menyelesaikan tugas user berdasarkan "
            + "rencana, jawaban akhir Eksekutor, dan "
            + "output tool terakhir yang diberikan. "
            + "Jangan mengarang bukti yang tidak ada di "
            + "bahan itu. Format keluaran WAJIB: baris "
            + "pertama persis LOLOS atau PERLU PERBAIKAN, "
            + "lalu alasan singkat berpoin dalam bahasa "
            + "user. PERLU PERBAIKAN hanya bila ada "
            + "kekurangan nyata yang bisa diperbaiki "
            + "Eksekutor (tugas belum selesai, error "
            + "tool belum ditangani, klaim tanpa bukti "
            + "output, langkah rencana penting "
            + "terlewat); sebut persis apa yang harus "
            + "diperbaiki. Bila hasil sudah cukup, LOLOS "
            + "walau gaya jawaban bisa lebih bagus."
    }

    private func executorEphemeral(planText: String,
                                   reviewNote: String,
                                   reviewRound: Int)
        -> String {
        var text = "[Multi Agent — kamu Eksekutor. "
            + "Kerjakan tugas user terakhir memakai tool "
            + "bila perlu, verifikasi hasilnya, lalu "
            + "jawaban akhir ringkas berisi hasil + "
            + "bukti verifikasi. Hasil tool yang sudah "
            + "ada di history jangan dijalankan ulang "
            + "tanpa alasan baru.]"
        if !planText.isEmpty {
            text += "\n\nRencana Perencana:\n"
                + macAIHeadTail(planText, limit: 2500)
                + "\nIkuti rencana itu; sesuaikan hanya "
                + "bila hasil tool menunjukkan rencana "
                + "keliru, dan sebut penyesuaiannya di "
                + "jawaban akhir."
        }
        if !reviewNote.isEmpty {
            text += "\n\nCatatan Reviewer (putaran "
                + "\(max(reviewRound, 1))):\n"
                + macAIHeadTail(reviewNote, limit: 2000)
                + "\nPerbaiki hanya yang disebut "
                + "Reviewer, jangan ulangi tool yang "
                + "sudah selesai dan tidak terkait "
                + "perbaikan."
        }
        return text
    }

    // MARK: Request peran tanpa tool

    // Satu request teks TANPA tool untuk Perencana/
    // Reviewer lewat provider/model peran itu. Usage
    // dicatat di sini sekali; kegagalan dicatat tidak
    // dilaporkan oleh pemanggil sekali. Teks kosong
    // (mis. model malah mengembalikan tool call)
    // dikembalikan sebagai catatan, tidak gagal diam.
    // onText provider bersama mengirim teks kumulatif
    // (AIProviders: onText(content)), jadi assignment,
    // bukan +=.
    private func callRoleText(ctx: MacAIRoleContext,
                              system: String,
                              userText: String)
        async throws -> (text: String, emptyNote: String) {
        streamingText = ""
        let reply = try await aiCallProvider(
            system: system,
            history: [["role": "user",
                       "content": userText]],
            tools: nil, key: ctx.config.apiKey,
            config: ctx.config,
            onText: { [weak self] text in
                Task { @MainActor in
                    self?.streamingText = text
                }
            },
            onReasoning: { _ in })
        recordMultiUsage(reply.usage, roleCtx: ctx)
        streamingText = ""
        let text = macAIHistoryPlainText(reply.message)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let toolCalls = (reply.message["tool_calls"]
            as? [[String: Any]]) ?? []
        if text.isEmpty && !toolCalls.isEmpty {
            return ("", "model mengembalikan tool call "
                + "padahal peran \(ctx.display) berjalan "
                + "tanpa tool")
        }
        return (text, "")
    }

    // Backoff network terbatas yang sama seperti iOS
    // (3x: 2/5/10 detik), khusus request peran tanpa
    // tool. Tool tidak pernah di-retry otomatis.
    private func callRoleTextWithRetry(
        ctx: MacAIRoleContext, system: String,
        userText: String)
        async throws -> (text: String, emptyNote: String) {
        var attempt = 0
        while true {
            do {
                return try await callRoleText(
                    ctx: ctx, system: system,
                    userText: userText)
            } catch {
                if Task.isCancelled
                    || error is CancellationError {
                    throw CancellationError()
                }
                attempt += 1
                guard Self.isNetworkError(error),
                      attempt <= 3 else { throw error }
                updateMultiCheckpoint {
                    $0.lastError = "Koneksi terputus, "
                        + "mencoba lagi request "
                        + "\(ctx.display) (\(attempt)/3)… "
                        + "checkpoint tersimpan."
                }
                try await Task.sleep(
                    nanoseconds: UInt64(
                        [2, 5, 10][attempt - 1])
                        * 1_000_000_000)
            }
        }
    }

    static func isNetworkError(_ error: Error) -> Bool {
        guard let urlError = error as? URLError else {
            return false
        }
        return [.timedOut, .cannotConnectToHost,
                .networkConnectionLost,
                .notConnectedToInternet,
                .dnsLookupFailed, .cannotFindHost]
            .contains(urlError.code)
    }

    // MARK: Checkpoint peran

    func updateMultiCheckpoint(
        _ mutate: (inout MacMultiCheckpoint) -> Void) {
        guard var cp = multiCheckpoint else { return }
        mutate(&cp)
        multiCheckpoint = cp
        persist()
    }

    // Kegagalan satu peran: checkpoint menyebut peran+
    // provider, Lanjutkan mengulang peran itu saja.
    private func failRole(ctx: MacAIRoleContext,
                          detail: String) {
        let message = "\(ctx.display) "
            + "(\(ctx.config.label)) gagal: \(detail) "
            + "Checkpoint tersimpan; ganti model "
            + "\(ctx.display) di Settings → Multi Agent "
            + "bila perlu, lalu klik Lanjutkan — hanya "
            + "peran \(ctx.display) yang diulang, tool "
            + "yang sudah selesai tidak dijalankan ulang."
        updateMultiCheckpoint {
            $0.status = "interrupted"
            $0.role = ctx.role
            $0.lastError = message
        }
        error = message
        interruptedMulti = multiCheckpoint
        streamingText = ""
        persist()
    }

    private func interruptRole(ctx: MacAIRoleContext) {
        updateMultiCheckpoint {
            $0.status = "interrupted"
            $0.role = ctx.role
            $0.lastError = "Dihentikan saat peran "
                + "\(ctx.display) (\(ctx.config.label)). "
                + "Checkpoint tersimpan; Lanjutkan "
                + "melanjutkan peran \(ctx.display), "
                + "bukan dari awal."
        }
        interruptedMulti = multiCheckpoint
        streamingText = ""
        persist()
    }

    // Cek key/model peran sebelum request; gagal =
    // banner peran itu, tanpa request (tanpa usage).
    private func roleReady(ctx: MacAIRoleContext) -> Bool {
        let key = ctx.config.apiKey
            .trimmingCharacters(in: .whitespaces)
        let model = ctx.config.model
            .trimmingCharacters(in: .whitespaces)
        guard !key.isEmpty, !model.isEmpty else {
            failRole(
                ctx: ctx,
                detail: key.isEmpty
                    ? "API Key provider "
                        + "\(ctx.config.providerName) belum "
                        + "diisi. Buka Settings, pilih "
                        + "provider itu, isi API Key."
                    : "model peran ini kosong. Pilih "
                        + "model di Settings → Multi Agent.")
            return false
        }
        return true
    }

    // Lanjutkan checkpoint Multi terputus: peran itu
    // saja yang jalan lagi, target asal dipertahankan
    // (profil dicari ulang view dari profileId; profil
    // hilang/berbeda = jujur gagal, tidak dialihkan).
    func resumeMulti(profile: HostProfile?) {
        guard let cp = interruptedMulti, !busy else {
            return
        }
        if planMode {
            error = "Mode Plan aktif: matikan Plan dulu "
                + "untuk melanjutkan Multi Agent "
                + "(Eksekutor butuh tool)."
            return
        }
        interruptedMulti = nil
        error = nil
        // Target asal checkpoint dipulihkan, bukan
        // toggle Tanpa Target yang mungkin berubah.
        if let raw = cp.targetRaw,
           let restored = MacAITarget(storageValue: raw) {
            setTarget(restored)
            if let shell = cp.agentShell {
                setAgentShell(shell)
            }
        } else {
            withoutTarget = cp.withoutTarget
        }
        busy = true
        task = Task { [weak self] in
            guard let self else { return }
            if cp.targetRaw == nil || cp.targetRaw == "server",
               !cp.withoutTarget, cp.profileId != nil,
               profile?.id != cp.profileId {
                self.error = "Profil target checkpoint "
                    + "Multi Agent tidak ditemukan/berbeda; "
                    + "peran tidak dijalankan di target "
                    + "lain. Pilih server asal lalu "
                    + "Lanjutkan lagi."
                self.interruptedMulti = cp
                self.busy = false
                self.persist()
                return
            }
            await self.runMultiLoop(
                profile: profile, freshTask: false)
            self.finishBusy()
        }
    }

    func discardMulti() {
        guard interruptedMulti != nil else { return }
        interruptedMulti = nil
        multiCheckpoint = nil
        activeRoleLabel = ""
        persist()
    }

    // MARK: Loop Multi Agent

    // freshTask true = pesan user baru (mulai Perencana
    // bila aktif, putaran/catatan lama tidak dibawa).
    // false = resume checkpoint (peran checkpoint yang
    // dilanjutkan). Tool Eksekutor yang masih terputus
    // (MacToolCheckpoint) selalu diselesaikan lewat
    // banner tool dulu; sesudahnya runLoop dispatcher
    // masuk sini lagi dengan peran executor.
    func runMultiLoop(profile: HostProfile?,
                      freshTask: Bool) async {
        defer {
            activeRoleLabel = ""
            activeMultiRole = ""
            streamingText = ""
            persist()
        }
        if freshTask || multiCheckpoint == nil {
            multiCheckpoint = MacMultiCheckpoint(
                role: multiConfig.planner.enabled
                    ? "planner" : "executor",
                profileId: withoutTarget
                    ? nil : profile?.id,
                withoutTarget: withoutTarget,
                targetRaw: target.storageValue,
                agentShell: agentShell)
        }
        interruptedMulti = nil
        var phase = multiCheckpoint?.role ?? "executor"
        if !["planner", "executor", "reviewer"]
            .contains(phase) {
            phase = "executor"
        }
        // Catatan Reviewer terakhir untuk deteksi
        // putaran identik tanpa perubahan (anti-loop,
        // bukan stop paksa).
        var lastReviewText =
            multiCheckpoint?.reviewNote ?? ""
        while true {
            if Task.isCancelled {
                interruptRole(ctx: roleContext(phase))
                return
            }
            switch phase {
            case "planner":
                if !multiConfig.planner.enabled {
                    phase = "executor"
                    continue
                }
                let ctx = roleContext("planner")
                activeRoleLabel = ctx.label
                activeMultiRole = "planner"
                updateMultiCheckpoint {
                    $0.status = "running"
                    $0.role = "planner"
                    $0.lastError = ""
                }
                guard roleReady(ctx: ctx) else { return }
                let userText = "Tugas user terakhir:\n"
                    + macAIHeadTail(lastUserTaskText(),
                                    limit: 3000)
                    + "\n\nKonteks percakapan (ringkasan "
                    + "hemat token; tool berikut sudah "
                    + "dijalankan, jangan direncanakan "
                    + "ulang tanpa alasan baru):\n"
                    + flattenedRoleContext()
                    + "\n\nSusun rencana langkah bernomor "
                    + "untuk Eksekutor."
                do {
                    let result = try await
                        callRoleTextWithRetry(
                            ctx: ctx,
                            system: plannerSystemPrompt(
                                profile: profile),
                            userText: userText)
                    guard !result.text.isEmpty else {
                        failRole(
                            ctx: ctx,
                            detail: result.emptyNote.isEmpty
                                ? "menjawab kosong."
                                : result.emptyNote + ".")
                        return
                    }
                    messages.append(MacChatMessage(
                        role: "assistant",
                        text: result.text,
                        roleLabel: ctx.label))
                    updateMultiCheckpoint {
                        $0.status = "running"
                        $0.role = "executor"
                        $0.planText = result.text
                        $0.lastError = ""
                    }
                    persist()
                    phase = "executor"
                } catch {
                    if Task.isCancelled
                        || error is CancellationError {
                        interruptRole(ctx: ctx)
                    } else {
                        recordMultiUnreported(roleCtx: ctx)
                        failRole(
                            ctx: ctx,
                            detail: error
                                .localizedDescription)
                    }
                    return
                }
            case "reviewer":
                if !multiConfig.reviewer.enabled {
                    // Reviewer dimatikan: tugas selesai,
                    // jawaban Eksekutor tetap utama.
                    multiCheckpoint = nil
                    persist()
                    return
                }
                let ctx = roleContext("reviewer")
                activeRoleLabel = ctx.label
                activeMultiRole = "reviewer"
                updateMultiCheckpoint {
                    $0.status = "running"
                    $0.role = "reviewer"
                    $0.lastError = ""
                }
                guard roleReady(ctx: ctx) else { return }
                let cp = multiCheckpoint
                let userText = "Tugas user terakhir:\n"
                    + macAIHeadTail(lastUserTaskText(),
                                    limit: 3000)
                    + ((cp?.planText ?? "").isEmpty ? ""
                        : "\n\nRencana Perencana:\n"
                            + macAIHeadTail(
                                cp?.planText ?? "",
                                limit: 2500))
                    + "\n\nJawaban akhir Eksekutor:\n"
                    + macAIHeadTail(
                        (cp?.executorSummary ?? "").isEmpty
                            ? "(Eksekutor tidak memberi "
                                + "jawaban akhir)"
                            : (cp?.executorSummary ?? ""),
                        limit: 6000)
                    + "\n\nOutput tool terakhir:\n"
                    + lastToolOutputsText()
                    + "\n\nNilai dengan format wajib: "
                    + "baris pertama LOLOS atau PERLU "
                    + "PERBAIKAN, lalu alasan singkat."
                do {
                    let result = try await
                        callRoleTextWithRetry(
                            ctx: ctx,
                            system: reviewerSystemPrompt(),
                            userText: userText)
                    guard !result.text.isEmpty else {
                        failRole(
                            ctx: ctx,
                            detail: result.emptyNote.isEmpty
                                ? "menjawab kosong."
                                : result.emptyNote + ".")
                        return
                    }
                    let round =
                        (multiCheckpoint?.reviewRound ?? 0) + 1
                    let firstLine = result.text
                        .components(separatedBy: "\n")
                        .map {
                            $0.trimmingCharacters(
                                in: .whitespaces)
                        }
                        .first(where: { !$0.isEmpty })?
                        .uppercased() ?? ""
                    let needsFix = firstLine.contains(
                        "PERLU PERBAIKAN")
                    let passed = !needsFix
                        && firstLine.contains("LOLOS")
                    // maxRounds 0 = tanpa batas: putaran
                    // lanjut sampai LOLOS/Stop/error.
                    let cap = multiConfig.reviewCap
                    let capReached = cap > 0 && round >= cap
                    var segment = result.text
                    if needsFix && capReached {
                        segment += "\n\n— Batas \(cap) "
                            + "putaran review tercapai; "
                            + "berhenti di sini dan laporkan "
                            + "apa adanya. Jawaban Eksekutor "
                            + "di atas tetap jawaban utama, "
                            + "catatan Reviewer ini belum "
                            + "terpenuhi."
                    } else if !needsFix && !passed {
                        segment += "\n\n— Format Reviewer "
                            + "tidak jelas (baris pertama "
                            + "bukan LOLOS/PERLU PERBAIKAN), "
                            + "jadi tidak ada putaran "
                            + "perbaikan otomatis; jawaban "
                            + "Eksekutor tetap jawaban utama."
                    }
                    messages.append(MacChatMessage(
                        role: "assistant", text: segment,
                        roleLabel: ctx.label))
                    if needsFix && !capReached {
                        // Catatan identik persis dengan
                        // putaran sebelumnya: catatan
                        // anti-loop ke Eksekutor, jangan
                        // hard-stop.
                        let repeated =
                            !lastReviewText.isEmpty
                            && result.text == lastReviewText
                        lastReviewText = result.text
                        let note = result.text
                            + (repeated
                                ? "\n\n[Catatan sistem "
                                    + "anti-loop: catatan "
                                    + "Reviewer ini identik "
                                    + "persis dengan putaran "
                                    + "sebelumnya. Jangan "
                                    + "ulangi tool+argumen "
                                    + "yang sama tanpa "
                                    + "perubahan; ubah "
                                    + "pendekatan, periksa "
                                    + "bukti hasil tool "
                                    + "sebelumnya, atau "
                                    + "jelaskan di jawaban "
                                    + "akhir kenapa hasil "
                                    + "sudah benar.]"
                                : "")
                        updateMultiCheckpoint {
                            $0.status = "running"
                            $0.role = "executor"
                            $0.reviewRound = round
                            $0.reviewNote = note
                            $0.lastError = ""
                        }
                        persist()
                        phase = "executor"
                    } else {
                        // LOLOS, format tak jelas, atau
                        // batas putaran: selesai.
                        multiCheckpoint = nil
                        persist()
                        return
                    }
                } catch {
                    if Task.isCancelled
                        || error is CancellationError {
                        interruptRole(ctx: ctx)
                    } else {
                        recordMultiUnreported(roleCtx: ctx)
                        failRole(
                            ctx: ctx,
                            detail: error
                                .localizedDescription)
                    }
                    return
                }
            default:  // executor (wajib, tak bisa mati)
                let ctx = roleContext("executor")
                activeRoleLabel = ctx.label
                activeMultiRole = "executor"
                updateMultiCheckpoint {
                    $0.status = "running"
                    $0.role = "executor"
                }
                guard roleReady(ctx: ctx) else { return }
                let cp = multiCheckpoint
                let outcome = await runExecutorLoop(
                    profile: profile, config: ctx.config,
                    roleCtx: ctx,
                    ephemeral: executorEphemeral(
                        planText: cp?.planText ?? "",
                        reviewNote: cp?.reviewNote ?? "",
                        reviewRound: cp?.reviewRound ?? 0))
                switch outcome {
                case .final(let text):
                    updateMultiCheckpoint {
                        $0.executorSummary =
                            String(text.prefix(6000))
                        $0.reviewNote = ""
                        $0.role = "reviewer"
                    }
                    if !multiConfig.reviewer.enabled {
                        multiCheckpoint = nil
                        persist()
                        return
                    }
                    phase = "reviewer"
                case .cancelled:
                    // Checkpoint tool (bila ada) tetap
                    // tersimpan untuk banner tool; peran
                    // tetap executor untuk resume Multi.
                    interruptRole(ctx: ctx)
                    return
                case .failed, .stepLimit:
                    // Error sudah ditulis runExecutorLoop;
                    // checkpoint peran executor supaya
                    // Lanjutkan mengulang Eksekutor saja
                    // (history + hasil tool utuh).
                    updateMultiCheckpoint {
                        $0.status = "interrupted"
                        $0.role = "executor"
                        $0.lastError = error ?? ""
                    }
                    interruptedMulti = multiCheckpoint
                    persist()
                    return
                }
            }
        }
    }
}

// MARK: - Settings Multi Agent (default chat baru)
//
// Section mandiri untuk MacSettingsView: mengedit
// template default (AIStore.multiAgentTemplate) —
// enable default, batas putaran review, dan
// provider/model tiap peran. Chat yang sedang terbuka
// memakai toggle per chat di header AI Chat; perubahan
// di sana juga memperbarui template ini (semantik iOS).
struct MacMultiAgentSettingsSection: View {
    @State private var config: MacAIMultiConfig =
        AIStore.multiAgentTemplate ?? MacAIMultiConfig()

    var body: some View {
        Section("Multi Agent") {
            Toggle("Multi Agent aktif secara default",
                   isOn: $config.enabled)
            Text(config.enabled
                 ? "Chat baru mulai dengan Perencana "
                    + "(tanpa tool) → Eksekutor (tool, "
                    + "persetujuan tetap berlaku) → "
                    + "Reviewer (tanpa tool). Toggle per "
                    + "chat ada di header AI Chat."
                 : "Chat baru memakai satu model seperti "
                    + "biasa. Aktifkan per chat lewat "
                    + "toggle Multi di header AI Chat.")
                .font(.caption)
                .foregroundStyle(.secondary)
            Picker("Batas putaran review",
                   selection: $config.maxRounds) {
                Text("1").tag(1)
                Text("2").tag(2)
                Text("3").tag(3)
                Text("5").tag(5)
                Text("Tanpa batas (sampai LOLOS)")
                    .tag(0)
            }
            roleRow(title: "Perencana",
                    icon: "list.bullet.clipboard",
                    role: $config.planner,
                    canDisable: true)
            roleRow(title: "Eksekutor", icon: "hammer",
                    role: $config.executor,
                    canDisable: false)
            roleRow(title: "Reviewer",
                    icon: "checkmark.shield",
                    role: $config.reviewer,
                    canDisable: true)
            if let warning = executorWarning {
                Text(warning)
                    .font(.caption)
                    .foregroundStyle(.orange)
            }
        }
        .onAppear {
            config = AIStore.multiAgentTemplate
                ?? MacAIMultiConfig()
        }
        .onChange(of: config) { _, newValue in
            var value = newValue
            value.executor.enabled = true
            AIStore.multiAgentTemplate = value
        }
    }

    private var executorWarning: String? {
        let resolved = AIStore.providerConfig(
            for: config.executor)
        return macAIToolCallingWarning(
            providerId: resolved.providerId,
            model: resolved.model)
    }

    @ViewBuilder
    private func roleRow(
        title: String, icon: String,
        role: Binding<MacAIRoleConfig>,
        canDisable: Bool) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Label(title, systemImage: icon)
                    .font(.callout.weight(.semibold))
                Spacer()
                if canDisable {
                    Toggle("\(title) aktif",
                           isOn: role.enabled)
                        .labelsHidden()
                } else {
                    Text("Wajib aktif")
                        .font(.caption)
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
                if role.wrappedValue.provider.isEmpty {
                    Text("Memakai provider+model chat "
                         + "saat ini.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    HStack {
                        TextField(
                            "Model \(title) (kosong = "
                                + "model tersimpan provider)",
                            text: role.model)
                            .font(.body.monospaced())
                        Menu("Preset") {
                            ForEach(AIStore.preset(
                                for: role.wrappedValue
                                    .provider)
                                .defaultModels,
                                    id: \.self) { item in
                                Button(item) {
                                    role.wrappedValue
                                        .model = item
                                }
                            }
                        }
                        .disabled(AIStore.preset(
                            for: role.wrappedValue.provider)
                            .defaultModels.isEmpty)
                        .frame(width: 90)
                    }
                    if AIStore.apiKey(
                        for: role.wrappedValue.provider)
                        .isEmpty {
                        Text("API key provider ini belum "
                             + "diisi; peran \(title) akan "
                             + "gagal jujur sampai key diisi "
                             + "di AI Provider di atas.")
                            .font(.caption)
                            .foregroundStyle(.orange)
                    }
                }
            }
        }
    }
}
