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
        "/sbin", "/boot", "/etc", "/opt/hatch/bin", "/var/log", "/var/lib")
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

sealed interface Screen {
    data object Home : Screen
    data class Browser(val profile: HostProfile, val path: String) : Screen
    data class Editor(val profile: HostProfile, val entry: Entry) : Screen
    data class Terminal(val profile: HostProfile) : Screen
    data class Vps(val profile: HostProfile) : Screen
}

@Composable
fun App(store: Store) {
    var screen by remember { mutableStateOf<Screen>(Screen.Home) }
    when (val s = screen) {
        Screen.Home -> Home(store) { screen = it }
        is Screen.Browser -> Browser(store, s.profile, s.path,
            { screen = it }, { screen = Screen.Home })
        is Screen.Editor -> Editor(s.profile, s.entry) {
            screen = Screen.Browser(s.profile,
                s.entry.path.substringBeforeLast('/', "/").ifEmpty { "/" })
        }
        is Screen.Terminal -> Terminal(s.profile) { screen = Screen.Home }
        is Screen.Vps -> Vps(s.profile) { screen = Screen.Home }
    }
}

@Composable
fun Home(store: Store, go: (Screen) -> Unit) {
    var tab by remember { mutableIntStateOf(2) }
    val tabs = listOf(
        "Metrics" to Icons.Default.Memory,
        "Terminal" to Icons.Default.Terminal,
        "SFTP" to Icons.Default.Folder,
        "Container" to Icons.Default.Inventory2,
        "More" to Icons.Default.MoreHoriz,
    )
    Scaffold(bottomBar = {
        NavigationBar {
            tabs.forEachIndexed { index, (label, icon) ->
                NavigationBarItem(
                    selected = tab == index,
                    onClick = { tab = index },
                    icon = { Icon(icon, label) },
                    label = { Text(label) })
            }
        }
    }) { padding ->
        Box(Modifier.padding(padding)) {
            when (tab) {
                0 -> Metrics(store)
                1 -> ProfileList(store, "Terminal") { go(Screen.Terminal(it)) }
                2 -> Hosts(store, go)
                3 -> ProfileList(store, "Container Server") { go(Screen.Vps(it)) }
                else -> Settings(store)
            }
        }
    }
}

@Composable
fun ProfileRow(profile: HostProfile) {
    Row(verticalAlignment = Alignment.CenterVertically) {
        val (icon, color) = when (profile.type) {
            "api" -> Icons.Default.Cloud to Color(0xFF0A84FF)
            "vps" -> Icons.Default.Dns to Color(0xFF30D158)
            else -> Icons.Default.Folder to Color(0xFFFF9F0A)
        }
        Box(Modifier.size(42.dp).clip(RoundedCornerShape(10.dp)).background(color),
            contentAlignment = Alignment.Center) {
            Icon(icon, null, tint = Color.White)
        }
        Spacer(Modifier.width(12.dp))
        Column {
            Text(profile.name, style = MaterialTheme.typography.titleMedium)
            Text(profile.detail, style = MaterialTheme.typography.bodySmall,
                fontFamily = FontFamily.Monospace,
                color = MaterialTheme.colorScheme.onSurfaceVariant)
        }
    }
}

@Composable
fun ProfileList(store: Store, title: String, onClick: (HostProfile) -> Unit) {
    Column(Modifier.fillMaxSize().padding(16.dp)) {
        Text(title, style = MaterialTheme.typography.headlineLarge)
        Spacer(Modifier.height(16.dp))
        LazyColumn {
            items(store.profiles.filter { !it.isApi }) { profile ->
                Card(Modifier.fillMaxWidth().padding(bottom = 10.dp)
                    .clickable { onClick(profile) }) {
                    Box(Modifier.padding(16.dp)) { ProfileRow(profile) }
                }
            }
        }
    }
}

@Composable
fun Hosts(store: Store, go: (Screen) -> Unit) {
    var editing by remember { mutableStateOf<HostProfile?>(null) }
    var adding by remember { mutableStateOf(false) }
    var renaming by remember { mutableStateOf<HostProfile?>(null) }
    var renameName by remember { mutableStateOf("") }
    Scaffold(floatingActionButton = {
        ExtendedFloatingActionButton(onClick = { adding = true }) {
            Icon(Icons.Default.Add, null); Text("Akun baru")
        }
    }) { padding ->
        Column(Modifier.padding(padding).padding(16.dp)) {
            Text("Hosts", style = MaterialTheme.typography.headlineLarge)
            Text("${store.profiles.size} akun",
                color = MaterialTheme.colorScheme.onSurfaceVariant)
            Spacer(Modifier.height(16.dp))
            LazyColumn {
                items(store.profiles) { profile ->
                    Card(Modifier.fillMaxWidth().padding(bottom = 10.dp)
                        .clickable { go(Screen.Browser(profile, profile.path)) }) {
                        Row(Modifier.padding(16.dp),
                            verticalAlignment = Alignment.CenterVertically) {
                            Box(Modifier.weight(1f)) { ProfileRow(profile) }
                            IconButton(onClick = {
                                renameName = profile.name
                                renaming = profile
                            }) {
                                Icon(Icons.Default.DriveFileRenameOutline, "Ganti Nama")
                            }
                            IconButton(onClick = { editing = profile }) {
                                Icon(Icons.Default.Edit, "Atur ulang")
                            }
                            IconButton(onClick = { store.delete(profile) }) {
                                Icon(Icons.Default.Delete, "Hapus")
                            }
                        }
                    }
                }
            }
        }
    }
    if (adding) ProfileEditor(null, { adding = false }) { store.upsert(it); adding = false }
    editing?.let { profile ->
        ProfileEditor(profile, { editing = null }) { store.upsert(it); editing = null }
    }
    renaming?.let { profile ->
        AlertDialog(
            onDismissRequest = { renaming = null },
            title = { Text("Ganti Nama Akun") },
            text = {
                Column {
                    Field("Nama", renameName) { renameName = it }
                    Text("Contoh: SFTP - Scout, Backend - Vex. Nama tampil di Hosts, Terminal, Metrics, dan Container.",
                        style = MaterialTheme.typography.bodySmall)
                }
            },
            confirmButton = {
                Button(onClick = {
                    val name = renameName.trim()
                    if (name.isNotEmpty()) {
                        store.upsert(profile.copy(name = name))
                    }
                    renaming = null
                }) { Text("Simpan") }
            },
            dismissButton = {
                TextButton(onClick = { renaming = null }) { Text("Batal") }
            })
    }
}

