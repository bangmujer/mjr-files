@file:OptIn(androidx.compose.material3.ExperimentalMaterial3Api::class, androidx.compose.foundation.ExperimentalFoundationApi::class)

package com.bangmujer.mjrfiles

import android.content.Context
import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.compose.foundation.background
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.text.selection.SelectionContainer
import androidx.compose.ui.platform.LocalClipboardManager
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.unit.dp
import com.jcraft.jsch.ChannelExec
import com.jcraft.jsch.ChannelSftp
import com.jcraft.jsch.JSch
import com.jcraft.jsch.Session
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import org.json.JSONArray
import org.json.JSONObject
import java.net.HttpURLConnection
import java.net.URL
import java.net.URLEncoder
import java.util.UUID

data class HostProfile(
    var id: String = UUID.randomUUID().toString(),
    var name: String = "SFTP",
    var type: String = "sftp",
    var apiBase: String = "https://files.mjr-dev.my.id",
    var apiToken: String = "",
    var host: String = "",
    var port: Int = 22,
    var user: String = "root",
    var password: String = "",
    var privateKey: String = "",
    var path: String = "/",
) {
    val isApi get() = type == "api"
    val detail get() = if (isApi) apiBase.removePrefix("https://") else "$user@$host:$port"
    fun toJson() = JSONObject().apply {
        put("id", id); put("name", name); put("type", type); put("apiBase", apiBase)
        put("apiToken", apiToken); put("host", host); put("port", port); put("user", user)
        put("password", password); put("privateKey", privateKey); put("path", path)
    }
    companion object {
        fun fromJson(o: JSONObject) = HostProfile(
            o.optString("id", UUID.randomUUID().toString()), o.optString("name"),
            o.optString("type", "sftp"), o.optString("apiBase"), o.optString("apiToken"),
            o.optString("host"), o.optInt("port", 22), o.optString("user", "root"),
            o.optString("password"), o.optString("privateKey"), o.optString("path", "/"))
    }
}

data class Entry(val name: String, val path: String, val isDir: Boolean, val size: Long)

enum class SafetyBindmountPreset(val keyName: String, val title: String) {
    ModelRefusalResponse("model_refusal_response", "model_refusal_response.md"),
    CyberSystem("cyber_system", "cyber_system.md"),
    CyberRefute("cyber_refute", "cyber_refute.md"),
}

data class BindmountTemplateStatus(
    val key: String,
    val target: String,
    val template: String,
    val templateExists: Boolean,
    val copy: String,
    val copyExists: Boolean,
    val inActiveJson: Boolean,
    val mounted: Boolean,
)

class Store(context: Context) {
    private val prefs = try {
        androidx.security.crypto.EncryptedSharedPreferences.create(
            context, "mjr-secure",
            androidx.security.crypto.MasterKey.Builder(context)
                .setKeyScheme(
                    androidx.security.crypto.MasterKey.KeyScheme.AES256_GCM)
                .build(),
            androidx.security.crypto.EncryptedSharedPreferences
                .PrefKeyEncryptionScheme.AES256_SIV,
            androidx.security.crypto.EncryptedSharedPreferences
                .PrefValueEncryptionScheme.AES256_GCM)
    } catch (_: Exception) {
        context.getSharedPreferences("mjr", Context.MODE_PRIVATE)
    }
    var profiles by mutableStateOf(loadProfiles())
    var theme by mutableStateOf(prefs.getString("theme", "system") ?: "system")

    private fun loadProfiles(): List<HostProfile> {
        val raw = prefs.getString("profiles_v1", null) ?: return emptyList()
        val arr = JSONArray(raw)
        return List(arr.length()) { HostProfile.fromJson(arr.getJSONObject(it)) }
    }
    fun save() {
        val arr = JSONArray()
        profiles.forEach { arr.put(it.toJson()) }
        prefs.edit().putString("profiles_v1", arr.toString()).apply()
    }
    fun upsert(p: HostProfile) {
        profiles = if (profiles.any { it.id == p.id })
            profiles.map { if (it.id == p.id) p else it } else profiles + p
        save()
    }
    fun delete(p: HostProfile) { profiles = profiles.filter { it.id != p.id }; save() }
    fun applyTheme(value: String) {
        theme = value
        prefs.edit().putString("theme", value).apply()
    }
}

