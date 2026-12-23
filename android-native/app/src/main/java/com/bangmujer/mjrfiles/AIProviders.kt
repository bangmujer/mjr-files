package com.bangmujer.mjrfiles

import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.withContext
import org.json.JSONArray
import org.json.JSONObject
import java.io.BufferedReader
import java.io.InputStreamReader
import java.net.HttpURLConnection
import java.net.URL
import java.util.UUID

// Provider AI Android: ArxPays (default lama), ChatGPT OpenAI,
// Gemini (endpoint OpenAI-compatible Google), Claude Anthropic
// (Messages API, x-api-key + anthropic-version, tool use
// diterjemahkan), Custom OpenAI-compatible. Semua dinormalisasi
// ke bentuk OpenAI (choices/message/tool_calls + usage) supaya
// loop alat + persetujuan per tool tidak berubah. Streaming SSE;
// server yang membalas JSON utuh tetap diterima. Base URL/model/
// key tersimpan per provider (AISettings), tidak dilog.

data class AIProviderPreset(
    val id: String, val name: String, val defaultBase: String,
    val defaultModel: String, val defaultModels: List<String>,
    val note: String
)

val AI_PROVIDERS = listOf(
    AIProviderPreset("arxpays", "ArxPays", "https://arxpay.my.id/v1",
        "deepseek-v4.1-flash-1214-uncensored",
        listOf("deepseek-v4.1-flash-1214-uncensored", "qwen4-35b-abliterated"),
        "OpenAI-compatible, auth Bearer. Default lama, key/model " +
            "tersimpanmu tetap di sini."),
    AIProviderPreset("openai", "ChatGPT (OpenAI)",
        "https://api.openai.com/v1", "gpt-4o",
        listOf("gpt-4o", "gpt-4o-mini", "o4-mini"),
        "API OpenAI resmi, auth Bearer. Key dari " +
            "platform.openai.com (bukan langganan ChatGPT)."),
    AIProviderPreset("gemini", "Gemini (Google)",
        "https://generativelanguage.googleapis.com/v1beta/openai",
        "gemini-2.5-flash",
        listOf("gemini-2.5-flash", "gemini-2.5-pro", "gemini-2.0-flash"),
        "Endpoint OpenAI-compatible Google, auth Bearer dengan " +
            "API key AI Studio."),
    AIProviderPreset("claude", "Claude (Anthropic)",
        "https://api.anthropic.com", "claude-sonnet-4-5",
        listOf("claude-sonnet-4-5", "claude-opus-4-5", "claude-haiku-4-5"),
        "Messages API Anthropic, auth x-api-key + " +
            "anthropic-version. Tool use diterjemahkan otomatis; " +
            "gambar lampiran dikirim sebagai image block."),
    AIProviderPreset("custom", "Custom (OpenAI-compatible)",
        "https://api.example.com/v1", "", emptyList(),
        "Provider OpenAI-compatible apa pun: isi Base URL " +
            "sendiri, auth Bearer.")
)

fun aiPreset(settings: AISettings): AIProviderPreset =
    AI_PROVIDERS.firstOrNull { it.id == settings.provider }
        ?: AI_PROVIDERS[0]

