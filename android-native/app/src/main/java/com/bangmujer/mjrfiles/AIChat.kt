package com.bangmujer.mjrfiles

import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.List
import androidx.compose.material.icons.automirrored.filled.Send
import androidx.compose.material.icons.filled.ArrowBack
import androidx.compose.material.icons.filled.Check
import androidx.compose.material.icons.filled.ContentCopy
import androidx.compose.material.icons.filled.Delete
import androidx.compose.material.icons.filled.Edit
import androidx.compose.material.icons.filled.History
import androidx.compose.material.icons.filled.KeyboardArrowDown
import androidx.compose.material.icons.filled.KeyboardArrowUp
import androidx.compose.material.icons.filled.MoreVert
import androidx.compose.material.icons.filled.Stop
import androidx.compose.material.icons.filled.Terminal
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.Card
import androidx.compose.material3.CardDefaults
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Surface
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import org.json.JSONArray
import org.json.JSONObject
import java.net.HttpURLConnection
import java.net.URL
import java.util.UUID

// AI Chat bawaan gaya NeoServer: agen OpenAI-compatible dengan alat
// run_script lewat Remote(profile target). API key di
// EncryptedSharedPreferences (AppStore.aiGet/aiPut), tidak di-log.

data class AIItem(
    val id: String = UUID.randomUUID().toString(),
    val kind: String, // user | assistant | tool | error
    val text: String = "",
    val script: String = "",
    val output: String = "",
    val duration: Double = 0.0,
    val state: String = "done"
)

data class AISession(
    val id: String = UUID.randomUUID().toString(),
    var title: String = "Chat baru",
    var serverId: String = "",
    var serverName: String = "",
    var model: String = "",
    val items: MutableList<AIItem> = mutableListOf(),
    val history: MutableList<String> = mutableListOf()
)

data class AISkill(
    val id: String = UUID.randomUUID().toString(),
    val name: String,
    val instruction: String,
    var enabled: Boolean = true
)

class AISettings(private val store: AppStore) {
    var baseUrl: String
        get() = store.aiGet("base_url") ?: "https://arxpay.my.id/v1"
        set(v) = store.aiPut("base_url", v)
    var model: String
        get() = store.aiGet("model") ?: "deepseek-v4.1-flash-1214-uncensored"
        set(v) = store.aiPut("model", v)
    var models: List<String>
        get() = (store.aiGet("models")
            ?: "deepseek-v4.1-flash-1214-uncensored\nqwen4-35b-abliterated")
            .split("\n").filter { it.isNotBlank() }
        set(v) = store.aiPut("models", v.joinToString("\n"))
    var apiKey: String
        get() = store.aiGet("api_key") ?: ""
        set(v) = store.aiPut("api_key", v)
    var approvalMode: String
        get() = store.aiGet("approval_mode") ?: "ask"
        set(v) = store.aiPut("approval_mode", v)
    // Tool "Selalu izinkan tool ini": tool itu saja tidak ditanya
    // lagi selamanya; tool lain tetap tanya setiap kali (default).
    var alwaysAllowedTools: List<String>
        get() = (store.aiGet("always_allowed_tools") ?: "")
            .split("\n").filter { it.isNotBlank() }
        set(v) = store.aiPut("always_allowed_tools", v.joinToString("\n"))
    val providerHost: String
        get() = try { URL(baseUrl).host } catch (e: Exception) { baseUrl }

    fun skills(): MutableList<AISkill> {
        val raw = store.aiGet("skills") ?: return mutableListOf()
        val out = mutableListOf<AISkill>()
        try {
            val arr = JSONArray(raw)
            for (i in 0 until arr.length()) {
                val o = arr.getJSONObject(i)
                out.add(AISkill(o.optString("id", UUID.randomUUID().toString()),
                    o.optString("name"), o.optString("instruction"),
                    o.optBoolean("enabled", true)))
            }
        } catch (e: Exception) { }
        return out
    }

    fun saveSkills(skills: List<AISkill>) {
        val arr = JSONArray()
        for (s in skills) arr.put(JSONObject().put("id", s.id)
            .put("name", s.name).put("instruction", s.instruction)
            .put("enabled", s.enabled))
        store.aiPut("skills", arr.toString())
    }

    fun sessions(): MutableList<AISession> {
        val raw = store.aiGet("sessions") ?: return mutableListOf()
        val out = mutableListOf<AISession>()
        try {
            val arr = JSONArray(raw)
            for (i in 0 until arr.length()) {
                val o = arr.getJSONObject(i)
                val session = AISession(
                    o.optString("id", UUID.randomUUID().toString()),
                    o.optString("title", "Chat baru"),
                    o.optString("serverId"), o.optString("serverName"),
                    o.optString("model"))
                val items = o.optJSONArray("items") ?: JSONArray()
                for (j in 0 until items.length()) {
                    val it = items.getJSONObject(j)
                    session.items.add(AIItem(
                        it.optString("id", UUID.randomUUID().toString()),
                        it.optString("kind"), it.optString("text"),
                        it.optString("script"), it.optString("output"),
                        it.optDouble("duration", 0.0),
                        it.optString("state", "done")))
                }
                val history = o.optJSONArray("history") ?: JSONArray()
                for (j in 0 until history.length()) {
                    session.history.add(history.optString(j))
                }
                out.add(session)
            }
        } catch (e: Exception) { }
        return out
    }

    fun saveSessions(sessions: List<AISession>) {
        val arr = JSONArray()
        for (s in sessions) {
            val items = JSONArray()
            for (it in s.items) items.put(JSONObject().put("id", it.id)
                .put("kind", it.kind).put("text", it.text)
                .put("script", it.script).put("output", it.output)
                .put("duration", it.duration).put("state", it.state))
            val history = JSONArray()
            for (h in s.history) history.put(h)
            arr.put(JSONObject().put("id", s.id).put("title", s.title)
                .put("serverId", s.serverId).put("serverName", s.serverName)
                .put("model", s.model).put("items", items)
                .put("history", history))
        }
        store.aiPut("sessions", arr.toString())
    }