@Composable
fun ProfileEditor(initial: HostProfile?, dismiss: () -> Unit, save: (HostProfile) -> Unit) {
    var draft by remember { mutableStateOf(initial?.copy() ?: HostProfile()) }
    var pairCode by remember { mutableStateOf("") }
    var error by remember { mutableStateOf<String?>(null) }
    val scope = rememberCoroutineScope()
    AlertDialog(
        onDismissRequest = dismiss,
        title = { Text("Akun") },
        text = {
            LazyColumn {
                item {
                    Row {
                        listOf("api" to "API", "sftp" to "SFTP", "vps" to "VPS")
                            .forEach { (value, label) ->
                                FilterChip(draft.type == value,
                                    { draft = draft.copy(type = value) },
                                    { Text(label) }, Modifier.padding(end = 6.dp))
                            }
                    }
                    Field("Nama", draft.name) { draft = draft.copy(name = it) }
                    if (draft.isApi) {
                        Field("Alamat", draft.apiBase) { draft = draft.copy(apiBase = it) }
                        Field("Kode pairing", pairCode) { pairCode = it }
                        if (draft.apiToken.isNotEmpty()) Text("Sudah terhubung")
                    } else {
                        Field("Host", draft.host) { draft = draft.copy(host = it) }
                        Field("Port", draft.port.toString()) {
                            draft = draft.copy(port = it.toIntOrNull() ?: 22)
                        }
                        Field("User", draft.user) { draft = draft.copy(user = it) }
                        Field("Password", draft.password) { draft = draft.copy(password = it) }
                        Field("Folder awal", draft.path) { draft = draft.copy(path = it) }
                        Field("Private key PEM", draft.privateKey, 5) {
                            draft = draft.copy(privateKey = it)
                        }
                    }
                    error?.let { Text(it, color = MaterialTheme.colorScheme.error) }
                }
            }
        },
        confirmButton = {
            Button(onClick = {
                scope.launch {
                    try {
                        if (draft.isApi && pairCode.isNotEmpty()) {
                            val token = withContext(Dispatchers.IO) {
                                Remote.pair(draft.apiBase, pairCode)
                            }
                            draft = draft.copy(apiToken = token)
                        }
                        save(draft)
                    } catch (e: Exception) { error = e.message }
                }
            }) { Text("Simpan") }
        },
        dismissButton = { TextButton(onClick = dismiss) { Text("Batal") } })
}

@Composable
fun Field(label: String, value: String, lines: Int = 1, onChange: (String) -> Unit) {
    OutlinedTextField(value, onChange, label = { Text(label) },
        modifier = Modifier.fillMaxWidth().padding(vertical = 4.dp),
        minLines = lines, singleLine = lines == 1)
}

@Composable
fun SafetyTemplatesDialog(
    profile: HostProfile,
    dismiss: () -> Unit,
    onDone: (String) -> Unit,
) {
    val scope = rememberCoroutineScope()
    var statuses by remember { mutableStateOf<List<BindmountTemplateStatus>>(emptyList()) }
    var busy by remember { mutableStateOf(false) }
    var error by remember { mutableStateOf<String?>(null) }

    fun refresh() {
        busy = true
        scope.launch {
            try {
                statuses = withContext(Dispatchers.IO) { Remote(profile).fetchBindmountTemplates() }
                error = null
            } catch (e: Exception) {
                error = e.message
            }
            busy = false
        }
    }

    LaunchedEffect(profile.id) { refresh() }

    AlertDialog(
        onDismissRequest = dismiss,
        title = { Text("Safety Bindmount Templates") },
        text = {
            Column {
                if (busy) CircularProgressIndicator(Modifier.padding(bottom = 8.dp))
                error?.let { Text(it, color = MaterialTheme.colorScheme.error) }
                statuses.forEach { item ->
                    Row(
                        Modifier.fillMaxWidth().padding(vertical = 6.dp),
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        Column(Modifier.weight(1f)) {
                            Text(item.key, style = MaterialTheme.typography.titleSmall)
                            Text(
                                if (item.mounted) "Mounted · active.json" else "Belum ter-mount",
                                style = MaterialTheme.typography.bodySmall,
                                color = if (item.mounted) Color(0xFF2E9E4F) else MaterialTheme.colorScheme.onSurfaceVariant,
                            )
                        }
                        val preset = SafetyBindmountPreset.entries.firstOrNull { it.keyName == item.key }
                        if (preset != null) {
                            TextButton(enabled = !busy, onClick = {
                                busy = true
                                scope.launch {
                                    try {
                                        withContext(Dispatchers.IO) {
                                            Remote(profile).revertBindmountTemplates(listOf(preset))
                                        }
                                        refresh()
                                        onDone("Revert ${item.key} selesai.")
                                    } catch (e: Exception) {
                                        error = e.message
                                        busy = false
                                    }
                                }
                            }) { Text("Revert") }
                        }
                    }
                }
            }
        },
        confirmButton = {
            Button(enabled = !busy, onClick = {
                busy = true
                scope.launch {
                    try {
                        withContext(Dispatchers.IO) {
                            Remote(profile).applyBindmountTemplates(remount = true)
                        }
                        refresh()
                        onDone("Semua template safety di-apply & remount.")
                    } catch (e: Exception) {
                        error = e.message
                        busy = false
                    }
                }
            }) { Text("Apply All") }
        },
        dismissButton = {
            TextButton(onClick = dismiss) { Text("Tutup") }
        },
    )
}

