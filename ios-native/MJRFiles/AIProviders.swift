import Foundation

// MARK: - Provider AI (ArxPays / ChatGPT OpenAI / Gemini / Claude / Custom)
//
// Semua provider dinormalisasi ke bentuk pesan OpenAI
// (choices/message/tool_calls + usage) supaya loop alat,
// persetujuan per tool, dan riwayat sesi tidak berubah.
// - OpenAI-compatible (ArxPays, OpenAI, Gemini endpoint Google,
//   Custom): POST {base}/chat/completions, auth Bearer, streaming
//   SSE; server yang mengabaikan stream dan membalas JSON utuh
//   tetap diterima (fallback parse JSON).
// - Claude Anthropic: POST {base}/v1/messages, auth x-api-key +
//   anthropic-version, Messages API; riwayat/tool diterjemahkan
//   ke tool_use/tool_result dan sebaliknya, streaming SSE.
// API key per provider hanya di Keychain (AIStore), tidak dilog.

// Konfigurasi request satu provider+model (Multi Agent:
// tiap peran bisa beda provider/API). Dibangun AIStore dari
// pengaturan tersimpan per provider; apiKey hanya lewat
// Keychain dan tidak pernah ditampilkan/log.
struct AIProviderConfig {
    var providerId: String
    var providerName: String
    var baseURL: String
    var model: String
    var apiKey: String

    var isClaude: Bool { providerId == "claude" }
    var host: String { URL(string: baseURL)?.host ?? baseURL }
    // Label segmen/usage: "ArxPays · model".
    var label: String {
        model.isEmpty ? providerName
            : providerName + " · " + model
    }

    static var current: AIProviderConfig {
        AIProviderConfig(
            providerId: AIStore.provider,
            providerName: AIStore.preset.name,
            baseURL: AIStore.baseURL, model: AIStore.model,
            apiKey: AIStore.apiKey)
    }
}

struct AIReply {
    var message: [String: Any]
    var usage: [String: Any]?
    // Reasoning terpisah dari content jawaban; tidak masuk
    // history sebagai assistant content.
    var reasoning: String = ""
}