    // total,input,cached,output,requests,context
    fun usage(): LongArray {
        val raw = store.aiGet("usage") ?: return LongArray(6)
        val parts = raw.split(",").map { it.toLongOrNull() ?: 0L }
        return LongArray(6) { parts.getOrElse(it) { 0L } }
    }

    fun saveUsage(u: LongArray) = store.aiPut("usage", u.joinToString(","))
}

fun aiShortNumber(n: Long): String = when {
    n >= 1_000_000 -> String.format("%.2fM", n / 1_000_000.0)
    n >= 1_000 -> String.format("%.1fK", n / 1_000.0)
    else -> n.toString()
}

private suspend fun aiHttp(
    url: String, method: String, key: String, body: JSONObject?
): JSONObject = withContext(Dispatchers.IO) {
    val conn = URL(url).openConnection() as HttpURLConnection
    conn.requestMethod = method
    conn.connectTimeout = 30000
    conn.readTimeout = 180000
    if (key.isNotBlank()) conn.setRequestProperty("Authorization", "Bearer $key")
    if (body != null) {
        conn.doOutput = true
        conn.setRequestProperty("Content-Type", "application/json")
        conn.outputStream.use { it.write(body.toString().toByteArray(Charsets.UTF_8)) }
    }
    val code = conn.responseCode
    val data = try {
        (if (code >= 400) conn.errorStream else conn.inputStream)
            ?.readBytes() ?: ByteArray(0)
    } catch (e: Exception) { ByteArray(0) }
    val text = String(data, Charsets.UTF_8)
    val json = try { JSONObject(text) } catch (e: Exception) { JSONObject() }
    if (code >= 400) {
        val detail = json.optJSONObject("error")?.optString("message")
            ?.takeIf { it.isNotBlank() } ?: text
        throw RemoteException("HTTP $code: ${detail.take(400)}")
    }
    json
}