@Composable
fun Browser(store: Store, profile: HostProfile, path: String,
            go: (Screen) -> Unit, back: () -> Unit) {
    var entries by remember { mutableStateOf<List<Entry>>(emptyList()) }
    var error by remember { mutableStateOf<String?>(null) }
    var showHidden by remember { mutableStateOf(true) }
    var search by remember { mutableStateOf("") }
    var searchMode by remember { mutableStateOf(0) }
    var searchResults by remember { mutableStateOf<List<Entry>?>(null) }
    var searchSnippets by remember { mutableStateOf>(emptyMap()) }
    var searching by remember { mutableStateOf(false) }
    var newName by remember { mutableStateOf("") }
    var creating by remember { mutableStateOf<String?>(null) }
    var menuEntry by remember { mutableStateOf<Entry?>(null) }
    var renameEntry by remember { mutableStateOf<Entry?>(null) }
    var renameText by remember { mutableStateOf("") }
    var infoText by remember { mutableStateOf<String?>(null) }
    var chmodEntry by remember { mutableStateOf<Entry?>(null) }
    var chmodText by remember { mutableStateOf("755") }
    var selecting by remember { mutableStateOf(false) }
    var bindEntry by remember { mutableStateOf<Entry?>(null) }
    var bindMessage by remember { mutableStateOf<String?>(null) }
    var showTemplates by remember { mutableStateOf(false) }
    var selected by remember { mutableStateOf<Set<String>>(emptySet()) }
    var busy by remember { mutableStateOf<String?>(null) }
    val scope = rememberCoroutineScope()

    fun load() {
        scope.launch {
            try {
                entries = withContext(Dispatchers.IO) { Remote(profile).list(path) }
                error = null
            } catch (e: Exception) { error = e.message }
        }
    }
    val context = LocalContext.current
    var bindPaths by remember { mutableStateOf<List<String>>(emptyList()) }
    var showBindList by remember { mutableStateOf(false) }
    val uploadLauncher = androidx.activity.compose.rememberLauncherForActivityResult(
        androidx.activity.result.contract.ActivityResultContracts.GetContent()
    ) { uri ->
        if (uri != null) {
            busy = "Mengunggah…"
            scope.launch {
                try {
                    val name = uri.lastPathSegment?.substringAfterLast('/')
                        ?: "upload.bin"
                    val data = withContext(Dispatchers.IO) {
                        context.contentResolver.openInputStream(uri)
                            ?.readBytes() ?: ByteArray(0)
                    }
                    val target = if (path.endsWith("/")) path + name
                        else "$path/$name"
                    withContext(Dispatchers.IO) {
                        Remote(profile).upload(data, target)
                    }
                    load()
                } catch (e: Exception) { error = e.message }
                busy = null
            }
        }
    }
    LaunchedEffect(path) {
        load()
        bindPaths = withContext(Dispatchers.IO) {
            runCatching { Remote(profile).bindMounts() }.getOrDefault(emptyList())
        }
    }

    Scaffold(topBar = {
        TopAppBar(
            title = { Text(path.substringAfterLast('/').ifEmpty { profile.name }) },
            navigationIcon = {
                IconButton(onClick = back) { Icon(Icons.Default.ArrowBack, "Kembali") }
            },
            actions = {
                if (profile.isApi) IconButton(onClick = { showTemplates = true }) {
                    Icon(Icons.Default.Shield, "Safety Templates")
                }
                if (!profile.isApi) IconButton(onClick = { go(Screen.Vps(profile)) }) {
                    Icon(Icons.Default.Dns, "Dashboard VPS")
                }
                IconButton(onClick = { go(Screen.Terminal(profile)) }) {
                    Icon(Icons.Default.Terminal, "Terminal")
                }
                IconButton(onClick = { showHidden = !showHidden }) {
                    Icon(if (showHidden) Icons.Default.Visibility
                        else Icons.Default.VisibilityOff, "Tersembunyi")
                }
                IconButton(onClick = { creating = "dir" }) {
                    Icon(Icons.Default.CreateNewFolder, "Folder baru")
                }
                IconButton(onClick = { creating = "file" }) {
                    Icon(Icons.Default.NoteAdd, "File baru")
                }
                IconButton(onClick = { uploadLauncher.launch("*/*") }) {
                    Icon(Icons.Default.Upload, "Upload dari HP")
                }
                IconButton(onClick = { showBindList = true }) {
                    Icon(Icons.Default.Link, "Bind mount aktif")
                }
            })
    }) { padding ->
        Column(Modifier.padding(padding).padding(horizontal = 16.dp)) {
            Text(path, fontFamily = FontFamily.Monospace,
                color = MaterialTheme.colorScheme.primary)
            OutlinedTextField(search, {
                    search = it
                    if (it.isEmpty()) searchResults = null
                },
                label = { Text("Cari nama atau isi teks") },
                modifier = Modifier.fillMaxWidth().padding(vertical = 8.dp),
                singleLine = true)
            if (search.isNotEmpty()) {
                Row {
                    FilterChip(searchMode == 0, { searchMode = 0 },
                        { Text("Nama file") }, Modifier.padding(end = 6.dp))
                    FilterChip(searchMode == 1, { searchMode = 1 },
                        { Text("Isi teks") })
                }
                Button(onClick = {
                    searching = true
                    scope.launch {
                        try {
                            if (searchMode == 0) {
                                searchResults = withContext(Dispatchers.IO) {
                                    Remote(profile).searchFiles(path, search.trim())
                                }
                                searchSnippets = emptyMap()
                            } else {
                                val hits = withContext(Dispatchers.IO) {
                                    Remote(profile).grepFiles(path, search.trim())
                                }
                                searchResults = hits.map { it.first }
                                searchSnippets = hits.associate { it.first.path to it.second }
                            }
                            error = null
                        } catch (e: Exception) { error = e.message }
                        searching = false
                    }
                }, enabled = !searching) {
                    Text(if (searching) "Mencari…" else "Cari di folder ini dan subfoldernya")
                }
                searchResults?.let {
                    Text("Hasil pencarian (${it.size})",
                        style = MaterialTheme.typography.titleSmall)
                }
            }
            if (selecting) {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Text("${selected.size} dipilih")
                    Spacer(Modifier.weight(1f))
                    TextButton(onClick = {
                        val targets = selected.toList()
                        selecting = false; selected = emptySet()
                        busy = "Mengompres…"
                        scope.launch {
                            withContext(Dispatchers.IO) {
                                targets.forEach {
                                    runCatching { Remote(profile).compress(it, "tar.gz") }
                                }
                            }
                            busy = null; load()
                        }
                    }, enabled = selected.isNotEmpty()) { Text("Compress") }
                    TextButton(onClick = {
                        val targets = selected.toList()
                        selecting = false; selected = emptySet()
                        busy = "Menghapus…"
                        scope.launch {
                            withContext(Dispatchers.IO) {
                                targets.forEach {
                                    runCatching { Remote(profile).delete(it) }
                                }
                            }
                            busy = null; load()
                        }
                    }, enabled = selected.isNotEmpty()) {
                        Text("Hapus", color = MaterialTheme.colorScheme.error)
                    }
                    TextButton(onClick = {
                        selecting = false; selected = emptySet()
                    }) { Text("Selesai") }
                }
            }
            error?.let { Text(it, color = MaterialTheme.colorScheme.error) }
            LazyColumn {
                items(searchResults ?: entries.filter {
                    (showHidden || !it.name.startsWith(".")) &&
                        (search.isEmpty() || it.name.contains(search, true))
                }) { entry ->
                    Card(Modifier.fillMaxWidth().padding(bottom = 8.dp)
                        .combinedClickable(
                            onClick = {
                                if (selecting) {
                                    selected = if (entry.path in selected)
                                        selected - entry.path
                                    else selected + entry.path
                                } else if (entry.isDir)
                                    go(Screen.Browser(profile, entry.path))
                                else go(Screen.Editor(profile, entry))
                            },
                            onLongClick = { menuEntry = entry })) {
                        Row(Modifier.padding(14.dp),
                            verticalAlignment = Alignment.CenterVertically) {
                            Box {
                                Icon(if (entry.isDir) Icons.Default.Folder
                                    else Icons.Default.Description, null)
                                Box(Modifier.size(9.dp).clip(CircleShape)
                                    .background(safetyColor(entry.path))
                                    .align(Alignment.BottomEnd))
                            }
                            Spacer(Modifier.width(12.dp))
                            Column {
                                Text(entry.name)
                                Text(searchSnippets[entry.path]
                                    ?: if (entry.isDir) "Folder" else "${entry.size} byte",
                                    style = MaterialTheme.typography.bodySmall,
                                    color = MaterialTheme.colorScheme.onSurfaceVariant)
                            }
                            Spacer(Modifier.weight(1f))
                            IconButton(onClick = {
                                scope.launch {
                                    try {
                                        withContext(Dispatchers.IO) {
                                            Remote(profile).delete(entry.path)
                                        }
                                        load()
                                    } catch (e: Exception) { error = e.message }
                                }
                            }) { Icon(Icons.Default.Delete, "Hapus") }
                        }
                    }
                }
            }
        }
    }
    if (showTemplates) {
        SafetyTemplatesDialog(
            profile = profile,
            dismiss = { showTemplates = false },
            onDone = { msg ->
                bindMessage = msg
                load()
            },
        )
    }
    busy?.let { message ->
        AlertDialog(onDismissRequest = {}, title = { Text(message) },
            text = { CircularProgressIndicator() }, confirmButton = {})
    }
    menuEntry?.let { entry ->
        fun act(label: String, block: () -> Unit) {
            menuEntry = null
            busy = label
            scope.launch {
                try {
                    withContext(Dispatchers.IO) { block() }
                    load()
                } catch (e: Exception) { error = e.message }
                busy = null
            }
        }
        AlertDialog(
            onDismissRequest = { menuEntry = null },
            title = { Text(entry.name) },
            text = {
                Column {
                    if (entry.isDir) {
                        TextButton(onClick = {
                            act("Mengompres ${entry.name}…") {
                                val remote = Remote(profile)
                                val archive = remote.compress(entry.path, "zip")
                                val bytes = remote.downloadBytes(archive)
                                val name = archive.substringAfterLast('/')
                                val values = android.content.ContentValues().apply {
                                    put(android.provider.MediaStore.Downloads.DISPLAY_NAME, name)
                                    put(android.provider.MediaStore.Downloads.MIME_TYPE, "application/zip")
                                }
                                val uri = context.contentResolver.insert(
                                    android.provider.MediaStore.Downloads.EXTERNAL_CONTENT_URI,
                                    values)
                                uri?.let {
                                    context.contentResolver.openOutputStream(it)
                                        ?.use { out -> out.write(bytes) }
                                }
                            }
                        }) { Text("Download Folder (zip ke Downloads)") }
                    }
                    TextButton(onClick = {
                        act("Mengompres ${entry.name}…") {
                            Remote(profile).compress(entry.path, "tar.gz")
                        }
                    }) { Text("Compress tar.gz") }
                    TextButton(onClick = {
                        act("Mengompres ${entry.name}…") {
                            Remote(profile).compress(entry.path, "zip")
                        }
                    }) { Text("Compress zip") }
                    TextButton(onClick = {
                        act("Menduplikat…") { Remote(profile).duplicate(entry.path) }
                    }) { Text("Duplicate") }
                    val clipboard = LocalClipboardManager.current
                    TextButton(onClick = {
                        clipboard.setText(AnnotatedString(entry.path))
                        menuEntry = null
                    }) { Text("Salin Path") }
                    TextButton(onClick = {
                        menuEntry = null
                        scope.launch {
                            try {
                                infoText = withContext(Dispatchers.IO) {
                                    Remote(profile).info(entry.path)
                                }
                            } catch (e: Exception) { error = e.message }
                        }
                    }) { Text("Get Info") }
                    TextButton(onClick = {
                        chmodText = if (entry.isDir) "755" else "644"
                        chmodEntry = entry
                        menuEntry = null
                    }) { Text("Permission") }
                    TextButton(onClick = {
                        selecting = true
                        selected = selected + entry.path
                        menuEntry = null
                    }) { Text("Select") }
                    if (safetyColor(entry.path) != Color(0xFFD64545)) {
                        TextButton(onClick = {
                            bindEntry = entry
                            menuEntry = null
                        }) { Text("Salin & Bind Mount") }
                        TextButton(onClick = {
                            menuEntry = null
                            busy = "Melepas bind mount…"
                            scope.launch {
                                try {
                                    withContext(Dispatchers.IO) {
                                        Remote(profile).unbind(entry.path)
                                    }
                                    bindMessage = "Bind mount ${entry.path} dilepas."
                                    load()
                                } catch (e: Exception) { error = e.message }
                                busy = null
                            }
                        }) { Text("Lepas Bind Mount") }
                    }
                    TextButton(onClick = {
                        renameText = entry.name
                        renameEntry = entry
                        menuEntry = null
                    }) { Text("Rename") }
                    TextButton(onClick = {
                        act("Menghapus…") { Remote(profile).delete(entry.path) }
                    }) { Text("Delete", color = MaterialTheme.colorScheme.error) }
                }
            },
            confirmButton = {},
            dismissButton = {
                TextButton(onClick = { menuEntry = null }) { Text("Batal") }
            })
    }
    if (showBindList) {
        AlertDialog(
            onDismissRequest = { showBindList = false },
            title = { Text("Bind mount aktif (${bindPaths.size})") },
            text = {
                Column {
                    if (bindPaths.isEmpty()) Text("Tidak ada bind mount aktif.")
                    bindPaths.forEach { item ->
                        Row(verticalAlignment = Alignment.CenterVertically) {
                            Text(item, Modifier.weight(1f),
                                fontFamily = FontFamily.Monospace,
                                style = MaterialTheme.typography.bodySmall)
                            TextButton(onClick = {
                                showBindList = false
                                busy = "Melepas bind mount…"
                                scope.launch {
                                    try {
                                        withContext(Dispatchers.IO) {
                                            Remote(profile).unbind(item)
                                        }
                                        bindPaths = bindPaths - item
                                        load()
                                    } catch (e: Exception) { error = e.message }
                                    busy = null
                                }
                            }) { Text("Lepas") }
                        }
                    }
                }
            },
            confirmButton = {
                Button(onClick = { showBindList = false }) { Text("Tutup") }
            })
    }
    bindEntry?.let { entry ->
        AlertDialog(
            onDismissRequest = { bindEntry = null },
            title = { Text("Salin & Bind Mount") },
            text = {
                Text("Folder ${entry.path} disalin ke workspace persisten lalu dipasang menimpa path aslinya, jadi bisa diedit lewat path asli. Sifatnya sementara, hilang saat VM ter-replace, salinan edit tetap ada di home. Lepas dengan menu Lepas Bind Mount. Folder konfigurasi internal dan binary runtime ditolak server.")
            },
            confirmButton = {
                Button(onClick = {
                    bindEntry = null
                    busy = "Menyalin & memasang bind mount…"
                    scope.launch {
                        try {
                            bindMessage = withContext(Dispatchers.IO) {
                                Remote(profile).bindMount(entry.path)
                            }
                            load()
                        } catch (e: Exception) { error = e.message }
                        busy = null
                    }
                }) { Text("Pasang") }
            },
            dismissButton = {
                TextButton(onClick = { bindEntry = null }) { Text("Batal") }
            })
    }
    bindMessage?.let { text ->
        AlertDialog(
            onDismissRequest = { bindMessage = null },
            title = { Text("Bind Mount") },
            text = { Text(text) },
            confirmButton = {
                Button(onClick = { bindMessage = null }) { Text("OK") }
            })
    }
    infoText?.let { text ->
        val clipboard = LocalClipboardManager.current
        AlertDialog(
            onDismissRequest = { infoText = null },
            title = { Text("Get Info") },
            text = { SelectionContainer { Text(text) } },
            confirmButton = {
                Button(onClick = {
                    clipboard.setText(AnnotatedString(text))
                    infoText = null
                }) { Text("Salin") }
            },
            dismissButton = {
                TextButton(onClick = { infoText = null }) { Text("Tutup") }
            })
    }
    chmodEntry?.let { entry ->
        AlertDialog(
            onDismissRequest = { chmodEntry = null },
            title = { Text("Permission (chmod)") },
            text = {
                Column {
                    Text(entry.path, style = MaterialTheme.typography.bodySmall)
                    OutlinedTextField(chmodText, { chmodText = it },
                        label = { Text("Mode oktal, mis. 755") },
                        singleLine = true)
                }
            },
            confirmButton = {
                Button(onClick = {
                    val mode = chmodText.trim()
                    chmodEntry = null
                    if (mode.length == 3 && mode.all { it in '0'..'7' }) {
                        scope.launch {
                            try {
                                withContext(Dispatchers.IO) {
                                    Remote(profile).chmod(entry.path, mode)
                                }
                                load()
                            } catch (e: Exception) { error = e.message }
                        }
                    } else error = "Mode harus 3 digit oktal, mis. 755"
                }) { Text("Terapkan") }
            },
            dismissButton = {
                TextButton(onClick = { chmodEntry = null }) { Text("Batal") }
            })
    }
    renameEntry?.let { entry ->
        AlertDialog(
            onDismissRequest = { renameEntry = null },
            title = { Text("Rename") },
            text = {
                Column {
                    Text(entry.path, style = MaterialTheme.typography.bodySmall)
                    OutlinedTextField(renameText, { renameText = it },
                        label = { Text("Nama baru") }, singleLine = true)
                }
            },
            confirmButton = {
                Button(onClick = {
                    val name = renameText.trim()
                    renameEntry = null
                    if (name.isNotEmpty() && name != entry.name && !name.contains('/')) {
                        val parent = entry.path.substringBeforeLast('/', "/")
                        val dest = if (parent == "/") "/$name" else "$parent/$name"
                        busy = "Mengganti nama…"
                        scope.launch {
                            try {
                                withContext(Dispatchers.IO) {
                                    Remote(profile).rename(entry.path, dest)
                                }
                                load()
                            } catch (e: Exception) { error = e.message }
                            busy = null
                        }
                    }
                }) { Text("Simpan") }
            },
            dismissButton = {
                TextButton(onClick = { renameEntry = null }) { Text("Batal") }
            })
    }
    creating?.let { kind ->
        AlertDialog(
            onDismissRequest = { creating = null },
            title = { Text(if (kind == "dir") "Folder baru" else "File baru") },
            text = { Field("Nama", newName) { newName = it } },
            confirmButton = {
                Button(onClick = {
                    val target = if (path.endsWith("/")) path + newName else "$path/$newName"
                    creating = null; newName = ""
                    scope.launch {
                        try {
                            withContext(Dispatchers.IO) {
                                if (kind == "dir") Remote(profile).mkdir(target)
                                else Remote(profile).createFile(target)
                            }
                            load()
                        } catch (e: Exception) { error = e.message }
                    }
                }) { Text("Buat") }
            },
            dismissButton = {
                TextButton(onClick = { creating = null }) { Text("Batal") }
            })
    }
}