func aiToolDefinitions() -> [[String: Any]] {
    return [
        [
            "type": "function",
            "function": [
                "name": "run_script",
                "description": "Jalankan perintah shell di server "
                    + "target dan kembalikan outputnya.",
                "parameters": [
                    "type": "object",
                    "properties": [
                        "script": [
                            "type": "string",
                            "description": "Perintah shell "
                                + "non-interaktif",
                        ],
                    ],
                    "required": ["script"],
                ],
            ],
        ],
        [
            "type": "function",
            "function": [
                "name": "save_file",
                "description": "Tulis file teks langsung ke "
                    + "Files di HP user (folder MJR Files/AI, "
                    + "terlihat di Files > On My iPhone > MJR "
                    + "Files). Pakai bila user minta dibuatkan/"
                    + "disimpan file. File yang sudah ada tidak "
                    + "ditimpa, diberi suffix (2). Hasil tool "
                    + "hanya nama+ukuran+path.",
                "parameters": [
                    "type": "object",
                    "properties": [
                        "name": [
                            "type": "string",
                            "description": "Nama file beserta "
                                + "ekstensi, mis. tes.md, "
                                + "script.py. Tanpa path.",
                        ],
                        "content": [
                            "type": "string",
                            "description": "Isi teks file "
                                + "(UTF-8, maks 5 MB)",
                        ],
                        "folder": [
                            "type": "string",
                            "description": "Subfolder opsional "
                                + "di dalam MJR Files/AI",
                        ],
                    ],
                    "required": ["name", "content"],
                ],
            ],
        ],
        [
            "type": "function",
            "function": [
                "name": "save_script",
                "description": "Simpan script langsung ke menu "
                    + "Script app (tidak auto-run). Pakai bila "
                    + "user minta dibuatkan/disimkan script. "
                    + "Nama duplikat diberi suffix (2) kecuali "
                    + "update_existing true untuk menimpa script "
                    + "lama bernama sama. Hasil tool hanya "
                    + "nama+grup+jenis+id.",
                "parameters": [
                    "type": "object",
                    "properties": [
                        "name": [
                            "type": "string",
                            "description": "Nama script, mis. "
                                + "Tes Backup",
                        ],
                        "code": [
                            "type": "string",
                            "description": "Isi script. Python "
                                + "boleh mentah (dibungkus "
                                + "heredoc otomatis), timpa "
                                + "berisi markdown .md dengan "
                                + "komentar target bila ada.",
                        ],
                        "group": [
                            "type": "string",
                            "description": "Grup opsional, "
                                + "mis. VM. Default VM, Python "
                                + "default grup Python.",
                        ],
                        "kind": [
                            "type": "string",
                            "description": "shell | python | "
                                + "timpa",
                        ],
                        "update_existing": [
                            "type": "boolean",
                            "description": "true hanya bila "
                                + "user eksplisit minta update/"
                                + "timpa script lama bernama "
                                + "sama",
                        ],
                    ],
                    "required": ["name", "code"],
                ],
            ],
        ],
        [
            "type": "function",
            "function": [
                "name": "web_search",
                "description": "Cari di web (DuckDuckGo, dari HP) "
                    + "untuk info terkini atau dokumentasi. "
                    + "Mengembalikan judul, URL, dan cuplikan "
                    + "hasil teratas.",
                "parameters": [
                    "type": "object",
                    "properties": [
                        "query": [
                            "type": "string",
                            "description": "Kata kunci pencarian",
                        ],
                    ],
                    "required": ["query"],
                ],
            ],
        ],
        [
            "type": "function",
            "function": [
                "name": "web_fetch",
                "description": "Buka URL http(s) di WebView "
                    + "ber-JavaScript dari HP dan kembalikan judul + "
                    + "teks bersih + link penting halamannya "
                    + "(dipotong wajar).",
                "parameters": [
                    "type": "object",
                    "properties": [
                        "url": [
                            "type": "string",
                            "description": "URL halaman yang dibuka",
                        ],
                    ],
                    "required": ["url"],
                ],
            ],
        ],
        [
            "type": "function",
            "function": [
                "name": "browser_action",
                "description": "Navigasi sesi browser WebView "
                    + "ber-JavaScript yang sama langkah demi "
                    + "langkah. action: open (url), click "
                    + "(text tombol/link atau selector CSS), "
                    + "type (selector + text, bukan password), "
                    + "scroll (direction down/up + amount px), "
                    + "back, extract. Mengembalikan judul, URL, "
                    + "teks halaman, link, dan kontrol penting. "
                    + "Tanpa login otomatis; captcha/OTP urusan "
                    + "user; jangan masukkan kredensial.",
                "parameters": [
                    "type": "object",
                    "properties": [
                        "action": [
                            "type": "string",
                            "enum": ["open", "click", "type",
                                     "scroll", "back", "extract"],
                        ],
                        "url": ["type": "string"],
                        "text": ["type": "string"],
                        "selector": ["type": "string"],
                        "value": ["type": "string"],
                        "direction": [
                            "type": "string",
                            "enum": ["down", "up"],
                        ],
                        "amount": ["type": "integer"],
                    ],
                    "required": ["action"],
                ],
            ],
        ],
        [
            "type": "function",
            "function": [
                "name": "browser_open",
                "description": "Buka URL di browser gabungan (mode Lokal di HP atau Remote VPS sesuai pengaturan Browser; argumen mode lokal/remote menimpa). Membuka tab baru dan mengembalikan judul+URL+teks halaman.",
                "parameters": [
                    "type": "object",
                    "properties": [
                        "url": ["type": "string"],
                        "mode": ["type": "string", "enum": ["lokal", "remote"]],
                    ],
                    "required": ["url"],
                ],
            ],
        ],
        [
            "type": "function",
            "function": [
                "name": "browser_list_tabs",
                "description": "Daftar tab browser (lokal/remote) beserta id, judul, URL, tab aktif.",
                "parameters": [
                    "type": "object",
                    "properties": [
                        "mode": ["type": "string", "enum": ["lokal", "remote"]],
                    ],
                ],
            ],
        ],
        [
            "type": "function",
            "function": [
                "name": "browser_close_tab",
                "description": "Tutup tab browser berdasarkan tab_id (kosong = tab aktif).",
                "parameters": [
                    "type": "object",
                    "properties": [
                        "tab_id": ["type": "string"],
                        "mode": ["type": "string", "enum": ["lokal", "remote"]],
                    ],
                ],
            ],
        ],
        [
            "type": "function",
            "function": [
                "name": "browser_click",
                "description": "Klik elemen di tab aktif: text label tombol/link atau selector CSS (remote juga x/y). Elemen disorot dulu di mode lokal. Tanpa login otomatis/captcha.",
                "parameters": [
                    "type": "object",
                    "properties": [
                        "text": ["type": "string"],
                        "selector": ["type": "string"],
                        "tab_id": ["type": "string"],
                        "mode": ["type": "string", "enum": ["lokal", "remote"]],
                    ],
                ],
            ],
        ],
        [
            "type": "function",
            "function": [
                "name": "browser_type",
                "description": "Isi field teks berdasarkan selector CSS + value. Field password/kartu/OTP DITOLAK; jangan masukkan kredensial.",
                "parameters": [
                    "type": "object",
                    "properties": [
                        "selector": ["type": "string"],
                        "value": ["type": "string"],
                        "text": ["type": "string"],
                        "tab_id": ["type": "string"],
                        "mode": ["type": "string", "enum": ["lokal", "remote"]],
                    ],
                    "required": ["selector"],
                ],
            ],
        ],
        [
            "type": "function",
            "function": [
                "name": "browser_scroll",
                "description": "Scroll halaman direction down/up sebesar amount px.",
                "parameters": [
                    "type": "object",
                    "properties": [
                        "direction": ["type": "string", "enum": ["down", "up"]],
                        "amount": ["type": "integer"],
                        "tab_id": ["type": "string"],
                        "mode": ["type": "string", "enum": ["lokal", "remote"]],
                    ],
                ],
            ],
        ],
        [
            "type": "function",
            "function": [
                "name": "browser_extract",
                "description": "Ambil judul, URL, teks bersih, link, dan kontrol tab aktif.",
                "parameters": [
                    "type": "object",
                    "properties": [
                        "tab_id": ["type": "string"],
                        "mode": ["type": "string", "enum": ["lokal", "remote"]],
                    ],
                ],
            ],
        ],
        [
            "type": "function",
            "function": [
                "name": "browser_screenshot",
                "description": "Screenshot tab aktif, disimpan PNG ke Documents/MJR Files/AI; hasil tool hanya path+ukuran.",
                "parameters": [
                    "type": "object",
                    "properties": [
                        "name": ["type": "string"],
                        "tab_id": ["type": "string"],
                        "mode": ["type": "string", "enum": ["lokal", "remote"]],
                    ],
                ],
            ],
        ],
        [
            "type": "function",
            "function": [
                "name": "browser_har_start",
                "description": "Mulai rekam HAR (lokal: hook fetch/XHR+navigasi WebKit, subresource/Cookie asli tidak tertangkap; remote: HAR Chromium VPS).",
                "parameters": [
                    "type": "object",
                    "properties": [
                        "mode": ["type": "string", "enum": ["lokal", "remote"]],
                    ],
                ],
            ],
        ],
        [
            "type": "function",
            "function": [
                "name": "browser_har_stop",
                "description": "Berhenti rekam HAR dan laporkan jumlah entri.",
                "parameters": [
                    "type": "object",
                    "properties": [
                        "mode": ["type": "string", "enum": ["lokal", "remote"]],
                    ],
                ],
            ],
        ],
        [
            "type": "function",
            "function": [
                "name": "browser_har_export",
                "description": "Ekspor entri HAR terekam sebagai file .har 1.2 ke Documents/MJR Files/AI. filter: all/xhr-fetch/successful.",
                "parameters": [
                    "type": "object",
                    "properties": [
                        "name": ["type": "string"],
                        "filter": ["type": "string", "enum": ["all", "xhr-fetch", "successful"]],
                        "mode": ["type": "string", "enum": ["lokal", "remote"]],
                    ],
                ],
            ],
        ],
        [
            "type": "function",
            "function": [
                "name": "browser_make_python_script",
                "description": "Buat script dari entri HAR terekam, simpan ke menu Script (tidak auto-run) + file mentah. language: python (requests, kind python, file .py, default) atau php (cURL, grup PHP shell heredoc php, file .php). filter: all/xhr-fetch/successful. PERINGATAN: script memuat header/cookie asli rekaman; hasil tool tidak memuat nilai rahasia.",
                "parameters": [
                    "type": "object",
                    "properties": [
                        "name": ["type": "string"],
                        "language": ["type": "string", "enum": ["python", "php"]],
                        "filter": ["type": "string", "enum": ["all", "xhr-fetch", "successful"]],
                        "mode": ["type": "string", "enum": ["lokal", "remote"]],
                    ],
                ],
            ],
        ],
        [
            "type": "function",
            "function": [
                "name": "browser_make_php_script",
                "description": "Alias browser_make_python_script dengan language=php: buat script PHP cURL dari entri HAR terekam, simpan ke menu Script grup PHP (shell heredoc php, tidak auto-run) + file .php. filter: all/xhr-fetch/successful. PERINGATAN: script memuat header/cookie asli rekaman; hasil tool tidak memuat nilai rahasia.",
                "parameters": [
                    "type": "object",
                    "properties": [
                        "name": ["type": "string"],
                        "filter": ["type": "string", "enum": ["all", "xhr-fetch", "successful"]],
                        "mode": ["type": "string", "enum": ["lokal", "remote"]],
                    ],
                ],
            ],
        ],
        [
            "type": "function",
            "function": [
                "name": "cpanel_action",
                "description": "Panggil cPanel UAPI di profil "
                    + "cPanel target: module+function+params. "
                    + "Contoh DomainInfo/list_domains, "
                    + "Mysql/list_databases, "
                    + "Fileman/list_files {dir: public_html}, "
                    + "Email/add_pop, ZoneEdit/fetch_zone_records "
                    + "{domain}. Untuk baca dan tulis hosting.",
                "parameters": [
                    "type": "object",
                    "properties": [
                        "module": ["type": "string"],
                        "function": ["type": "string"],
                        "params": ["type": "object"],
                    ],
                    "required": ["module", "function"],
                ],
            ],
        ],
        [
            "type": "function",
            "function": [
                "name": "directadmin_action",
                "description": "Panggil DirectAdmin API di profil "
                    + "DirectAdmin target: command CMD_API_* + "
                    + "params. Contoh CMD_API_SHOW_DOMAINS, "
                    + "CMD_API_DATABASES, CMD_API_EMAIL_POP "
                    + "{domain, action: list}.",
                "parameters": [
                    "type": "object",
                    "properties": [
                        "command": ["type": "string"],
                        "params": ["type": "object"],
                    ],
                    "required": ["command"],
                ],
            ],
        ],
        [
            "type": "function",
            "function": [
                "name": "plesk_action",
                "description": "Panggil Plesk REST API di profil "
                    + "Plesk target: method + path /api/v2/... "
                    + "+ body JSON opsional. Contoh GET /domains, "
                    + "GET /server.",
                "parameters": [
                    "type": "object",
                    "properties": [
                        "method": ["type": "string"],
                        "path": ["type": "string"],
                        "body": ["type": "object"],
                    ],
                    "required": ["method", "path"],
                ],
            ],
        ],
        [
            "type": "function",
            "function": [
                "name": "cloudflare_action",
                "description": "Panggil Cloudflare API v4 di profil "
                    + "Cloudflare target: method + path + body "
                    + "JSON opsional. Contoh GET /zones, GET "
                    + "/zones/{zone_id}/dns_records, POST "
                    + "/zones/{zone_id}/purge_cache.",
                "parameters": [
                    "type": "object",
                    "properties": [
                        "method": ["type": "string"],
                        "path": ["type": "string"],
                        "body": ["type": "object"],
                    ],
                    "required": ["method", "path"],
                ],
            ],
        ],
    ]}