@Composable
fun AIChatScreen(store: AppStore, onBack: () -> Unit) {
    val settings = remember { AISettings(store) }
    val scope = rememberCoroutineScope()
    val sessions = remember { settings.sessions() }
    var session by remember {
        mutableStateOf(sessions.firstOrNull() ?: AISession())
    }
    val items = remember { mutableStateListOf<AIItem>() }
    var serverId by remember { mutableStateOf(session.serverId) }
    var input by remember { mutableStateOf("") }
    var thinking by remember { mutableStateOf(false) }
    var planMode by remember { mutableStateOf(false) }
    var liveTool by remember { mutableStateOf<AIItem?>(null) }
    var liveState by remember { mutableStateOf("") }
    var modelName by remember { mutableStateOf(settings.model) }
    var usage by remember { mutableStateOf(settings.usage()) }
    var dialog by remember { mutableStateOf("") }
    var approval by remember {
        mutableStateOf<Pair<String, CompletableDeferred<Boolean>>?>(null)
    }
    var job by remember { mutableStateOf<Job?>(null) }
    val listState = rememberLazyListState()

    val server = store.profiles.firstOrNull { it.id == serverId }
        ?: store.profiles.firstOrNull()
    val running = thinking || liveTool != null

    fun persist() {
        session.items.clear(); session.items.addAll(items)
        val idx = sessions.indexOfFirst { it.id == session.id }
        if (idx >= 0) sessions[idx] = session else sessions.add(0, session)
        settings.saveSessions(sessions)
    }

    fun loadSession(picked: AISession) {
        session = picked
        items.clear(); items.addAll(picked.items)
        serverId = picked.serverId
    }

    LaunchedEffect(Unit) { items.addAll(session.items) }
    LaunchedEffect(items.size, thinking) {
        if (items.isNotEmpty()) listState.animateScrollToItem(items.size + 1)
    }

    fun systemPrompt(): String {
        var text = "Kamu asisten server di aplikasi MJR Files. Target server: " +
            "${server?.name ?: "-"} (${server?.detail ?: "-"}). Kamu punya alat " +
            "run_script untuk menjalankan perintah shell di server itu. Pakai " +
            "alat itu untuk memeriksa dan mengerjakan permintaan user, jangan " +
            "mengarang isi file atau hasil perintah. Perintah harus " +
            "non-interaktif dan selesai sendiri. Jawab dalam bahasa yang " +
            "dipakai user, ringkas dan jelas."
        val active = settings.skills().filter { it.enabled }
        if (active.isNotEmpty()) {
            text += "\n\nSkills aktif:\n" + active.joinToString("\n") {
                "- ${it.name}: ${it.instruction}"
            }
        }
        if (planMode) text += "\n\nMode Plan: susun rencana langkah saja, " +
            "jangan menjalankan alat apa pun."
        return text
    }

    fun send(raw: String) {
        val text = raw.trim()
        if (text.isEmpty() || running) return
        when (text.lowercase()) {
            "/new" -> {
                loadSession(AISession(serverId = server?.id ?: "",
                    serverName = server?.name ?: "", model = settings.model))
                return
            }
            "/plan" -> { planMode = !planMode; return }
            "/model" -> { dialog = "model"; return }
            "/skills" -> { dialog = "skills"; return }
            "/usage" -> { dialog = "usage"; return }
        }
        if (items.isEmpty()) session.title = text.take(48)
        session.serverId = server?.id ?: ""
        session.serverName = server?.name ?: ""
        session.model = settings.model
        items.add(AIItem(kind = "user", text = text))
        session.history.add(JSONObject().put("role", "user")
            .put("content", text).toString())
        persist()
        job = scope.launch {
            try {
                val key = settings.apiKey.trim()
                if (key.isEmpty()) {
                    items.add(AIItem(kind = "error", text = "API Key belum " +
                        "diisi. Buka menu … → Model Settings, isi Base URL " +
                        "+ API Key, lalu muat daftar model."))
                    return@launch
                }
                if (server == null && !planMode) {
                    items.add(AIItem(kind = "error", text = "Belum ada " +
                        "server target. Pilih server dari chip di bawah " +
                        "composer (profil SFTP/Backend)."))
                    return@launch
                }
                var steps = 0
                while (steps < 25) {
                    steps++
                    thinking = true
                    val messages = JSONArray()
                    messages.put(JSONObject().put("role", "system")
                        .put("content", systemPrompt()))
                    for (rawMsg in session.history) {
                        try { messages.put(JSONObject(rawMsg)) }
                        catch (e: Exception) { }
                    }
                    val body = JSONObject().put("model", settings.model)
                        .put("messages", messages)
                    if (!planMode) {
                        body.put("tools", JSONArray().put(JSONObject()
                            .put("type", "function")
                            .put("function", JSONObject()
                                .put("name", "run_script")
                                .put("description", "Jalankan perintah " +
                                    "shell di server target dan " +
                                    "kembalikan outputnya.")
                                .put("parameters", JSONObject()
                                    .put("type", "object")
                                    .put("properties", JSONObject()
                                        .put("script", JSONObject()
                                            .put("type", "string")
                                            .put("description",
                                                "Perintah shell non-interaktif")))
                                    .put("required",
                                        JSONArray().put("script"))))))
                        body.put("tool_choice", "auto")
                    }
                    val base = settings.baseUrl.trim().trimEnd('/')
                    val reply = aiHttp("$base/chat/completions", "POST",
                        key, body)
                    thinking = false
                    val u = reply.optJSONObject("usage")
                    if (u != null) {
                        val inp = u.optLong("prompt_tokens")
                        val out = u.optLong("completion_tokens")
                        val cached = u.optJSONObject("prompt_tokens_details")
                            ?.optLong("cached_tokens")
                            ?: u.optLong("cached_tokens")
                        val next = usage.copyOf()
                        next[1] += inp; next[3] += out; next[2] += cached
                        next[0] += u.optLong("total_tokens", inp + out)
                        next[4] += 1; next[5] = inp
                        usage = next
                        settings.saveUsage(next)
                    }
                    val message = reply.optJSONArray("choices")
                        ?.optJSONObject(0)?.optJSONObject("message")
                    if (message == null) {
                        items.add(AIItem(kind = "error", text = "Respons " +
                            "API tidak berisi choices/message. Cek Base " +
                            "URL dan nama model di Model Settings."))
                        return@launch
                    }
                    session.history.add(message.toString())
                    val content = message.optString("content")
                    val calls = message.optJSONArray("tool_calls")
                    if (calls == null || calls.length() == 0 || planMode) {
                        if (content.isNotBlank()) {
                            items.add(AIItem(kind = "assistant", text = content))
                        } else if (calls == null || calls.length() == 0) {
                            items.add(AIItem(kind = "error", text = "Model " +
                                "menjawab kosong. Coba lagi atau ganti model."))
                        }
                        return@launch
                    }
                    if (content.isNotBlank()) {
                        items.add(AIItem(kind = "assistant", text = content))
                    }
                    for (i in 0 until calls.length()) {
                        val call = calls.getJSONObject(i)
                        val callId = call.optString("id",
                            UUID.randomUUID().toString())
                        val argsText = call.optJSONObject("function")
                            ?.optString("arguments") ?: "{}"
                        val script = try {
                            JSONObject(argsText).optString("script")
                        } catch (e: Exception) { "" }
                        var item = AIItem(kind = "tool", script = script)
                        liveTool = item
                        var output: String
                        var approved = true
                        if (settings.approvalMode != "auto" &&
                            "run_script" !in settings.alwaysAllowedTools) {
                            liveState = "waiting"
                            val deferred = CompletableDeferred<Boolean>()
                            approval = script to deferred
                            approved = deferred.await()
                            approval = null
                        }
                        if (!approved) {
                            item = item.copy(output = "Dibatalkan user.",
                                state = "cancelled")
                            output = "User membatalkan perintah ini. " +
                                "Jangan ulangi perintah yang sama; tanya " +
                                "atau usulkan cara lain."
                        } else {
                            liveState = "running"
                            val start = System.currentTimeMillis()
                            output = try {
                                val out = Remote(server!!, store).run(script)
                                item = item.copy(output = out, state = "done")
                                out.ifEmpty { "(tidak ada output)" }
                            } catch (e: CancellationException) {
                                throw e
                            } catch (e: Exception) {
                                val msg = "GAGAL: ${e.message}"
                                item = item.copy(output = msg, state = "failed")
                                msg
                            }
                            item = item.copy(duration =
                                (System.currentTimeMillis() - start) / 1000.0)
                        }
                        items.add(item)
                        liveTool = null
                        liveState = ""
                        session.history.add(JSONObject().put("role", "tool")
                            .put("tool_call_id", callId)
                            .put("content", output.take(12000)).toString())
                        persist()
                    }
                }
                items.add(AIItem(kind = "error", text = "Berhenti: batas " +
                    "25 langkah alat tercapai. Kirim pesan lagi untuk " +
                    "melanjutkan."))
            } catch (e: CancellationException) {
                // Stop ditekan user.
            } catch (e: Exception) {
                items.add(AIItem(kind = "error",
                    text = "Error API: ${e.message}"))
            } finally {
                thinking = false
                liveTool = null
                liveState = ""
                approval = null
                persist()
            }
        }
    }

    Column(Modifier.fillMaxSize()) {
        // Header gaya NeoServer
        Row(
            Modifier.fillMaxWidth().padding(horizontal = 10.dp, vertical = 8.dp),
            verticalAlignment = Alignment.CenterVertically
        ) {
            IconButton(onClick = onBack) {
                Icon(Icons.Filled.ArrowBack, contentDescription = "Kembali")
            }
            IconButton(onClick = { dialog = "history" }) {
                Icon(Icons.Filled.History, contentDescription = "Riwayat")
            }
            Column(
                Modifier.weight(1f).clickable { dialog = "model" }
            ) {
                Text(modelName, fontWeight = FontWeight.Bold,
                    maxLines = 1, overflow = TextOverflow.Ellipsis)
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Box(Modifier.size(7.dp).background(Color(0xFF43A047),
                        CircleShape))
                    Spacer(Modifier.width(4.dp))
                    Text(server?.name ?: "Belum ada server",
                        style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                        maxLines = 1)
                }
            }
            IconButton(onClick = {
                loadSession(AISession(serverId = server?.id ?: "",
                    serverName = server?.name ?: "", model = settings.model))
            }) {
                Icon(Icons.Filled.Edit, contentDescription = "New Chat")
            }
            Box {
                var menuOpen by remember { mutableStateOf(false) }
                IconButton(onClick = { menuOpen = true }) {
                    Icon(Icons.Filled.MoreVert, contentDescription = "Menu")
                }
                DropdownMenu(expanded = menuOpen,
                    onDismissRequest = { menuOpen = false }) {
                    DropdownMenuItem(text = { Text("New Chat") }, onClick = {
                        menuOpen = false
                        loadSession(AISession(serverId = server?.id ?: "",
                            serverName = server?.name ?: "",
                            model = settings.model))
                    })
                    DropdownMenuItem(text = { Text("Open Chats") },
                        onClick = { menuOpen = false; dialog = "history" })
                    DropdownMenuItem(text = { Text("Chat History") },
                        onClick = { menuOpen = false; dialog = "history" })
                    DropdownMenuItem(text = { Text("Sent Messages") },
                        onClick = { menuOpen = false; dialog = "sent" })
                    HorizontalDivider()
                    DropdownMenuItem(text = { Text("Model Settings") },
                        onClick = { menuOpen = false; dialog = "modelSettings" })
                    DropdownMenuItem(text = { Text("Chat Settings") },
                        onClick = { menuOpen = false; dialog = "chatSettings" })
                    DropdownMenuItem(text = { Text("Skills") },
                        onClick = { menuOpen = false; dialog = "skills" })
                    HorizontalDivider()
                    DropdownMenuItem(
                        text = { Text("Token Usage: ${aiShortNumber(usage[0])}") },
                        onClick = { menuOpen = false; dialog = "usage" })
                }
            }
        }
        HorizontalDivider()
        LazyColumn(
            state = listState,
            modifier = Modifier.weight(1f).fillMaxWidth(),
            contentPadding = PaddingValues(14.dp),
            verticalArrangement = Arrangement.spacedBy(10.dp)
        ) {
            if (items.isEmpty() && !running) {
                item {
                    Text("Tanya apa saja tentang ${server?.name ?: "server"} " +
                        "— AI bisa menjalankan perintah lewat SFTP/Backend " +
                        "dengan persetujuanmu.",
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                        modifier = Modifier.padding(top = 24.dp))
                }
            }
            items(items, key = { it.id }) { item -> AIItemRow(item) }
            liveTool?.let { live ->
                item(key = "live") { AIToolCard(live, liveState) }
            }
            if (thinking) {
                item(key = "thinking") {
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        repeat(3) {
                            Box(Modifier.size(7.dp)
                                .background(Color(0xFF2E7CD6), CircleShape))
                            Spacer(Modifier.width(4.dp))
                        }
                        Text("Thinking...",
                            color = MaterialTheme.colorScheme.onSurfaceVariant)
                    }
                }
            }
            item(key = "bottom") { Spacer(Modifier.height(1.dp)) }
        }
        // Composer
        Surface(
            shape = RoundedCornerShape(22.dp),
            color = MaterialTheme.colorScheme.surfaceVariant,
            modifier = Modifier.padding(horizontal = 10.dp, vertical = 8.dp)
        ) {
            Column(Modifier.padding(12.dp)) {
                OutlinedTextField(
                    value = input, onValueChange = { input = it },
                    placeholder = {
                        Text("Ask about ${server?.name ?: "server"}...")
                    },
                    modifier = Modifier.fillMaxWidth(),
                    maxLines = 5
                )
                Spacer(Modifier.height(8.dp))
                Row(
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(8.dp)
                ) {
                    Box {
                        var slashOpen by remember { mutableStateOf(false) }
                        AIChip("/") { slashOpen = true }
                        DropdownMenu(expanded = slashOpen,
                            onDismissRequest = { slashOpen = false }) {
                            DropdownMenuItem(text = { Text("/new — chat baru") },
                                onClick = { slashOpen = false; send("/new") })
                            DropdownMenuItem(
                                text = { Text("/plan — mode rencana") },
                                onClick = { slashOpen = false; send("/plan") })
                            DropdownMenuItem(
                                text = { Text("/model — pilih model") },
                                onClick = { slashOpen = false; dialog = "model" })
                            DropdownMenuItem(
                                text = { Text("/skills — kelola skills") },
                                onClick = { slashOpen = false; dialog = "skills" })
                            DropdownMenuItem(
                                text = { Text("/usage — token usage") },
                                onClick = { slashOpen = false; dialog = "usage" })
                        }
                    }
                    AIChip("Plan", active = planMode) {
                        planMode = !planMode
                    }
                    Box {
                        var serverOpen by remember { mutableStateOf(false) }
                        Surface(
                            shape = RoundedCornerShape(50),
                            color = Color(0xFF0D8A8A).copy(alpha = 0.18f),
                            modifier = Modifier.clickable { serverOpen = true }
                        ) {
                            Row(
                                Modifier.padding(horizontal = 12.dp,
                                    vertical = 8.dp),
                                verticalAlignment = Alignment.CenterVertically
                            ) {
                                Text(server?.name ?: "Pilih server",
                                    color = Color(0xFF0D8A8A),
                                    fontWeight = FontWeight.Bold,
                                    maxLines = 1)
                                Icon(Icons.Filled.KeyboardArrowDown,
                                    contentDescription = null,
                                    tint = Color(0xFF0D8A8A),
                                    modifier = Modifier.size(16.dp))
                            }
                        }
                        DropdownMenu(expanded = serverOpen,
                            onDismissRequest = { serverOpen = false }) {
                            if (store.profiles.isEmpty()) {
                                DropdownMenuItem(
                                    text = { Text("Belum ada profil server") },
                                    onClick = { serverOpen = false })
                            }
                            for (profile in store.profiles) {
                                DropdownMenuItem(
                                    text = { Text(profile.name) },
                                    leadingIcon = {
                                        if (profile.id == server?.id) {
                                            Icon(Icons.Filled.Check,
                                                contentDescription = null)
                                        }
                                    },
                                    onClick = {
                                        serverId = profile.id
                                        serverOpen = false
                                    })
                            }
                        }
                    }
                    AIChip(aiShortNumber(usage[0])) { dialog = "usage" }
                    Spacer(Modifier.weight(1f))
                    if (running) {
                        IconButton(onClick = {
                            approval?.second?.complete(false)
                            job?.cancel()
                        }) {
                            Icon(Icons.Filled.Stop, contentDescription = "Stop",
                                tint = Color(0xFF2E7CD6))
                        }
                    } else {
                        IconButton(
                            onClick = { val t = input; input = ""; send(t) },
                            enabled = input.isNotBlank()
                        ) {
                            Icon(Icons.AutoMirrored.Filled.Send,
                                contentDescription = "Kirim",
                                tint = Color(0xFF2E7CD6))
                        }
                    }
                }
            }
        }
    }

    approval?.let { (script, deferred) ->
        AlertDialog(
            onDismissRequest = { deferred.complete(false) },
            title = { Text("Run this command?") },
            text = {
                Column {
                    Text(server?.name ?: "-",
                        fontWeight = FontWeight.Bold)
                    Spacer(Modifier.height(8.dp))
                    Text(script, fontFamily = FontFamily.Monospace,
                        style = MaterialTheme.typography.bodySmall)
                }
            },
            confirmButton = {
                Column(horizontalAlignment = Alignment.End) {
                    Button(onClick = { deferred.complete(true) }) {
                        Text("Run (tanya setiap kali)")
                    }
                    TextButton(onClick = {
                        if ("run_script" !in settings.alwaysAllowedTools) {
                            settings.alwaysAllowedTools =
                                settings.alwaysAllowedTools + "run_script"
                        }
                        deferred.complete(true)
                    }) { Text("Selalu izinkan tool ini (run_script)") }
                }
            },
            dismissButton = {
                TextButton(onClick = { deferred.complete(false) }) {
                    Text("Cancel")
                }
            }
        )
    }

    when (dialog) {
        "model" -> AIModelPopup(settings, modelName, server?.name ?: "-",
            store.profiles, { picked ->
                settings.model = picked; modelName = picked; dialog = ""
            }, { profile -> serverId = profile.id },
            { dialog = "modelSettings" }, { dialog = "" })
        "history" -> AIHistoryDialog(sessions,
            { picked -> loadSession(picked); dialog = "" },
            { picked ->
                sessions.removeAll { it.id == picked.id }
                settings.saveSessions(sessions)
            }, { dialog = "" })
        "sent" -> AISentDialog(sessions) { dialog = "" }
        "modelSettings" -> AIModelSettingsDialog(settings, { picked ->
            modelName = picked
        }) { dialog = "" }
        "chatSettings" -> AIChatSettingsDialog(settings) {
            usage = settings.usage(); dialog = ""
        }
        "skills" -> AISkillsDialog(settings) { dialog = "" }
        "usage" -> AIUsageDialog(usage) { dialog = "" }
    }
}