class Remote(val profile: HostProfile) {
    private var session: Session? = null
    private val cleanBase get() = profile.apiBase.trimEnd('/')

    private fun api(method: String, path: String, body: String? = null, isJson: Boolean = false): String {
        val conn = URL(cleanBase + path).openConnection() as HttpURLConnection
        conn.requestMethod = method
        conn.setRequestProperty("Authorization", "Bearer ${profile.apiToken}")
        if (body != null) {
            conn.doOutput = true
            if (isJson) conn.setRequestProperty("Content-Type", "application/json")
            conn.outputStream.write(body.toByteArray())
        }
        val code = conn.responseCode
        val text = (if (code >= 400) conn.errorStream else conn.inputStream)
            ?.bufferedReader()?.readText() ?: ""
        if (code >= 400) throw Exception("HTTP $code $text")
        return text
    }

    fun openSession(): Session = connect()

    private fun connect(): Session {
        session?.let { if (it.isConnected) return it }
        val jsch = JSch()
        if (profile.privateKey.isNotBlank()) {
            jsch.addIdentity("mjr", profile.privateKey.toByteArray(), null, null)
        }
        val s = jsch.getSession(profile.user, profile.host, profile.port)
        if (profile.password.isNotEmpty()) s.setPassword(profile.password)
        s.setConfig("StrictHostKeyChecking", "no")
        s.connect(15000)
        session = s
        return s
    }

    fun list(path: String): List<Entry> {
        if (profile.isApi) {
            val encoded = URLEncoder.encode(path, "UTF-8")
            val json = JSONObject(api("GET", "/api/list?path=$encoded"))
            val arr = json.optJSONArray("entries") ?: JSONArray()
            return List(arr.length()) {
                val o = arr.getJSONObject(it)
                Entry(o.optString("name"), o.optString("path"),
                    o.optBoolean("is_dir"), o.optLong("size"))
            }
        }
        val channel = connect().openChannel("sftp") as ChannelSftp
        channel.connect()
        @Suppress("UNCHECKED_CAST")
        val files = channel.ls(path) as java.util.Vector<ChannelSftp.LsEntry>
        val result = files.filter { it.filename != "." && it.filename != ".." }.map {
            Entry(it.filename,
                if (path.endsWith("/")) path + it.filename else "$path/${it.filename}",
                it.attrs.isDir, it.attrs.size)
        }.sortedWith(compareBy({ !it.isDir }, { it.name.lowercase() }))
        channel.disconnect()
        return result
    }

    fun readText(entry: Entry): String {
        if (profile.isApi) {
            val encoded = URLEncoder.encode(entry.path, "UTF-8")
            return JSONObject(api("GET", "/api/read?path=$encoded")).optString("content")
        }
        val channel = connect().openChannel("sftp") as ChannelSftp
        channel.connect()
        val text = channel.get(entry.path).bufferedReader().readText()
        channel.disconnect()
        return text
    }

    fun writeText(path: String, content: String) {
        if (profile.isApi) {
            api("PUT", "/api/write",
                JSONObject().put("path", path).put("content", content).toString(), isJson = true)
            return
        }
        val channel = connect().openChannel("sftp") as ChannelSftp
        channel.connect()
        channel.put(content.byteInputStream(), path)
        channel.disconnect()
    }

    fun mkdir(path: String) {
        if (profile.isApi) api("POST", "/api/mkdir",
            JSONObject().put("path", path).toString(), isJson = true)
        else run("mkdir -p ${quote(path)}")
    }

    fun createFile(path: String) {
        if (profile.isApi) api("POST", "/api/create",
            JSONObject().put("path", path).toString(), isJson = true)
        else run("touch ${quote(path)}")
    }

    fun delete(path: String) {
        if (profile.isApi) {
            val encoded = URLEncoder.encode(path, "UTF-8")
            api("DELETE", "/api/delete?path=$encoded")
        } else run("rm -rf ${quote(path)}")
    }