private func aiBaseTrimmed(_ config: AIProviderConfig) -> String {
    config.baseURL
        .trimmingCharacters(in: .whitespaces)
        .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
}

private func aiHTTPError(_ code: Int, _ raw: String,
                         config: AIProviderConfig) -> RemoteError {
    var detail = raw
    if let obj = try? JSONSerialization.jsonObject(
        with: Data(raw.utf8)) as? [String: Any],
       let err = obj["error"] as? [String: Any],
       let msg = err["message"] as? String {
        detail = msg
    }
    return RemoteError.message(
        "HTTP \(code) dari \(config.providerName) "
        + "(\(config.host)): " + String(detail.prefix(400)))
}

// Baca respons streaming baris demi baris. Mengembalikan baris
// mentah bila ternyata bukan SSE (fallback JSON utuh).
private func aiStreamLines(_ request: URLRequest,
                           config: AIProviderConfig,
                           onLine: (String) throws -> Void)
    async throws -> String {
    let (bytes, response) = try await URLSession.shared.bytes(for: request)
    let code = (response as? HTTPURLResponse)?.statusCode ?? 0
    var raw = ""
    var sawSSE = false
    for try await line in bytes.lines {
        if Task.isCancelled { throw CancellationError() }
        if code >= 400 {
            raw += line + "\n"
            continue
        }
        if line.hasPrefix("data:") || line.hasPrefix("event:") {
            sawSSE = true
            try onLine(line)
        } else if !sawSSE {
            raw += line + "\n"
        }
    }
    if code >= 400 { throw aiHTTPError(code, raw, config: config) }
    return sawSSE ? "" : raw
}