@Composable
private fun AIChip(text: String, active: Boolean = false,
                   onClick: () -> Unit) {
    Surface(
        shape = RoundedCornerShape(50),
        color = if (active) Color(0xFF2E7CD6)
            else MaterialTheme.colorScheme.surface,
        modifier = Modifier.clickable(onClick = onClick)
    ) {
        Text(text,
            color = if (active) Color.White
                else MaterialTheme.colorScheme.onSurface,
            modifier = Modifier.padding(horizontal = 12.dp, vertical = 8.dp))
    }
}

@Composable
private fun AIItemRow(item: AIItem) {
    when (item.kind) {
        "user" -> Row(Modifier.fillMaxWidth(),
            horizontalArrangement = Arrangement.End) {
            Surface(shape = RoundedCornerShape(16.dp),
                color = Color(0xFF2E7CD6).copy(alpha = 0.22f)) {
                Text(item.text, Modifier.padding(11.dp))
            }
        }
        "tool" -> Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
            AIToolCard(item, "")
            AIToolOutputCard(item.output)
        }
        "error" -> Surface(shape = RoundedCornerShape(14.dp),
            color = Color(0xFFD64545).copy(alpha = 0.12f),
            modifier = Modifier.fillMaxWidth()) {
            Text(item.text, color = Color(0xFFD64545),
                modifier = Modifier.padding(11.dp))
        }
        else -> Text(item.text, Modifier.fillMaxWidth())
    }
}