data class DiffHunk(val id: Int, val oldLines: List<String>,
                    val newLines: List<String>,
                    val before: String?, val after: String?)

object DiffEngine {
    private fun ops(a: List<String>, b: List<String>): List<Pair<String, String>> {
        val dp = Array(a.size + 1) { IntArray(b.size + 1) }
        for (i in a.size - 1 downTo 0) for (j in b.size - 1 downTo 0) {
            dp[i][j] = if (a[i] == b[j]) dp[i + 1][j + 1] + 1
            else maxOf(dp[i + 1][j], dp[i][j + 1])
        }
        val out = mutableListOf<Pair<String, String>>()
        var i = 0; var j = 0
        while (i < a.size && j < b.size) {
            when {
                a[i] == b[j] -> { out.add(" " to a[i]); i++; j++ }
                dp[i + 1][j] >= dp[i][j + 1] -> { out.add("-" to a[i]); i++ }
                else -> { out.add("+" to b[j]); j++ }
            }
        }
        while (i < a.size) { out.add("-" to a[i]); i++ }
        while (j < b.size) { out.add("+" to b[j]); j++ }
        return out
    }

    fun hunks(old: String, new: String): List<DiffHunk> {
        val a = old.split("\n"); val b = new.split("\n")
        if (a.size > 1500 || b.size > 1500)
            return listOf(DiffHunk(0, a, b, null, null))
        val ops = ops(a, b)
        val result = mutableListOf<DiffHunk>()
        var idx = 0
        while (idx < ops.size) {
            if (ops[idx].first == " ") { idx++; continue }
            val before = if (idx > 0) ops[idx - 1].second else null
            val oldLines = mutableListOf<String>()
            val newLines = mutableListOf<String>()
            while (idx < ops.size && ops[idx].first != " ") {
                if (ops[idx].first == "-") oldLines.add(ops[idx].second)
                else newLines.add(ops[idx].second)
                idx++
            }
            val after = if (idx < ops.size) ops[idx].second else null
            result.add(DiffHunk(result.size, oldLines, newLines, before, after))
        }
        return result
    }