// config nil = provider+model chat saat ini (jalur satu
// model lama, perilaku persis sama; key dari pemanggil).
// config terisi = provider/model/key peran Multi Agent itu,
// tanpa mengubah provider aktif chat. tools nil/kosong =
// field tools/tool_choice TIDAK dikirim sama sekali
// (Perencana/Reviewer tanpa tool; sebagian provider menolak
// tools kosong).
func aiCallProvider(system: String, history: [[String: Any]],
                    tools: [[String: Any]]?, key: String,
                    config: AIProviderConfig? = nil,
                    onText: @escaping (String) -> Void,
                    onReasoning: @escaping (String) -> Void = { _ in })
    async throws -> AIReply {
    var resolved = config ?? AIProviderConfig.current
    if config == nil { resolved.apiKey = key }
    let effectiveTools = (tools?.isEmpty ?? true) ? nil : tools
    if resolved.isClaude {
        return try await aiCallClaude(
            system: system, history: history,
            tools: effectiveTools, config: resolved,
            onText: onText, onReasoning: onReasoning)
    }
    return try await aiCallOpenAICompatible(
        system: system, history: history, tools: effectiveTools,
        config: resolved, onText: onText,
        onReasoning: onReasoning)
}

// Gemini native melaporkan usageMetadata; normalisasi ke bentuk
// usage OpenAI-compatible. Tanpa field itu = nil (tidak ditebak).
func aiNormalizedUsage(_ json: [String: Any]) -> [String: Any]? {
    if let u = json["usage"] as? [String: Any], !u.isEmpty {
        return u
    }
    guard let m = json["usageMetadata"] as? [String: Any] else {
        return nil
    }
    let input = (m["promptTokenCount"] as? Int) ?? 0
    let output = (m["candidatesTokenCount"] as? Int) ?? 0
    return [
        "prompt_tokens": input,
        "completion_tokens": output,
        "cached_tokens": (m["cachedContentTokenCount"] as? Int) ?? 0,
        "total_tokens": (m["totalTokenCount"] as? Int)
            ?? (input + output),
    ]
}