@Composable
private fun AIToolCard(item: AIItem, liveState: String) {
    var expanded by remember(item.id) { mutableStateOf(false) }
    val context = LocalContext.current
    val status = when {
        liveState == "waiting" -> "waiting"
        liveState == "running" -> "running"
        item.state == "cancelled" -> "cancelled"
        item.state == "failed" -> String.format("gagal · %.1fs", item.duration)
        else -> String.format("%.1fs", item.duration)
    }
    val color = when {
        liveState == "waiting" -> Color(0xFFFB8C00)
        liveState == "running" -> Color(0xFF2E7CD6)
        item.state == "done" -> Color(0xFF43A047)
        else -> Color(0xFFD64545)
    }
    Card(
        shape = RoundedCornerShape(16.dp),
        colors = CardDefaults.cardColors(
            containerColor = MaterialTheme.colorScheme.surfaceVariant),
        modifier = Modifier.fillMaxWidth()
    ) {
        Column(Modifier.padding(12.dp)) {
            Row(
                Modifier.fillMaxWidth().clickable { expanded = !expanded },
                verticalAlignment = Alignment.CenterVertically
            ) {
                Surface(shape = RoundedCornerShape(8.dp),
                    color = color.copy(alpha = 0.18f)) {
                    Icon(Icons.Filled.Terminal, contentDescription = null,
                        tint = color, modifier = Modifier.padding(6.dp))
                }
                Spacer(Modifier.width(9.dp))
                Text("Run script", fontWeight = FontWeight.Bold)
                Spacer(Modifier.width(8.dp))
                Text(status,
                    color = MaterialTheme.colorScheme.onSurfaceVariant)
                Spacer(Modifier.weight(1f))
                Icon(if (expanded) Icons.Filled.KeyboardArrowUp
                    else Icons.Filled.KeyboardArrowDown,
                    contentDescription = null)
            }
            Spacer(Modifier.height(8.dp))
            if (expanded) {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Text("Script",
                        color = MaterialTheme.colorScheme.onSurfaceVariant)
                    Spacer(Modifier.weight(1f))
                    TextButton(onClick = {
                        val cm = context.getSystemService(
                            Context.CLIPBOARD_SERVICE) as ClipboardManager
                        cm.setPrimaryClip(
                            ClipData.newPlainText("script", item.script))
                    }) {
                        Icon(Icons.Filled.ContentCopy,
                            contentDescription = null,
                            modifier = Modifier.size(16.dp))
                        Spacer(Modifier.width(4.dp))
                        Text("Copy")
                    }
                }
                Surface(shape = RoundedCornerShape(10.dp),
                    color = MaterialTheme.colorScheme.surface,
                    modifier = Modifier.fillMaxWidth()) {
                    Text(item.script, fontFamily = FontFamily.Monospace,
                        style = MaterialTheme.typography.bodySmall,
                        modifier = Modifier.padding(10.dp))
                }
            } else {
                Text(item.script, fontFamily = FontFamily.Monospace,
                    style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                    maxLines = 2, overflow = TextOverflow.Ellipsis)
            }
        }
    }
}