    fun apply(old: String, new: String, accepted: Set<Int>): String {
        val a = old.split("\n"); val b = new.split("\n")
        if (a.size > 1500 || b.size > 1500)
            return if (0 in accepted) new else old
        val out = mutableListOf<String>()
        var hunk = -1; var inHunk = false
        for ((kind, line) in ops(a, b)) {
            when (kind) {
                " " -> { out.add(line); inHunk = false }
                "-" -> {
                    if (!inHunk) { hunk++; inHunk = true }
                    if (hunk !in accepted) out.add(line)
                }
                else -> {
                    if (!inHunk) { hunk++; inHunk = true }
                    if (hunk in accepted) out.add(line)
                }
            }
        }
        return out.joinToString("\n")
    }
}

@Composable
fun Editor(profile: HostProfile, entry: Entry, back: () -> Unit) {
    var text by remember { mutableStateOf("") }
    var loaded by remember { mutableStateOf("") }
    var showDiff by remember { mutableStateOf(false) }
    var error by remember { mutableStateOf<String?>(null) }
    val scope = rememberCoroutineScope()
    LaunchedEffect(entry.path) {
        try {
            text = withContext(Dispatchers.IO) { Remote(profile).readText(entry) }
            loaded = text
        } catch (e: Exception) { error = e.message }
    }
    Scaffold(topBar = {
        TopAppBar(
            title = {
                Column {
                    Text(entry.name, maxLines = 1)
                    Text(if (text != loaded) "Belum disimpan" else "Ready",
                        style = MaterialTheme.typography.bodySmall)
                }
            },
            navigationIcon = { TextButton(onClick = back) { Text("Done") } },
            actions = {
                TextButton(onClick = { showDiff = true },
                    enabled = text != loaded) { Text("Save") }
            })
    }) { padding ->
        Column(Modifier.padding(padding)) {
            error?.let { Text(it, color = MaterialTheme.colorScheme.error) }
            Row(Modifier.weight(1f)) {
                LazyColumn(Modifier.width(52.dp)
                    .background(MaterialTheme.colorScheme.surfaceVariant)
                    .padding(top = 12.dp)) {
                    items((1..maxOf(1, text.count { it == '\n' } + 1)).toList()) { line ->
                        Text("$line", Modifier.fillMaxWidth().padding(end = 8.dp),
                            fontFamily = FontFamily.Monospace,
                            color = MaterialTheme.colorScheme.onSurfaceVariant)
                    }
                }
                OutlinedTextField(text, { text = it },
                    modifier = Modifier.weight(1f).fillMaxHeight(),
                    textStyle = LocalTextStyle.current.copy(fontFamily = FontFamily.Monospace))
            }
            Row(Modifier.horizontalScroll(rememberScrollState()).padding(6.dp)) {
                listOf("|", "/", "~", "-", "_", ".", ":", ";", "$", "&", "*", "?",
                    "=", "+", "<", ">", "(", ")", "[", "]", "{", "}", "'", "\"",
                    "\\", "#", "@", "!").forEach { symbol ->
                    OutlinedButton(onClick = { text += symbol },
                        Modifier.padding(end = 4.dp)) { Text(symbol) }
                }
            }
            Text("Ln ${text.count { it == '\n' } + 1} · UTF-8 · " +
                if (text != loaded) "Belum disimpan" else "Tersimpan",
                Modifier.padding(10.dp), style = MaterialTheme.typography.bodySmall)
        }
    }
    if (showDiff) {
        val hunks = remember(loaded, text) { DiffEngine.hunks(loaded, text) }
        var accepted by remember(loaded, text) {
            mutableStateOf(hunks.map { it.id }.toSet())
        }
        AlertDialog(
            onDismissRequest = { showDiff = false },
            title = { Text("Diff sebelum simpan") },
            text = {
                LazyColumn {
                    item {
                        Text("${hunks.size} blok perubahan. Centang blok yang jadi disimpan.",
                            style = MaterialTheme.typography.bodySmall)
                        Row {
                            TextButton(onClick = {
                                accepted = hunks.map { it.id }.toSet()
                            }) { Text("Pilih semua") }
                            TextButton(onClick = { accepted = emptySet() }) {
                                Text("Batalkan semua")
                            }
                        }
                    }
                    items(hunks) { hunk ->
                        Column(Modifier.padding(vertical = 6.dp)) {
                            Row(verticalAlignment = Alignment.CenterVertically) {
                                Checkbox(checked = hunk.id in accepted,
                                    onCheckedChange = { on ->
                                        accepted = if (on) accepted + hunk.id
                                        else accepted - hunk.id
                                    })
                                Text("Simpan blok ini")
                            }
                            hunk.before?.let {
                                Text("  $it", fontFamily = FontFamily.Monospace,
                                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                                    style = MaterialTheme.typography.bodySmall)
                            }
                            hunk.oldLines.forEach {
                                Text("- $it", fontFamily = FontFamily.Monospace,
                                    color = MaterialTheme.colorScheme.error,
                                    style = MaterialTheme.typography.bodySmall)
                            }
                            hunk.newLines.forEach {
                                Text("+ $it", fontFamily = FontFamily.Monospace,
                                    color = Color(0xFF2E9E4F),
                                    style = MaterialTheme.typography.bodySmall)
                            }
                            hunk.after?.let {
                                Text("  $it", fontFamily = FontFamily.Monospace,
                                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                                    style = MaterialTheme.typography.bodySmall)
                            }
                        }
                    }
                }
            },
            confirmButton = {
                Button(onClick = {
                    val result = DiffEngine.apply(loaded, text, accepted)
                    text = result
                    showDiff = false
                    scope.launch {
                        try {
                            withContext(Dispatchers.IO) {
                                Remote(profile).writeText(entry.path, result)
                            }
                            loaded = result
                        } catch (e: Exception) { error = e.message }
                    }
                }, enabled = accepted.isNotEmpty()) {
                    Text("Simpan ${accepted.size}/${hunks.size}")
                }
            },
            dismissButton = {
                TextButton(onClick = { showDiff = false }) { Text("Batal") }
            })
    }
}