// Isi pesan asisten -> teks markdown, termasuk content array dan
// field images (hasil generate gambar beberapa provider).
fun aiMessageContentText(message: JSONObject): String {
    var text = ""
    val content = message.opt("content")
    when (content) {
        is String -> text = content
        is JSONArray -> {
            for (i in 0 until content.length()) {
                val part = content.optJSONObject(i) ?: continue
                val partType = part.optString("type")
                if (partType == "thinking" || partType == "reasoning" ||
                    part.optBoolean("thought")) {
                    continue // reasoning dipisah, bukan jawaban
                }
                val t = part.optString("text")
                if (t.isNotEmpty()) text += t
                val img = part.optJSONObject("image_url")
                if (img != null && img.optString("url").isNotEmpty()) {
                    text += "\n\n![gambar](${img.optString("url")})"
                }
                val src = part.optJSONObject("source")
                if (src != null && src.optString("data").isNotEmpty()) {
                    val mime = src.optString("media_type", "image/png")
                    text += "\n\n![gambar](data:$mime;base64," +
                        "${src.optString("data")})"
                }
            }
        }
    }
    val images = message.optJSONArray("images")
    if (images != null) {
        for (i in 0 until images.length()) {
            val img = images.optJSONObject(i) ?: continue
            val url = img.optJSONObject("image_url")?.optString("url")
                ?.takeIf { it.isNotEmpty() } ?: img.optString("url")
            if (url.isNotEmpty()) {
                text += "\n\n![gambar hasil generate]($url)"
            }
        }
    }
    return text.trim()
}

// Reasoning terpisah: field reasoning_content/reasoning/thinking
// atau content part thought/thinking (Gemini/Claude). Provider
// yang mencampur ke content tanpa field terpisah tidak ditebak.
fun aiMessageReasoningText(message: JSONObject): String {
    for (key in listOf("reasoning_content", "reasoning", "thinking")) {
        val v = message.optString(key)
        if (v.isNotBlank()) return v.trim()
    }
    var out = ""
    val parts = message.optJSONArray("content")
    if (parts != null) {
        for (i in 0 until parts.length()) {
            val part = parts.optJSONObject(i) ?: continue
            val partType = part.optString("type")
            if (partType == "thinking" || partType == "reasoning" ||
                part.optBoolean("thought")) {
                out += part.optString("thinking")
                    .ifEmpty { part.optString("text") }
            }
        }
    }
    return out.trim()
}

private fun aiBaseTrimmed(settings: AISettings): String =
    settings.baseUrl.trim().trimEnd('/')

private fun aiHTTPError(settings: AISettings, code: Int,
                        raw: String): RemoteException {
    var detail = raw
    try {
        val msg = JSONObject(raw).optJSONObject("error")
            ?.optString("message")
        if (!msg.isNullOrBlank()) detail = msg
    } catch (e: Exception) { }
    return RemoteException("HTTP $code dari ${aiPreset(settings).name} " +
        "(${settings.providerHost}): ${detail.take(400)}")
}

// POST streaming; onLine dipanggil per baris SSE. Mengembalikan
// teks mentah bila respons bukan SSE (fallback JSON utuh).
private suspend fun aiStreamPost(
    settings: AISettings, url: String, headers: Map<String, String>,
    body: JSONObject, onLine: (String) -> Unit
): String = withContext(Dispatchers.IO) {
    val conn = URL(url).openConnection() as HttpURLConnection
    conn.requestMethod = "POST"
    conn.connectTimeout = 30000
    conn.readTimeout = 300000
    conn.doOutput = true
    conn.setRequestProperty("Content-Type", "application/json")
    for ((k, v) in headers) conn.setRequestProperty(k, v)
    conn.outputStream.use {
        it.write(body.toString().toByteArray(Charsets.UTF_8))
    }
    val code = conn.responseCode
    val stream = if (code >= 400) conn.errorStream else conn.inputStream
    val raw = StringBuilder()
    var sawSSE = false
    if (stream != null) {
        BufferedReader(InputStreamReader(stream, Charsets.UTF_8)).use { r ->
            while (true) {
                currentCoroutineContext().ensureActive()
                val line = r.readLine() ?: break
                if (code >= 400) {
                    raw.append(line).append("\n")
                } else if (line.startsWith("data:") ||
                    line.startsWith("event:")) {
                    sawSSE = true
                    onLine(line)
                } else if (!sawSSE) {
                    raw.append(line).append("\n")
                }
            }
        }
    }
    if (code >= 400) throw aiHTTPError(settings, code, raw.toString())
    if (sawSSE) "" else raw.toString()
}