@Composable
private fun AIToolOutputCard(output: String) {
    var expanded by remember(output) { mutableStateOf(false) }
    val lines = if (output.isEmpty()) 0 else output.count { it == '\n' } + 1
    Card(
        shape = RoundedCornerShape(16.dp),
        colors = CardDefaults.cardColors(
            containerColor = MaterialTheme.colorScheme.surfaceVariant
                .copy(alpha = 0.6f)),
        modifier = Modifier.fillMaxWidth()
    ) {
        Column(Modifier.padding(12.dp)) {
            Row(
                Modifier.fillMaxWidth().clickable { expanded = !expanded },
                verticalAlignment = Alignment.CenterVertically
            ) {
                Icon(Icons.AutoMirrored.Filled.List,
                    contentDescription = null,
                    tint = MaterialTheme.colorScheme.onSurfaceVariant)
                Spacer(Modifier.width(8.dp))
                Text("Tool output · $lines",
                    color = MaterialTheme.colorScheme.onSurfaceVariant)
                Spacer(Modifier.weight(1f))
                Icon(if (expanded) Icons.Filled.KeyboardArrowUp
                    else Icons.Filled.KeyboardArrowDown,
                    contentDescription = null)
            }
            Spacer(Modifier.height(8.dp))
            Text(if (expanded) output else output.take(400),
                fontFamily = FontFamily.Monospace,
                style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
                maxLines = if (expanded) Int.MAX_VALUE else 4,
                overflow = TextOverflow.Ellipsis)
        }
    }
}

@Composable
private fun AIModelPopup(
    settings: AISettings, current: String, serverName: String,
    profiles: List<HostProfile>, onPick: (String) -> Unit,
    onServer: (HostProfile) -> Unit, onSettings: () -> Unit,
    onDismiss: () -> Unit
) {
    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text(settings.providerHost) },
        text = {
            Column {
                for (name in settings.models) {
                    Row(
                        Modifier.fillMaxWidth()
                            .clickable { onPick(name) }
                            .padding(vertical = 10.dp),
                        verticalAlignment = Alignment.CenterVertically
                    ) {
                        if (name == current) {
                            Icon(Icons.Filled.Check, contentDescription = null,
                                tint = Color(0xFF2E7CD6))
                        } else {
                            Spacer(Modifier.width(24.dp))
                        }
                        Spacer(Modifier.width(8.dp))
                        Text(name)
                    }
                }
                HorizontalDivider()
                Box {
                    var open by remember { mutableStateOf(false) }
                    TextButton(onClick = { open = true }) {
                        Text("Target Server: $serverName")
                    }
                    DropdownMenu(expanded = open,
                        onDismissRequest = { open = false }) {
                        for (profile in profiles) {
                            DropdownMenuItem(text = { Text(profile.name) },
                                onClick = { onServer(profile); open = false })
                        }
                    }
                }
                TextButton(onClick = onSettings) { Text("Model Settings") }
            }
        },
        confirmButton = {
            TextButton(onClick = onDismiss) { Text("Tutup") }
        }
    )
}