    fun info(path: String): String {
        if (profile.isApi) {
            val encoded = URLEncoder.encode(path, "UTF-8")
            val json = JSONObject(api("GET", "/api/info?path=$encoded"))
            return "Path: ${json.optString("path", path)}\n" +
                "Tipe: ${if (json.optBoolean("is_dir")) "Folder" else "File"}\n" +
                "Ukuran: ${json.optLong("size")} byte\n" +
                "Permission: ${json.optString("mode")} (${json.optString("mode_text")})\n" +
                "Owner: ${json.optString("owner")}:${json.optString("group")}"
        }
        return run("stat -c 'Path: %n\nTipe: %F\nUkuran: %s byte\n" +
            "Permission: %a (%A)\nOwner: %U:%G\nDiubah: %y' ${quote(path)}")
    }

    fun chmod(path: String, mode: String) {
        if (profile.isApi) {
            api("POST", "/api/chmod",
                JSONObject().put("path", path).put("mode", mode).toString(), isJson = true)
            return
        }
        run("chmod $mode ${quote(path)}")
    }

    fun upload(data: ByteArray, path: String) {
        if (profile.isApi) {
            val encoded = URLEncoder.encode(path, "UTF-8")
            val conn = URL("$cleanBase/api/upload?path=$encoded")
                .openConnection() as HttpURLConnection
            conn.requestMethod = "PUT"
            conn.doOutput = true
            conn.setRequestProperty("Authorization", "Bearer ${profile.apiToken}")
            conn.outputStream.write(data)
            if (conn.responseCode >= 400)
                throw Exception("Upload gagal HTTP ${conn.responseCode}")
            return
        }
        val channel = connect().openChannel("sftp") as ChannelSftp
        channel.connect()
        channel.put(data.inputStream(), path)
        channel.disconnect()
    }

    fun bindMounts(): List<String> {
        if (profile.isApi) {
            val json = JSONObject(api("GET", "/api/bindmounts"))
            val arr = json.optJSONArray("mounts") ?: return emptyList()
            return (0 until arr.length()).map {
                arr.getJSONObject(it).optString("path")
            }
        }
        return run("awk '\$1 ~ /bindmount/ {print \$2}' /proc/mounts")
            .lines().filter { it.isNotBlank() && !it.startsWith("[") }
    }

    fun bindMount(path: String): String {
        if (profile.isApi) {
            val json = JSONObject(api("POST", "/api/bindmount",
                JSONObject().put("path", path).toString(), isJson = true))
            return "Terpasang. Salinan persisten: ${json.optString("copy")}"
        }
        val copy = "\$HOME/workspace/bindmount/" +
            path.trim('/').replace('/', '_')
        return run("mkdir -p \"\$(dirname $copy)\" && " +
            "[ -e $copy ] || cp -a ${quote(path)} $copy; " +
            "mount --bind $copy ${quote(path)} && echo Terpasang: $copy")
    }

    fun unbind(path: String) {
        if (profile.isApi) {
            api("POST", "/api/unbind",
                JSONObject().put("path", path).toString(), isJson = true)
            return
        }
        run("umount ${quote(path)}")
    }

    fun fetchBindmountTemplates(): List<BindmountTemplateStatus> {
        if (!profile.isApi) throw Exception("Template bind mount hanya tersedia via API.")
        val json = JSONObject(api("GET", "/api/bindmount/templates"))
        val arr = json.optJSONArray("templates") ?: JSONArray()
        return List(arr.length()) { i ->
            val o = arr.getJSONObject(i)
            BindmountTemplateStatus(
                key = o.optString("key"),
                target = o.optString("target"),
                template = o.optString("template"),
                templateExists = o.optBoolean("template_exists"),
                copy = o.optString("copy"),
                copyExists = o.optBoolean("copy_exists"),
                inActiveJson = o.optBoolean("in_active_json"),
                mounted = o.optBoolean("mounted"),
            )
        }
    }