suspend fun aiCallProvider(
    settings: AISettings, system: String, history: List<JSONObject>,
    tools: JSONArray?, key: String, onText: (String) -> Unit,
    onReasoning: (String) -> Unit = {}
): JSONObject {
    return if (settings.provider == "claude") {
        aiCallClaude(settings, system, history, tools, key, onText,
            onReasoning)
    } else {
        aiCallOpenAICompatible(settings, system, history, tools, key,
            onText, onReasoning)
    }
}

// Gemini native melaporkan usageMetadata; normalisasi ke bentuk
// usage OpenAI-compatible. Tanpa field itu = null (tidak ditebak).
private fun aiNormalizedUsage(json: JSONObject): JSONObject? {
    json.optJSONObject("usage")?.let {
        if (it.length() > 0) return it
    }
    val m = json.optJSONObject("usageMetadata") ?: return null
    val input = m.optLong("promptTokenCount")
    val output = m.optLong("candidatesTokenCount")
    return JSONObject().put("prompt_tokens", input)
        .put("completion_tokens", output)
        .put("cached_tokens", m.optLong("cachedContentTokenCount"))
        .put("total_tokens",
            if (m.has("totalTokenCount")) m.optLong("totalTokenCount")
            else input + output)
}

private suspend fun aiCallOpenAICompatible(
    settings: AISettings, system: String, history: List<JSONObject>,
    tools: JSONArray?, key: String, onText: (String) -> Unit,
    onReasoning: (String) -> Unit
): JSONObject {
    val messages = JSONArray()
    messages.put(JSONObject().put("role", "system").put("content", system))
    for (m in history) messages.put(m)
    val body = JSONObject().put("model", settings.model)
        .put("messages", messages).put("stream", true)
    if (settings.provider == "openai" || settings.provider == "gemini") {
        body.put("stream_options",
            JSONObject().put("include_usage", true))
    }
    if (tools != null) {
        body.put("tools", tools)
        body.put("tool_choice", "auto")
    }
    var content = ""
    var reasoning = ""
    val toolCalls = sortedMapOf<Int, JSONObject>()
    var usage: JSONObject? = null
    val images = JSONArray()
    val raw = aiStreamPost(
        settings, aiBaseTrimmed(settings) + "/chat/completions",
        mapOf("Authorization" to "Bearer $key"), body) { line ->
        if (!line.startsWith("data:")) return@aiStreamPost
        val payload = line.drop(5).trim()
        if (payload == "[DONE]" || payload.isEmpty()) return@aiStreamPost
        val chunk = try { JSONObject(payload) }
            catch (e: Exception) { return@aiStreamPost }
        aiNormalizedUsage(chunk)?.let { usage = it }
        val choice = chunk.optJSONArray("choices")?.optJSONObject(0)
            ?: return@aiStreamPost
        val delta = choice.optJSONObject("delta")
            ?: choice.optJSONObject("message") ?: return@aiStreamPost
        for (key in listOf("reasoning_content", "reasoning",
            "thinking")) {
            val piece = delta.optString(key)
            if (piece.isNotEmpty()) {
                reasoning += piece
                onReasoning(reasoning)
            }
        }
        val piece = delta.optString("content")
        if (piece.isNotEmpty()) {
            content += piece
            onText(content)
        }
        val parts = delta.optJSONArray("content")
        if (parts != null) {
            for (i in 0 until parts.length()) {
                val part = parts.optJSONObject(i) ?: continue
                val partType = part.optString("type")
                if (partType == "thinking" || partType == "reasoning" ||
                    part.optBoolean("thought")) {
                    val piece = part.optString("thinking")
                        .ifEmpty { part.optString("text") }
                    if (piece.isNotEmpty()) {
                        reasoning += piece
                        onReasoning(reasoning)
                    }
                    continue
                }
                val t = part.optString("text")
                if (t.isNotEmpty()) {
                    content += t
                    onText(content)
                }
                part.optJSONObject("image_url")?.let {
                    images.put(JSONObject().put("image_url", it))
                }
            }
        }
        delta.optJSONArray("images")?.let { imgs ->
            for (i in 0 until imgs.length()) images.put(imgs.opt(i))
        }
        val calls = delta.optJSONArray("tool_calls")
        if (calls != null) {
            for (i in 0 until calls.length()) {
                val call = calls.optJSONObject(i) ?: continue
                val idx = if (call.has("index")) call.optInt("index")
                    else toolCalls.size
                val entry = toolCalls.getOrPut(idx) {
                    JSONObject().put("id", "").put("type", "function")
                        .put("function", JSONObject().put("name", "")
                            .put("arguments", ""))
                }
                val id = call.optString("id")
                if (id.isNotEmpty()) entry.put("id", id)
                val fn = entry.optJSONObject("function")!!
                val deltaFn = call.optJSONObject("function")
                if (deltaFn != null) {
                    val name = deltaFn.optString("name")
                    if (name.isNotEmpty()) {
                        fn.put("name", fn.optString("name") + name)
                    }
                    val args = deltaFn.optString("arguments")
                    if (args.isNotEmpty()) {
                        fn.put("arguments",
                            fn.optString("arguments") + args)
                    }
                }
            }
        }
    }
    if (raw.isNotBlank()) {
        val json = try { JSONObject(raw) } catch (e: Exception) {
            throw RemoteException("Respons ${aiPreset(settings).name} " +
                "tidak bisa dibaca. Cek Base URL dan nama model di " +
                "Model Settings.")
        }
        aiNormalizedUsage(json)?.let { json.put("usage", it) }
        json.optJSONArray("choices")?.optJSONObject(0)
            ?.optJSONObject("message")?.let { msg ->
                val r = aiMessageReasoningText(msg)
                if (r.isNotEmpty()) json.put("reasoning", r)
            }
        if (json.optJSONArray("choices")?.optJSONObject(0)
                ?.optJSONObject("message") == null) {
            throw RemoteException("Respons ${aiPreset(settings).name} " +
                "tidak berisi choices/message. Cek Base URL dan " +
                "nama model di Model Settings.")
        }
        return json
    }
    val message = JSONObject().put("role", "assistant")
        .put("content", content)
    if (images.length() > 0) message.put("images", images)
    if (toolCalls.isNotEmpty()) {
        val calls = JSONArray()
        for ((idx, call) in toolCalls) {
            if (call.optString("id").isEmpty()) call.put("id", "call_$idx")
            calls.put(call)
        }
        message.put("tool_calls", calls)
    }
    val reply = JSONObject().put("choices",
        JSONArray().put(JSONObject().put("message", message)))
    usage?.let { reply.put("usage", it) }
    if (reasoning.isNotBlank()) reply.put("reasoning", reasoning.trim())
    return reply
}