// MARK: OpenAI-compatible (ArxPays/OpenAI/Gemini/Custom)

private func aiCallOpenAICompatible(
    system: String, history: [[String: Any]],
    tools: [[String: Any]]?, config: AIProviderConfig,
    onText: @escaping (String) -> Void,
    onReasoning: @escaping (String) -> Void) async throws -> AIReply {
    let base = aiBaseTrimmed(config)
    guard let url = URL(string: base + "/chat/completions") else {
        throw RemoteError.message(
            "Base URL tidak valid: \(config.baseURL)")
    }
    var messages: [[String: Any]] = [["role": "system",
                                      "content": system]]
    messages += history
    var body: [String: Any] = ["model": config.model,
                               "messages": messages,
                               "stream": true]
    // include_usage hanya untuk preset resmi; provider custom/
    // ArxPays belum tentu menerima field ini.
    if config.providerId == "openai"
        || config.providerId == "gemini" {
        body["stream_options"] = ["include_usage": true]
    }
    if let tools {
        body["tools"] = tools
        body["tool_choice"] = "auto"
    }
    var request = URLRequest(url: url)
    request.httpMethod = "POST"
    request.timeoutInterval = 300
    request.setValue("application/json", forHTTPHeaderField: "Content-Type")
    request.setValue("Bearer \(config.apiKey)",
                     forHTTPHeaderField: "Authorization")
    request.httpBody = try JSONSerialization.data(withJSONObject: body)

    var content = ""
    var reasoning = ""
    var toolCalls: [Int: [String: Any]] = [:]
    var usage: [String: Any]?
    var images: [[String: Any]] = []
    let raw = try await aiStreamLines(request, config: config) { line in
        guard line.hasPrefix("data:") else { return }
        let payload = String(line.dropFirst(5))
            .trimmingCharacters(in: .whitespaces)
        if payload == "[DONE]" || payload.isEmpty { return }
        guard let chunk = try? JSONSerialization.jsonObject(
            with: Data(payload.utf8)) as? [String: Any] else { return }
        if let u = aiNormalizedUsage(chunk) { usage = u }
        guard let choice = (chunk["choices"] as? [[String: Any]])?.first
        else { return }
        let delta = (choice["delta"] as? [String: Any])
            ?? (choice["message"] as? [String: Any]) ?? [:]
        // Reasoning field terpisah (DeepSeek/Qwen reasoning_content,
        // sebagian provider reasoning/thinking): jangan campur content.
        for key in ["reasoning_content", "reasoning", "thinking"] {
            if let piece = delta[key] as? String, !piece.isEmpty {
                reasoning += piece
                onReasoning(reasoning)
            }
        }
        if let piece = delta["content"] as? String, !piece.isEmpty {
            content += piece
            onText(content)
        }
        if let parts = delta["content"] as? [[String: Any]] {
            for part in parts {
                let partType = (part["type"] as? String) ?? ""
                if partType == "thinking" || partType == "reasoning"
                    || (part["thought"] as? Bool) == true {
                    // Part thought Gemini / thinking: reasoning saja.
                    let piece = (part["thinking"] as? String)
                        ?? (part["text"] as? String) ?? ""
                    if !piece.isEmpty {
                        reasoning += piece
                        onReasoning(reasoning)
                    }
                    continue
                }
                if let t = part["text"] as? String, !t.isEmpty {
                    content += t
                    onText(content)
                }
                if let img = part["image_url"] as? [String: Any] {
                    images.append(["image_url": img])
                }
            }
        }
        if let imgs = delta["images"] as? [[String: Any]] {
            images += imgs
        }
        for call in (delta["tool_calls"] as? [[String: Any]]) ?? [] {
            let idx = (call["index"] as? Int) ?? toolCalls.count
            var entry = toolCalls[idx] ?? [
                "id": "", "type": "function",
                "function": ["name": "", "arguments": ""] as [String: Any],
            ]
            if let id = call["id"] as? String, !id.isEmpty {
                entry["id"] = id
            }
            var fn = (entry["function"] as? [String: Any]) ?? [:]
            let deltaFn = (call["function"] as? [String: Any]) ?? [:]
            if let name = deltaFn["name"] as? String, !name.isEmpty {
                fn["name"] = ((fn["name"] as? String) ?? "") + name
            }
            if let args = deltaFn["arguments"] as? String {
                fn["arguments"] = ((fn["arguments"] as? String) ?? "") + args
            }
            entry["function"] = fn
            toolCalls[idx] = entry
        }
    }
    if !raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
        // Server mengabaikan stream: JSON utuh seperti sebelumnya.
        guard let json = try? JSONSerialization.jsonObject(
            with: Data(raw.utf8)) as? [String: Any],
              let message = (json["choices"] as? [[String: Any]])?
                  .first?["message"] as? [String: Any] else {
            throw RemoteError.message(
                "Respons \(config.providerName) tidak bisa dibaca. "
                + "Cek Base URL dan nama model di Model Settings.")
        }
        return AIReply(message: message,
                       usage: aiNormalizedUsage(json),
                       reasoning: aiMessageReasoningText(message))
    }
    var message: [String: Any] = ["role": "assistant",
                                  "content": content]
    if !images.isEmpty { message["images"] = images }
    let calls = toolCalls.keys.sorted().map { idx -> [String: Any] in
        var call = toolCalls[idx] ?? [:]
        if ((call["id"] as? String) ?? "").isEmpty {
            call["id"] = "call_\(idx)"
        }
        return call
    }
    if !calls.isEmpty { message["tool_calls"] = calls }
    return AIReply(message: message, usage: usage,
                   reasoning: reasoning.trimmingCharacters(
                       in: .whitespacesAndNewlines))
}