val quickCommands = listOf(
    "Status service" to "systemctl --failed --no-pager",
    "who" to "who", "w" to "w", "last" to "last -n 20",
    "Disk" to "df -h", "Memori" to "free -h", "Uptime" to "uptime",
    "Proses CPU" to "ps aux --sort=-%cpu | head -20",
    "Port listen" to "ss -tlnp", "IP" to "ip -brief address",
    "Log error" to "journalctl -p err -n 50 --no-pager",
    "Isi home" to "ls -la ~", "Versi OS" to "cat /etc/os-release",
    "Hostname" to "hostname; date", "clear" to "clear",
)

@Composable
fun Terminal(profile: HostProfile, back: () -> Unit) {
    var output by remember { mutableStateOf("Terminal ${profile.name}\n") }
    var command by remember { mutableStateOf("") }
    var running by remember { mutableStateOf(false) }
    var loginState by remember { mutableStateOf("checking") }
    var loginError by remember { mutableStateOf("") }
    var ptyOut by remember { mutableStateOf<java.io.OutputStream?>(null) }
    val scope = rememberCoroutineScope()
    fun checkLogin() {
        loginState = "checking"
        loginError = ""
        scope.launch {
            try {
                withContext(Dispatchers.IO) {
                    val session = Remote(profile).openSession()
                    val channel = session.openChannel("shell")
                        as com.jcraft.jsch.ChannelShell
                    channel.setPtyType("xterm-256color", 100, 32, 0, 0)
                    val input = channel.inputStream
                    val out = channel.outputStream
                    channel.connect()
                    ptyOut = out
                    out.write("exec zsh -l\n".toByteArray()); out.flush()
                    loginState = "ok"
                    val buffer = ByteArray(4096)
                    while (channel.isConnected) {
                        val read = input.read(buffer)
                        if (read < 0) break
                        val raw = String(buffer, 0, read)
                        val clean = raw.replace(
                            Regex("\u001B\\[[0-9;?]*[A-Za-z]"), "")
                        output += clean
                    }
                    output += "\n[sesi terminal berakhir]\n"
                    ptyOut = null
                }
            } catch (e: Exception) {
                if (loginState == "checking") {
                    loginError = e.message ?: "Login gagal"
                    loginState = "failed"
                } else output += "\n${e.message}\n"
            }
        }
    }
    fun sendPTY(text: String) {
        val out = ptyOut ?: return
        scope.launch(Dispatchers.IO) {
            runCatching { out.write(text.toByteArray()); out.flush() }
        }
    }
    LaunchedEffect(profile) { checkLogin() }
    fun run(cmd: String) {
        if (cmd.trim() == "clear") { output = ""; return }
        if (cmd.isBlank()) return
        sendPTY(cmd + "\n")
    }
    Scaffold(topBar = {
        TopAppBar(title = { Text("Terminal · ${profile.name}") },
            navigationIcon = {
                IconButton(onClick = back) { Icon(Icons.Default.ArrowBack, "Kembali") }
            },
            actions = {
                val clipboard = LocalClipboardManager.current
                IconButton(onClick = {
                    clipboard.setText(AnnotatedString(output))
                }) { Icon(Icons.Default.ContentCopy, "Salin semua") }
                IconButton(onClick = { output = "" }) {
                    Icon(Icons.Default.Delete, "Bersihkan")
                }
            })
    }) { padding ->
        if (loginState == "checking") {
            Column(Modifier.padding(padding).fillMaxSize().padding(24.dp),
                horizontalAlignment = Alignment.CenterHorizontally,
                verticalArrangement = Arrangement.Center) {
                CircularProgressIndicator()
                Spacer(Modifier.height(14.dp))
                Text("Memeriksa login…", style = MaterialTheme.typography.titleMedium)
                Text(profile.detail, fontFamily = FontFamily.Monospace,
                    style = MaterialTheme.typography.bodySmall)
                Text("Menghubungi server dan memeriksa auth public key/password.",
                    style = MaterialTheme.typography.bodySmall)
            }
            return@Scaffold
        }
        if (loginState == "failed") {
            Column(Modifier.padding(padding).fillMaxSize().padding(24.dp),
                horizontalAlignment = Alignment.CenterHorizontally,
                verticalArrangement = Arrangement.Center) {
                Text("Login gagal", style = MaterialTheme.typography.titleMedium,
                    color = MaterialTheme.colorScheme.error)
                Text(profile.detail, fontFamily = FontFamily.Monospace,
                    style = MaterialTheme.typography.bodySmall)
                SelectionContainer {
                    Text(loginError, fontFamily = FontFamily.Monospace,
                        style = MaterialTheme.typography.bodySmall)
                }
                Spacer(Modifier.height(14.dp))
                Button(onClick = { checkLogin() }) { Text("Coba lagi") }
            }
            return@Scaffold
        }
        Column(Modifier.padding(padding)) {
            Box(Modifier.weight(1f).fillMaxWidth().background(Color.Black)
                .padding(12.dp)) {
                LazyColumn {
                    item {
                        SelectionContainer {
                            Text(output, color = Color(0xFFBFF2CC),
                                fontFamily = FontFamily.Monospace,
                                style = MaterialTheme.typography.bodySmall)
                        }
                    }
                }
            }
            Row(Modifier.horizontalScroll(rememberScrollState()).padding(8.dp)) {
                quickCommands.forEach { (label, cmd) ->
                    OutlinedButton(onClick = { run(cmd) },
                        Modifier.padding(end = 6.dp)) { Text(label) }
                }
            }
            Row(Modifier.padding(10.dp), verticalAlignment = Alignment.CenterVertically) {
                OutlinedTextField(command, { command = it },
                    label = { Text("Perintah") },
                    modifier = Modifier.weight(1f), singleLine = true)
                Spacer(Modifier.width(8.dp))
                Button(onClick = { run(command); command = "" },
                    enabled = !running) { Text("Jalankan") }
            }
        }
    }
}