// --- Claude Anthropic Messages API ---

private fun aiClaudeURL(settings: AISettings, path: String): String {
    val base = aiBaseTrimmed(settings)
    return if (base.endsWith("/v1")) base + path else base + "/v1" + path
}

private fun aiClaudeSchema(value: Any?): Any? {
    return when (value) {
        is JSONObject -> {
            val out = JSONObject()
            val keys = value.keys()
            while (keys.hasNext()) {
                val k = keys.next()
                out.put(k, aiClaudeSchema(value.opt(k)))
            }
            if (out.optString("type") == "object" &&
                !out.has("properties")) {
                out.put("properties", JSONObject())
            }
            out
        }
        is JSONArray -> {
            val out = JSONArray()
            for (i in 0 until value.length()) {
                out.put(aiClaudeSchema(value.opt(i)))
            }
            out
        }
        else -> value
    }
}

private fun aiClaudeMessages(history: List<JSONObject>): JSONArray {
    val out = mutableListOf<JSONObject>()
    fun append(role: String, blocks: JSONArray) {
        if (blocks.length() == 0) return
        val last = out.lastOrNull()
        if (last != null && last.optString("role") == role) {
            val content = last.optJSONArray("content") ?: JSONArray()
            for (i in 0 until blocks.length()) content.put(blocks.opt(i))
            last.put("content", content)
        } else {
            out.add(JSONObject().put("role", role).put("content", blocks))
        }
    }
    for (message in history) {
        when (message.optString("role", "user")) {
            "tool" -> append("user", JSONArray().put(JSONObject()
                .put("type", "tool_result")
                .put("tool_use_id", message.optString("tool_call_id"))
                .put("content", message.optString("content"))))
            "assistant" -> {
                val blocks = JSONArray()
                val plain = aiMessageContentText(message)
                    .substringBefore("\n\n![")
                if (plain.isNotEmpty()) {
                    blocks.put(JSONObject().put("type", "text")
                        .put("text", plain))
                }
                val calls = message.optJSONArray("tool_calls")
                if (calls != null) {
                    for (i in 0 until calls.length()) {
                        val call = calls.optJSONObject(i) ?: continue
                        val fn = call.optJSONObject("function")
                        val input = try {
                            JSONObject(fn?.optString("arguments") ?: "{}")
                        } catch (e: Exception) { JSONObject() }
                        blocks.put(JSONObject().put("type", "tool_use")
                            .put("id", call.optString("id", "toolu_0"))
                            .put("name",
                                fn?.optString("name") ?: "run_script")
                            .put("input", input))
                    }
                }
                append("assistant", blocks)
            }
            else -> {
                val blocks = JSONArray()
                val content = message.opt("content")
                when (content) {
                    is String -> if (content.isNotEmpty()) {
                        blocks.put(JSONObject().put("type", "text")
                            .put("text", content))
                    }
                    is JSONArray -> {
                        for (i in 0 until content.length()) {
                            val part = content.optJSONObject(i) ?: continue
                            val t = part.optString("text")
                            if (t.isNotEmpty()) {
                                blocks.put(JSONObject().put("type", "text")
                                    .put("text", t))
                            }
                            val url = part.optJSONObject("image_url")
                                ?.optString("url") ?: ""
                            if (url.startsWith("data:") &&
                                url.contains(",")) {
                                val mime = url.substring(5)
                                    .substringBefore(",")
                                    .substringBefore(";")
                                    .ifEmpty { "image/jpeg" }
                                blocks.put(JSONObject()
                                    .put("type", "image")
                                    .put("source", JSONObject()
                                        .put("type", "base64")
                                        .put("media_type", mime)
                                        .put("data",
                                            url.substringAfter(","))))
                            } else if (url.isNotEmpty()) {
                                blocks.put(JSONObject()
                                    .put("type", "image")
                                    .put("source", JSONObject()
                                        .put("type", "url")
                                        .put("url", url)))
                            }
                        }
                    }
                }
                append("user", blocks)
            }
        }
    }
    while (out.isNotEmpty() && out.first().optString("role") != "user") {
        out.removeAt(0)
    }
    val arr = JSONArray()
    for (m in out) arr.put(m)
    return arr
}