@Composable
private fun AIHistoryDialog(
    sessions: List<AISession>, onPick: (AISession) -> Unit,
    onDelete: (AISession) -> Unit, onDismiss: () -> Unit
) {
    var refresh by remember { mutableStateOf(0) }
    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text("Chat History") },
        text = {
            LazyColumn {
                if (sessions.isEmpty()) {
                    item { Text("Belum ada chat tersimpan.") }
                }
                items(sessions, key = { it.id + refresh }) { session ->
                    Row(
                        Modifier.fillMaxWidth()
                            .clickable { onPick(session) }
                            .padding(vertical = 8.dp),
                        verticalAlignment = Alignment.CenterVertically
                    ) {
                        Column(Modifier.weight(1f)) {
                            Text(session.title, maxLines = 1,
                                overflow = TextOverflow.Ellipsis)
                            Text("${session.serverName} · ${session.model}",
                                style = MaterialTheme.typography.bodySmall,
                                color = MaterialTheme.colorScheme
                                    .onSurfaceVariant, maxLines = 1)
                        }
                        IconButton(onClick = {
                            onDelete(session); refresh++
                        }) {
                            Icon(Icons.Filled.Delete,
                                contentDescription = "Hapus")
                        }
                    }
                }
            }
        },
        confirmButton = {
            TextButton(onClick = onDismiss) { Text("Tutup") }
        }
    )
}

@Composable
private fun AISentDialog(sessions: List<AISession>, onDismiss: () -> Unit) {
    val sent = sessions.flatMap { s ->
        s.items.filter { it.kind == "user" }.map { s.title to it.text }
    }
    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text("Sent Messages") },
        text = {
            LazyColumn {
                if (sent.isEmpty()) {
                    item { Text("Belum ada pesan terkirim.") }
                }
                items(sent) { pair ->
                    Column(Modifier.padding(vertical = 6.dp)) {
                        Text(pair.second)
                        Text(pair.first,
                            style = MaterialTheme.typography.bodySmall,
                            color = MaterialTheme.colorScheme.onSurfaceVariant)
                    }
                }
            }
        },
        confirmButton = {
            TextButton(onClick = onDismiss) { Text("Tutup") }
        }
    )
}

@Composable
private fun AIModelSettingsDialog(
    settings: AISettings, onModel: (String) -> Unit, onDismiss: () -> Unit
) {
    val scope = rememberCoroutineScope()
    var baseUrl by remember { mutableStateOf(settings.baseUrl) }
    var apiKey by remember { mutableStateOf("") }
    var hasKey by remember { mutableStateOf(settings.apiKey.isNotBlank()) }
    var models by remember { mutableStateOf(settings.models) }
    var current by remember { mutableStateOf(settings.model) }
    var newModel by remember { mutableStateOf("") }
    var status by remember { mutableStateOf("") }
    var loading by remember { mutableStateOf(false) }

    fun saveBasics() {
        settings.baseUrl = baseUrl.trim()
        if (apiKey.isNotBlank()) {
            settings.apiKey = apiKey.trim()
            apiKey = ""
            hasKey = true
        }
    }

    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text("Model Settings") },
        text = {
            LazyColumn(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                item {
                    OutlinedTextField(baseUrl, { baseUrl = it },
                        label = { Text("Base URL") }, singleLine = true,
                        modifier = Modifier.fillMaxWidth())
                }
                item {
                    OutlinedTextField(apiKey, { apiKey = it },
                        label = {
                            Text(if (hasKey) "API Key (tersimpan, isi untuk ganti)"
                                else "API Key")
                        },
                        singleLine = true,
                        visualTransformation = PasswordVisualTransformation(),
                        modifier = Modifier.fillMaxWidth())
                }
                item {
                    Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        Button(onClick = {
                            saveBasics()
                            status = "Tersimpan. Key hanya di penyimpanan terenkripsi."
                        }) { Text("Simpan") }
                        Button(enabled = !loading, onClick = {
                            saveBasics()
                            loading = true
                            scope.launch {
                                try {
                                    val base = settings.baseUrl.trim()
                                        .trimEnd('/')
                                    val json = aiHttp("$base/models", "GET",
                                        settings.apiKey.trim(), null)
                                    val arr = json.optJSONArray("data")
                                    val fetched = mutableListOf<String>()
                                    if (arr != null) {
                                        for (i in 0 until arr.length()) {
                                            val id = arr.getJSONObject(i)
                                                .optString("id")
                                            if (id.isNotBlank()) fetched.add(id)
                                        }
                                    }
                                    if (fetched.isEmpty()) {
                                        status = "Provider tidak " +
                                            "mengembalikan model. Tambah " +
                                            "manual di bawah."
                                    } else {
                                        models = fetched.sorted()
                                        settings.models = models
                                        status = "${models.size} model dimuat."
                                    }
                                } catch (e: Exception) {
                                    status = "Gagal memuat model: ${e.message}"
                                } finally {
                                    loading = false
                                }
                            }
                        }) { Text(if (loading) "Memuat..." else "Muat model") }
                    }
                }
                if (status.isNotBlank()) {
                    item {
                        Text(status,
                            style = MaterialTheme.typography.bodySmall,
                            color = MaterialTheme.colorScheme.onSurfaceVariant)
                    }
                }
                item { Text("Model aktif", fontWeight = FontWeight.Bold) }
                items(models, key = { it }) { name ->
                    Row(
                        Modifier.fillMaxWidth()
                            .clickable {
                                settings.model = name
                                current = name
                                onModel(name)
                            }
                            .padding(vertical = 8.dp),
                        verticalAlignment = Alignment.CenterVertically
                    ) {
                        Text(name, Modifier.weight(1f))
                        if (name == current) {
                            Icon(Icons.Filled.Check, contentDescription = null,
                                tint = Color(0xFF2E7CD6))
                        }
                        IconButton(onClick = {
                            models = models.filter { it != name }
                            settings.models = models
                        }) {
                            Icon(Icons.Filled.Delete,
                                contentDescription = "Hapus model")
                        }
                    }
                }
                item {
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        OutlinedTextField(newModel, { newModel = it },
                            label = { Text("Tambah model manual") },
                            singleLine = true, modifier = Modifier.weight(1f))
                        Spacer(Modifier.width(8.dp))
                        Button(onClick = {
                            val name = newModel.trim()
                            if (name.isNotEmpty() && name !in models) {
                                models = models + name
                                settings.models = models
                                newModel = ""
                            }
                        }) { Text("Tambah") }
                    }
                }
            }
        },
        confirmButton = {
            TextButton(onClick = onDismiss) { Text("Tutup") }
        }
    )
}