data class Stats(val os: String = "-", val uptime: String = "-",
                 val cpu: Float? = null, val cores: String = "-",
                 val mem: Float? = null, val memTotal: String = "-",
                 val disk: Float? = null, val diskTotal: String = "-")

fun fetchStats(profile: HostProfile): Stats {
    val out = Remote(profile).run(
        "echo \"OS=\$(. /etc/os-release 2>/dev/null; echo \$PRETTY_NAME)\"; " +
        "echo \"UPTIME=\$(uptime -p)\"; " +
        "echo \"CPU=\$(top -bn1 | awk '/^%Cpu/{printf \"%.0f\", 100-\$8}')\"; " +
        "echo \"CORES=\$(nproc)\"; " +
        "echo \"MEM=\$(free | awk '/^Mem:/{printf \"%.0f\", \$3/\$2*100}')\"; " +
        "echo \"MEMTOTAL=\$(free -g | awk '/^Mem:/{print \$2\" GB\"}')\"; " +
        "echo \"DISK=\$(df / | awk 'NR==2{gsub(\"%\",\"\",\$5); print \$5}')\"; " +
        "echo \"DISKTOTAL=\$(df -h / | awk 'NR==2{print \$2}')\"")
    val map = out.lines().mapNotNull {
        val i = it.indexOf('=')
        if (i > 0) it.substring(0, i) to it.substring(i + 1) else null
    }.toMap()
    return Stats(map["OS"] ?: "-", map["UPTIME"] ?: "-",
        map["CPU"]?.toFloatOrNull(), map["CORES"] ?: "-",
        map["MEM"]?.toFloatOrNull(), map["MEMTOTAL"] ?: "-",
        map["DISK"]?.toFloatOrNull(), map["DISKTOTAL"] ?: "-")
}

@Composable
fun Ring(label: String, value: Float?, sub: String) {
    Column(horizontalAlignment = Alignment.CenterHorizontally,
        modifier = Modifier.padding(8.dp)) {
        Text(label, color = MaterialTheme.colorScheme.onSurfaceVariant)
        Box(contentAlignment = Alignment.Center, modifier = Modifier.size(72.dp)) {
            CircularProgressIndicator(
                progress = { ((value ?: 0f) / 100f).coerceIn(0f, 1f) },
                modifier = Modifier.fillMaxSize(), strokeWidth = 7.dp,
                color = Color(0xFF30D158))
            Text(value?.let { "${it.toInt()}%" } ?: "—", color = Color(0xFF30D158))
        }
        Text(sub, style = MaterialTheme.typography.bodySmall,
            color = MaterialTheme.colorScheme.onSurfaceVariant)
    }
}

@Composable
fun Metrics(store: Store) {
    Column(Modifier.fillMaxSize().padding(16.dp)) {
        Text("Metrics", style = MaterialTheme.typography.headlineLarge)
        Spacer(Modifier.height(16.dp))
        LazyColumn {
            items(store.profiles.filter { !it.isApi }) { profile ->
                var stats by remember(profile.id) { mutableStateOf<Stats?>(null) }
                var error by remember(profile.id) { mutableStateOf<String?>(null) }
                var busy by remember(profile.id) { mutableStateOf(false) }
                val scope = rememberCoroutineScope()
                Card(Modifier.fillMaxWidth().padding(bottom = 12.dp)) {
                    Column(Modifier.padding(16.dp)) {
                        ProfileRow(profile)
                        Text(stats?.os ?: profile.detail,
                            style = MaterialTheme.typography.bodySmall)
                        stats?.uptime?.let { Text(it, style = MaterialTheme.typography.bodySmall) }
                        Row(Modifier.fillMaxWidth(),
                            horizontalArrangement = Arrangement.SpaceEvenly) {
                            Ring("CPU", stats?.cpu, "${stats?.cores ?: "-"} Cores")
                            Ring("Memory", stats?.mem, stats?.memTotal ?: "-")
                            Ring("Disk", stats?.disk, stats?.diskTotal ?: "-")
                        }
                        error?.let { Text(it, color = MaterialTheme.colorScheme.error) }
                        Button(onClick = {
                            busy = true
                            scope.launch {
                                try {
                                    stats = withContext(Dispatchers.IO) { fetchStats(profile) }
                                    error = null
                                } catch (e: Exception) { error = e.message }
                                busy = false
                            }
                        }, enabled = !busy) {
                            Text(if (busy) "Mengambil…" else "Ambil metrik")
                        }
                    }
                }
            }
        }
    }
}