private suspend fun aiCallClaude(
    settings: AISettings, system: String, history: List<JSONObject>,
    tools: JSONArray?, key: String, onText: (String) -> Unit,
    onReasoning: (String) -> Unit
): JSONObject {
    val body = JSONObject().put("model", settings.model)
        .put("max_tokens", 8192).put("system", system)
        .put("messages", aiClaudeMessages(history))
        .put("stream", true)
    if (tools != null) {
        val claudeTools = JSONArray()
        for (i in 0 until tools.length()) {
            val fn = tools.optJSONObject(i)?.optJSONObject("function")
                ?: continue
            claudeTools.put(JSONObject()
                .put("name", fn.optString("name"))
                .put("description", fn.optString("description"))
                .put("input_schema", aiClaudeSchema(
                    fn.optJSONObject("parameters")
                        ?: JSONObject().put("type", "object"))))
        }
        body.put("tools", claudeTools)
        body.put("tool_choice", JSONObject().put("type", "auto"))
    }
    var content = ""
    var reasoning = ""
    val blocks = sortedMapOf<Int, JSONObject>()
    var inputTokens = 0
    var outputTokens = 0
    var cachedTokens = 0
    var sawUsage = false
    val raw = aiStreamPost(
        settings, aiClaudeURL(settings, "/messages"),
        mapOf("x-api-key" to key, "anthropic-version" to "2023-06-01"),
        body) { line ->
        if (!line.startsWith("data:")) return@aiStreamPost
        val event = try { JSONObject(line.drop(5).trim()) }
            catch (e: Exception) { return@aiStreamPost }
        when (event.optString("type")) {
            "message_start" -> {
                val u = event.optJSONObject("message")
                    ?.optJSONObject("usage")
                if (u != null) {
                    sawUsage = true
                    cachedTokens = u.optInt("cache_read_input_tokens")
                    inputTokens = u.optInt("input_tokens") + cachedTokens +
                        u.optInt("cache_creation_input_tokens")
                }
            }
            "content_block_start" -> {
                val block = event.optJSONObject("content_block")
                if (block?.optString("type") == "thinking") {
                    val piece = block.optString("thinking")
                    if (piece.isNotEmpty()) {
                        reasoning += piece
                        onReasoning(reasoning)
                    }
                }
                if (block?.optString("type") == "tool_use") {
                    val idx = event.optInt("index", blocks.size)
                    blocks[idx] = JSONObject()
                        .put("id", block.optString("id", "toolu_$idx"))
                        .put("name", block.optString("name"))
                        .put("json", "")
                }
            }
            "content_block_delta" -> {
                val delta = event.optJSONObject("delta")
                when (delta?.optString("type")) {
                    "thinking_delta" -> {
                        val piece = delta.optString("thinking")
                        if (piece.isNotEmpty()) {
                            reasoning += piece
                            onReasoning(reasoning)
                        }
                    }
                    "text_delta" -> {
                        val piece = delta.optString("text")
                        if (piece.isNotEmpty()) {
                            content += piece
                            onText(content)
                        }
                    }
                    "input_json_delta" -> {
                        val block = blocks[event.optInt("index", -1)]
                        if (block != null) {
                            block.put("json", block.optString("json") +
                                delta.optString("partial_json"))
                        }
                    }
                }
            }
            "message_delta" -> {
                val u = event.optJSONObject("usage")
                if (u != null) {
                    sawUsage = true
                    outputTokens = u.optInt("output_tokens", outputTokens)
                }
            }
            "error" -> throw RemoteException("Claude: " +
                (event.optJSONObject("error")?.optString("message")
                    ?: "error streaming Claude"))
        }
    }
    val message = JSONObject().put("role", "assistant")
    if (raw.isNotBlank()) {
        val json = try { JSONObject(raw) } catch (e: Exception) {
            throw RemoteException("Respons Claude tidak bisa dibaca. " +
                "Cek Base URL dan nama model di Model Settings.")
        }
        var text = ""
        val calls = JSONArray()
        val contentArr = json.optJSONArray("content")
        if (contentArr != null) {
            for (i in 0 until contentArr.length()) {
                val block = contentArr.optJSONObject(i) ?: continue
                when (block.optString("type")) {
                    "thinking" -> reasoning +=
                        block.optString("thinking")
                    "text" -> text += block.optString("text")
                    "tool_use" -> calls.put(JSONObject()
                        .put("id", block.optString("id", "toolu_0"))
                        .put("type", "function")
                        .put("function", JSONObject()
                            .put("name", block.optString("name"))
                            .put("arguments",
                                (block.optJSONObject("input")
                                    ?: JSONObject()).toString())))
                }
            }
        }
        message.put("content", text)
        if (calls.length() > 0) message.put("tool_calls", calls)
        val u = json.optJSONObject("usage")
        if (u == null || u.length() == 0) {
            // Tidak dilaporkan server, jangan klaim 0 token.
            val noUsage = JSONObject()
                .put("choices", JSONArray().put(
                    JSONObject().put("message", message)))
            if (reasoning.isNotBlank()) {
                noUsage.put("reasoning", reasoning.trim())
            }
            return noUsage
        }
        val inp = (u.optInt("input_tokens")) +
            (u?.optInt("cache_read_input_tokens") ?: 0) +
            (u?.optInt("cache_creation_input_tokens") ?: 0)
        val out = u?.optInt("output_tokens") ?: 0
        val withUsage = JSONObject()
            .put("choices", JSONArray().put(
                JSONObject().put("message", message)))
            .put("usage", JSONObject().put("prompt_tokens", inp)
                .put("completion_tokens", out)
                .put("cached_tokens",
                    u.optInt("cache_read_input_tokens"))
                .put("total_tokens", inp + out))
        if (reasoning.isNotBlank()) {
            withUsage.put("reasoning", reasoning.trim())
        }
        return withUsage
    }
    message.put("content", content)
    if (blocks.isNotEmpty()) {
        val calls = JSONArray()
        for ((idx, block) in blocks) {
            val json = block.optString("json")
            calls.put(JSONObject()
                .put("id", block.optString("id", "toolu_$idx"))
                .put("type", "function")
                .put("function", JSONObject()
                    .put("name", block.optString("name"))
                    .put("arguments", json.ifEmpty { "{}" })))
        }
        message.put("tool_calls", calls)
    }
    val reply = JSONObject()
        .put("choices", JSONArray().put(
            JSONObject().put("message", message)))
    // Tanpa event usage Anthropic = tidak dilaporkan server.
    if (reasoning.isNotBlank()) reply.put("reasoning", reasoning.trim())
    if (sawUsage) {
        reply.put("usage", JSONObject()
            .put("prompt_tokens", inputTokens)
            .put("completion_tokens", outputTokens)
            .put("cached_tokens", cachedTokens)
            .put("total_tokens", inputTokens + outputTokens))
    }
    return reply
}