// MARK: Claude Anthropic Messages API

private func aiClaudeEndpoint(_ path: String,
                              config: AIProviderConfig) -> URL? {
    let base = aiBaseTrimmed(config)
    if base.hasSuffix("/v1") { return URL(string: base + path) }
    return URL(string: base + "/v1" + path)
}

private func aiClaudeHeaders(_ request: inout URLRequest, key: String) {
    request.setValue(key, forHTTPHeaderField: "x-api-key")
    request.setValue("2023-06-01",
                     forHTTPHeaderField: "anthropic-version")
    request.setValue("application/json", forHTTPHeaderField: "Content-Type")
}

// JSON schema Anthropic lebih ketat: type object wajib properties.
private func aiClaudeSchema(_ value: Any) -> Any {
    if var dict = value as? [String: Any] {
        for (k, v) in dict { dict[k] = aiClaudeSchema(v) }
        if (dict["type"] as? String) == "object",
           dict["properties"] == nil {
            dict["properties"] = [String: Any]()
        }
        return dict
    }
    if let arr = value as? [Any] { return arr.map(aiClaudeSchema) }
    return value
}

// Riwayat format OpenAI -> pesan Anthropic (alternating role,
// tool_result digabung dalam satu pesan user).
private func aiClaudeMessages(
    _ history: [[String: Any]]) -> [[String: Any]] {
    var out: [[String: Any]] = []
    func append(role: String, blocks: [[String: Any]]) {
        guard !blocks.isEmpty else { return }
        if var last = out.last, (last["role"] as? String) == role {
            var content = (last["content"] as? [[String: Any]]) ?? []
            content += blocks
            last["content"] = content
            out[out.count - 1] = last
        } else {
            out.append(["role": role, "content": blocks])
        }
    }
    for message in history {
        let role = (message["role"] as? String) ?? "user"
        switch role {
        case "tool":
            append(role: "user", blocks: [[
                "type": "tool_result",
                "tool_use_id": (message["tool_call_id"] as? String) ?? "",
                "content": (message["content"] as? String) ?? "",
            ]])
        case "assistant":
            var blocks: [[String: Any]] = []
            let text = aiMessageContentText(message)
            // Gambar hasil generate tidak dikirim balik ke Claude
            // sebagai teks markdown raksasa; cukup teksnya.
            let plain = text.components(separatedBy: "\n\n![")
                .first ?? text
            if !plain.isEmpty {
                blocks.append(["type": "text", "text": plain])
            }
            for call in (message["tool_calls"] as? [[String: Any]]) ?? [] {
                let fn = (call["function"] as? [String: Any]) ?? [:]
                let argsText = (fn["arguments"] as? String) ?? "{}"
                let input = (try? JSONSerialization.jsonObject(
                    with: Data(argsText.utf8))) as? [String: Any] ?? [:]
                blocks.append([
                    "type": "tool_use",
                    "id": (call["id"] as? String) ?? "toolu_0",
                    "name": (fn["name"] as? String) ?? "run_script",
                    "input": input,
                ])
            }
            append(role: "assistant", blocks: blocks)
        default:  // user
            var blocks: [[String: Any]] = []
            if let text = message["content"] as? String {
                if !text.isEmpty {
                    blocks.append(["type": "text", "text": text])
                }
            } else if let parts = message["content"] as? [[String: Any]] {
                for part in parts {
                    if let t = part["text"] as? String, !t.isEmpty {
                        blocks.append(["type": "text", "text": t])
                    } else if let img = part["image_url"] as? [String: Any],
                              let url = img["url"] as? String {
                        if url.hasPrefix("data:"),
                           let comma = url.firstIndex(of: ",") {
                            let dataStart = url.index(
                                url.startIndex, offsetBy: 5)
                            let header = String(url[dataStart..<comma])
                            let mime = header
                                .components(separatedBy: ";").first
                                ?? "image/jpeg"
                            blocks.append([
                                "type": "image",
                                "source": [
                                    "type": "base64",
                                    "media_type": mime,
                                    "data": String(
                                        url[url.index(after: comma)...]),
                                ],
                            ])
                        } else {
                            blocks.append([
                                "type": "image",
                                "source": ["type": "url", "url": url],
                            ])
                        }
                    }
                }
            }
            append(role: "user", blocks: blocks)
        }
    }
    // Anthropic wajib pesan pertama user.
    while let first = out.first,
          (first["role"] as? String) != "user" {
        out.removeFirst()
    }
    return out
}