@Composable
fun Vps(profile: HostProfile, back: () -> Unit) {
    var stats by remember { mutableStateOf<Stats?>(null) }
    var services by remember { mutableStateOf<List<String>>(emptyList()) }
    var containers by remember { mutableStateOf<List<String>>(emptyList()) }
    var error by remember { mutableStateOf<String?>(null) }
    var confirm by remember { mutableStateOf<Pair<String, String>?>(null) }
    val scope = rememberCoroutineScope()

    fun load() {
        scope.launch {
            try {
                val result = withContext(Dispatchers.IO) {
                    val remote = Remote(profile)
                    Triple(fetchStats(profile),
                        remote.run("systemctl list-units --type=service " +
                            "--state=running --no-legend --plain | awk '{print \$1}' | head -60")
                            .lines().filter { it.isNotBlank() },
                        runCatching {
                            remote.run("docker ps -a --format '{{.Names}}|{{.Status}}' | head -40")
                                .lines().filter { it.isNotBlank() }
                        }.getOrDefault(emptyList()))
                }
                stats = result.first; services = result.second
                containers = result.third; error = null
            } catch (e: Exception) { error = e.message }
        }
    }
    LaunchedEffect(profile.id) { load() }

    Scaffold(topBar = {
        TopAppBar(title = { Text("Dashboard VPS") },
            navigationIcon = {
                IconButton(onClick = back) { Icon(Icons.Default.ArrowBack, "Kembali") }
            },
            actions = {
                IconButton(onClick = { load() }) { Icon(Icons.Default.Refresh, "Muat ulang") }
            })
    }) { padding ->
        LazyColumn(Modifier.padding(padding).padding(16.dp)) {
            stats?.let { s ->
                item {
                    Card(Modifier.fillMaxWidth().padding(bottom = 12.dp)) {
                        Column(Modifier.padding(16.dp)) {
                            Text(profile.name, style = MaterialTheme.typography.titleLarge)
                            Text("OS: ${s.os}")
                            Text("Uptime: ${s.uptime}")
                            Text("CPU: ${s.cpu?.toInt() ?: "-"}% · Memory: " +
                                "${s.mem?.toInt() ?: "-"}% · Disk: ${s.disk?.toInt() ?: "-"}%")
                        }
                    }
                }
            }
            error?.let { item { Text(it, color = MaterialTheme.colorScheme.error) } }
            item { Text("Service systemd", style = MaterialTheme.typography.titleMedium) }
            items(services) { service ->
                ListItem(
                    headlineContent = { Text(service) },
                    leadingContent = {
                        Box(Modifier.size(9.dp).clip(CircleShape)
                            .background(Color(0xFF30D158)))
                    },
                    trailingContent = {
                        Row {
                            IconButton(onClick = {
                                confirm = "Restart $service?" to "systemctl restart $service"
                            }) { Icon(Icons.Default.RestartAlt, "Restart") }
                            IconButton(onClick = {
                                confirm = "Stop $service?" to "systemctl stop $service"
                            }) { Icon(Icons.Default.Stop, "Stop") }
                        }
                    })
            }
            item { Text("Container Docker", style = MaterialTheme.typography.titleMedium) }
            if (containers.isEmpty()) {
                item {
                    Text("Tidak ada container atau Docker tidak terpasang.",
                        color = MaterialTheme.colorScheme.onSurfaceVariant)
                }
            }
            items(containers) { line ->
                val name = line.substringBefore('|')
                ListItem(
                    headlineContent = { Text(line) },
                    leadingContent = { Icon(Icons.Default.Inventory2, null) },
                    trailingContent = {
                        Row {
                            IconButton(onClick = {
                                confirm = "Restart $name?" to "docker restart $name"
                            }) { Icon(Icons.Default.RestartAlt, "Restart") }
                            IconButton(onClick = {
                                confirm = "Stop $name?" to "docker stop $name"
                            }) { Icon(Icons.Default.Stop, "Stop") }
                            IconButton(onClick = {
                                confirm = "Start $name?" to "docker start $name"
                            }) { Icon(Icons.Default.PlayArrow, "Start") }
                        }
                    })
            }
        }
    }
    confirm?.let { (title, command) ->
        AlertDialog(
            onDismissRequest = { confirm = null },
            title = { Text(title) },
            text = { Text(command, fontFamily = FontFamily.Monospace) },
            confirmButton = {
                Button(onClick = {
                    confirm = null
                    scope.launch {
                        runCatching {
                            withContext(Dispatchers.IO) { Remote(profile).run(command) }
                        }
                        load()
                    }
                }) { Text("Jalankan") }
            },
            dismissButton = { TextButton(onClick = { confirm = null }) { Text("Batal") } })
    }
}

@Composable
fun Settings(store: Store) {
    var page by remember { mutableStateOf<String?>(null) }
    Column(Modifier.fillMaxSize().padding(16.dp)) {
        Text("Setting", style = MaterialTheme.typography.headlineLarge)
        Spacer(Modifier.height(16.dp))
        when (page) {
            null -> {
                SettingRow(Icons.Default.Terminal, Color(0xFF0A84FF),
                    "Terminal Settings", "${quickCommands.size} perintah siap pakai") {
                    page = "terminal"
                }
                SettingRow(Icons.Default.Folder, Color(0xFFFF9F0A),
                    "SFTP Settings", "${store.profiles.size} akun tersimpan") {
                    page = "sftp"
                }
                SettingRow(Icons.Default.BarChart, Color(0xFFBF5AF2),
                    "Metrics Settings", "CPU, memory, disk per server") {
                    page = "metrics"
                }
                SettingRow(Icons.Default.Brightness6, Color(0xFF0A84FF),
                    "Tema", "Sistem, terang, gelap") { page = "theme" }
                SettingRow(Icons.Default.Shield, Color(0xFF30D158),
                    "Legenda keamanan edit", "Hijau, kuning, merah") { page = "legend" }
                SettingRow(Icons.Default.Info, Color.Gray,
                    "MJR Files", "Native Kotlin") { page = "about" }
            }
            "terminal" -> {
                BackRow { page = null }
                LazyColumn {
                    items(quickCommands) { (label, cmd) ->
                        ListItem(headlineContent = { Text(label) },
                            supportingContent = {
                                Text(cmd, fontFamily = FontFamily.Monospace)
                            })
                    }
                }
            }
            "sftp" -> {
                BackRow { page = null }
                LazyColumn {
                    items(store.profiles) { profile ->
                        Card(Modifier.fillMaxWidth().padding(bottom = 8.dp)) {
                            Box(Modifier.padding(14.dp)) { ProfileRow(profile) }
                        }
                    }
                }
            }
            "metrics" -> {
                BackRow { page = null }
                Text("Metrik diambil lewat SSH saat tombol Ambil metrik ditekan.")
            }
            "theme" -> {
                BackRow { page = null }
                Row {
                    listOf("system" to "Sistem", "light" to "Terang", "dark" to "Gelap")
                        .forEach { (value, label) ->
                            FilterChip(store.theme == value, { store.applyTheme(value) },
                                { Text(label) }, Modifier.padding(end = 6.dp))
                        }
                }
            }
            "legend" -> {
                BackRow { page = null }
                Text("Hijau: relatif aman diedit sebagai file kerja biasa, tetap " +
                    "perhatikan isi proyeknya.\n\nKuning: boleh diubah, tetapi " +
                    "sebaiknya lewat Muse, dengan backup dan verifikasi.\n\n" +
                    "Merah: jangan edit/hapus manual. Ini state runtime, log, " +
                    "cache sesi, kredensial, atau file sistem.")
            }
            else -> {
                BackRow { page = null }
                Text("MJR Files native Kotlin. File manager, terminal, dashboard VPS.")
            }
        }
    }
}

@Composable
fun BackRow(onClick: () -> Unit) {
    TextButton(onClick = onClick) {
        Icon(Icons.Default.ArrowBack, null); Text("Setting")
    }
}

@Composable
fun SettingRow(icon: androidx.compose.ui.graphics.vector.ImageVector, color: Color,
               title: String, subtitle: String, onClick: () -> Unit) {
    Card(Modifier.fillMaxWidth().padding(bottom = 10.dp).clickable { onClick() }) {
        Row(Modifier.padding(16.dp), verticalAlignment = Alignment.CenterVertically) {
            Box(Modifier.size(40.dp).clip(RoundedCornerShape(10.dp)).background(color),
                contentAlignment = Alignment.Center) {
                Icon(icon, null, tint = Color.White)
            }
            Spacer(Modifier.width(12.dp))
            Column(Modifier.weight(1f)) {
                Text(title)
                Text(subtitle, style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant)
            }
            Icon(Icons.Default.ChevronRight, null)
        }
    }
}