// Daftar model dari API provider bila mendukung; gagal/kosong =
// tambah manual di Model Settings.
suspend fun aiFetchProviderModels(settings: AISettings): List<String> =
    withContext(Dispatchers.IO) {
        val key = settings.apiKey.trim()
        val url = if (settings.provider == "claude") {
            aiClaudeURL(settings, "/models")
        } else {
            aiBaseTrimmed(settings) + "/models"
        }
        val conn = URL(url).openConnection() as HttpURLConnection
        conn.requestMethod = "GET"
        conn.connectTimeout = 30000
        conn.readTimeout = 30000
        if (settings.provider == "claude") {
            conn.setRequestProperty("x-api-key", key)
            conn.setRequestProperty("anthropic-version", "2023-06-01")
        } else if (key.isNotEmpty()) {
            conn.setRequestProperty("Authorization", "Bearer $key")
        }
        val code = conn.responseCode
        val text = try {
            (if (code >= 400) conn.errorStream else conn.inputStream)
                ?.readBytes()?.toString(Charsets.UTF_8) ?: ""
        } catch (e: Exception) { "" }
        if (code >= 400) throw aiHTTPError(settings, code, text)
        val arr = try { JSONObject(text).optJSONArray("data") }
            catch (e: Exception) { null }
        val out = mutableListOf<String>()
        if (arr != null) {
            for (i in 0 until arr.length()) {
                val id = arr.optJSONObject(i)?.optString("id") ?: ""
                if (id.isNotBlank()) out.add(id)
            }
        }
        out.sorted()
    }