private func aiCallClaude(
    system: String, history: [[String: Any]],
    tools: [[String: Any]]?, config: AIProviderConfig,
    onText: @escaping (String) -> Void,
    onReasoning: @escaping (String) -> Void) async throws -> AIReply {
    guard let url = aiClaudeEndpoint("/messages",
                                     config: config) else {
        throw RemoteError.message(
            "Base URL tidak valid: \(config.baseURL)")
    }
    var body: [String: Any] = [
        "model": config.model,
        "max_tokens": 8192,
        "system": system,
        "messages": aiClaudeMessages(history),
        "stream": true,
    ]
    if let tools {
        body["tools"] = tools.map { tool -> [String: Any] in
            let fn = (tool["function"] as? [String: Any]) ?? [:]
            return [
                "name": (fn["name"] as? String) ?? "",
                "description": (fn["description"] as? String) ?? "",
                "input_schema": aiClaudeSchema(
                    fn["parameters"] ?? ["type": "object"]),
            ]
        }
        body["tool_choice"] = ["type": "auto"]
    }
    var request = URLRequest(url: url)
    request.httpMethod = "POST"
    request.timeoutInterval = 300
    aiClaudeHeaders(&request, key: config.apiKey)
    request.httpBody = try JSONSerialization.data(withJSONObject: body)

    var content = ""
    var reasoning = ""
    var blocks: [Int: [String: Any]] = [:]  // tool_use per index
    var inputTokens = 0
    var outputTokens = 0
    var cachedTokens = 0
    var sawUsage = false
    let raw = try await aiStreamLines(request, config: config) { line in
        guard line.hasPrefix("data:") else { return }
        let payload = String(line.dropFirst(5))
            .trimmingCharacters(in: .whitespaces)
        guard let event = try? JSONSerialization.jsonObject(
            with: Data(payload.utf8)) as? [String: Any] else { return }
        switch (event["type"] as? String) ?? "" {
        case "message_start":
            let u = ((event["message"] as? [String: Any])?["usage"]
                as? [String: Any]) ?? [:]
            if !u.isEmpty { sawUsage = true }
            inputTokens = (u["input_tokens"] as? Int) ?? 0
            cachedTokens = (u["cache_read_input_tokens"] as? Int) ?? 0
            inputTokens += cachedTokens
                + ((u["cache_creation_input_tokens"] as? Int) ?? 0)
        case "content_block_start":
            let idx = (event["index"] as? Int) ?? blocks.count
            let block = (event["content_block"] as? [String: Any]) ?? [:]
            if (block["type"] as? String) == "thinking",
               let piece = block["thinking"] as? String,
               !piece.isEmpty {
                reasoning += piece
                onReasoning(reasoning)
            }
            if (block["type"] as? String) == "tool_use" {
                blocks[idx] = [
                    "id": (block["id"] as? String) ?? "toolu_\(idx)",
                    "name": (block["name"] as? String) ?? "",
                    "json": "",
                ]
            }
        case "content_block_delta":
            let idx = (event["index"] as? Int) ?? -1
            let delta = (event["delta"] as? [String: Any]) ?? [:]
            if (delta["type"] as? String) == "thinking_delta",
               let piece = delta["thinking"] as? String,
               !piece.isEmpty {
                reasoning += piece
                onReasoning(reasoning)
            } else if (delta["type"] as? String) == "text_delta",
               let piece = delta["text"] as? String, !piece.isEmpty {
                content += piece
                onText(content)
            } else if (delta["type"] as? String) == "input_json_delta",
                      let piece = delta["partial_json"] as? String,
                      var block = blocks[idx] {
                block["json"] = ((block["json"] as? String) ?? "") + piece
                blocks[idx] = block
            }
        case "message_delta":
            let u = (event["usage"] as? [String: Any]) ?? [:]
            if !u.isEmpty { sawUsage = true }
            outputTokens = (u["output_tokens"] as? Int) ?? outputTokens
        case "error":
            let msg = ((event["error"] as? [String: Any])?["message"]
                as? String) ?? "error streaming Claude"
            throw RemoteError.message("Claude: \(msg)")
        default:
            break
        }
    }
    var message: [String: Any] = ["role": "assistant",
                                  "content": content]
    if !raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
        // Fallback JSON utuh Messages API.
        guard let json = try? JSONSerialization.jsonObject(
            with: Data(raw.utf8)) as? [String: Any] else {
            throw RemoteError.message(
                "Respons Claude tidak bisa dibaca. Cek Base URL "
                + "dan nama model di Model Settings.")
        }
        var text = ""
        var calls: [[String: Any]] = []
        for block in (json["content"] as? [[String: Any]]) ?? [] {
            if (block["type"] as? String) == "thinking" {
                reasoning += (block["thinking"] as? String) ?? ""
            } else if (block["type"] as? String) == "text" {
                text += (block["text"] as? String) ?? ""
            } else if (block["type"] as? String) == "tool_use" {
                let input = (block["input"] as? [String: Any]) ?? [:]
                let args = (try? JSONSerialization.data(
                    withJSONObject: input))
                    .flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
                calls.append([
                    "id": (block["id"] as? String) ?? "toolu_0",
                    "type": "function",
                    "function": [
                        "name": (block["name"] as? String) ?? "",
                        "arguments": args,
                    ],
                ])
            }
        }
        message["content"] = text
        if !calls.isEmpty { message["tool_calls"] = calls }
        guard let u = json["usage"] as? [String: Any],
              !u.isEmpty else {
            return AIReply(message: message, usage: nil,
                           reasoning: reasoning.trimmingCharacters(
                               in: .whitespacesAndNewlines))
        }
        let inp = ((u["input_tokens"] as? Int) ?? 0)
            + ((u["cache_read_input_tokens"] as? Int) ?? 0)
            + ((u["cache_creation_input_tokens"] as? Int) ?? 0)
        let out = (u["output_tokens"] as? Int) ?? 0
        return AIReply(message: message, usage: [
            "prompt_tokens": inp, "completion_tokens": out,
            "cached_tokens": (u["cache_read_input_tokens"] as? Int) ?? 0,
            "total_tokens": inp + out,
        ], reasoning: reasoning.trimmingCharacters(
            in: .whitespacesAndNewlines))
    }
    let calls = blocks.keys.sorted().map { idx -> [String: Any] in
        let block = blocks[idx] ?? [:]
        let json = (block["json"] as? String) ?? ""
        return [
            "id": (block["id"] as? String) ?? "toolu_\(idx)",
            "type": "function",
            "function": [
                "name": (block["name"] as? String) ?? "",
                "arguments": json.isEmpty ? "{}" : json,
            ],
        ]
    }
    if !calls.isEmpty { message["tool_calls"] = calls }
    // Tanpa event usage dari Anthropic = tidak dilaporkan server.
    return AIReply(message: message, usage: sawUsage ? [
        "prompt_tokens": inputTokens,
        "completion_tokens": outputTokens,
        "cached_tokens": cachedTokens,
        "total_tokens": inputTokens + outputTokens,
    ] : nil, reasoning: reasoning.trimmingCharacters(
        in: .whitespacesAndNewlines))
}