@Composable
private fun AIChatSettingsDialog(settings: AISettings, onDismiss: () -> Unit) {
    var mode by remember { mutableStateOf(settings.approvalMode) }
    var alwaysAllowed by remember {
        mutableStateOf(settings.alwaysAllowedTools) }
    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text("Chat Settings") },
        text = {
            Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                Text("Persetujuan perintah", fontWeight = FontWeight.Bold)
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    AIChip("Tanya dulu", active = mode == "ask") {
                        mode = "ask"; settings.approvalMode = "ask"
                    }
                    AIChip("Gas sendiri", active = mode == "auto") {
                        mode = "auto"; settings.approvalMode = "auto"
                    }
                }
                Text(
                    if (mode == "auto") "AI menjalankan perintah tanpa " +
                        "bertanya. Hati-hati: aksesnya root di server target."
                    else "Setiap perintah muncul kartu Run this command? " +
                        "Pilih Run (tanya setiap kali) atau Selalu " +
                        "izinkan tool ini.",
                    style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant)
                Text("Tool selalu diizinkan", fontWeight = FontWeight.Bold)
                if (alwaysAllowed.isEmpty()) {
                    Text("Belum ada. Semua tool ditanya setiap kali.",
                        style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant)
                } else {
                    for (tool in alwaysAllowed) {
                        Row(verticalAlignment = Alignment.CenterVertically) {
                            Text(tool, Modifier.weight(1f),
                                fontFamily = FontFamily.Monospace)
                            TextButton(onClick = {
                                alwaysAllowed =
                                    alwaysAllowed.filter { it != tool }
                                settings.alwaysAllowedTools = alwaysAllowed
                            }) { Text("Cabut") }
                        }
                    }
                    TextButton(onClick = {
                        alwaysAllowed = emptyList()
                        settings.alwaysAllowedTools = emptyList()
                    }) { Text("Reset: tanya lagi semua tool") }
                }
                TextButton(onClick = {
                    settings.saveUsage(LongArray(6))
                }) { Text("Reset Token Usage") }
            }
        },
        confirmButton = {
            TextButton(onClick = onDismiss) { Text("Tutup") }
        }
    )
}

@Composable
private fun AISkillsDialog(settings: AISettings, onDismiss: () -> Unit) {
    val skills = remember { mutableStateListOf<AISkill>() }
    var name by remember { mutableStateOf("") }
    var instruction by remember { mutableStateOf("") }
    LaunchedEffect(Unit) { skills.addAll(settings.skills()) }
    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text("Skills") },
        text = {
            LazyColumn(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                item {
                    Text("Skills aktif disisipkan ke system prompt.",
                        style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant)
                }
                if (skills.isEmpty()) {
                    item {
                        Text("Belum ada skill. Tambah di bawah, mis. " +
                            "\"Jawab singkat\".",
                            style = MaterialTheme.typography.bodySmall)
                    }
                }
                items(skills, key = { it.id }) { skill ->
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Column(Modifier.weight(1f)) {
                            Text(skill.name, fontWeight = FontWeight.Bold)
                            Text(skill.instruction,
                                style = MaterialTheme.typography.bodySmall,
                                color = MaterialTheme.colorScheme
                                    .onSurfaceVariant)
                        }
                        Switch(checked = skill.enabled, onCheckedChange = { v ->
                            val idx = skills.indexOfFirst { it.id == skill.id }
                            if (idx >= 0) {
                                skills[idx] = skill.copy(enabled = v)
                                settings.saveSkills(skills)
                            }
                        })
                        IconButton(onClick = {
                            skills.removeAll { it.id == skill.id }
                            settings.saveSkills(skills)
                        }) {
                            Icon(Icons.Filled.Delete,
                                contentDescription = "Hapus skill")
                        }
                    }
                }
                item {
                    OutlinedTextField(name, { name = it },
                        label = { Text("Nama") }, singleLine = true,
                        modifier = Modifier.fillMaxWidth())
                }
                item {
                    OutlinedTextField(instruction, { instruction = it },
                        label = { Text("Instruksi") },
                        modifier = Modifier.fillMaxWidth())
                }
                item {
                    Button(onClick = {
                        if (name.isNotBlank() && instruction.isNotBlank()) {
                            skills.add(AISkill(name = name.trim(),
                                instruction = instruction.trim()))
                            settings.saveSkills(skills)
                            name = ""; instruction = ""
                        }
                    }) { Text("Tambah") }
                }
            }
        },
        confirmButton = {
            TextButton(onClick = onDismiss) { Text("Tutup") }
        }
    )
}

@Composable
private fun AIUsageDialog(usage: LongArray, onDismiss: () -> Unit) {
    val rows = listOf(
        "Total" to aiShortNumber(usage[0]),
        "Input" to aiShortNumber(usage[1]),
        "Cached Input" to aiShortNumber(usage[2]),
        "Output" to aiShortNumber(usage[3]),
        "Requests" to usage[4].toString(),
        "Current Context" to aiShortNumber(usage[5])
    )
    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text("Token Usage") },
        text = {
            Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                for ((label, value) in rows) {
                    Row(Modifier.fillMaxWidth()) {
                        Text(label, Modifier.weight(1f))
                        Text(value,
                            color = MaterialTheme.colorScheme.onSurfaceVariant)
                    }
                }
            }
        },
        confirmButton = {
            TextButton(onClick = onDismiss) { Text("Tutup") }
        }
    )
}