    fun applyBindmountTemplates(
        presets: List<SafetyBindmountPreset> = SafetyBindmountPreset.entries,
        remount: Boolean = true,
    ): Int {
        if (!profile.isApi) throw Exception("Template bind mount hanya tersedia via API.")
        val payload = JSONObject()
            .put("presets", JSONArray(presets.map { it.keyName }))
            .put("remount", remount)
        val json = JSONObject(api("POST", "/api/bindmount/templates", payload.toString(), isJson = true))
        return json.optJSONArray("applied")?.length() ?: 0
    }

    fun revertBindmountTemplates(
        presets: List<SafetyBindmountPreset> = SafetyBindmountPreset.entries,
    ): Int {
        if (!profile.isApi) throw Exception("Template bind mount hanya tersedia via API.")
        val payload = JSONObject()
            .put("presets", JSONArray(presets.map { it.keyName }))
        val json = JSONObject(api("POST", "/api/bindmount/templates/revert", payload.toString(), isJson = true))
        return json.optJSONArray("reverted")?.length() ?: 0
    }

    fun rename(from: String, to: String) {
        if (profile.isApi) {
            api("POST", "/api/rename",
                JSONObject().put("from", from).put("to", to).toString(), isJson = true)
            return
        }
        run("mv ${quote(from)} ${quote(to)}")
    }

    fun compress(path: String, format: String): String {
        if (profile.isApi) {
            val json = JSONObject(api("POST", "/api/compress",
                JSONObject().put("path", path).put("format", format).toString(), isJson = true))
            return json.optString("path", "$path.$format")
        }
        val parent = path.substringBeforeLast('/', "/").ifEmpty { "/" }
        val name = path.substringAfterLast('/')
        val dest = "$path.$format"
        if (format == "zip") {
            run("cd ${quote(parent)} && zip -qr ${quote("$name.zip")} ${quote(name)}")
        } else {
            run("tar -czf ${quote(dest)} -C ${quote(parent)} ${quote(name)}")
        }
        return dest
    }

    fun duplicate(path: String) {
        if (profile.isApi) throw Exception("Duplikat lewat API belum didukung.")
        run("cp -a ${quote(path)} ${quote("$path copy")}")
    }

    fun downloadBytes(path: String): ByteArray {
        if (profile.isApi) {
            val encoded = URLEncoder.encode(path, "UTF-8")
            val conn = URL("$cleanBase/api/download?path=$encoded")
                .openConnection() as HttpURLConnection
            conn.setRequestProperty("Authorization", "Bearer ${profile.apiToken}")
            if (conn.responseCode >= 400) throw Exception("HTTP ${conn.responseCode}")
            return conn.inputStream.readBytes()
        }
        val channel = connect().openChannel("sftp") as ChannelSftp
        channel.connect()
        val bytes = channel.get(path).readBytes()
        channel.disconnect()
        return bytes
    }

    fun searchFiles(root: String, query: String): List<Entry> {
        if (profile.isApi) {
            val q = URLEncoder.encode(query, "UTF-8")
            val r = URLEncoder.encode(root, "UTF-8")
            val json = JSONObject(api("GET", "/api/search?path=$r&q=$q"))
            val arr = json.optJSONArray("results") ?: JSONArray()
            return (0 until arr.length()).map {
                val item = arr.getJSONObject(it)
                val path = item.optString("path")
                Entry(path.substringAfterLast('/'), path,
                    item.optBoolean("is_dir"), item.optLong("size"))
            }
        }
        val out = run("find ${quote(root)} -iname ${quote("*$query*")} " +
            "-printf '%y %s %p\\n' 2>/dev/null | head -200")
        return out.lines().mapNotNull { line ->
            val parts = line.split(" ", limit = 3)
            if (parts.size < 3) null
            else Entry(parts[2].substringAfterLast('/'), parts[2],
                parts[0] == "d", parts[1].toLongOrNull() ?: 0)
        }
    }