// Daftar model dari API provider bila mendukung; gagal/kosong =
// user tambah manual (fallback di Model Settings).
func aiFetchProviderModels() async throws -> [String] {
    let config = AIProviderConfig.current
    let key = config.apiKey.trimmingCharacters(in: .whitespaces)
    let url: URL?
    if config.isClaude {
        url = aiClaudeEndpoint("/models", config: config)
    } else {
        url = URL(string: aiBaseTrimmed(config) + "/models")
    }
    guard let url else {
        throw RemoteError.message("Base URL tidak valid")
    }
    var request = URLRequest(url: url)
    request.timeoutInterval = 30
    if config.isClaude {
        aiClaudeHeaders(&request, key: key)
    } else if !key.isEmpty {
        request.setValue("Bearer \(key)",
                         forHTTPHeaderField: "Authorization")
    }
    let (data, response) = try await URLSession.shared.data(for: request)
    let code = (response as? HTTPURLResponse)?.statusCode ?? 0
    guard code < 400 else {
        throw aiHTTPError(code,
                          String(data: data, encoding: .utf8) ?? "",
                          config: config)
    }
    let json = (try? JSONSerialization.jsonObject(with: data))
        as? [String: Any] ?? [:]
    let list = (json["data"] as? [[String: Any]]) ?? []
    return list.compactMap { $0["id"] as? String }.sorted()
}