    fun grepFiles(root: String, query: String): List<Pair<Entry, String>> {
        if (profile.isApi) {
            val q = URLEncoder.encode(query, "UTF-8")
            val r = URLEncoder.encode(root, "UTF-8")
            val json = JSONObject(api("GET", "/api/grep?path=$r&q=$q"))
            val arr = json.optJSONArray("results") ?: JSONArray()
            return (0 until arr.length()).map {
                val item = arr.getJSONObject(it)
                val path = item.optString("path")
                Entry(path.substringAfterLast('/'), path, false, 0) to
                    "Baris ${item.optInt("line")}: ${item.optString("snippet")}"
            }
        }
        val out = run("grep -rInI -m 3 --exclude-dir=.git " +
            "--exclude-dir=node_modules ${quote(query)} ${quote(root)} " +
            "2>/dev/null | head -200")
        return out.lines().mapNotNull { line ->
            val first = line.indexOf(':')
            if (first < 0) return@mapNotNull null
            val second = line.indexOf(':', first + 1)
            if (second < 0) return@mapNotNull null
            val path = line.substring(0, first)
            Entry(path.substringAfterLast('/'), path, false, 0) to
                "Baris ${line.substring(first + 1, second)}: " +
                line.substring(second + 1).trim()
        }
    }

    fun run(command: String): String {
        val channel = connect().openChannel("exec") as ChannelExec
        channel.setCommand(command)
        val input = channel.inputStream
        val error = channel.errStream
        channel.connect()
        val output = input.bufferedReader().readText() + error.bufferedReader().readText()
        val status = channel.exitStatus
        channel.disconnect()
        if (status != 0) throw Exception("Exit $status: $output")
        return output
    }

    private fun quote(value: String) = "'" + value.replace("'", "'\\''") + "'"

    companion object {
        fun pair(base: String, code: String): String {
            val clean = base.trimEnd('/')
            val conn = URL("$clean/api/pair").openConnection() as HttpURLConnection
            conn.requestMethod = "POST"
            conn.doOutput = true
            conn.setRequestProperty("Content-Type", "application/json")
            conn.outputStream.write(JSONObject().put("code", code).toString().toByteArray())
            if (conn.responseCode >= 400) throw Exception("Pairing gagal HTTP ${conn.responseCode}")
            return JSONObject(conn.inputStream.bufferedReader().readText()).optString("token")
        }
    }
}

fun safetyColor(path: String): Color {
    val name = path.substringAfterLast('/')
    val red = listOf("/proc", "/sys", "/dev", "/run", "/usr/lib", "/lib", "/bin",
        "/sbin", "/boot", "/etc", "/opt/hatch-private", "/opt/hatch/bin", "/var/log", "/var/lib")
    if (red.any { path == it || path.startsWith("$it/") }) return Color(0xFFD64545)
    val segments = path.split('/')
    if (segments.any { it in setOf(".ssh", ".cloudflared", ".gnupg", ".aws", "hostkeys",
            ".mjr-files", ".cache", "cache", "logs", "log", "sessions") })
        return Color(0xFFD64545)
    if (name.startsWith("id_") || name.endsWith(".key") || name.endsWith(".pem") ||
        name.startsWith(".env") || "token" in name || "credential" in name ||
        "secret" in name || name == "devices.json" || name == "sftp_key" ||
        name.startsWith("sshd_config")) return Color(0xFFD64545)
    if (path == "/opt/hatch" || path.startsWith("/opt/hatch/"))
        return Color(0xFFE0A800)
    if (name in setOf("MEMORY.md", "SOUL.md", "AGENTS.md", "USER.md", "IDENTITY.md",
            "TOOLS.md", "pubspec.yaml", "restore-vm-ssh.sh") ||
        segments.any { it in setOf("memory", "goals", "cron.d", ".config", ".github") } ||
        name.endsWith(".service") || name.endsWith(".socket")) return Color(0xFFE0A800)
    return Color(0xFF2E9E4F)
}

class MainActivity : ComponentActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        setContent {
            val focusManager = LocalFocusManager.current
            val store = remember { Store(this) }
            val dark = when (store.theme) {
                "light" -> false
                "dark" -> true
                else -> isSystemInDarkTheme()
            }
            MaterialTheme(colorScheme = if (dark) darkColorScheme() else lightColorScheme()) {
                Box(Modifier.fillMaxSize().pointerInput(Unit) {
                    detectTapGestures(onTap = { focusManager.clearFocus() })
                }) {
                    App(store)
                }
            }
        }
    }
}