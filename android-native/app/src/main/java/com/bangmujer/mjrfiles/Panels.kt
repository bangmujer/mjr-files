@file:OptIn(ExperimentalMaterial3Api::class)

package com.bangmujer.mjrfiles

import android.net.Uri
import android.provider.OpenableColumns
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.grid.items
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.*
import androidx.compose.material.icons.outlined.*
import androidx.compose.material.icons.automirrored.outlined.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.text.input.VisualTransformation
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import org.json.JSONArray
import org.json.JSONObject
import java.io.BufferedReader
import java.io.File
import java.io.OutputStreamWriter
import java.net.HttpURLConnection
import java.net.Socket
import java.net.URL
import java.net.URLEncoder
import java.security.MessageDigest
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import java.util.TimeZone
import javax.crypto.Mac
import javax.crypto.spec.SecretKeySpec
import java.io.InputStreamReader
import java.net.InetSocketAddress
import java.security.KeyStore
import java.security.cert.CertificateException
import java.security.cert.X509Certificate
import javax.net.ssl.SSLContext
import javax.net.ssl.SSLSocket
import javax.net.ssl.TrustManagerFactory
import javax.net.ssl.X509TrustManager

// Panel satu tempat: cPanel, DirectAdmin, Plesk, Cloudflare,
// FTP/FTPS, WebDAV, S3-compatible. Kredensial di
// EncryptedSharedPreferences (AppStore), tidak dilog/ditampilkan
// ulang. Menu yang API tidak sediakan menampilkan error asli API.

val panelTypes = listOf(
    "cpanel", "directadmin", "plesk", "ftp", "webdav", "s3", "cloudflare")

fun panelCleanHost(raw: String): String {
    var h = raw.trim()
    for (prefix in listOf("https://", "http://")) {
        if (h.startsWith(prefix)) h = h.removePrefix(prefix)
    }
    h = h.substringBefore("/")
    if (h.contains(":")) h = h.substringBeforeLast(":")
    return h
}

fun panelEncode(value: String): String =
    URLEncoder.encode(value, "UTF-8").replace("+", "%20")

data class PanelHttpResult(val code: Int, val body: ByteArray)

suspend fun panelHttp(
    method: String, urlText: String,
    headers: Map<String, String> = emptyMap(),
    body: ByteArray? = null
): PanelHttpResult = withContext(Dispatchers.IO) {
    val conn = URL(urlText).openConnection() as HttpURLConnection
    conn.requestMethod = method
    conn.connectTimeout = 30000
    conn.readTimeout = 60000
    conn.instanceFollowRedirects = false
    for ((k, v) in headers) conn.setRequestProperty(k, v)
    if (body != null) {
        conn.doOutput = true
        conn.outputStream.use { it.write(body) }
    }
    val code = conn.responseCode
    val stream = if (code >= 400) conn.errorStream else conn.inputStream
    val bytes = stream?.readBytes() ?: ByteArray(0)
    conn.disconnect()
    PanelHttpResult(code, bytes)
}

fun panelJsonError(body: ByteArray, code: Int, what: String): String {
    val text = String(body, Charsets.UTF_8)
    try {
        val json = JSONObject(text)
        val errors = json.optJSONArray("errors")
        if (errors != null && errors.length() > 0) {
            val messages = (0 until errors.length()).mapNotNull {
                errors.optJSONObject(it)?.optString("message")
                    ?.takeIf { m -> m.isNotBlank() }
            }
            if (messages.isNotEmpty()) return messages.joinToString("; ")
        }
        for (key in listOf("message", "error", "detail", "title")) {
            val value = json.optString(key)
            if (value.isNotBlank()) return value
        }
    } catch (_: Exception) {
    }
    return what + " HTTP " + code +
        if (text.isBlank()) "" else ": " + text.take(300)
}

fun jsonToAny(value: Any?): Any? = when (value) {
    null, JSONObject.NULL -> null
    is JSONObject -> {
        val map = LinkedHashMap<String, Any?>()
        val keys = value.keys()
        while (keys.hasNext()) {
            val key = keys.next()
            map[key] = jsonToAny(value.opt(key))
        }
        map
    }
    is JSONArray -> (0 until value.length()).map { jsonToAny(value.opt(it)) }
    else -> value
}

fun parseJsonAny(body: ByteArray): Any? {
    val text = String(body, Charsets.UTF_8).trim()
    if (text.isEmpty()) return emptyMap<String, Any?>()
    return try {
        jsonToAny(JSONObject(text))
    } catch (_: Exception) {
        try {
            jsonToAny(JSONArray(text))
        } catch (_: Exception) {
            text
        }
    }
}

@Suppress("UNCHECKED_CAST")
fun cpRows(data: Any?): List<Map<String, Any?>> {
    if (data is List<*>) {
        return data.map { item ->
            if (item is Map<*, *>) item as Map<String, Any?>
            else mapOf("nilai" to item)
        }
    }
    if (data is Map<*, *>) {
        val rows = mutableListOf<Map<String, Any?>>()
        val scalars = LinkedHashMap<String, Any?>()
        for ((rawKey, value) in data) {
            val key = rawKey.toString()
            when {
                value is List<*> && value.isNotEmpty() &&
                    value.all { it is Map<*, *> } -> {
                    for (item in value) {
                        val row = LinkedHashMap(item as Map<String, Any?>)
                        row["_grup"] = key
                        rows.add(row)
                    }
                }
                value is List<*> -> scalars[key] =
                    value.mapNotNull { cpString(it) }.joinToString(", ")
                value is Map<*, *> -> {
                    val row = LinkedHashMap(value as Map<String, Any?>)
                    row["_grup"] = key
                    rows.add(row)
                }
                else -> scalars[key] = value
            }
        }
        if (scalars.isNotEmpty()) rows.add(0, scalars)
        return rows
    }
    val text = cpString(data)
    return if (text != null) listOf(mapOf("nilai" to text)) else emptyList()
}

fun cpString(value: Any?): String? {
    if (value == null) return null
    if (value is String) return value.takeIf { it.isNotEmpty() }
    if (value is Number || value is Boolean) return value.toString()
    return value.toString().takeIf { it.isNotEmpty() && it.length <= 500 }
}

fun cpPretty(value: Any?): String {
    fun render(v: Any?, indent: String): String = when (v) {
        null -> "null"
        is Map<*, *> -> if (v.isEmpty()) "{}" else
            "{\n" + v.entries.joinToString(",\n") {
                indent + "  \"" + it.key + "\": " +
                    render(it.value, indent + "  ")
            } + "\n" + indent + "}"
        is List<*> -> if (v.isEmpty()) "[]" else
            "[\n" + v.joinToString(",\n") {
                indent + "  " + render(it, indent + "  ")
            } + "\n" + indent + "]"
        is String -> JSONObject.quote(v)
        else -> v.toString()
    }
    return render(value, "")
}

fun cpRowTitle(row: Map<String, Any?>): String {
    val keys = listOf(
        "domain", "subdomain", "email", "user", "username", "name",
        "database", "db", "host", "ip", "record", "command", "file",
        "filename", "main_domain", "parked_domain", "addon_domain",
        "cert_id", "id", "line", "nilai", "_grup")
    for (key in keys) cpString(row[key])?.let { return it }
    return row.keys.sorted().firstOrNull() ?: "(kosong)"
}

fun cpRowSubtitle(row: Map<String, Any?>): String {
    val title = cpRowTitle(row)
    val parts = mutableListOf<String>()
    cpString(row["_grup"])?.let { parts.add(it) }
    for (key in row.keys.sorted()) {
        if (key == "_grup") continue
        val value = cpString(row[key]) ?: continue
        if (value == title || value.length > 80) continue
        parts.add(key + ": " + value)
        if (parts.size >= 5) break
    }
    return parts.joinToString(" · ")
}

// MARK: definisi modul generik

data class CPField(
    val key: String, val label: String,
    val placeholder: String = "", val secure: Boolean = false
)

data class CPAction(
    val title: String, val module: String, val function: String,
    val fields: List<CPField> = emptyList(),
    val fixed: Map<String, String> = emptyMap()
)

data class CPRowAction(
    val title: String, val module: String, val function: String,
    val paramMap: Map<String, String> = emptyMap(),
    val destructive: Boolean = false
)

data class CPSection(
    val title: String, val listModule: String, val listFunction: String,
    val listParams: Map<String, String> = emptyMap(),
    val paramField: CPField? = null,
    val actions: List<CPAction> = emptyList(),
    val rowActions: List<CPRowAction> = emptyList()
)

data class CPModule(
    val id: String, val title: String, val icon: ImageVector,
    val color: Color, val sections: List<CPSection>
)

typealias PanelCall = suspend (String, String, Map<String, String>) -> Any?

fun cpf(key: String, label: String, placeholder: String = "",
        secure: Boolean = false) = CPField(key, label, placeholder, secure)

// MARK: cPanel UAPI

class CPanelClient(val profile: HostProfile) {
    val host: String get() = panelCleanHost(profile.host)
    val port: Int get() =
        if (profile.port == 22 || profile.port <= 0) 2083 else profile.port

    suspend fun call(
        module: String, function: String,
        params: Map<String, String> = emptyMap()
    ): Any? {
        if (host.isEmpty() || profile.user.isEmpty() ||
            profile.apiToken.isEmpty()) {
            throw Exception(
                "Profil cPanel belum lengkap: isi domain hosting, " +
                    "username, dan API Token (cPanel → Manage API Tokens).")
        }
        val query = params.entries.sortedBy { it.key }.joinToString("&") {
            panelEncode(it.key) + "=" + panelEncode(it.value)
        }
        val url = "https://" + host + ":" + port + "/execute/" +
            module + "/" + function +
            if (query.isEmpty()) "" else "?" + query
        val result = panelHttp(
            "GET", url,
            mapOf("Authorization" to
                "cpanel " + profile.user + ":" + profile.apiToken,
                "Accept" to "application/json"))
        if (result.code == 401 || result.code == 403) {
            throw Exception(
                "HTTP " + result.code +
                    ": username/API Token ditolak hosting.")
        }
        val json = parseJsonAny(result.body) as? Map<*, *>
            ?: throw Exception(panelJsonError(
                result.body, result.code, "cPanel " + module))
        val status = (json["status"] as? Number)?.toInt() ?: 0
        if (status != 1) {
            val errors = (json["errors"] as? List<*>)
                ?.mapNotNull { cpString(it) } ?: emptyList()
            val messages = (json["messages"] as? List<*>)
                ?.mapNotNull { cpString(it) } ?: emptyList()
            val detail = (errors + messages).joinToString("; ")
            throw Exception(
                detail.ifEmpty {
                    "cPanel " + module + "::" + function +
                        " gagal (HTTP " + result.code + ")."
                })
        }
        return json["data"] ?: emptyMap<String, Any?>()
    }

    suspend fun api2(
        module: String, function: String, params: Map<String, String>
    ): Any? {
        val all = LinkedHashMap(params)
        all["cpanel_jsonapi_user"] = profile.user
        all["cpanel_jsonapi_apiversion"] = "2"
        all["cpanel_jsonapi_module"] = module
        all["cpanel_jsonapi_func"] = function
        val query = all.entries.joinToString("&") {
            panelEncode(it.key) + "=" + panelEncode(it.value)
        }
        val result = panelHttp(
            "GET", "https://" + host + ":" + port +
                "/json-api/cpanel?" + query,
            mapOf("Authorization" to
                "cpanel " + profile.user + ":" + profile.apiToken))
        val json = parseJsonAny(result.body) as? Map<*, *> ?: emptyMap<String, Any?>()
        val res = json["cpanelresult"] as? Map<*, *>
        val error = cpString(res?.get("error"))
        if (!error.isNullOrEmpty()) throw Exception(error)
        if (result.code >= 400) {
            throw Exception(panelJsonError(
                result.body, result.code, "cPanel API2 " + module))
        }
        return res?.get("data") ?: emptyList<Any?>()
    }

    suspend fun fileOp(
        op: String, source: String, dest: String = "",
        extra: Map<String, String> = emptyMap()
    ) {
        val params = LinkedHashMap(extra)
        params["op"] = op
        params["sourcefiles"] = source
        if (dest.isNotEmpty()) params["destfiles"] = dest
        api2("Fileman", "fileop", params)
    }

    suspend fun upload(dir: String, fileName: String, data: ByteArray) {
        val boundary = "MJRFiles-" + System.nanoTime()
        val body = StringBuilder()
        fun field(name: String, value: String) {
            body.append("--").append(boundary).append("\r\n")
                .append("Content-Disposition: form-data; name=\"")
                .append(name).append("\"\r\n\r\n").append(value)
                .append("\r\n")
        }
        field("dir", dir)
        field("overwrite", "1")
        body.append("--").append(boundary).append("\r\n")
            .append("Content-Disposition: form-data; name=\"file-0\"; ")
            .append("filename=\"").append(fileName).append("\"\r\n")
            .append("Content-Type: application/octet-stream\r\n\r\n")
        val bytes = body.toString().toByteArray(Charsets.UTF_8) + data +
            ("\r\n--" + boundary + "--\r\n").toByteArray(Charsets.UTF_8)
        val result = panelHttp(
            "POST", "https://" + host + ":" + port +
                "/execute/Fileman/upload_files",
            mapOf("Authorization" to
                "cpanel " + profile.user + ":" + profile.apiToken,
                "Content-Type" to
                    "multipart/form-data; boundary=" + boundary),
            bytes)
        val json = parseJsonAny(result.body) as? Map<*, *>
        val status = (json?.get("status") as? Number)?.toInt() ?: 0
        if (status != 1) {
            throw Exception(panelJsonError(
                result.body, result.code, "Upload cPanel"))
        }
    }

    val panelCall: PanelCall = { module, function, params ->
        call(module, function, params)
    }

    suspend fun testConnection(): String {
        val rows = cpRows(call("DomainInfo", "list_domains"))
        val main = rows.firstOrNull()?.let { cpString(it["main_domain"]) }
            ?: host
        return "Terhubung ke " + host + " sebagai " + profile.user +
            ". Domain utama: " + main + "."
    }
}

// MARK: DirectAdmin

class DirectAdminClient(val profile: HostProfile) {
    val host: String get() = panelCleanHost(profile.host)
    val port: Int get() =
        if (profile.port == 22 || profile.port <= 0) 2222 else profile.port

    suspend fun call(
        command: String, params: Map<String, String> = emptyMap()
    ): Any? {
        if (host.isEmpty() || profile.user.isEmpty()) {
            throw Exception(
                "Profil DirectAdmin belum lengkap: isi host dan username.")
        }
        val all = LinkedHashMap(params)
        all["json"] = "yes"
        val query = all.entries.sortedBy { it.key }.joinToString("&") {
            panelEncode(it.key) + "=" + panelEncode(it.value)
        }
        val secret = profile.password.ifEmpty { profile.apiToken }
        val basic = android.util.Base64.encodeToString(
            (profile.user + ":" + secret).toByteArray(Charsets.UTF_8),
            android.util.Base64.NO_WRAP)
        val result = panelHttp(
            "GET", "https://" + host + ":" + port + "/" + command +
                "?" + query,
            mapOf("Authorization" to "Basic " + basic))
        if (result.code == 401 || result.code == 403) {
            throw Exception(
                "HTTP " + result.code +
                    ": username/login key DirectAdmin ditolak.")
        }
        val parsed = parseJsonAny(result.body)
        if (parsed is Map<*, *>) {
            val error = cpString(parsed["error"])
            if (error != null && error != "0") {
                throw Exception(
                    cpString(parsed["text"]) ?: cpString(parsed["details"])
                        ?: "DirectAdmin error.")
            }
            return parsed
        }
        if (parsed is List<*>) return parsed
        val text = String(result.body, Charsets.UTF_8)
        val rows = mutableListOf<Map<String, Any?>>()
        val scalars = LinkedHashMap<String, Any?>()
        for (pair in text.split("&")) {
            val idx = pair.indexOf('=')
            if (idx <= 0) continue
            val key = java.net.URLDecoder.decode(
                pair.substring(0, idx), "UTF-8")
            val value = java.net.URLDecoder.decode(
                pair.substring(idx + 1), "UTF-8")
            if (key.endsWith("[]")) rows.add(mapOf("nilai" to value))
            else scalars[key] = value
        }
        val error = scalars["error"] as? String
        if (error != null && error != "0") {
            throw Exception(
                scalars["text"] as? String ?: "DirectAdmin error.")
        }
        if (rows.isEmpty() && scalars.isEmpty()) {
            throw Exception(panelJsonError(
                result.body, result.code, "DirectAdmin " + command))
        }
        if (scalars.isNotEmpty()) rows.add(0, scalars)
        return rows
    }

    val panelCall: PanelCall = { module, _, params -> call(module, params) }

    suspend fun testConnection(): String {
        val rows = cpRows(call("CMD_API_SHOW_DOMAINS"))
        return "Terhubung ke DirectAdmin " + host + " sebagai " +
            profile.user + ". Domain terbaca: " + rows.size + "."
    }
}

// MARK: Plesk

class PleskClient(val profile: HostProfile) {
    val host: String get() = panelCleanHost(profile.host)
    val port: Int get() =
        if (profile.port == 22 || profile.port <= 0) 8443 else profile.port

    suspend fun call(
        method: String, path: String, body: Map<String, Any?>? = null
    ): Any? {
        if (host.isEmpty() || profile.apiToken.isEmpty()) {
            throw Exception(
                "Profil Plesk belum lengkap: isi host dan API key.")
        }
        var clean = if (path.startsWith("/")) path else "/" + path
        if (!clean.startsWith("/api/v2")) clean = "/api/v2" + clean
        val bytes = body?.let {
            JSONObject(it.filterValues { v -> v != null })
                .toString().toByteArray(Charsets.UTF_8)
        }
        val result = panelHttp(
            method.uppercase(), "https://" + host + ":" + port + clean,
            mapOf("X-API-Key" to profile.apiToken,
                "Accept" to "application/json",
                "Content-Type" to "application/json"),
            bytes)
        if (result.code >= 400) {
            throw Exception(panelJsonError(
                result.body, result.code, "Plesk " + method + " " + clean))
        }
        if (result.body.isEmpty()) {
            return mapOf("hasil" to "OK (HTTP " + result.code + ")")
        }
        return parseJsonAny(result.body)
    }

    val panelCall: PanelCall = { module, function, params ->
        var path = function
        val rest = LinkedHashMap(params)
        for ((key, value) in params) {
            if (path.contains("{" + key + "}")) {
                path = path.replace("{" + key + "}", value)
                rest.remove(key)
            }
        }
        var body: Map<String, Any?>? = null
        if (!module.equals("GET", true)) {
            val json = rest["_json"]
            body = if (json != null) {
                @Suppress("UNCHECKED_CAST")
                parseJsonAny(json.toByteArray(Charsets.UTF_8))
                    as? Map<String, Any?>
            } else if (rest.isNotEmpty()) rest else null
        } else if (rest.isNotEmpty()) {
            val query = rest.entries.sortedBy { it.key }
                .joinToString("&") {
                    panelEncode(it.key) + "=" + panelEncode(it.value)
                }
            path += (if (path.contains("?")) "&" else "?") + query
        }
        call(module, path, body)
    }

    suspend fun testConnection(): String {
        val rows = cpRows(call("GET", "/server"))
        val name = rows.firstOrNull()?.let {
            cpString(it["hostname"]) ?: cpString(it["name"])
        } ?: host
        return "Terhubung ke Plesk " + host + ". Server: " + name + "."
    }
}

// MARK: Cloudflare

fun cfTypedValue(value: String): Any = when {
    value == "true" -> true
    value == "false" -> false
    value.toIntOrNull() != null -> value.toInt()
    else -> value
}

class CloudflareClient(val profile: HostProfile) {
    suspend fun call(
        method: String, path: String, body: Map<String, Any?>? = null
    ): Any? {
        if (profile.apiToken.isEmpty()) {
            throw Exception(
                "Profil Cloudflare belum lengkap: isi API Token.")
        }
        val clean = if (path.startsWith("/")) path else "/" + path
        val bytes = body?.let {
            JSONObject(it.filterValues { v -> v != null })
                .toString().toByteArray(Charsets.UTF_8)
        }
        val result = panelHttp(
            method.uppercase(),
            "https://api.cloudflare.com/client/v4" + clean,
            mapOf("Authorization" to "Bearer " + profile.apiToken,
                "Accept" to "application/json",
                "Content-Type" to "application/json"),
            bytes)
        val json = parseJsonAny(result.body) as? Map<*, *>
        val success = (json?.get("success") as? Boolean) ?: false
        if (result.code >= 400 || !success) {
            throw Exception(
                panelJsonError(result.body, result.code,
                    "Cloudflare " + method + " " + clean) +
                    " — cek izin API Token untuk menu ini.")
        }
        return json?.get("result") ?: emptyMap<String, Any?>()
    }

    val panelCall: PanelCall = { module, function, params ->
        var path = function
        val rest = LinkedHashMap(params)
        for ((key, value) in params) {
            if (path.contains("{" + key + "}")) {
                path = path.replace("{" + key + "}", value)
                rest.remove(key)
            }
        }
        val method = module.uppercase()
        if (method == "GET") {
            if (rest.isNotEmpty()) {
                val query = rest.entries.sortedBy { it.key }
                    .joinToString("&") {
                        panelEncode(it.key) + "=" + panelEncode(it.value)
                    }
                path += (if (path.contains("?")) "&" else "?") + query
            }
            call(method, path)
        } else {
            var body: Map<String, Any?>? = null
            val json = rest["_json"]
            if (json != null) {
                @Suppress("UNCHECKED_CAST")
                body = parseJsonAny(json.toByteArray(Charsets.UTF_8))
                    as? Map<String, Any?>
            } else if (rest.size == 1 && rest.containsKey("value")) {
                body = mapOf("value" to cfTypedValue(rest["value"] ?: ""))
            } else if (rest.isNotEmpty()) {
                body = rest.mapValues { cfTypedValue(it.value) }
            }
            call(method, path, body)
        }
    }

    /** Account ID Cloudflare dari API (untuk endpoint R2 S3);
     *  null bila token tidak mengizinkan membaca akun/zona. */
    suspend fun accountId(): String? {
        try {
            val rows = cpRows(call("GET", "/accounts?per_page=5"))
            rows.firstOrNull()?.let { row ->
                cpString(row["id"])?.let { return it }
            }
        } catch (_: Exception) {
        }
        return try {
            val rows = cpRows(call("GET", "/zones?per_page=1"))
            val account = rows.firstOrNull()?.get("account")
                as? Map<*, *>
            cpString(account?.get("id"))
        } catch (_: Exception) {
            null
        }
    }

    suspend fun testConnection(): String {
        val rows = cpRows(call("GET", "/zones?per_page=5"))
        val names = rows.mapNotNull { cpString(it["name"]) }
            .joinToString(", ")
        return "Terhubung ke Cloudflare. Zona terbaca: " + rows.size +
            if (names.isEmpty()) "." else " (" + names + ")."
    }
}

// MARK: definisi menu (semua memanggil API asli; tidak tersedia =
// error asli API ditampilkan)

fun cpanelModules(mainDomain: String): List<CPModule> {
    fun sec(
        title: String, module: String, function: String,
        params: Map<String, String> = emptyMap(),
        paramField: CPField? = null,
        actions: List<CPAction> = emptyList(),
        rowActions: List<CPRowAction> = emptyList()
    ) = CPSection(title, module, function, params, paramField, actions, rowActions)
    fun act(title: String, module: String, function: String,
            fields: List<CPField> = emptyList()) =
        CPAction(title, module, function, fields)
    return listOf(
        CPModule("database", "Database MySQL", Icons.Outlined.Storage,
            Color(0xFF8E24AA), listOf(
            sec("Database", "Mysql", "list_databases",
                actions = listOf(act("Buat Database", "Mysql",
                    "create_database",
                    listOf(cpf("name", "Nama database")))),
                rowActions = listOf(CPRowAction("Hapus Database", "Mysql",
                    "delete_database", mapOf("name" to "database"), true))),
            sec("User Database", "Mysql", "list_users",
                actions = listOf(
                    act("Buat User", "Mysql", "create_user", listOf(
                        cpf("name", "Nama user"),
                        cpf("password", "Password", "", true))),
                    act("Beri Hak Akses", "Mysql",
                        "set_privileges_on_database", listOf(
                            cpf("user", "User database"),
                            cpf("database", "Database"),
                            cpf("privileges", "Privileges",
                                "ALL PRIVILEGES")))),
                rowActions = listOf(CPRowAction("Hapus User", "Mysql",
                    "delete_user", mapOf("name" to "user"), true))),
            sec("Remote MySQL Host", "Mysql", "get_remote_hosts",
                actions = listOf(act("Tambah Host", "Mysql", "add_host",
                    listOf(cpf("host", "Host / IP", "%")))),
                rowActions = listOf(CPRowAction("Hapus Host", "Mysql",
                    "delete_host", mapOf("host" to "host"), true)))
        )),
        CPModule("domain", "Domain", Icons.Outlined.Language,
            Color(0xFF00897B), listOf(
            sec("Semua Domain", "DomainInfo", "list_domains"),
            sec("Subdomain", "DomainInfo", "list_domains",
                actions = listOf(act("Buat Subdomain", "SubDomain",
                    "addsubdomain", listOf(
                        cpf("domain", "Nama subdomain", "api"),
                        cpf("rootdomain", "Domain utama", mainDomain),
                        cpf("dir", "Folder (opsional)",
                            "public_html/api")))),
                rowActions = listOf(CPRowAction("Hapus Subdomain",
                    "SubDomain", "delsubdomain",
                    mapOf("domain" to "domain"), true))),
            sec("Addon Domain", "AddonDomain", "listaddondomains",
                actions = listOf(act("Tambah Addon Domain", "AddonDomain",
                    "addaddondomain", listOf(
                        cpf("newdomain", "Domain baru"),
                        cpf("subdomain", "Subdomain internal"),
                        cpf("dir", "Folder dokumen",
                            "public_html/domainbaru")))),
                rowActions = listOf(CPRowAction("Hapus Addon Domain",
                    "AddonDomain", "deladdondomain",
                    mapOf("domain" to "domain",
                        "subdomain" to "rootdomain"), true))),
            sec("Alias / Parked Domain", "Park", "listparkeddomains",
                actions = listOf(act("Tambah Alias", "Park", "park",
                    listOf(cpf("domain", "Domain alias")))),
                rowActions = listOf(CPRowAction("Hapus Alias", "Park",
                    "unpark", mapOf("domain" to "domain"), true))),
            sec("Redirect", "Mime", "list_redirects",
                actions = listOf(act("Buat Redirect", "Mime",
                    "add_redirect", listOf(
                        cpf("domain", "Domain", mainDomain),
                        cpf("src", "Dari path", "/lama"),
                        cpf("redirect", "Ke URL"),
                        cpf("type", "Tipe", "permanent"),
                        cpf("redirect_wildcard", "Wildcard 0/1", "0"),
                        cpf("redirect_www", "www 0/1/2", "1")))),
                rowActions = listOf(CPRowAction("Hapus Redirect", "Mime",
                    "delete_redirect",
                    mapOf("domain" to "domain", "src" to "src"), true)))
        )),
        CPModule("dns", "DNS Zone Editor", Icons.AutoMirrored.Outlined.List,
            Color(0xFF3949AB), listOf(
            sec("Record DNS", "ZoneEdit", "fetch_zone_records",
                paramField = cpf("domain", "Domain", mainDomain),
                actions = listOf(act("Tambah Record", "ZoneEdit",
                    "add_zone_record", listOf(
                        cpf("domain", "Domain", mainDomain),
                        cpf("name", "Nama", "www"),
                        cpf("type", "Tipe", "A"),
                        cpf("address", "Alamat / nilai"),
                        cpf("ttl", "TTL", "14400"),
                        cpf("preference", "Preference (MX)", "0")))),
                rowActions = listOf(CPRowAction("Hapus Record", "ZoneEdit",
                    "remove_zone_record",
                    mapOf("domain" to "=" + mainDomain, "line" to "line"),
                    true)))
        )),
        CPModule("ssl", "SSL / TLS", Icons.Outlined.Lock,
            Color(0xFF43A047), listOf(
            sec("Sertifikat Terpasang", "SSL", "installed_hosts"),
            sec("Semua Sertifikat", "SSL", "list_certs",
                actions = listOf(
                    act("Jalankan AutoSSL", "SSL", "start_autossl_check"),
                    act("Paksa HTTPS", "SSL",
                        "toggle_ssl_redirect_for_domains", listOf(
                            cpf("domain", "Domain", mainDomain),
                            cpf("enable", "1 nyala / 0 mati", "1"))))),
            sec("Masalah AutoSSL", "SSL", "get_autossl_problems")
        )),
        CPModule("email", "Email", Icons.Outlined.Email,
            Color(0xFFFB8C00), listOf(
            sec("Akun Email", "Email", "list_pops",
                actions = listOf(
                    act("Buat Akun Email", "Email", "add_pop", listOf(
                        cpf("email", "Alamat email"),
                        cpf("password", "Password", "", true),
                        cpf("quota", "Kuota MB (0=tak terbatas)", "0"))),
                    act("Ganti Password", "Email", "passwd_pop", listOf(
                        cpf("email", "Alamat email"),
                        cpf("password", "Password baru", "", true))),
                    act("Ubah Kuota", "Email", "edit_pop_quota", listOf(
                        cpf("email", "Alamat email"),
                        cpf("quota", "Kuota MB", "1024")))),
                rowActions = listOf(CPRowAction("Hapus Akun", "Email",
                    "delete_pop", mapOf("email" to "email"), true))),
            sec("Forwarder", "Email", "list_forwarders",
                params = mapOf("domain" to mainDomain),
                actions = listOf(act("Buat Forwarder", "Email",
                    "add_forwarder", listOf(
                        cpf("email", "Dari alamat"),
                        cpf("fwdopt", "Opsi", "fwd"),
                        cpf("fwdemail", "Ke alamat tujuan")))),
                rowActions = listOf(CPRowAction("Hapus Forwarder", "Email",
                    "delete_forwarder",
                    mapOf("address" to "dest", "forwarder" to "forward"),
                    true))),
            sec("Autoresponder", "Email", "list_auto_responders",
                actions = listOf(act("Buat Autoresponder", "Email",
                    "add_auto_responder", listOf(
                        cpf("email", "Alamat email"),
                        cpf("from", "Nama pengirim"),
                        cpf("subject", "Subjek"),
                        cpf("body", "Isi balasan otomatis"),
                        cpf("interval", "Jeda jam", "8")))),
                rowActions = listOf(CPRowAction("Hapus Autoresponder",
                    "Email", "delete_auto_responder",
                    mapOf("email" to "email"), true))),
            sec("Filter Email", "Email", "list_filters",
                actions = listOf(act("Buat Filter", "Email",
                    "store_filter", listOf(
                        cpf("filtername", "Nama filter"),
                        cpf("action-1", "Aksi", "deliver"),
                        cpf("dest-1", "Tujuan"),
                        cpf("part-1", "Bagian", "\$header_from:"),
                        cpf("match-1", "Cocok", "contains"),
                        cpf("val-1", "Nilai")))),
                rowActions = listOf(CPRowAction("Hapus Filter", "Email",
                    "delete_filter", mapOf("filtername" to "filtername"),
                    true)))
        )),
        CPModule("ftp", "Akun FTP", Icons.Outlined.SwapVert,
            Color(0xFF1E88E5), listOf(
            sec("Akun FTP", "Ftp", "list_ftp",
                actions = listOf(
                    act("Buat Akun FTP", "Ftp", "add_ftp", listOf(
                        cpf("user", "Username FTP"),
                        cpf("pass", "Password", "", true),
                        cpf("homedir", "Folder", "public_html"),
                        cpf("quota", "Kuota MB", "0"))),
                    act("Ganti Password FTP", "Ftp", "passwd_ftp", listOf(
                        cpf("user", "Username FTP"),
                        cpf("pass", "Password baru", "", true)))),
                rowActions = listOf(CPRowAction("Hapus Akun FTP", "Ftp",
                    "delete_ftp",
                    mapOf("user" to "user", "destroy" to "=0"), true)))
        )),
        CPModule("cron", "Cron Job", Icons.Outlined.Schedule,
            Color(0xFFD81B60), listOf(
            sec("Jadwal Cron", "Cron", "list_cron",
                actions = listOf(act("Tambah Cron", "Cron", "add_line",
                    listOf(
                        cpf("minute", "Menit", "0"),
                        cpf("hour", "Jam", "*"),
                        cpf("day", "Tanggal", "*"),
                        cpf("month", "Bulan", "*"),
                        cpf("weekday", "Hari (0=Minggu)", "*"),
                        cpf("command", "Perintah")))),
                rowActions = listOf(CPRowAction("Hapus Cron", "Cron",
                    "remove_line", mapOf("linekey" to "linekey"), true)))
        )),
        CPModule("backup", "Backup", Icons.Outlined.Backup,
            Color(0xFF6D4C41), listOf(
            sec("Backup Penuh", "Backup", "list_full_backups",
                actions = listOf(
                    act("Buat Backup Penuh ke Home", "Backup",
                        "fullbackup_to_homedir",
                        listOf(cpf("email", "Email notifikasi (opsional)"))),
                    act("Buat Backup Penuh via FTP", "Backup",
                        "fullbackup_to_ftp", listOf(
                            cpf("host", "Host FTP"),
                            cpf("user", "User FTP"),
                            cpf("pass", "Password FTP", "", true),
                            cpf("dir", "Folder tujuan", "/"),
                            cpf("port", "Port", "21"))))),
            sec("Backup Database", "Backup", "list_backups",
                actions = listOf(act("Info Backup", "Backup",
                    "get_backup_info")))
        )),
        CPModule("php", "PHP", Icons.Outlined.Code,
            Color(0xFF5E35B1), listOf(
            sec("Versi PHP per Domain", "LangPHP",
                "php_get_vhost_versions",
                actions = listOf(act("Ubah Versi PHP Domain", "LangPHP",
                    "php_set_vhost_version", listOf(
                        cpf("vhost", "Domain", mainDomain),
                        cpf("version", "Versi", "ea-php82"))))),
            sec("Versi Default Sistem", "LangPHP",
                "php_get_system_default_version"),
            sec("Ekstensi / Info PHP", "LangPHP",
                "php_get_installed_versions")
        )),
        CPModule("logs", "Logs & Statistik", Icons.Outlined.BarChart,
            Color(0xFF00ACC1), listOf(
            sec("Error Log Terakhir", "LogManager",
                "get_last_error_logs",
                params = mapOf("domain" to mainDomain)),
            sec("Statistik Visitor", "Stats", "get_site_stats",
                params = mapOf("domain" to mainDomain)),
            sec("Bandwidth", "Bandwidth", "query",
                params = mapOf("grouping" to "domain")),
            sec("Kuota Akun", "Quota", "get_quota_info")
        )),
        CPModule("security", "Keamanan", Icons.Outlined.Shield,
            Color(0xFFE53935), listOf(
            sec("IP Blocker", "IPBlock", "list",
                actions = listOf(act("Blokir IP", "IPBlock", "add",
                    listOf(cpf("ip", "Alamat IP / range")))),
                rowActions = listOf(CPRowAction("Buka Blokir", "IPBlock",
                    "remove", mapOf("ip" to "ip"), true))),
            sec("Hotlink Protection", "Hotlink",
                "get_hotlink_protection",
                actions = listOf(
                    act("Nyalakan Hotlink Protection", "Hotlink",
                        "enable", listOf(
                            cpf("urls", "URL yang diizinkan",
                                "https://" + mainDomain),
                            cpf("extensions", "Ekstensi",
                                "jpg,jpeg,png,gif"),
                            cpf("redirect_url", "Redirect (opsional)"))),
                    act("Matikan Hotlink Protection", "Hotlink",
                        "disable"))),
            sec("SSH Keys", "SSH", "list_keys",
                actions = listOf(
                    act("Generate Key Pair", "SSH", "gen_key", listOf(
                        cpf("name", "Nama key"),
                        cpf("password", "Passphrase (opsional)", "", true),
                        cpf("keytype", "Tipe", "ed25519"))),
                    act("Impor Public Key", "SSH", "import_key", listOf(
                        cpf("name", "Nama key"),
                        cpf("public_key", "Public key OpenSSH")))),
                rowActions = listOf(
                    CPRowAction("Authorize Key", "SSH", "authorize_key",
                        mapOf("name" to "name")),
                    CPRowAction("Hapus Key", "SSH", "delete_key",
                        mapOf("name" to "name"), true)))
        )),
        CPModule("apps", "WordPress / Installer", Icons.Outlined.Apps,
            Color(0xFF3949AB), listOf(
            sec("Instalasi WordPress", "WordPressInstanceManager",
                "get_instances"),
            sec("Softaculous", "Softaculous", "get_installations")
        ))
    )
}

fun directAdminModules(domain: String): List<CPModule> {
    fun sec(
        title: String, command: String,
        params: Map<String, String> = emptyMap(),
        paramField: CPField? = null,
        actions: List<CPAction> = emptyList(),
        rowActions: List<CPRowAction> = emptyList()
    ) = CPSection(title, command, "", params, paramField, actions, rowActions)
    fun act(title: String, command: String,
            fields: List<CPField> = emptyList()) =
        CPAction(title, command, "", fields)
    return listOf(
        CPModule("da-domain", "Domain", Icons.Outlined.Language,
            Color(0xFF00897B), listOf(
            sec("Domain", "CMD_API_SHOW_DOMAINS",
                actions = listOf(act("Tambah Domain", "CMD_API_DOMAIN",
                    listOf(cpf("action", "Aksi", "create"),
                        cpf("domain", "Domain baru"),
                        cpf("php", "PHP 1/0", "1"),
                        cpf("ssl", "SSL 1/0", "1")))),
                rowActions = listOf(CPRowAction("Hapus Domain",
                    "CMD_API_DOMAIN", "",
                    mapOf("action" to "=delete", "domain" to "nilai"),
                    true))),
            sec("Subdomain", "CMD_API_SUBDOMAINS",
                paramField = cpf("domain", "Domain", domain),
                actions = listOf(act("Buat Subdomain",
                    "CMD_API_SUBDOMAINS", listOf(
                        cpf("domain", "Domain", domain),
                        cpf("action", "Aksi", "create"),
                        cpf("subdomain", "Nama subdomain", "api")))),
                rowActions = listOf(CPRowAction("Hapus Subdomain",
                    "CMD_API_SUBDOMAINS", "",
                    mapOf("domain" to "=" + domain,
                        "action" to "=delete", "select0" to "nilai"),
                    true))),
            sec("Domain Pointer / Alias", "CMD_API_DOMAIN_POINTER",
                paramField = cpf("domain", "Domain", domain),
                actions = listOf(act("Tambah Pointer",
                    "CMD_API_DOMAIN_POINTER", listOf(
                        cpf("domain", "Domain", domain),
                        cpf("action", "Aksi", "add"),
                        cpf("from", "Domain pointer"))))),
            sec("DNS", "CMD_API_DNS_CONTROL",
                paramField = cpf("domain", "Domain", domain),
                actions = listOf(act("Tambah Record DNS",
                    "CMD_API_DNS_CONTROL", listOf(
                        cpf("domain", "Domain", domain),
                        cpf("action", "Aksi", "add"),
                        cpf("type", "Tipe", "A"),
                        cpf("name", "Nama", "www"),
                        cpf("value", "Nilai")))))
        )),
        CPModule("da-db", "Database", Icons.Outlined.Storage,
            Color(0xFF8E24AA), listOf(
            sec("Database MySQL", "CMD_API_DATABASES",
                actions = listOf(act("Buat Database", "CMD_API_DATABASES",
                    listOf(cpf("action", "Aksi", "create"),
                        cpf("name", "Nama database"),
                        cpf("user", "User database"),
                        cpf("passwd", "Password", "", true),
                        cpf("passwd2", "Ulangi password", "", true)))),
                rowActions = listOf(CPRowAction("Hapus Database",
                    "CMD_API_DATABASES", "",
                    mapOf("action" to "=delete", "select0" to "nilai"),
                    true)))
        )),
        CPModule("da-email", "Email", Icons.Outlined.Email,
            Color(0xFFFB8C00), listOf(
            sec("Akun Email", "CMD_API_EMAIL_POP",
                params = mapOf("action" to "list"),
                paramField = cpf("domain", "Domain", domain),
                actions = listOf(
                    act("Buat Akun Email", "CMD_API_EMAIL_POP", listOf(
                        cpf("domain", "Domain", domain),
                        cpf("action", "Aksi", "create"),
                        cpf("user", "Nama user email"),
                        cpf("passwd", "Password", "", true),
                        cpf("quota", "Kuota MB", "0"))),
                    act("Ganti Password", "CMD_API_EMAIL_POP", listOf(
                        cpf("domain", "Domain", domain),
                        cpf("action", "Aksi", "modify"),
                        cpf("user", "Nama user email"),
                        cpf("passwd", "Password baru", "", true)))),
                rowActions = listOf(CPRowAction("Hapus Akun",
                    "CMD_API_EMAIL_POP", "",
                    mapOf("domain" to "=" + domain,
                        "action" to "=delete", "user" to "nilai"),
                    true))),
            sec("Forwarder", "CMD_API_EMAIL_FORWARDERS",
                paramField = cpf("domain", "Domain", domain),
                actions = listOf(act("Buat Forwarder",
                    "CMD_API_EMAIL_FORWARDERS", listOf(
                        cpf("domain", "Domain", domain),
                        cpf("action", "Aksi", "create"),
                        cpf("user", "Dari user"),
                        cpf("email", "Ke alamat tujuan"))))),
            sec("Autoresponder", "CMD_API_EMAIL_AUTORESPONDER",
                paramField = cpf("domain", "Domain", domain),
                actions = listOf(act("Buat Autoresponder",
                    "CMD_API_EMAIL_AUTORESPONDER", listOf(
                        cpf("domain", "Domain", domain),
                        cpf("action", "Aksi", "create"),
                        cpf("user", "User email"),
                        cpf("subject", "Subjek"),
                        cpf("message", "Isi balasan")))))
        )),
        CPModule("da-system", "Sistem & Kuota", Icons.Outlined.Speed,
            Color(0xFF1E88E5), listOf(
            sec("Pemakaian / Kuota", "CMD_API_SHOW_USER_USAGE"),
            sec("Cron Job", "CMD_API_CRON_JOBS",
                actions = listOf(act("Tambah Cron", "CMD_API_CRON_JOBS",
                    listOf(cpf("action", "Aksi", "create"),
                        cpf("minute", "Menit", "0"),
                        cpf("hour", "Jam", "*"),
                        cpf("dayofmonth", "Tanggal", "*"),
                        cpf("month", "Bulan", "*"),
                        cpf("dayofweek", "Hari", "*"),
                        cpf("command", "Perintah")))),
                rowActions = listOf(CPRowAction("Hapus Cron",
                    "CMD_API_CRON_JOBS", "",
                    mapOf("action" to "=delete", "select0" to "id"),
                    true))),
            sec("SSL", "CMD_API_SSL",
                paramField = cpf("domain", "Domain", domain),
                actions = listOf(act("Minta Let's Encrypt", "CMD_API_SSL",
                    listOf(cpf("domain", "Domain", domain),
                        cpf("action", "Aksi", "save"),
                        cpf("type", "Tipe", "create"),
                        cpf("request", "Request", "letsencrypt"),
                        cpf("name", "Nama domain", domain),
                        cpf("keysize", "Ukuran key", "4096"),
                        cpf("encryption", "Enkripsi", "sha256"))))),
            sec("Backup", "CMD_API_SITE_BACKUP",
                actions = listOf(act("Buat Backup", "CMD_API_SITE_BACKUP",
                    listOf(cpf("action", "Aksi", "backup"),
                        cpf("type", "Tipe", "full"))))),
            sec("FTP", "CMD_API_FTP",
                actions = listOf(act("Buat Akun FTP", "CMD_API_FTP",
                    listOf(cpf("action", "Aksi", "create"),
                        cpf("user", "Username FTP"),
                        cpf("passwd", "Password", "", true),
                        cpf("type", "Tipe", "domain"),
                        cpf("domain", "Domain", domain)))),
                rowActions = listOf(CPRowAction("Hapus Akun FTP",
                    "CMD_API_FTP", "",
                    mapOf("action" to "=delete", "select0" to "nilai"),
                    true))),
            sec("File Manager (API)", "CMD_API_FILE_MANAGER",
                params = mapOf("action" to "list", "path" to "/domains"))
        ))
    )
}

fun pleskModules(): List<CPModule> {
    fun sec(
        title: String, path: String, paramField: CPField? = null,
        actions: List<CPAction> = emptyList(),
        rowActions: List<CPRowAction> = emptyList()
    ) = CPSection(title, "GET", path, emptyMap(), paramField, actions,
        rowActions)
    fun act(title: String, method: String, path: String,
            fields: List<CPField>) = CPAction(title, method, path, fields)
    return listOf(
        CPModule("plesk-domain", "Domain & Hosting",
            Icons.Outlined.Language, Color(0xFF00897B), listOf(
            sec("Domain", "/domains",
                actions = listOf(act("Buat Domain", "POST", "/domains",
                    listOf(cpf("_json", "Body JSON",
                        "{\"name\":\"contoh.com\",\"hosting_type\":"
                            + "\"virtual\",\"hosting_settings\":{}}")))),
                rowActions = listOf(CPRowAction("Hapus Domain", "DELETE",
                    "/domains/{id}", mapOf("id" to "id"), true))),
            sec("Server", "/server"),
            sec("Klien / Customer", "/clients"),
            sec("Service Plan", "/service-plans")
        )),
        CPModule("plesk-db", "Database", Icons.Outlined.Storage,
            Color(0xFF8E24AA), listOf(
            sec("Database per Domain", "/domains/{domain_id}/databases",
                paramField = cpf("domain_id", "ID domain", "1"),
                actions = listOf(act("Buat Database", "POST",
                    "/domains/{domain_id}/databases", listOf(
                        cpf("domain_id", "ID domain", "1"),
                        cpf("_json", "Body JSON",
                            "{\"name\":\"db_baru\",\"type\":\"mysql\"}"))))),
            sec("Server Database", "/dbservers")
        )),
        CPModule("plesk-mail", "Email", Icons.Outlined.Email,
            Color(0xFFFB8C00), listOf(
            sec("Akun Email per Domain", "/domains/{domain_id}/mail",
                paramField = cpf("domain_id", "ID domain", "1"),
                actions = listOf(act("Buat Akun Email", "POST",
                    "/domains/{domain_id}/mail", listOf(
                        cpf("domain_id", "ID domain", "1"),
                        cpf("_json", "Body JSON",
                            "{\"name\":\"nama\",\"password\":\"ganti\","
                                + "\"quota\":-1}")))))
        )),
        CPModule("plesk-file", "File & Ekstensi", Icons.Outlined.Folder,
            Color(0xFF1E88E5), listOf(
            sec("File Domain (API)", "/domains/{domain_id}/files",
                paramField = cpf("domain_id", "ID domain", "1")),
            sec("Ekstensi Terpasang", "/extensions"),
            sec("Sertifikat SSL", "/certificates")
        ))
    )
}

fun cloudflareModules(): List<CPModule> {
    fun sec(
        title: String, path: String, paramField: CPField? = null,
        params: Map<String, String> = emptyMap(),
        actions: List<CPAction> = emptyList(),
        rowActions: List<CPRowAction> = emptyList()
    ) = CPSection(title, "GET", path, params, paramField, actions, rowActions)
    fun act(title: String, method: String, path: String,
            fields: List<CPField> = emptyList()) =
        CPAction(title, method, path, fields)
    val zone = cpf("zone_id", "Zone ID (dari daftar Zona)")
    val account = cpf("account_id", "Account ID")
    fun setting(title: String, name: String, hint: String) =
        act(title, "PATCH", "/zones/{zone_id}/settings/" + name,
            listOf(zone, cpf("value", "Nilai", hint)))
    return listOf(
        CPModule("cf-zona", "Zona & Domain", Icons.Outlined.Language,
            Color(0xFFFB8C00), listOf(
            sec("Zona (status + plan)", "/zones",
                params = mapOf("per_page" to "50"),
                rowActions = listOf(
                    CPRowAction("Purge Cache Semua", "POST",
                        "/zones/{id}/purge_cache",
                        mapOf("id" to "id",
                            "_json" to "={\"purge_everything\":true}")),
                    CPRowAction("Development Mode ON", "PATCH",
                        "/zones/{id}/settings/development_mode",
                        mapOf("id" to "id", "value" to "=on")),
                    CPRowAction("Development Mode OFF", "PATCH",
                        "/zones/{id}/settings/development_mode",
                        mapOf("id" to "id", "value" to "=off")),
                    CPRowAction("Under Attack Mode ON", "PATCH",
                        "/zones/{id}/settings/security_level",
                        mapOf("id" to "id", "value" to "=under_attack")),
                    CPRowAction("Security Level Medium", "PATCH",
                        "/zones/{id}/settings/security_level",
                        mapOf("id" to "id", "value" to "=medium")))),
            sec("Registrar Domain",
                "/accounts/{account_id}/registrar/domains",
                paramField = account),
            sec("Analytics Zona (24 jam)",
                "/zones/{zone_id}/analytics/dashboard",
                paramField = zone, params = mapOf("since" to "-1440"))
        )),
        CPModule("cf-dns", "DNS Records", Icons.AutoMirrored.Outlined.List,
            Color(0xFF3949AB), listOf(
            sec("DNS Record", "/zones/{zone_id}/dns_records",
                paramField = zone, params = mapOf("per_page" to "100"),
                actions = listOf(
                    act("Tambah Record", "POST",
                        "/zones/{zone_id}/dns_records", listOf(
                            zone,
                            cpf("type", "Tipe",
                                "A/AAAA/CNAME/MX/TXT/NS/SRV/CAA"),
                            cpf("name", "Nama", "www"),
                            cpf("content", "Isi / tujuan"),
                            cpf("ttl", "TTL (1=auto)", "1"),
                            cpf("proxied", "Proxy true/false", "true"),
                            cpf("priority", "Priority (MX/SRV)", "10"))),
                    act("Ubah Record", "PUT",
                        "/zones/{zone_id}/dns_records/{record_id}", listOf(
                            zone, cpf("record_id", "Record ID"),
                            cpf("type", "Tipe", "A"),
                            cpf("name", "Nama"),
                            cpf("content", "Isi / tujuan"),
                            cpf("ttl", "TTL (1=auto)", "1"),
                            cpf("proxied", "Proxy true/false", "true")))),
                rowActions = listOf(CPRowAction("Hapus Record", "DELETE",
                    "/zones/{zone_id}/dns_records/{id}",
                    mapOf("zone_id" to "zone_id", "id" to "id"), true)))
        )),
        CPModule("cf-cache", "Cache & Mode", Icons.Outlined.Bolt,
            Color(0xFFF9A825), listOf(
            sec("Pengaturan Zona", "/zones/{zone_id}/settings",
                paramField = zone,
                actions = listOf(
                    act("Purge Cache Semua", "POST",
                        "/zones/{zone_id}/purge_cache", listOf(
                            zone, cpf("_json", "Body JSON",
                                "{\"purge_everything\":true}"))),
                    act("Purge Cache URL", "POST",
                        "/zones/{zone_id}/purge_cache", listOf(
                            zone, cpf("_json", "Body JSON",
                                "{\"files\":[\"https://contoh.com/"
                                    + "file.css\"]}"))),
                    setting("Development Mode", "development_mode", "on/off"),
                    setting("Under Attack / Security Level",
                        "security_level",
                        "under_attack/high/medium/low/essentially_off"),
                    setting("Cache Level", "cache_level",
                        "aggressive/basic/simplified"),
                    setting("Browser Cache TTL (detik)",
                        "browser_cache_ttl", "14400"),
                    setting("Always Online", "always_online", "on/off")))
        )),
        CPModule("cf-ssl", "SSL / TLS", Icons.Outlined.Lock,
            Color(0xFF43A047), listOf(
            sec("Pengaturan SSL", "/zones/{zone_id}/settings/ssl",
                paramField = zone,
                actions = listOf(
                    setting("Mode SSL", "ssl", "off/flexible/full/strict"),
                    setting("Always Use HTTPS", "always_use_https",
                        "on/off"),
                    setting("Minimum TLS Version", "min_tls_version",
                        "1.0/1.1/1.2/1.3"),
                    setting("TLS 1.3", "tls_1_3", "on/off/zrt"),
                    setting("Automatic HTTPS Rewrites",
                        "automatic_https_rewrites", "on/off"),
                    act("HSTS (security_header)", "PATCH",
                        "/zones/{zone_id}/settings/security_header",
                        listOf(zone, cpf("_json", "Body JSON",
                            "{\"value\":{\"strict_transport_security\":"
                                + "{\"enabled\":true,\"max_age\":31536000,"
                                + "\"include_subdomains\":true,"
                                + "\"preload\":false,\"nosniff\":true}}}"))))),
            sec("Sertifikat Edge",
                "/zones/{zone_id}/ssl/certificate_packs",
                paramField = zone)
        )),
        CPModule("cf-speed", "Speed", Icons.Outlined.Speed,
            Color(0xFF00ACC1), listOf(
            sec("Pengaturan Speed", "/zones/{zone_id}/settings/brotli",
                paramField = zone,
                actions = listOf(
                    setting("Brotli", "brotli", "on/off"),
                    act("Auto Minify", "PATCH",
                        "/zones/{zone_id}/settings/minify", listOf(
                            zone, cpf("_json", "Body JSON",
                                "{\"value\":{\"css\":true,\"html\":true,"
                                    + "\"js\":true}}"))),
                    setting("HTTP/2", "http2", "on/off"),
                    setting("HTTP/3", "http3", "on/off"),
                    setting("WebSockets", "websockets", "on/off"),
                    setting("Rocket Loader", "rocket_loader", "on/off"),
                    setting("Polish (gambar)", "polish",
                        "off/lossless/lossy"),
                    setting("Early Hints", "early_hints", "on/off")))
        )),
        CPModule("cf-rules", "Rules & Firewall", Icons.Outlined.Shield,
            Color(0xFFE53935), listOf(
            sec("Page Rules", "/zones/{zone_id}/pagerules",
                paramField = zone,
                actions = listOf(act("Buat Page Rule", "POST",
                    "/zones/{zone_id}/pagerules", listOf(
                        zone, cpf("_json", "Body JSON",
                            "{\"targets\":[{\"target\":\"url\","
                                + "\"constraint\":{\"operator\":\"matches\","
                                + "\"value\":\"*contoh.com/lama*\"}}],"
                                + "\"actions\":[{\"id\":\"forwarding_url\","
                                + "\"value\":{\"url\":\"https://contoh.com/"
                                + "baru\",\"status_code\":301}}],"
                                + "\"priority\":1,\"status\":\"active\"}")))),
                rowActions = listOf(CPRowAction("Hapus Page Rule",
                    "DELETE", "/zones/{zone_id}/pagerules/{id}",
                    mapOf("zone_id" to "zone_id", "id" to "id"), true))),
            sec("Redirect Rules (ruleset)",
                "/zones/{zone_id}/rulesets/phases/" +
                    "http_request_dynamic_redirect/entrypoint",
                paramField = zone,
                actions = listOf(act("Tulis Redirect Ruleset", "PUT",
                    "/zones/{zone_id}/rulesets/phases/" +
                        "http_request_dynamic_redirect/entrypoint",
                    listOf(zone, cpf("_json", "Body JSON ruleset",
                        "{\"rules\":[]}"))))),
            sec("WAF Custom Rules (ruleset)",
                "/zones/{zone_id}/rulesets/phases/" +
                    "http_request_firewall_custom/entrypoint",
                paramField = zone,
                actions = listOf(act("Tulis WAF Custom Ruleset", "PUT",
                    "/zones/{zone_id}/rulesets/phases/" +
                        "http_request_firewall_custom/entrypoint",
                    listOf(zone, cpf("_json", "Body JSON ruleset",
                        "{\"rules\":[]}"))))),
            sec("Rate Limiting (ruleset)",
                "/zones/{zone_id}/rulesets/phases/http_ratelimit/entrypoint",
                paramField = zone,
                actions = listOf(act("Tulis Rate Limit Ruleset", "PUT",
                    "/zones/{zone_id}/rulesets/phases/" +
                        "http_ratelimit/entrypoint",
                    listOf(zone, cpf("_json", "Body JSON ruleset",
                        "{\"rules\":[]}"))))),
            sec("IP Access Rules",
                "/zones/{zone_id}/firewall/access_rules/rules",
                paramField = zone, params = mapOf("per_page" to "100"),
                actions = listOf(act("Tambah IP Access Rule", "POST",
                    "/zones/{zone_id}/firewall/access_rules/rules",
                    listOf(zone, cpf("_json", "Body JSON",
                        "{\"mode\":\"block\",\"configuration\":"
                            + "{\"target\":\"ip\",\"value\":\"1.2.3.4\"},"
                            + "\"notes\":\"dari MJR Files\"}")))),
                rowActions = listOf(CPRowAction("Hapus IP Access Rule",
                    "DELETE",
                    "/zones/{zone_id}/firewall/access_rules/rules/{id}",
                    mapOf("zone_id" to "zone_id", "id" to "id"), true)))
        )),
        CPModule("cf-email", "Email Routing", Icons.Outlined.Email,
            Color(0xFFFB8C00), listOf(
            sec("Status Email Routing", "/zones/{zone_id}/email/routing",
                paramField = zone,
                actions = listOf(
                    act("Aktifkan Email Routing", "POST",
                        "/zones/{zone_id}/email/routing/enable",
                        listOf(zone)),
                    act("Nonaktifkan Email Routing", "POST",
                        "/zones/{zone_id}/email/routing/disable",
                        listOf(zone)))),
            sec("Alamat Tujuan",
                "/accounts/{account_id}/email/routing/addresses",
                paramField = account,
                actions = listOf(act("Tambah Alamat Tujuan", "POST",
                    "/accounts/{account_id}/email/routing/addresses",
                    listOf(account, cpf("email", "Alamat email")))),
                rowActions = listOf(CPRowAction("Hapus Alamat", "DELETE",
                    "/accounts/{account_id}/email/routing/addresses/{id}",
                    mapOf("account_id" to "account_id", "id" to "id"),
                    true))),
            sec("Rule Email Routing",
                "/zones/{zone_id}/email/routing/rules",
                paramField = zone,
                actions = listOf(act("Buat Rule", "POST",
                    "/zones/{zone_id}/email/routing/rules", listOf(
                        zone, cpf("_json", "Body JSON",
                            "{\"name\":\"rule\",\"enabled\":true,"
                                + "\"matchers\":[{\"type\":\"literal\","
                                + "\"field\":\"to\",\"value\":"
                                + "\"info@contoh.com\"}],\"actions\":"
                                + "[{\"type\":\"forward\",\"value\":"
                                + "[\"tujuan@gmail.com\"]}]}")))),
                rowActions = listOf(CPRowAction("Hapus Rule", "DELETE",
                    "/zones/{zone_id}/email/routing/rules/{id}",
                    mapOf("zone_id" to "zone_id", "id" to "id"), true)))
        )),
        CPModule("cf-workers", "Workers, R2, KV", Icons.Outlined.Apps,
            Color(0xFF8E24AA), listOf(
            sec("Workers Scripts",
                "/accounts/{account_id}/workers/scripts",
                paramField = account,
                rowActions = listOf(CPRowAction("Hapus Script", "DELETE",
                    "/accounts/{account_id}/workers/scripts/{id}",
                    mapOf("account_id" to "account_id", "id" to "id"),
                    true))),
            sec("Workers Routes", "/zones/{zone_id}/workers/routes",
                paramField = zone,
                actions = listOf(act("Buat Route", "POST",
                    "/zones/{zone_id}/workers/routes", listOf(
                        zone, cpf("pattern", "Pattern", "contoh.com/api/*"),
                        cpf("script", "Nama script")))),
                rowActions = listOf(CPRowAction("Hapus Route", "DELETE",
                    "/zones/{zone_id}/workers/routes/{id}",
                    mapOf("zone_id" to "zone_id", "id" to "id"), true))),
            sec("R2 Buckets", "/accounts/{account_id}/r2/buckets",
                paramField = account,
                actions = listOf(act("Buat Bucket R2", "POST",
                    "/accounts/{account_id}/r2/buckets",
                    listOf(account, cpf("name", "Nama bucket")))),
                rowActions = listOf(CPRowAction("Hapus Bucket", "DELETE",
                    "/accounts/{account_id}/r2/buckets/{name}",
                    mapOf("account_id" to "account_id", "name" to "name"),
                    true))),
            sec("KV Namespaces",
                "/accounts/{account_id}/storage/kv/namespaces",
                paramField = account,
                actions = listOf(act("Buat Namespace KV", "POST",
                    "/accounts/{account_id}/storage/kv/namespaces",
                    listOf(account, cpf("title", "Judul")))),
                rowActions = listOf(CPRowAction("Hapus Namespace",
                    "DELETE",
                    "/accounts/{account_id}/storage/kv/namespaces/{id}",
                    mapOf("account_id" to "account_id", "id" to "id"),
                    true)))
        ))
    )
}

// MARK: UI Liquid Glass tiruan (gradasi + kartu putih transparan)

@Composable
fun PanelBackground(content: @Composable () -> Unit) {
    Box(
        modifier = Modifier.fillMaxSize().dismissKeyboardOnTap().background(
            Brush.linearGradient(
                listOf(Color(0xFFD9EAFF), Color(0xFFEDE6FF),
                    Color(0xFFE0FAF2))))
    ) { content() }
}

@Composable
fun GlassCard(
    modifier: Modifier = Modifier,
    content: @Composable ColumnScope.() -> Unit
) {
    Card(
        modifier = modifier,
        shape = RoundedCornerShape(20.dp),
        colors = CardDefaults.cardColors(
            containerColor = Color.White.copy(alpha = 0.72f)),
        elevation = CardDefaults.cardElevation(defaultElevation = 2.dp)
    ) {
        Column(modifier = Modifier.padding(16.dp), content = content)
    }
}

data class PanelConfig(
    val title: String, val icon: ImageVector, val color: Color,
    val modules: List<CPModule>, val call: PanelCall,
    val test: suspend () -> String,
    val mainDomain: String = ""
)

fun panelConfig(profile: HostProfile): PanelConfig = when (profile.type) {
    "cpanel" -> {
        val client = CPanelClient(profile)
        PanelConfig("cPanel", Icons.Outlined.Dashboard, MJRAccent.Teal,
            cpanelModules(client.host), client.panelCall,
            { client.testConnection() }, client.host)
    }
    "directadmin" -> {
        val client = DirectAdminClient(profile)
        PanelConfig("DirectAdmin", Icons.Outlined.Tune, MJRAccent.Blue,
            directAdminModules(client.host), client.panelCall,
            { client.testConnection() }, client.host)
    }
    "plesk" -> {
        val client = PleskClient(profile)
        PanelConfig("Plesk", Icons.Outlined.Apps, MJRAccent.Purple,
            pleskModules(), client.panelCall, { client.testConnection() })
    }
    else -> {
        val client = CloudflareClient(profile)
        PanelConfig("Cloudflare", Icons.Outlined.Cloud, MJRAccent.Orange,
            cloudflareModules(), client.panelCall,
            { client.testConnection() })
    }
}

private fun panelSectionIcon(title: String): ImageVector {
    val t = title.lowercase()
    return when {
        "database" in t || "mysql" in t -> Icons.Outlined.Storage
        "domain" in t || "dns" in t -> Icons.Outlined.Language
        "email" in t || "mail" in t -> Icons.Outlined.Mail
        "ssl" in t || "sertifikat" in t || "certificate" in t ->
            Icons.Outlined.VerifiedUser
        "ftp" in t -> Icons.Outlined.SwapVert
        "cron" in t || "jadwal" in t -> Icons.Outlined.Schedule
        "backup" in t -> Icons.Outlined.Archive
        "php" in t -> Icons.Outlined.Code
        "log" in t -> Icons.Outlined.Article
        "bandwidth" in t || "statistik" in t || "stats" in t ->
            Icons.Outlined.BarChart
        "kuota" in t || "quota" in t || "usage" in t ||
            "pemakaian" in t -> Icons.Outlined.Speed
        "ip" in t || "block" in t || "firewall" in t ->
            Icons.Outlined.Block
        "ssh" in t || "key" in t -> Icons.Outlined.VpnKey
        "wordpress" in t || "softaculous" in t ||
            "instalasi" in t -> Icons.Outlined.Apps
        "zone" in t || "record" in t -> Icons.Outlined.Language
        "worker" in t -> Icons.Outlined.Code
        "r2" in t || "bucket" in t || "storage" in t ->
            Icons.Outlined.Storage
        "kv" in t -> Icons.Outlined.Storage
        "cache" in t -> Icons.Outlined.Cached
        "redirect" in t -> Icons.Outlined.AltRoute
        "user" in t || "akun" in t -> Icons.Outlined.Person
        else -> Icons.Outlined.Dashboard
    }
}

private fun panelActionIcon(title: String): Pair<ImageVector, Color> {
    val t = title.lowercase()
    return when {
        "hapus" in t || "delete" in t || "remove" in t ->
            Icons.Outlined.Delete to MJRAccent.Red
        "tambah" in t || "buat" in t || "add" in t ||
            "create" in t -> Icons.Outlined.Add to MJRAccent.Green
        "edit" in t || "ubah" in t || "ganti" in t ->
            Icons.Outlined.Edit to MJRAccent.Blue
        "download" in t || "unduh" in t ->
            Icons.Outlined.Download to MJRAccent.Blue
        "upload" in t || "unggah" in t ->
            Icons.Outlined.Upload to MJRAccent.Teal
        "backup" in t -> Icons.Outlined.Archive to MJRAccent.Brown
        "restore" in t -> Icons.Outlined.Unarchive to MJRAccent.Indigo
        "purge" in t || "cache" in t ->
            Icons.Outlined.Cached to MJRAccent.Cyan
        "restart" in t -> Icons.Outlined.RestartAlt to MJRAccent.Orange
        "kuota" in t || "quota" in t ->
            Icons.Outlined.Speed to MJRAccent.Teal
        "password" in t || "key" in t || "token" in t ->
            Icons.Outlined.VpnKey to MJRAccent.Amber
        else -> Icons.Outlined.Settings to MJRAccent.Gray
    }
}

private fun panelQuotaIcon(title: String): ImageVector {
    val t = title.lowercase()
    return when {
        "disk" in t || "storage" in t || "space" in t ->
            Icons.Outlined.Storage
        "bandwidth" in t || "transfer" in t ->
            Icons.Outlined.SwapVert
        "email" in t || "mail" in t -> Icons.Outlined.Mail
        "database" in t || "mysql" in t -> Icons.Outlined.Storage
        "domain" in t -> Icons.Outlined.Language
        "inode" in t || "file" in t -> Icons.Outlined.Description
        "cpu" in t -> Icons.Outlined.Memory
        "memory" in t || "ram" in t -> Icons.Outlined.Memory
        else -> Icons.Outlined.Speed
    }
}

@Composable
fun PanelDashboardScreen(
    store: AppStore,
    profile: HostProfile,
    onBack: () -> Unit,
    openBrowser: (HostProfile, String?) -> Unit = { _, _ -> }
) {
    val config = remember(profile.id) { panelConfig(profile) }
    var status by remember { mutableStateOf<String?>(null) }
    var error by remember { mutableStateOf<String?>(null) }
    var quotaRows by remember {
        mutableStateOf<List<Map<String, Any?>>>(emptyList())
    }
    var openModule by remember { mutableStateOf<CPModule?>(null) }
    var openFiles by remember { mutableStateOf(false) }
    var r2Prompt by remember { mutableStateOf<String?>(null) }
    var r2Busy by remember { mutableStateOf(false) }
    var creatingS3 by remember { mutableStateOf<HostProfile?>(null) }
    val scope = rememberCoroutineScope()

    fun load() {
        scope.launch {
            try {
                status = config.test()
                error = null
            } catch (e: Exception) {
                status = null
                error = e.message ?: e.javaClass.simpleName
            }
            if (profile.type == "cpanel") {
                quotaRows = try {
                    cpRows(CPanelClient(profile)
                        .call("Quota", "get_quota_info"))
                } catch (_: Exception) {
                    try {
                        cpRows(CPanelClient(profile).call(
                            "StatsBar", "get_stats",
                            mapOf("display" to
                                "diskusage|bandwidthusage|inodes")))
                    } catch (_: Exception) {
                        emptyList()
                    }
                }
            }
        }
    }
    LaunchedEffect(profile.id) { load() }

    creatingS3?.let { draft ->
        ProfileEditorScreen(store, draft, onDone = { creatingS3 = null })
        return
    }
    val module = openModule
    if (openFiles) {
        CPanelFileManagerScreen(store, profile, openBrowser) {
            openFiles = false
        }
        return
    }
    if (module != null) {
        PanelModuleScreen(module, config.call) { openModule = null }
        return
    }

    Scaffold(
        topBar = {
            TopAppBar(
                title = { Text(profile.name) },
                navigationIcon = {
                    IconButton(onClick = onBack) {
                        Icon(Icons.AutoMirrored.Outlined.ArrowBack, contentDescription = "Kembali")
                    }
                },
                actions = {
                    IconButton(onClick = { load() }) {
                        Icon(Icons.Outlined.Refresh, contentDescription = "Muat ulang")
                    }
                })
        }
    ) { padding ->
        PanelBackground {
            LazyColumn(
                modifier = Modifier.fillMaxSize().padding(padding),
                contentPadding = PaddingValues(16.dp),
                verticalArrangement = Arrangement.spacedBy(16.dp)
            ) {
                item {
                    GlassCard(modifier = Modifier.fillMaxWidth()) {
                        Row(verticalAlignment = Alignment.CenterVertically) {
                            MJRIconTile(
                                config.icon, config.color, size = 52
                            )
                            Spacer(Modifier.width(12.dp))
                            Column {
                                Text(
                                    if (profile.type == "cpanel" ||
                                        profile.type == "directadmin")
                                        config.mainDomain else config.title,
                                    fontWeight = FontWeight.Bold)
                                Text(profile.detail,
                                    fontFamily = FontFamily.Monospace,
                                    fontSize = 13.sp, color = Color.Gray,
                                    maxLines = 1,
                                    overflow = TextOverflow.Ellipsis)
                                status?.let {
                                    Text(it, fontSize = 12.sp,
                                        color = Color(0xFF2E7D32))
                                }
                                error?.let {
                                    Text(it, fontSize = 12.sp,
                                        color = Color(0xFFD32F2F))
                                }
                            }
                        }
                    }
                }
                if (profile.type == "cpanel") {
                    item {
                        GlassCard(modifier = Modifier.fillMaxWidth()) {
                            Row(
                                verticalAlignment =
                                    Alignment.CenterVertically,
                                horizontalArrangement =
                                    Arrangement.spacedBy(8.dp)
                            ) {
                                MJRPlainIcon(
                                    Icons.Outlined.Speed,
                                    MJRAccent.Teal
                                )
                                Text("Kuota Hosting",
                                    fontWeight = FontWeight.Bold)
                            }
                            Spacer(Modifier.height(8.dp))
                            if (quotaRows.isEmpty()) {
                                Text(
                                    "Kuota tidak terbaca dari API " +
                                        "hosting ini.",
                                    fontSize = 13.sp, color = Color.Gray)
                            } else {
                                for (row in quotaRows.take(6)) {
                                    Row(
                                        horizontalArrangement =
                                            Arrangement.spacedBy(10.dp),
                                        verticalAlignment =
                                            Alignment.CenterVertically
                                    ) {
                                        MJRPlainIcon(
                                            panelQuotaIcon(
                                                cpRowTitle(row)
                                            ),
                                            MJRAccent.Teal, size = 18
                                        )
                                        Column {
                                            Text(cpRowTitle(row),
                                                fontWeight =
                                                    FontWeight.SemiBold,
                                                fontSize = 14.sp)
                                            val sub = cpRowSubtitle(row)
                                            if (sub.isNotEmpty()) {
                                                Text(sub, fontSize = 12.sp,
                                                    color = Color.Gray)
                                            }
                                        }
                                    }
                                    Spacer(Modifier.height(6.dp))
                                }
                            }
                        }
                    }
                }
                if (profile.type == "cloudflare") {
                    item {
                        GlassCard(modifier = Modifier.fillMaxWidth()) {
                            Column(
                                verticalArrangement =
                                    Arrangement.spacedBy(8.dp)
                            ) {
                                Row(
                                    verticalAlignment =
                                        Alignment.CenterVertically,
                                    horizontalArrangement =
                                        Arrangement.spacedBy(8.dp)
                                ) {
                                    MJRPlainIcon(
                                        Icons.Outlined.Storage,
                                        MJRAccent.Amber
                                    )
                                    Text("Objek R2",
                                        fontWeight = FontWeight.Bold)
                                }
                                Text(
                                    "Objek R2 dibuka lewat profil S3 " +
                                        "(endpoint R2 + access key " +
                                        "R2). Menu yang izin tokennya " +
                                        "kurang menampilkan error " +
                                        "Cloudflare asli.",
                                    fontSize = 12.sp,
                                    color = Color.Gray)
                                Button(
                                    onClick = {
                                        r2Busy = true
                                        scope.launch {
                                            val account =
                                                CloudflareClient(profile)
                                                    .accountId()
                                            r2Busy = false
                                            r2Prompt = account ?: ""
                                        }
                                    },
                                    enabled = !r2Busy,
                                    modifier = Modifier.fillMaxWidth()
                                ) {
                                    Icon(
                                        Icons.Outlined.Storage,
                                        contentDescription = null,
                                        modifier = Modifier.size(18.dp)
                                    )
                                    Spacer(Modifier.width(8.dp))
                                    Text(
                                        if (r2Busy) {
                                            "Mengambil account ID…"
                                        } else {
                                            "Buka lewat profil S3"
                                        })
                                }
                            }
                        }
                    }
                }
                item {
                    val tiles = buildList {
                        if (profile.type == "cpanel") {
                            add(Triple("File Manager", Icons.Outlined.Folder,
                                MJRAccent.Orange) to null)
                        }
                        for (m in config.modules) {
                            add(Triple(m.title, m.icon, m.color) to m)
                        }
                    }
                    LazyVerticalGrid(
                        columns = GridCells.Fixed(3),
                        horizontalArrangement = Arrangement.spacedBy(12.dp),
                        verticalArrangement = Arrangement.spacedBy(12.dp),
                        modifier = Modifier.height(
                            ((tiles.size + 2) / 3 * 128).dp)
                    ) {
                        items(tiles) { (tile, mod) ->
                            GlassCard(
                                modifier = Modifier.clickable {
                                    if (mod == null) openFiles = true
                                    else openModule = mod
                                }
                            ) {
                                Column(
                                    horizontalAlignment =
                                        Alignment.CenterHorizontally,
                                    modifier = Modifier.fillMaxWidth()
                                ) {
                                    MJRIconTile(
                                        tile.second, tile.third,
                                        size = 46
                                    )
                                    Spacer(Modifier.height(8.dp))
                                    Text(tile.first, fontSize = 12.sp,
                                        fontWeight = FontWeight.Bold,
                                        maxLines = 2,
                                        overflow = TextOverflow.Ellipsis)
                                }
                            }
                        }
                    }
                }
            }
        }
    }
    r2Prompt?.let { accountId ->
        val endpoint = if (accountId.isNotBlank()) {
            "https://" + accountId + ".r2.cloudflarestorage.com"
        } else {
            ""
        }
        val s3Profiles = store.profiles.filter { it.type == "s3" }
            .sortedByDescending {
                endpoint.isNotBlank() &&
                    it.host.contains(accountId)
            }
        AlertDialog(
            onDismissRequest = { r2Prompt = null },
            title = { Text("Objek R2 lewat profil S3") },
            text = {
                Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    Text(
                        if (endpoint.isNotBlank()) {
                            "Endpoint R2: " + endpoint +
                                " (region auto). Pilih profil S3 " +
                                "tersimpan atau buat baru; Access " +
                                "Key ID + Secret R2 diisi sendiri " +
                                "di editor, tidak diminta di chat."
                        } else {
                            "Account ID tidak terbaca dari token " +
                                "ini. Buat profil S3 dan isi " +
                                "endpoint https://<account-id>" +
                                ".r2.cloudflarestorage.com + access " +
                                "key R2 sendiri di editor."
                        },
                        fontSize = 13.sp)
                    s3Profiles.forEach { target ->
                        OutlinedButton(
                            onClick = {
                                r2Prompt = null
                                openBrowser(target, null)
                            },
                            modifier = Modifier.fillMaxWidth()
                        ) {
                            MJRPlainIcon(
                                Icons.Outlined.Storage, MJRAccent.Amber
                            )
                            Spacer(Modifier.width(8.dp))
                            Text("Buka " + target.name + " (S3)")
                        }
                    }
                    OutlinedButton(
                        onClick = {
                            r2Prompt = null
                            creatingS3 = HostProfile(
                                name = "R2 Cloudflare",
                                type = "s3",
                                host = endpoint,
                                apiBase = "auto",
                                user = "",
                                path = "")
                        },
                        modifier = Modifier.fillMaxWidth()
                    ) {
                        Icon(
                            Icons.Outlined.Add,
                            contentDescription = null,
                            modifier = Modifier.size(18.dp)
                        )
                        Spacer(Modifier.width(8.dp))
                        Text("Buat profil S3 R2…")
                    }
                }
            },
            confirmButton = {},
            dismissButton = {
                TextButton(onClick = { r2Prompt = null }) {
                    Text("Batal")
                }
            }
        )
    }
}

@Composable
fun PanelModuleScreen(
    module: CPModule, call: PanelCall, onBack: () -> Unit
) {
    Scaffold(
        topBar = {
            TopAppBar(
                title = { Text(module.title) },
                navigationIcon = {
                    IconButton(onClick = onBack) {
                        Icon(Icons.AutoMirrored.Outlined.ArrowBack, contentDescription = "Kembali")
                    }
                })
        }
    ) { padding ->
        PanelBackground {
            LazyColumn(
                modifier = Modifier.fillMaxSize().padding(padding),
                contentPadding = PaddingValues(16.dp),
                verticalArrangement = Arrangement.spacedBy(16.dp)
            ) {
                items(module.sections) { section ->
                    PanelSectionCard(section, call)
                }
            }
        }
    }
}

@Composable
fun PanelSectionCard(section: CPSection, call: PanelCall) {
    val scope = rememberCoroutineScope()
    var rows by remember(section.title) {
        mutableStateOf<List<Map<String, Any?>>>(emptyList())
    }
    var error by remember(section.title) { mutableStateOf<String?>(null) }
    var loading by remember(section.title) { mutableStateOf(true) }
    var paramValue by remember(section.title) {
        mutableStateOf(section.paramField?.placeholder ?: "")
    }
    var activeAction by remember { mutableStateOf<CPAction?>(null) }
    var message by remember { mutableStateOf<String?>(null) }
    var detail by remember { mutableStateOf<String?>(null) }
    var menuFor by remember { mutableStateOf<Int?>(null) }

    fun load() {
        loading = true
        error = null
        scope.launch {
            val params = LinkedHashMap(section.listParams)
            section.paramField?.let { field ->
                params[field.key] = paramValue.ifEmpty { field.placeholder }
            }
            try {
                rows = cpRows(call(
                    section.listModule, section.listFunction, params))
            } catch (e: Exception) {
                rows = emptyList()
                error = e.message ?: e.javaClass.simpleName
            }
            loading = false
        }
    }
    LaunchedEffect(section.title) { load() }

    GlassCard(modifier = Modifier.fillMaxWidth()) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(8.dp),
                modifier = Modifier.weight(1f)
            ) {
                MJRPlainIcon(
                    panelSectionIcon(section.title), MJRAccent.Teal
                )
                Text(section.title, fontWeight = FontWeight.Bold)
            }
            if (loading) {
                CircularProgressIndicator(
                    modifier = Modifier.size(18.dp), strokeWidth = 2.dp)
            }
            IconButton(onClick = { load() }) {
                Icon(Icons.Outlined.Refresh, contentDescription = "Muat ulang")
            }
        }
        section.paramField?.let { field ->
            Row(verticalAlignment = Alignment.CenterVertically) {
                OutlinedTextField(
                    value = paramValue, onValueChange = { paramValue = it },
                    label = { Text(field.label) },
                    leadingIcon = {
                        MJRPlainIcon(
                            panelSectionIcon(field.label),
                            MJRAccent.Teal
                        )
                    },
                    singleLine = true,
                    modifier = Modifier.weight(1f))
                Spacer(Modifier.width(8.dp))
                Button(onClick = { load() }) {
                    Icon(
                        Icons.Outlined.Refresh,
                        contentDescription = null,
                        modifier = Modifier.size(16.dp)
                    )
                    Spacer(Modifier.width(6.dp))
                    Text("Muat")
                }
            }
            Spacer(Modifier.height(8.dp))
        }
        error?.let {
            Text("Tidak tersedia di hosting ini: " + it,
                fontSize = 12.sp, color = Color(0xFFEF6C00))
        }
        if (error == null && rows.isEmpty() && !loading) {
            Row(
                horizontalArrangement = Arrangement.spacedBy(8.dp),
                verticalAlignment = Alignment.CenterVertically
            ) {
                MJRPlainIcon(
                    panelSectionIcon(section.title), MJRAccent.Gray,
                    size = 18
                )
                Text("Kosong.", fontSize = 13.sp, color = Color.Gray)
            }
        }
        rows.forEachIndexed { index, row ->
            Row(
                verticalAlignment = Alignment.Top,
                modifier = Modifier.fillMaxWidth().padding(vertical = 4.dp)
            ) {
                MJRPlainIcon(
                    panelSectionIcon(section.title), MJRAccent.Teal,
                    size = 18
                )
                Spacer(Modifier.width(10.dp))
                Column(modifier = Modifier.weight(1f)) {
                    Text(cpRowTitle(row), fontWeight = FontWeight.SemiBold,
                        fontSize = 14.sp, maxLines = 1,
                        overflow = TextOverflow.Ellipsis)
                    val sub = cpRowSubtitle(row)
                    if (sub.isNotEmpty()) {
                        Text(sub, fontSize = 12.sp, color = Color.Gray,
                            maxLines = 3, overflow = TextOverflow.Ellipsis)
                    }
                }
                Box {
                    IconButton(onClick = { menuFor = index }) {
                        Icon(Icons.Outlined.MoreVert,
                            contentDescription = "Menu baris")
                    }
                    DropdownMenu(
                        expanded = menuFor == index,
                        onDismissRequest = { menuFor = null }
                    ) {
                        DropdownMenuItem(
leadingIcon = { MJRPlainIcon(Icons.Outlined.Info, MJRAccent.Blue) },
                            text = { Text("Lihat Detail") },
                            onClick = {
                                menuFor = null
                                detail = cpPretty(row)
                            })
                        for (action in section.rowActions) {
                            DropdownMenuItem(
                                leadingIcon = {
                                    MJRPlainIcon(
                                        panelActionIcon(action.title)
                                            .first,
                                        panelActionIcon(action.title)
                                            .second
                                    )
                                },
                                text = {
                                    Text(action.title,
                                        color = if (action.destructive)
                                            Color(0xFFD32F2F)
                                        else Color.Unspecified)
                                },
                                onClick = {
                                    menuFor = null
                                    scope.launch {
                                        val params =
                                            LinkedHashMap<String, String>()
                                        for ((param, source) in
                                            action.paramMap) {
                                            if (source.startsWith("=")) {
                                                params[param] =
                                                    source.drop(1)
                                            } else {
                                                cpString(row[source])?.let {
                                                    params[param] = it
                                                }
                                            }
                                        }
                                        try {
                                            call(action.module,
                                                action.function, params)
                                            message = action.title +
                                                ": berhasil."
                                            load()
                                        } catch (e: Exception) {
                                            message = action.title +
                                                " gagal: " +
                                                (e.message
                                                    ?: e.javaClass.simpleName)
                                        }
                                    }
                                })
                        }
                    }
                }
            }
            HorizontalDivider(color = Color.White.copy(alpha = 0.5f))
        }
        if (section.actions.isNotEmpty()) {
            Spacer(Modifier.height(8.dp))
            Row(
                horizontalArrangement = Arrangement.spacedBy(8.dp),
                modifier = Modifier.horizontalScroll(rememberScrollState())
            ) {
                for (action in section.actions) {
                    OutlinedButton(onClick = { activeAction = action }) {
                        MJRPlainIcon(
                            panelActionIcon(action.title).first,
                            panelActionIcon(action.title).second,
                            size = 16
                        )
                        Spacer(Modifier.width(6.dp))
                        Text(action.title, fontSize = 12.sp)
                    }
                }
            }
        }
        message?.let {
            Spacer(Modifier.height(6.dp))
            Text(it, fontSize = 12.sp, color = Color(0xFF2E7D32))
        }
    }

    activeAction?.let { action ->
        PanelActionDialog(action, call,
            onDismiss = { activeAction = null },
            onDone = { result ->
                message = result
                activeAction = null
                load()
            })
    }
    detail?.let { text ->
        AlertDialog(
            onDismissRequest = { detail = null },
            title = { Text("Detail") },
            text = {
                Text(text, fontFamily = FontFamily.Monospace,
                    fontSize = 11.sp,
                    modifier = Modifier.verticalScroll(
                        rememberScrollState()))
            },
            confirmButton = {
                TextButton(onClick = { detail = null }) { Text("Tutup") }
            })
    }
}

@Composable
fun PanelActionDialog(
    action: CPAction, call: PanelCall,
    onDismiss: () -> Unit, onDone: (String) -> Unit
) {
    val scope = rememberCoroutineScope()
    val values = remember(action.title) {
        mutableStateMapOf<String, String>().apply {
            for (field in action.fields) put(field.key, field.placeholder)
        }
    }
    var busy by remember { mutableStateOf(false) }
    var error by remember { mutableStateOf<String?>(null) }
    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text(action.title) },
        text = {
            Column(
                verticalArrangement = Arrangement.spacedBy(10.dp),
                modifier = Modifier.dismissKeyboardOnTap()
                    .verticalScroll(rememberScrollState())
            ) {
                if (action.fields.isEmpty()) {
                    Text("Jalankan " + action.module + "::" +
                        action.function + " di hosting ini?")
                }
                for (field in action.fields) {
                    OutlinedTextField(
                        value = values[field.key] ?: "",
                        onValueChange = { values[field.key] = it },
                        label = { Text(field.label) },
                        leadingIcon = {
                            MJRPlainIcon(
                                if (field.secure) {
                                    Icons.Outlined.VpnKey
                                } else {
                                    panelSectionIcon(field.label)
                                },
                                MJRAccent.Teal
                            )
                        },
                        singleLine = field.key != "_json",
                        visualTransformation = if (field.secure)
                            PasswordVisualTransformation()
                        else VisualTransformation.None,
                        modifier = Modifier.fillMaxWidth())
                }
                error?.let {
                    Text(it, fontSize = 12.sp, color = Color(0xFFD32F2F))
                }
                if (busy) LinearProgressIndicator(
                    modifier = Modifier.fillMaxWidth())
            }
        },
        confirmButton = {
            TextButton(
                enabled = !busy,
                onClick = {
                    busy = true
                    error = null
                    scope.launch {
                        val params = LinkedHashMap(action.fixed)
                        for (field in action.fields) {
                            val value = (values[field.key] ?: "").trim()
                            if (value.isNotEmpty()) params[field.key] = value
                        }
                        try {
                            val data = call(action.module,
                                action.function, params)
                            val detail = cpPretty(data)
                            onDone(action.title + ": berhasil." +
                                if (detail == "{}" || detail == "[]") ""
                                else " " + detail.take(300))
                        } catch (e: Exception) {
                            error = e.message ?: e.javaClass.simpleName
                        }
                        busy = false
                    }
                }
            ) {
                Icon(
                    Icons.Outlined.PlayCircle,
                    contentDescription = null,
                    modifier = Modifier.size(16.dp)
                )
                Spacer(Modifier.width(6.dp))
                Text(if (busy) "Menjalankan…" else "Jalankan")
            }
        },
        dismissButton = {
            TextButton(onClick = onDismiss) { Text("Batal") }
        })
}

// MARK: File Manager cPanel + browser generik FTP/WebDAV/S3

data class PanelEntry(
    val name: String, val isDir: Boolean, val size: Long = 0,
    val isSymlink: Boolean = false
)

class RemoteBackend(
    val list: suspend (String) -> List<PanelEntry>,
    val download: suspend (String) -> ByteArray,
    val upload: suspend (String, ByteArray) -> Unit,
    val delete: suspend (String, Boolean) -> Unit,
    val mkdir: suspend (String) -> Unit,
    val rename: suspend (String, String) -> Unit
)

fun joinPanelPath(base: String, name: String): String =
    if (base.isEmpty() || base == "/") name
    else if (base.endsWith("/")) base + name else base + "/" + name

fun parentPanelPath(path: String): String {
    val clean = path.trimEnd('/')
    val idx = clean.lastIndexOf('/')
    return if (idx <= 0) "" else clean.substring(0, idx)
}

private val panelBinaryExtensions = setOf(
    "zip", "tar", "gz", "tgz", "bz2", "xz", "7z", "rar", "iso",
    "img", "dmg", "exe", "dll", "so", "dylib", "apk", "ipa", "pdf",
    "jpg", "jpeg", "png", "gif", "webp", "heic", "mp4", "mov",
    "mkv", "avi", "mp3", "wav", "flac", "ogg", "bin", "dat", "db",
    "sqlite", "sqlite3", "keystore", "p12", "der", "docx", "xlsx",
    "pptx", "odt", "epub", "mobi", "woff", "woff2", "ttf", "otf"
)

/** File biner atau besar: jangan lewat get_file_content cPanel
 *  (teks, merusak biner); arahkan ke FTP/SFTP. */
fun panelIsBinaryOrLarge(name: String, size: Long): Boolean {
    val ext = name.substringAfterLast('.', "").lowercase()
    return ext in panelBinaryExtensions || size > 2L * 1024 * 1024
}

fun panelHostMatches(profileHost: String, targetHost: String): Boolean {
    val a = panelCleanHost(profileHost).lowercase()
    val b = panelCleanHost(targetHost).lowercase()
    if (a.isEmpty() || b.isEmpty()) return false
    return a == b || a.endsWith("." + b) || b.endsWith("." + a)
}

/** Petakan folder cPanel (relatif home, mis. public_html/sub) ke
 *  path awal profile FTP/SFTP tujuan. */
fun panelMappedPath(target: HostProfile, cpanelDir: String): String {
    val dir = cpanelDir.trim('/')
    if (target.type == "ftp") return dir
    val base = target.path.trim().trimEnd('/')
    return when {
        base.isEmpty() || base == "/" -> "/" + dir
        base.endsWith("/" + dir) || base == dir -> base
        else -> base + "/" + dir
    }
}

@Composable
fun PanelFileBrowser(
    title: String,
    backend: RemoteBackend,
    startPath: String,
    onBack: () -> Unit,
    extraActions: (@Composable (PanelEntry, String, () -> Unit) -> Unit)? = null,
    onCertTofu: ((FtpCertTofuException) -> Unit)? = null,
    // Guard biner/besar cPanel: return true = aksi ditangani di
    // luar (dialog jalur FTP/SFTP), jangan download/edit/upload
    // lewat jalur teks panel.
    fileGuard: ((PanelEntry, String) -> Boolean)? = null,
    uploadGuard: ((String, Long, String) -> Boolean)? = null
) {
    val scope = rememberCoroutineScope()
    val context = LocalContext.current
    var path by remember { mutableStateOf(startPath) }
    var entries by remember { mutableStateOf<List<PanelEntry>>(emptyList()) }
    var loading by remember { mutableStateOf(true) }
    var error by remember { mutableStateOf<String?>(null) }
    var message by remember { mutableStateOf<String?>(null) }
    var promptKind by remember { mutableStateOf<String?>(null) }
    var promptText by remember { mutableStateOf("") }
    var editing by remember { mutableStateOf<PanelEntry?>(null) }
    var editText by remember { mutableStateOf("") }
    var menuFor by remember { mutableStateOf<String?>(null) }
    // Generasi load: hasil load lama tidak boleh menimpa daftar baru
    // (mis. arsip hasil Kompres ZIP cPanel hilang sampai dibuka ulang).
    var loadGeneration by remember { mutableIntStateOf(0) }

    fun load() {
        val generation = ++loadGeneration
        val targetPath = path
        loading = true
        error = null
        scope.launch {
            try {
                val listed = backend.list(targetPath).sortedWith(
                    compareByDescending<PanelEntry> { it.isDir }
                        .thenBy { it.name.lowercase() })
                if (generation == loadGeneration && targetPath == path) {
                    entries = listed
                }
            } catch (e: FtpCertTofuException) {
                if (generation == loadGeneration && targetPath == path) {
                    entries = emptyList()
                    error = e.message
                    onCertTofu?.invoke(e)
                }
            } catch (e: Exception) {
                if (generation == loadGeneration && targetPath == path) {
                    entries = emptyList()
                    error = e.message ?: e.javaClass.simpleName
                }
            }
            if (generation == loadGeneration) loading = false
        }
    }
    LaunchedEffect(path) { load() }

    val uploadLauncher = rememberLauncherForActivityResult(
        ActivityResultContracts.OpenMultipleDocuments()
    ) { uris: List<Uri> ->
        if (uris.isEmpty()) return@rememberLauncherForActivityResult
        scope.launch {
            for (uri in uris) {
                try {
                    val name = panelDisplayName(context, uri)
                    val bytes = withContext(Dispatchers.IO) {
                        context.contentResolver.openInputStream(uri)
                            ?.readBytes() ?: ByteArray(0)
                    }
                    if (uploadGuard?.invoke(
                            name, bytes.size.toLong(), path) == true
                    ) {
                        continue
                    }
                    backend.upload(joinPanelPath(path, name), bytes)
                    message = name + " terupload."
                } catch (e: Exception) {
                    message = "Upload gagal: " +
                        (e.message ?: e.javaClass.simpleName)
                }
            }
            load()
        }
    }

    Scaffold(
        topBar = {
            TopAppBar(
                title = { Text(title) },
                navigationIcon = {
                    IconButton(onClick = onBack) {
                        Icon(Icons.AutoMirrored.Outlined.ArrowBack, contentDescription = "Kembali")
                    }
                },
                actions = {
                    IconButton(onClick = {
                        uploadLauncher.launch(arrayOf("*/*"))
                    }) {
                        Icon(Icons.Outlined.Upload, contentDescription = "Upload")
                    }
                    var menuOpen by remember { mutableStateOf(false) }
                    Box {
                        IconButton(onClick = { menuOpen = true }) {
                            Icon(Icons.Outlined.MoreVert,
                                contentDescription = "Menu")
                        }
                        DropdownMenu(expanded = menuOpen,
                            onDismissRequest = { menuOpen = false }) {
                            DropdownMenuItem(
leadingIcon = { MJRPlainIcon(Icons.Outlined.CreateNewFolder, MJRAccent.Orange) },
                                text = { Text("Folder Baru") },
                                onClick = {
                                    menuOpen = false
                                    promptText = ""
                                    promptKind = "folder"
                                })
                            DropdownMenuItem(
leadingIcon = { MJRPlainIcon(Icons.Outlined.NoteAdd, MJRAccent.Blue) },
                                text = { Text("File Baru") },
                                onClick = {
                                    menuOpen = false
                                    promptText = ""
                                    promptKind = "file"
                                })
                            DropdownMenuItem(
leadingIcon = { MJRPlainIcon(Icons.Outlined.Refresh, MJRAccent.Gray) },
                                text = { Text("Muat Ulang") },
                                onClick = { menuOpen = false; load() })
                        }
                    }
                })
        }
    ) { padding ->
        PanelBackground {
            Column(
                modifier = Modifier.fillMaxSize().padding(padding)
                    .padding(16.dp),
                verticalArrangement = Arrangement.spacedBy(12.dp)
            ) {
                GlassCard(modifier = Modifier.fillMaxWidth()) {
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        IconButton(
                            onClick = { path = parentPanelPath(path) },
                            enabled = path.isNotEmpty()
                        ) {
                            Icon(Icons.Outlined.KeyboardArrowUp,
                                contentDescription = "Naik")
                        }
                        MJRPlainIcon(
                            Icons.Outlined.Folder, MJRAccent.Orange
                        )
                        Spacer(Modifier.width(8.dp))
                        Text(path.ifEmpty { "/" },
                            fontFamily = FontFamily.Monospace,
                            fontSize = 13.sp, maxLines = 1,
                            overflow = TextOverflow.Ellipsis,
                            modifier = Modifier.weight(1f))
                        IconButton(onClick = { load() }) {
                            Icon(Icons.Outlined.Refresh,
                                contentDescription = "Muat ulang")
                        }
                    }
                }
                when {
                    loading -> Box(
                        modifier = Modifier.fillMaxWidth().weight(1f),
                        contentAlignment = Alignment.Center
                    ) { CircularProgressIndicator() }
                    error != null -> GlassCard(
                        modifier = Modifier.fillMaxWidth()
                    ) {
                        Text("Tidak bisa membuka folder",
                            fontWeight = FontWeight.Bold)
                        Text(error ?: "", fontSize = 13.sp,
                            color = Color(0xFFD32F2F))
                    }
                    else -> LazyColumn(
                        modifier = Modifier.weight(1f),
                        verticalArrangement = Arrangement.spacedBy(8.dp)
                    ) {
                        items(entries, key = { it.name }) { entry ->
                            GlassCard(
                                modifier = Modifier.fillMaxWidth()
                                    .clickable {
                                        if (entry.isDir) {
                                            path = joinPanelPath(
                                                path, entry.name)
                                        } else if (fileGuard?.invoke(
                                                entry, path) == true
                                        ) {
                                            // Dialog jalur FTP/SFTP
                                            // menangani file ini.
                                        } else {
                                            scope.launch {
                                                try {
                                                    val bytes =
                                                        backend.download(
                                                            joinPanelPath(
                                                                path,
                                                                entry.name))
                                                    val text = String(
                                                        bytes,
                                                        Charsets.UTF_8)
                                                    editText = text
                                                    editing = entry
                                                } catch (e: Exception) {
                                                    message =
                                                        "Gagal membaca: " +
                                                            (e.message
                                                                ?: e.javaClass
                                                                    .simpleName)
                                                }
                                            }
                                        }
                                    }
                            ) {
                                Row(
                                    verticalAlignment =
                                        Alignment.CenterVertically
                                ) {
                                    MJRFileIcon(
                                        name = entry.name,
                                        isDir = entry.isDir,
                                        isSymlink = entry.isSymlink,
                                        size = 38
                                    )
                                    Spacer(Modifier.width(12.dp))
                                    Column(modifier = Modifier.weight(1f)) {
                                        Text(entry.name,
                                            fontWeight = FontWeight.SemiBold,
                                            maxLines = 1,
                                            overflow =
                                                TextOverflow.Ellipsis)
                                        if (!entry.isDir) {
                                            Text(
                                                panelFormatSize(entry.size),
                                                fontSize = 12.sp,
                                                color = Color.Gray)
                                        }
                                    }
                                    Box {
                                        IconButton(onClick = {
                                            menuFor = entry.name
                                        }) {
                                            Icon(Icons.Outlined.MoreVert,
                                                contentDescription = "Menu file")
                                        }
                                        DropdownMenu(
                                            expanded = menuFor == entry.name,
                                            onDismissRequest = {
                                                menuFor = null
                                            }
                                        ) {
                                            if (!entry.isDir) {
                                                DropdownMenuItem(
leadingIcon = { MJRPlainIcon(Icons.Outlined.Download, MJRAccent.Blue) },
                                                    text = { Text("Download ke HP") },
                                                    onClick = {
                                                        menuFor = null
                                                        if (fileGuard?.invoke(
                                                                entry, path)
                                                            == true
                                                        ) {
                                                            return@DropdownMenuItem
                                                        }
                                                        scope.launch {
                                                            try {
                                                                val bytes =
                                                                    backend.download(
                                                                        joinPanelPath(
                                                                            path,
                                                                            entry.name))
                                                                val dir = File(
                                                                    context.filesDir,
                                                                    "downloads")
                                                                dir.mkdirs()
                                                                File(dir,
                                                                    entry.name)
                                                                    .writeBytes(
                                                                        bytes)
                                                                message =
                                                                    entry.name +
                                                                        " terdownload ke Local."
                                                            } catch (e: Exception) {
                                                                message =
                                                                    "Download gagal: " +
                                                                        (e.message
                                                                            ?: e.javaClass.simpleName)
                                                            }
                                                        }
                                                    })
                                            }
                                            DropdownMenuItem(
leadingIcon = { MJRPlainIcon(Icons.Outlined.Edit, MJRAccent.Blue) },
                                                text = { Text("Ganti Nama") },
                                                onClick = {
                                                    menuFor = null
                                                    promptText = entry.name
                                                    promptKind =
                                                        "rename:" + entry.name
                                                })
                                            extraActions?.invoke(
                                                entry, path) { load() }
                                            DropdownMenuItem(
leadingIcon = { MJRPlainIcon(Icons.Outlined.Delete, MJRAccent.Red) },
                                                text = {
                                                    Text("Hapus",
                                                        color = Color(
                                                            0xFFD32F2F))
                                                },
                                                onClick = {
                                                    menuFor = null
                                                    scope.launch {
                                                        try {
                                                            backend.delete(
                                                                joinPanelPath(
                                                                    path,
                                                                    entry.name),
                                                                entry.isDir)
                                                            message =
                                                                entry.name +
                                                                    " dihapus."
                                                            load()
                                                        } catch (e: Exception) {
                                                            message =
                                                                "Hapus gagal: " +
                                                                    (e.message
                                                                        ?: e.javaClass.simpleName)
                                                        }
                                                    }
                                                })
                                        }
                                    }
                                }
                            }
                        }
                        if (entries.isEmpty()) {
                            item {
                                MJREmptyState(
                                    title = "Folder kosong",
                                    icon = Icons.Outlined.FolderOpen,
                                    accent = MJRAccent.Orange,
                                    message = "Upload file atau "
                                        + "buat folder baru dari "
                                        + "menu di kanan atas."
                                )
                            }
                        }
                    }
                }
                GlassCard(modifier = Modifier.fillMaxWidth()) {
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Text(entries.size.toString() + " item",
                            fontSize = 12.sp, color = Color.Gray,
                            modifier = Modifier.weight(1f))
                        TextButton(onClick = {
                            uploadLauncher.launch(arrayOf("*/*"))
                        }) {
                            Icon(
                                Icons.Outlined.Upload,
                                contentDescription = null,
                                modifier = Modifier.size(16.dp)
                            )
                            Spacer(Modifier.width(6.dp))
                            Text("Upload")
                        }
                    }
                }
                message?.let {
                    Text(it, fontSize = 12.sp, color = Color.Gray,
                        maxLines = 3, overflow = TextOverflow.Ellipsis)
                }
            }
        }
    }

    promptKind?.let { kind ->
        AlertDialog(
            onDismissRequest = { promptKind = null },
            title = {
                Text(when {
                    kind == "folder" -> "Folder Baru"
                    kind == "file" -> "File Baru"
                    else -> "Ganti Nama"
                })
            },
            text = {
                OutlinedTextField(
                    value = promptText, onValueChange = { promptText = it },
                    label = { Text("Nama") }, leadingIcon = { MJRPlainIcon(Icons.Outlined.Label, MJRAccent.Blue) }, singleLine = true,
                    modifier = Modifier.fillMaxWidth())
            },
            confirmButton = {
                TextButton(onClick = {
                    val name = promptText.trim()
                    promptKind = null
                    if (name.isEmpty()) return@TextButton
                    scope.launch {
                        try {
                            when {
                                kind == "folder" -> backend.mkdir(
                                    joinPanelPath(path, name))
                                kind == "file" -> backend.upload(
                                    joinPanelPath(path, name), ByteArray(0))
                                kind.startsWith("rename:") ->
                                    backend.rename(
                                        joinPanelPath(path,
                                            kind.removePrefix("rename:")),
                                        joinPanelPath(path, name))
                            }
                            load()
                        } catch (e: Exception) {
                            message = "Gagal: " +
                                (e.message ?: e.javaClass.simpleName)
                        }
                    }
                }) { Text("OK") }
            },
            dismissButton = {
                TextButton(onClick = { promptKind = null }) {
                    Text("Batal")
                }
            })
    }

    editing?.let { entry ->
        AlertDialog(
            onDismissRequest = { editing = null },
            title = { Text(entry.name) },
            text = {
                OutlinedTextField(
                    value = editText, onValueChange = { editText = it },
                    modifier = Modifier.fillMaxWidth().height(360.dp),
                    textStyle = androidx.compose.ui.text.TextStyle(
                        fontFamily = FontFamily.Monospace, fontSize = 12.sp))
            },
            confirmButton = {
                TextButton(onClick = {
                    scope.launch {
                        try {
                            backend.upload(
                                joinPanelPath(path, entry.name),
                                editText.toByteArray(Charsets.UTF_8))
                            message = entry.name + " tersimpan."
                            editing = null
                            load()
                        } catch (e: Exception) {
                            message = "Simpan gagal: " +
                                (e.message ?: e.javaClass.simpleName)
                        }
                    }
                }) { Text("Simpan") }
            },
            dismissButton = {
                TextButton(onClick = { editing = null }) { Text("Tutup") }
            })
    }
}

fun panelDisplayName(context: android.content.Context, uri: Uri): String {
    var name: String? = null
    try {
        context.contentResolver.query(
            uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null
        )?.use { cursor ->
            if (cursor.moveToFirst()) name = cursor.getString(0)
        }
    } catch (_: Exception) {
    }
    return name ?: uri.lastPathSegment?.substringAfterLast('/')
        ?: "upload.bin"
}

fun panelFormatSize(bytes: Long): String {
    if (bytes < 1024) return bytes.toString() + " B"
    val units = listOf("KB", "MB", "GB", "TB")
    var value = bytes.toDouble()
    var unit = "B"
    for (u in units) {
        value /= 1024
        unit = u
        if (value < 1024) break
    }
    return String.format(Locale.US, "%.1f %s", value, unit)
}

@Composable
fun CPanelFileManagerScreen(
    store: AppStore,
    profile: HostProfile,
    openBrowser: (HostProfile, String?) -> Unit,
    onBack: () -> Unit
) {
    var binaryPrompt by remember {
        mutableStateOf<Pair<String, String>?>(null)
    }
    var creatingFtp by remember {
        mutableStateOf<HostProfile?>(null)
    }
    val matchingProfiles = store.profiles.filter {
        (it.type == "ftp" || it.isSSH) &&
            panelHostMatches(it.host, profile.host)
    }
    creatingFtp?.let { draft ->
        ProfileEditorScreen(store, draft, onDone = { creatingFtp = null })
        return
    }
    val client = remember(profile.id) { CPanelClient(profile) }
    val scope = rememberCoroutineScope()
    var message by remember { mutableStateOf<String?>(null) }
    val backend = remember(profile.id) {
        RemoteBackend(
            list = { dir ->
                val data = client.call(
                    "Fileman", "list_files",
                    mapOf("dir" to dir, "show_hidden" to "1"))
                cpRows(data).mapNotNull { row ->
                    val name = cpString(row["file"]) ?: return@mapNotNull null
                    if (name == "." || name == "..") return@mapNotNull null
                    PanelEntry(
                        name, cpString(row["type"]) == "dir",
                        cpString(row["size"])?.toLongOrNull() ?: 0)
                }
            },
            download = { path ->
                val dir = path.substringBeforeLast("/", "public_html")
                val file = path.substringAfterLast("/")
                val data = client.call(
                    "Fileman", "get_file_content",
                    mapOf("dir" to dir, "file" to file))
                val content = if (data is Map<*, *>) {
                    cpString(data["content"]) ?: ""
                } else cpString(data) ?: ""
                content.toByteArray(Charsets.UTF_8)
            },
            upload = { path, bytes ->
                val dir = path.substringBeforeLast("/", "public_html")
                val file = path.substringAfterLast("/")
                client.upload(dir, file, bytes)
            },
            delete = { path, _ -> client.fileOp("unlink", path) },
            mkdir = { path ->
                client.call("Fileman", "mkdir", mapOf(
                    "path" to path.substringBeforeLast("/", "public_html"),
                    "name" to path.substringAfterLast("/")))
                Unit
            },
            rename = { from, to -> client.fileOp("rename", from, to) }
        )
    }
    Box {
        PanelFileBrowser(
            title = "File Manager", backend = backend,
            startPath = "public_html", onBack = onBack,
            fileGuard = { entry, dir ->
                if (panelIsBinaryOrLarge(entry.name, entry.size)) {
                    binaryPrompt = entry.name to dir
                    true
                } else {
                    false
                }
            },
            uploadGuard = { name, size, dir ->
                if (panelIsBinaryOrLarge(name, size) ||
                    size > 5L * 1024 * 1024
                ) {
                    binaryPrompt = name to dir
                    true
                } else {
                    false
                }
            },
            extraActions = { entry, dir, reload ->
                DropdownMenuItem(
leadingIcon = { MJRPlainIcon(Icons.Outlined.Archive, MJRAccent.Brown) },
                    text = { Text("Kompres ZIP") },
                    onClick = {
                        scope.launch {
                            try {
                                client.fileOp("compress",
                                    joinPanelPath(dir, entry.name),
                                    joinPanelPath(dir, entry.name + ".zip"))
                                message = entry.name + ".zip dibuat."
                                reload()
                            } catch (e: Exception) {
                                message = "Kompres gagal: " +
                                    (e.message ?: e.javaClass.simpleName)
                            }
                        }
                    })
                if (entry.name.endsWith(".zip") ||
                    entry.name.endsWith(".tar.gz") ||
                    entry.name.endsWith(".tgz")) {
                    DropdownMenuItem(
leadingIcon = { MJRPlainIcon(Icons.Outlined.Unarchive, MJRAccent.Brown) },
                        text = { Text("Ekstrak di Sini") },
                        onClick = {
                            scope.launch {
                                try {
                                    client.fileOp("extract",
                                        joinPanelPath(dir, entry.name), dir)
                                    message = entry.name + " diekstrak."
                                    reload()
                                } catch (e: Exception) {
                                    message = "Ekstrak gagal: " +
                                        (e.message
                                            ?: e.javaClass.simpleName)
                                }
                            }
                        })
                }
                DropdownMenuItem(
leadingIcon = { MJRPlainIcon(Icons.Outlined.Lock, MJRAccent.Amber) },
                    text = { Text("Permission 644") },
                    onClick = {
                        scope.launch {
                            try {
                                client.fileOp("chmod",
                                    joinPanelPath(dir, entry.name),
                                    extra = mapOf("metadata" to "644"))
                                message = "Permission " + entry.name + " = 644."
                                reload()
                            } catch (e: Exception) {
                                message = "Permission gagal: " +
                                    (e.message ?: e.javaClass.simpleName)
                            }
                        }
                    })
                DropdownMenuItem(
leadingIcon = { MJRPlainIcon(Icons.Outlined.Lock, MJRAccent.Amber) },
                    text = { Text("Permission 755") },
                    onClick = {
                        scope.launch {
                            try {
                                client.fileOp("chmod",
                                    joinPanelPath(dir, entry.name),
                                    extra = mapOf("metadata" to "755"))
                                message = "Permission " + entry.name + " = 755."
                                reload()
                            } catch (e: Exception) {
                                message = "Permission gagal: " +
                                    (e.message ?: e.javaClass.simpleName)
                            }
                        }
                    })
            })
        message?.let {
            Text(it, fontSize = 12.sp, color = Color.Gray,
                modifier = Modifier.align(Alignment.BottomCenter)
                    .padding(16.dp))
        }
    }
    binaryPrompt?.let { (fileName, dir) ->
        AlertDialog(
            onDismissRequest = { binaryPrompt = null },
            title = { Text("File biner / besar") },
            text = {
                Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    Text(
                        fileName + " tidak diunduh/diunggah lewat " +
                            "get_file_content cPanel karena jalur " +
                            "itu teks dan merusak file biner. " +
                            "Pakai FTP/SFTP ke folder " + dir + ":")
                    if (matchingProfiles.isEmpty()) {
                        Text(
                            "Belum ada profile FTP/SFTP dengan host " +
                                "cocok (" + profile.host + "). Buat " +
                                "profile FTP terisi host cPanel ini; " +
                                "password FTP diisi sendiri di " +
                                "editor.",
                            fontSize = 13.sp)
                    }
                    matchingProfiles.forEach { target ->
                        OutlinedButton(
                            onClick = {
                                binaryPrompt = null
                                openBrowser(
                                    target,
                                    panelMappedPath(target, dir))
                            },
                            modifier = Modifier.fillMaxWidth()
                        ) {
                            MJRPlainIcon(
                                mjrProfileIconSpec(target.type).first,
                                mjrProfileIconSpec(target.type).second
                            )
                            Spacer(Modifier.width(8.dp))
                            Text(
                                "Buka " + target.name + " (" +
                                    if (target.type == "ftp") {
                                        target.ftpModeLabel
                                    } else {
                                        "SFTP"
                                    } + ") di " + dir)
                        }
                    }
                    OutlinedButton(
                        onClick = {
                            binaryPrompt = null
                            creatingFtp = HostProfile(
                                name = "FTP " + profile.host,
                                type = "ftp",
                                host = panelCleanHost(profile.host),
                                port = 21,
                                user = profile.user,
                                path = dir,
                                ftpMode = "explicit",
                                ftpProt = "P")
                        },
                        modifier = Modifier.fillMaxWidth()
                    ) {
                        MJRPlainIcon(
                                Icons.Outlined.SwapVert,
                                MJRAccent.Indigo
                            )
                            Spacer(Modifier.width(8.dp))
                            Text("Buat profile FTP (FTPS eksplisit)…")
                    }
                }
            },
            confirmButton = {},
            dismissButton = {
                TextButton(onClick = { binaryPrompt = null }) {
                    Text("Batal")
                }
            }
        )
    }
}

@Composable
fun RemoteBrowserScreen(
    store: AppStore,
    profile: HostProfile,
    onBack: () -> Unit,
    initialPath: String? = null
) {
    var current by remember(profile.id) { mutableStateOf(profile) }
    var tofuPrompt by remember {
        mutableStateOf<FtpCertTofuException?>(null)
    }
    val backend = remember(current) { panelBackend(current) }
    val title = when (current.type) {
        "ftp" -> current.ftpModeLabel
        "webdav" -> "WebDAV"
        "s3" -> "S3"
        else -> current.name
    }
    val start = initialPath ?: if (current.type == "s3") {
        current.path.trim('/')
    } else if (current.path == "/") "" else current.path
    PanelFileBrowser(
        title = title + " · " + current.name, backend = backend,
        startPath = start, onBack = onBack,
        onCertTofu = { tofuPrompt = it })
    tofuPrompt?.let { prompt ->
        AlertDialog(
            onDismissRequest = { tofuPrompt = null },
            title = {
                Text(
                    if (prompt.pinMismatch) {
                        "Sertifikat FTPS berubah"
                    } else {
                        "Sertifikat FTPS tidak terpercaya"
                    })
            },
            text = {
                Text(
                    prompt.reason + "\n\nSubjek: " + prompt.subject +
                        "\nSHA-256:\n" + prompt.fingerprint +
                        "\n\nPercaya sertifikat ini dan simpan " +
                        "pin-nya di profile " + current.name + "?")
            },
            confirmButton = {
                TextButton(onClick = {
                    val updated = current.copy(
                        ftpCertPin = prompt.fingerprint)
                    store.upsertProfile(updated)
                    current = updated
                    tofuPrompt = null
                }) { Text("Percaya & simpan pin") }
            },
            dismissButton = {
                TextButton(onClick = { tofuPrompt = null }) {
                    Text("Batal")
                }
            }
        )
    }
}

fun panelBackend(profile: HostProfile): RemoteBackend = when (profile.type) {
    "webdav" -> webdavBackend(profile)
    "s3" -> s3Backend(profile)
    else -> ftpBackend(profile)
}

suspend fun panelTestConnection(profile: HostProfile): String =
    when (profile.type) {
        "cpanel" -> CPanelClient(profile).testConnection()
        "directadmin" -> DirectAdminClient(profile).testConnection()
        "plesk" -> PleskClient(profile).testConnection()
        "cloudflare" -> CloudflareClient(profile).testConnection()
        "ftp" -> withContext(Dispatchers.IO) {
            val ftp = FTPConnection(profile)
            try {
                ftp.connect()
                val start = if (profile.path == "/") "" else profile.path
                val entries = ftp.list(start)
                "Terhubung. " + ftp.tlsInfo + ". " + entries.size +
                    " item di " + start.ifEmpty { "root" } + "."
            } finally {
                ftp.close()
            }
        }
        else -> {
            val start = if (profile.type == "s3") profile.path.trim('/')
            else if (profile.path == "/") "" else profile.path
            val entries = panelBackend(profile).list(start)
            "Terhubung. " + entries.size + " item di " +
                start.ifEmpty { "root" } + "."
        }
    }

// MARK: XML bantu

fun xmlValues(xml: String, tag: String): List<String> {
    val regex = Regex(
        "<(?:[A-Za-z0-9]+:)?" + tag + "(?:\\s[^>]*)?>([^<]*)</" +
            "(?:[A-Za-z0-9]+:)?" + tag + ">")
    return regex.findAll(xml).map { xmlDecode(it.groupValues[1]) }.toList()
}

fun xmlDecode(text: String): String = text
    .replace("&lt;", "<").replace("&gt;", ">")
    .replace("&quot;", "\"").replace("&apos;", "'")
    .replace("&amp;", "&")

// MARK: WebDAV

fun webdavBackend(profile: HostProfile): RemoteBackend {
    fun url(path: String): String {
        val base = profile.apiBase.trim().trimEnd('/')
        val encoded = path.split("/").filter { it.isNotEmpty() }
            .joinToString("/") { panelEncode(it) }
        return base + if (encoded.isEmpty()) "/" else "/" + encoded
    }
    suspend fun request(
        method: String, path: String, body: ByteArray? = null,
        headers: Map<String, String> = emptyMap()
    ): PanelHttpResult {
        val all = LinkedHashMap(headers)
        if (profile.user.isNotEmpty()) {
            val basic = android.util.Base64.encodeToString(
                (profile.user + ":" + profile.password)
                    .toByteArray(Charsets.UTF_8),
                android.util.Base64.NO_WRAP)
            all["Authorization"] = "Basic " + basic
        }
        val result = panelHttp(method, url(path), all, body)
        if (result.code == 401 || result.code == 403) {
            throw Exception(
                "HTTP " + result.code +
                    ": username/password WebDAV ditolak.")
        }
        return result
    }
    return RemoteBackend(
        list = { path ->
            val body = ("<?xml version=\"1.0\"?>" +
                "<d:propfind xmlns:d=\"DAV:\"><d:prop>" +
                "<d:displayname/><d:resourcetype/>" +
                "<d:getcontentlength/></d:prop></d:propfind>")
                .toByteArray(Charsets.UTF_8)
            val result = request("PROPFIND", path, body,
                mapOf("Depth" to "1", "Content-Type" to "application/xml"))
            if (result.code != 207 && result.code != 200) {
                throw Exception(panelJsonError(
                    result.body, result.code, "WebDAV PROPFIND"))
            }
            val xml = String(result.body, Charsets.UTF_8)
            val chunks = xml.split(Regex("<[dD]:response>")).drop(1)
            val current = path.trimEnd('/').substringAfterLast('/')
            chunks.mapNotNull { chunk ->
                val href = xmlValues(chunk, "href").firstOrNull() ?: ""
                var name = xmlValues(chunk, "displayname").firstOrNull()
                    ?: ""
                if (name.isEmpty()) {
                    name = java.net.URLDecoder.decode(href, "UTF-8")
                        .trimEnd('/').substringAfterLast('/')
                }
                if (name.isEmpty() || name == current) {
                    return@mapNotNull null
                }
                PanelEntry(
                    name, chunk.contains("collection"),
                    xmlValues(chunk, "getcontentlength").firstOrNull()
                        ?.toLongOrNull() ?: 0)
            }
        },
        download = { path ->
            val result = request("GET", path)
            if (result.code != 200) {
                throw Exception(panelJsonError(
                    result.body, result.code, "WebDAV GET"))
            }
            result.body
        },
        upload = { path, bytes ->
            val result = request("PUT", path, bytes)
            if (result.code !in listOf(200, 201, 204)) {
                throw Exception(panelJsonError(
                    result.body, result.code, "WebDAV PUT"))
            }
        },
        delete = { path, _ ->
            val result = request("DELETE", path)
            if (result.code !in listOf(200, 204)) {
                throw Exception(panelJsonError(
                    result.body, result.code, "WebDAV DELETE"))
            }
        },
        mkdir = { path ->
            val result = request("MKCOL", path)
            if (result.code !in listOf(200, 201, 204, 405)) {
                throw Exception(panelJsonError(
                    result.body, result.code, "WebDAV MKCOL"))
            }
        },
        rename = { from, to ->
            val result = request("MOVE", from, null,
                mapOf("Destination" to url(to), "Overwrite" to "T"))
            if (result.code !in listOf(200, 201, 204)) {
                throw Exception(panelJsonError(
                    result.body, result.code, "WebDAV MOVE"))
            }
        })
}

// MARK: S3-compatible (SigV4 path-style)

class S3Client(val profile: HostProfile) {
    val endpoint: String
        get() {
            val host = profile.host.trim()
            return if (host.startsWith("http://") ||
                host.startsWith("https://")) host.trimEnd('/')
            else "https://" + panelCleanHost(host)
        }
    val region: String
        get() {
            val value = profile.apiBase.trim()
            return if (value.isEmpty() || value.contains("://")) "auto"
            else value
        }

    private fun sha256Hex(data: ByteArray): String =
        MessageDigest.getInstance("SHA-256").digest(data)
            .joinToString("") { "%02x".format(it) }

    private fun hmac(key: ByteArray, text: String): ByteArray {
        val mac = Mac.getInstance("HmacSHA256")
        mac.init(SecretKeySpec(key, "HmacSHA256"))
        return mac.doFinal(text.toByteArray(Charsets.UTF_8))
    }

    suspend fun request(
        method: String, path: String,
        query: Map<String, String> = emptyMap(),
        body: ByteArray = ByteArray(0)
    ): PanelHttpResult {
        if (profile.user.isEmpty() || profile.apiToken.isEmpty()) {
            throw Exception(
                "Profil S3 belum lengkap: isi Access Key dan Secret Key.")
        }
        val encodedPath = "/" + path.split("/")
            .filter { it.isNotEmpty() }
            .joinToString("/") { panelEncode(it) }
        val queryString = query.entries.sortedBy { it.key }
            .joinToString("&") {
                panelEncode(it.key) + "=" +
                    panelEncode(it.value).replace("%2F", "/")
            }
        val urlText = endpoint + if (path.isEmpty()) "/" else encodedPath +
            if (queryString.isEmpty()) "" else "?" + queryString
        val host = URL(urlText).host
        val stampFormat = SimpleDateFormat(
            "yyyyMMdd'T'HHmmss'Z'", Locale.US)
        stampFormat.timeZone = TimeZone.getTimeZone("UTC")
        val stamp = stampFormat.format(Date())
        val date = stamp.substring(0, 8)
        val payloadHash = sha256Hex(body)
        val canonical = listOf(
            method, if (path.isEmpty()) "/" else encodedPath, queryString,
            "host:" + host + "\nx-amz-content-sha256:" + payloadHash +
                "\nx-amz-date:" + stamp + "\n",
            "host;x-amz-content-sha256;x-amz-date", payloadHash
        ).joinToString("\n")
        val scope = date + "/" + region + "/s3/aws4_request"
        val toSign = "AWS4-HMAC-SHA256\n" + stamp + "\n" + scope + "\n" +
            sha256Hex(canonical.toByteArray(Charsets.UTF_8))
        var key = hmac(("AWS4" + profile.apiToken)
            .toByteArray(Charsets.UTF_8), date)
        key = hmac(key, region)
        key = hmac(key, "s3")
        key = hmac(key, "aws4_request")
        val signature = hmac(key, toSign)
            .joinToString("") { "%02x".format(it) }
        return panelHttp(method, urlText, mapOf(
            "x-amz-date" to stamp,
            "x-amz-content-sha256" to payloadHash,
            "Authorization" to "AWS4-HMAC-SHA256 Credential=" +
                profile.user + "/" + scope +
                ", SignedHeaders=host;x-amz-content-sha256;x-amz-date" +
                ", Signature=" + signature),
            if (body.isEmpty() && method != "PUT") null else body)
    }

    suspend fun checked(
        method: String, path: String,
        query: Map<String, String> = emptyMap(),
        body: ByteArray = ByteArray(0)
    ): ByteArray {
        val result = request(method, path, query, body)
        if (result.code !in 200..299) {
            val xml = String(result.body, Charsets.UTF_8)
            val message = xmlValues(xml, "Message").firstOrNull()
                ?: xmlValues(xml, "Code").firstOrNull()
                ?: panelJsonError(result.body, result.code,
                    "S3 " + method + " " + path)
            throw Exception("S3 HTTP " + result.code + ": " + message)
        }
        return result.body
    }
}

fun s3Backend(profile: HostProfile): RemoteBackend {
    val client = S3Client(profile)
    lateinit var backend: RemoteBackend
    backend = RemoteBackend(
        list = { path ->
            if (path.isEmpty()) {
                val xml = String(
                    client.checked("GET", ""), Charsets.UTF_8)
                xmlValues(xml, "Name").map { PanelEntry(it, true) }
            } else {
                val bucket = path.substringBefore("/")
                val prefix = path.substringAfter("/", "")
                val xml = String(client.checked(
                    "GET", bucket,
                    mapOf("list-type" to "2", "delimiter" to "/",
                        "prefix" to
                            if (prefix.isEmpty()) "" else prefix + "/")),
                    Charsets.UTF_8)
                val entries = mutableListOf<PanelEntry>()
                for (chunk in xml.split("<CommonPrefixes>").drop(1)) {
                    val full = xmlValues(chunk, "Prefix").firstOrNull()
                        ?: continue
                    val name = full.trim('/').substringAfterLast('/')
                    entries.add(PanelEntry(name, true))
                }
                for (chunk in xml.split("<Contents>").drop(1)) {
                    val key = xmlValues(chunk, "Key").firstOrNull()
                        ?: continue
                    if (key.endsWith("/")) continue
                    entries.add(PanelEntry(
                        key.substringAfterLast('/'), false,
                        xmlValues(chunk, "Size").firstOrNull()
                            ?.toLongOrNull() ?: 0))
                }
                entries
            }
        },
        download = { path -> client.checked("GET", path) },
        upload = { path, bytes ->
            client.checked("PUT", path, body = bytes)
            Unit
        },
        delete = { path, isDir ->
            if (isDir) {
                for (child in backend.list(path).take(200)) {
                    backend.delete(
                        joinPanelPath(path, child.name), child.isDir)
                }
            } else {
                client.checked("DELETE", path)
            }
            Unit
        },
        mkdir = { path ->
            client.checked("PUT", path + "/", body = ByteArray(0))
            Unit
        },
        rename = { from, to ->
            val bytes = client.checked("GET", from)
            client.checked("PUT", to, body = bytes)
            client.checked("DELETE", from)
            Unit
        })
    return backend
}

// MARK: FTP / FTPS (biasa, eksplisit AUTH TLS, implisit 990)
//
// Mode eksplisit nyata: connect polos -> banner -> AUTH TLS ->
// handshake TLS kontrol (validasi sertifikat + hostname; self-signed
// hanya lewat pin SHA-256 TOFU yang dikonfirmasi user) -> PBSZ 0 ->
// PROT P (default) / PROT C (hanya pilihan eksplisit user) -> login
// sesudah TLS. Data channel EPSV/PASV; PROT P = TLS data dengan
// SSLContext yang sama dengan kontrol supaya session bisa di-reuse
// (server require_ssl_reuse). Mode eksplisit TIDAK PERNAH turun
// diam-diam ke plain: AUTH TLS/PROT P ditolak = error jelas.

/** Sertifikat tidak terpercaya dan belum ada pin yang cocok.
 *  UI menangkap ini, menampilkan fingerprint untuk konfirmasi
 *  user, menyimpan pin ke profile, lalu mencoba lagi. */
class FtpCertTofuException(
    val fingerprint: String,
    val subject: String,
    val reason: String,
    val pinMismatch: Boolean
) : Exception(
    (if (pinMismatch) {
        "Sertifikat FTPS berubah dari pin yang tersimpan. "
    } else {
        "Sertifikat FTPS tidak terpercaya (self-signed / tidak " +
            "valid untuk host ini). "
    }) + reason + " Subjek: " + subject +
        " SHA-256: " + fingerprint +
        " [FTPS_CERT_TOFU fp=" + fingerprint + "]"
)

private fun ftpCleanHost(raw: String): String {
    var h = raw.trim()
    for (prefix in listOf("ftps://", "ftp://", "https://", "http://")) {
        if (h.startsWith(prefix)) h = h.removePrefix(prefix)
    }
    h = h.substringBefore("/")
    if (h.startsWith("[") && h.contains("]")) {
        // Literal IPv6 [::1]:21 -> ::1
        return h.substring(1, h.indexOf(']'))
    }
    // host:port hanya bila satu titik dua (bukan IPv6 telanjang).
    if (h.count { it == ':' } == 1) h = h.substringBeforeLast(":")
    return h
}

private fun certSha256(cert: X509Certificate): String =
    MessageDigest.getInstance("SHA-256").digest(cert.encoded)
        .joinToString("") { "%02x".format(it) }

private fun certHostnames(cert: X509Certificate): List<String> {
    val names = mutableListOf<String>()
    try {
        cert.subjectAlternativeNames?.forEach { alt ->
            // alt[0]: 2 = dNSName, 7 = iPAddress
            val kind = alt.getOrNull(0) as? Int
            val value = alt.getOrNull(1) as? String
            if ((kind == 2 || kind == 7) && !value.isNullOrBlank()) {
                names.add(value.lowercase())
            }
        }
    } catch (_: Exception) {
    }
    if (names.isEmpty()) {
        // Fallback CN dari subject DN.
        val dn = cert.subjectX500Principal.name
        val cn = dn.split(",").map { it.trim() }
            .firstOrNull { it.startsWith("CN=", true) }
            ?.substring(3)?.trim()?.lowercase()
        if (!cn.isNullOrBlank()) names.add(cn)
    }
    return names
}

private fun hostnameMatches(host: String, cert: X509Certificate): Boolean {
    val h = host.lowercase()
    return certHostnames(cert).any { pattern ->
        pattern == h || (pattern.startsWith("*.") &&
            h.endsWith(pattern.substring(1)) &&
            h.count { it == '.' } == pattern.count { it == '.' })
    }
}

/** Trust manager: validasi rantai bawaan + hostname. Gagal validasi
 *  hanya lolos bila pin SHA-256 leaf cocok persis dengan pin yang
 *  pernah dikonfirmasi user; selain itu catat untuk prompt TOFU. */
private class FtpTrustManager(
    private val host: String,
    private val pin: String
) : X509TrustManager {
    var untrusted: FtpCertTofuException? = null
    private val delegate: X509TrustManager = run {
        val factory = TrustManagerFactory.getInstance(
            TrustManagerFactory.getDefaultAlgorithm())
        factory.init(null as KeyStore?)
        factory.trustManagers.filterIsInstance<X509TrustManager>()
            .first()
    }

    override fun checkServerTrusted(
        chain: Array<out X509Certificate>, authType: String
    ) {
        val leaf = chain.firstOrNull()
            ?: throw CertificateException("Server tidak mengirim " +
                "sertifikat.")
        val fingerprint = certSha256(leaf)
        var reason: String? = null
        try {
            delegate.checkServerTrusted(chain, authType)
        } catch (e: CertificateException) {
            reason = "Rantai sertifikat tidak terpercaya: " +
                (e.message ?: "validasi gagal") + "."
        }
        if (reason == null && !hostnameMatches(host, leaf)) {
            reason = "Sertifikat tidak berlaku untuk host " + host +
                " (nama di sertifikat: " +
                certHostnames(leaf).joinToString(", ")
                    .ifBlank { "-" } + ")."
        }
        if (reason == null) return
        val savedPin = pin.trim().lowercase()
            .replace(":", "").replace(" ", "")
        if (savedPin.isNotEmpty() && savedPin == fingerprint) return
        val subject = try {
            leaf.subjectX500Principal.name
        } catch (_: Exception) {
            "-"
        }
        untrusted = FtpCertTofuException(
            fingerprint, subject, reason,
            pinMismatch = savedPin.isNotEmpty())
        throw CertificateException(reason)
    }

    override fun checkClientTrusted(
        chain: Array<out X509Certificate>, authType: String
    ) {
        delegate.checkClientTrusted(chain, authType)
    }

    override fun getAcceptedIssuers(): Array<X509Certificate> =
        delegate.acceptedIssuers
}

class FTPConnection(val profile: HostProfile) {
    private var socket: Socket? = null
    private var reader: BufferedReader? = null
    private var writer: OutputStreamWriter? = null
    private var trustManager: FtpTrustManager? = null
    private var sslContext: SSLContext? = null

    val host: String get() = ftpCleanHost(profile.host)
    val port: Int get() = profile.resolvedFtpPort
    val mode: String get() = profile.resolvedFtpMode
    val prot: String get() = profile.resolvedFtpProt

    /** Ringkasan mode+TLS untuk Tes Koneksi; terisi sesudah connect. */
    var tlsInfo: String = ""
        private set

    private fun context(): SSLContext {
        sslContext?.let { return it }
        val tm = FtpTrustManager(host, profile.ftpCertPin)
        trustManager = tm
        val ctx = SSLContext.getInstance("TLS")
        ctx.init(null, arrayOf(tm), null)
        // Cache sesi yang sama untuk kontrol + data: syarat session
        // reuse di server require_ssl_reuse (vsftpd/ProFTPD).
        try {
            ctx.clientSessionContext.sessionCacheSize = 16
            ctx.clientSessionContext.sessionTimeout = 600
        } catch (_: Exception) {
        }
        sslContext = ctx
        return ctx
    }

    private fun wrapTls(
        plain: Socket, targetHost: String, targetPort: Int,
        what: String
    ): SSLSocket {
        val ssl = context().socketFactory.createSocket(
            plain, targetHost, targetPort, true) as SSLSocket
        ssl.soTimeout = 60000
        try {
            val params = ssl.sslParameters
            // SNI hanya untuk nama host, bukan literal IP.
            if (!targetHost.matches(Regex("[0-9.]+")) &&
                !targetHost.contains(":")
            ) {
                params.serverNames =
                    listOf(javax.net.ssl.SNIHostName(targetHost))
            }
            ssl.sslParameters = params
            val wanted = listOf("TLSv1.3", "TLSv1.2")
                .filter { it in ssl.supportedProtocols }
            if (wanted.isNotEmpty()) {
                ssl.enabledProtocols = wanted.toTypedArray()
            }
        } catch (_: Exception) {
        }
        ssl.enableSessionCreation = true
        try {
            ssl.startHandshake()
        } catch (e: Exception) {
            try { ssl.close() } catch (_: Exception) { }
            trustManager?.untrusted?.let { throw it }
            throw Exception(
                what + " gagal: " + (e.message ?: e.javaClass.simpleName) +
                    ". Mode " + profile.ftpModeLabel +
                    " tidak diturunkan ke FTP biasa.")
        }
        return ssl
    }

    private fun bindStreams(sock: Socket) {
        socket = sock
        reader = BufferedReader(
            InputStreamReader(sock.getInputStream(), Charsets.UTF_8))
        writer = OutputStreamWriter(
            sock.getOutputStream(), Charsets.UTF_8)
    }

    fun connect() {
        if (host.isBlank()) {
            throw Exception("Host FTP masih kosong.")
        }
        val plain = Socket()
        plain.connect(InetSocketAddress(host, port), 20000)
        plain.soTimeout = 60000
        when (mode) {
            "implicit" -> {
                val ssl = wrapTls(plain, host, port,
                    "Handshake TLS implisit")
                bindStreams(ssl)
                tlsInfo = profile.ftpModeLabel + " · " +
                    ssl.session.protocol + " · " +
                    ssl.session.cipherSuite + " · PROT " + prot
                readBanner()
                // Implisit: data selalu TLS; PBSZ/PROT dicoba untuk
                // server yang memintanya, penolakan tidak fatal di
                // mode ini (beda dengan eksplisit yang wajib).
                try {
                    command("PBSZ 0")
                    command("PROT " + prot)
                } catch (_: Exception) {
                }
            }
            "explicit" -> {
                bindStreams(plain)
                readBanner()
                val auth = command("AUTH TLS")
                if (auth.first != 234) {
                    close()
                    throw Exception(
                        "AUTH TLS ditolak server (" + auth.first +
                            " " + auth.second.trim() + "). Server " +
                            "ini mungkin hanya FTP biasa atau FTPS " +
                            "implisit; mode eksplisit tidak " +
                            "diturunkan diam-diam ke plain. Ganti " +
                            "mode di profile bila memang mau plain.")
                }
                val ssl = wrapTls(plain, host, port,
                    "Handshake TLS sesudah AUTH TLS")
                bindStreams(ssl)
                tlsInfo = profile.ftpModeLabel + " · " +
                    ssl.session.protocol + " · " +
                    ssl.session.cipherSuite + " · PROT " + prot
                val pbsz = command("PBSZ 0")
                if (pbsz.first != 200) {
                    close()
                    throw Exception(
                        "PBSZ 0 ditolak server (" + pbsz.first + " " +
                            pbsz.second.trim() + "); FTPS eksplisit " +
                            "tidak dilanjutkan tanpa PBSZ/PROT.")
                }
                val protReply = command("PROT " + prot)
                if (protReply.first != 200) {
                    close()
                    throw Exception(
                        if (prot == "P") {
                            "PROT P ditolak server (" +
                                protReply.first + " " +
                                protReply.second.trim() + "); data " +
                                "channel terenkripsi tidak tersedia " +
                                "dan tidak diturunkan ke PROT C " +
                                "diam-diam. Pilih PROT C eksplisit " +
                                "di profile hanya bila data polos " +
                                "memang diterima."
                        } else {
                            "PROT C ditolak server (" +
                                protReply.first + " " +
                                protReply.second.trim() + ")."
                        })
                }
            }
            else -> {
                bindStreams(plain)
                tlsInfo = "FTP biasa (tanpa TLS)"
                readBanner()
            }
        }
        // Login SELALU sesudah TLS pada mode FTPS.
        var reply = command("USER " + profile.user)
        if (reply.first == 331) {
            reply = command("PASS " + profile.password)
        }
        if (reply.first != 230) {
            throw Exception(
                "Login " + profile.ftpModeLabel + " gagal: " +
                    reply.first + " " + reply.second.trim())
        }
        try { command("OPTS UTF8 ON") } catch (_: Exception) { }
        command("TYPE I")
    }

    private fun readBanner() {
        val banner = readReply()
        if (banner.first != 220) {
            throw Exception(
                "Banner FTP tidak siap (" + banner.first + " " +
                    banner.second.trim() + ").")
        }
    }

    fun close() {
        try { command("QUIT") } catch (_: Exception) { }
        try { socket?.close() } catch (_: Exception) { }
        socket = null
    }

    fun readReply(): Pair<Int, String> {
        val lines = mutableListOf<String>()
        while (true) {
            val line = reader?.readLine()
                ?: throw Exception("Koneksi FTP tertutup server.")
            lines.add(line)
            if (line.length >= 4) {
                val code = line.substring(0, 3).toIntOrNull()
                if (code != null && line[3] == ' ') {
                    return code to lines.joinToString("\n")
                }
            } else if (line.length == 3 &&
                line.toIntOrNull() != null
            ) {
                return line.toInt() to lines.joinToString("\n")
            }
        }
    }

    fun command(text: String): Pair<Int, String> {
        val w = writer ?: throw Exception("Koneksi FTP belum terbuka.")
        w.write(text + "\r\n")
        w.flush()
        return readReply()
    }

    /** Buka socket data polos (EPSV dulu, fallback PASV). TLS data
     *  dibungkus SESUDAH perintah transfer diterima server, pola
     *  yang sama dengan FTPSClient Commons Net: server FTPS baru
     *  accept+handshake data sesudah LIST/RETR/STOR, membungkus
     *  lebih dulu bisa deadlock. */
    private fun openDataPlain(): Pair<Socket, Int> {
        var dataHost = host
        var dataPort: Int? = null
        val epsv = try { command("EPSV") } catch (_: Exception) { null }
        if (epsv != null && epsv.first == 229) {
            // 229 Entering Extended Passive Mode (|||49152|)
            val inside = epsv.second.substringAfter("(")
                .substringBefore(")")
            val parts = inside.split("|")
            dataPort = parts.getOrNull(3)?.toIntOrNull()
        }
        if (dataPort == null) {
            val reply = command("PASV")
            if (reply.first != 227) {
                throw Exception(
                    "EPSV dan PASV ditolak server: " + reply.first +
                        " " + reply.second.trim())
            }
            val inside = reply.second.substringAfter("(")
                .substringBefore(")")
            val numbers = inside.split(",")
                .mapNotNull { it.trim().toIntOrNull() }
            if (numbers.size != 6) {
                throw Exception("Respons PASV tidak terbaca.")
            }
            val pasvHost = numbers.take(4).joinToString(".")
            dataPort = numbers[4] * 256 + numbers[5]
            // Server di belakang NAT sering mengumumkan IP privat
            // di PASV; pakai host kontrol supaya data bisa sampai.
            val pasvPrivate = pasvHost.startsWith("10.") ||
                pasvHost.startsWith("192.168.") ||
                Regex("172\\.(1[6-9]|2[0-9]|3[01])\\.")
                    .containsMatchIn(pasvHost)
            dataHost = if (pasvPrivate && pasvHost != host) {
                host
            } else {
                pasvHost
            }
        }
        val sock = Socket()
        sock.connect(InetSocketAddress(dataHost, dataPort), 20000)
        sock.soTimeout = 60000
        return sock to dataPort
    }

    private fun prepareData(plain: Socket, dataPort: Int): Socket {
        if (mode == "plain" || prot == "C") return plain
        return try {
            wrapTls(plain, host, dataPort, "Data channel TLS")
        } catch (e: FtpCertTofuException) {
            throw e
        } catch (e: Exception) {
            throw Exception(
                "Data channel TLS gagal padahal kontrol TLS OK: " +
                    (e.message ?: e.javaClass.simpleName) +
                    ". Penyebab umum: server mewajibkan session " +
                    "reuse (sesi kontrol sudah dipakai ulang di " +
                    "sini), firewall memblokir port data, atau " +
                    "PROT P tidak didukung penuh. Tidak " +
                    "diturunkan ke data polos diam-diam.")
        }
    }

    fun list(path: String): List<PanelEntry> {
        val (plain, dataPort) = openDataPlain()
        val reply = command(if (path.isEmpty()) "LIST" else "LIST " + path)
        if (reply.first !in listOf(125, 150)) {
            plain.close()
            throw Exception(
                "LIST gagal: " + reply.first + " " + reply.second.trim())
        }
        val data = prepareData(plain, dataPort)
        val text = String(data.getInputStream().readBytes(),
            Charsets.UTF_8)
        data.close()
        readReply()
        return text.split("\n").mapNotNull { raw ->
            val line = raw.trim()
            if (line.isEmpty()) return@mapNotNull null
            val parts = line.split(Regex("\\s+"))
            if (parts.size >= 9 &&
                (parts[0].startsWith("d") || parts[0].startsWith("-") ||
                    parts[0].startsWith("l"))) {
                val name = parts.drop(8).joinToString(" ")
                    .substringBefore(" -> ")
                if (name == "." || name == "..") return@mapNotNull null
                PanelEntry(name, parts[0].startsWith("d"),
                    parts[4].toLongOrNull() ?: 0,
                    isSymlink = parts[0].startsWith("l"))
            } else if (parts.size >= 4) {
                PanelEntry(parts.drop(3).joinToString(" "),
                    line.contains("<DIR>"),
                    parts[2].toLongOrNull() ?: 0)
            } else {
                PanelEntry(line, false)
            }
        }
    }

    fun download(path: String): ByteArray {
        val (plain, dataPort) = openDataPlain()
        val reply = command("RETR " + path)
        if (reply.first !in listOf(125, 150)) {
            plain.close()
            throw Exception(
                "RETR gagal: " + reply.first + " " + reply.second.trim())
        }
        val data = prepareData(plain, dataPort)
        val bytes = data.getInputStream().readBytes()
        data.close()
        readReply()
        return bytes
    }

    fun upload(path: String, body: ByteArray) {
        val (plain, dataPort) = openDataPlain()
        val reply = command("STOR " + path)
        if (reply.first !in listOf(125, 150)) {
            plain.close()
            throw Exception(
                "STOR gagal: " + reply.first + " " + reply.second.trim())
        }
        val data = prepareData(plain, dataPort)
        data.getOutputStream().use { it.write(body) }
        data.close()
        val done = readReply()
        if (done.first !in listOf(226, 250)) {
            throw Exception(
                "Upload FTP gagal: " + done.first + " " +
                    done.second.trim())
        }
    }
}

fun ftpBackend(profile: HostProfile): RemoteBackend {
    suspend fun <T> run(body: (FTPConnection) -> T): T =
        withContext(Dispatchers.IO) {
            val ftp = FTPConnection(profile)
            try {
                ftp.connect()
                body(ftp)
            } finally {
                ftp.close()
            }
        }
    return RemoteBackend(
        list = { path -> run { it.list(path) } },
        download = { path -> run { it.download(path) } },
        upload = { path, bytes -> run { it.upload(path, bytes) } },
        delete = { path, isDir ->
            run { ftp ->
                val reply = ftp.command(
                    if (isDir) "RMD " + path else "DELE " + path)
                if (reply.first !in listOf(250, 200)) {
                    throw Exception("Hapus FTP gagal: " + reply.first +
                        " " + reply.second.trim())
                }
            }
        },
        mkdir = { path ->
            run { ftp ->
                val reply = ftp.command("MKD " + path)
                if (reply.first !in listOf(257, 250)) {
                    throw Exception(
                        "MKD gagal: " + reply.first + " " +
                            reply.second.trim())
                }
            }
        },
        rename = { from, to ->
            run { ftp ->
                var reply = ftp.command("RNFR " + from)
                if (reply.first != 350) {
                    throw Exception(
                        "RNFR gagal: " + reply.first + " " +
                            reply.second.trim())
                }
                reply = ftp.command("RNTO " + to)
                if (reply.first !in listOf(250, 200)) {
                    throw Exception(
                        "RNTO gagal: " + reply.first + " " +
                            reply.second.trim())
                }
            }
        })
}


// MARK: alat AI panel

fun aiPanelParamsDetail(raw: JSONObject?): String {
    if (raw == null || raw.length() == 0) return ""
    val keys = mutableListOf<String>()
    val iterator = raw.keys()
    while (iterator.hasNext()) keys.add(iterator.next())
    val parts = keys.sorted().map { key ->
        val lower = key.lowercase()
        if (lower.contains("pass") || lower.contains("token") ||
            lower.contains("secret") || lower.contains("key")) {
            key + "=•••"
        } else {
            key + "=" + raw.optString(key).take(100)
        }
    }
    return " " + parts.joinToString(" ")
}

fun aiPanelActionDetail(tool: String, args: JSONObject): String =
    when (tool) {
        "cpanel_action" -> args.optString("module", "?") + "::" +
            args.optString("function", "?") +
            aiPanelParamsDetail(args.optJSONObject("params"))
        "directadmin_action" -> args.optString("command", "?") +
            aiPanelParamsDetail(args.optJSONObject("params"))
        else -> args.optString("method", "GET").uppercase() + " " +
            args.optString("path", "?") +
            aiPanelParamsDetail(args.optJSONObject("body"))
    }

suspend fun aiPanelAction(
    tool: String, profile: HostProfile?, args: JSONObject
): String {
    val expected = when (tool) {
        "cpanel_action" -> "cpanel"
        "directadmin_action" -> "directadmin"
        "plesk_action" -> "plesk"
        else -> "cloudflare"
    }
    if (profile == null || profile.type != expected) {
        throw Exception(
            "Alat " + tool + " butuh profil " + expected +
                " sebagai server target. Pilih profil itu dari chip " +
                "server, atau tambah dulu di tab SFTP → +.")
    }
    fun paramsMap(obj: JSONObject?): Map<String, String> {
        if (obj == null) return emptyMap()
        val map = LinkedHashMap<String, String>()
        val keys = obj.keys()
        while (keys.hasNext()) {
            val key = keys.next()
            cpString(jsonToAny(obj.opt(key)))?.let { map[key] = it }
        }
        return map
    }
    fun bodyMap(obj: JSONObject?): Map<String, Any?>? {
        if (obj == null) return null
        @Suppress("UNCHECKED_CAST")
        return jsonToAny(obj) as? Map<String, Any?>
    }
    val data: Any? = when (tool) {
        "cpanel_action" -> {
            val module = args.optString("module")
            val function = args.optString("function")
            if (module.isEmpty() || function.isEmpty()) {
                throw Exception(
                    "cpanel_action butuh module dan function UAPI.")
            }
            CPanelClient(profile).call(
                module, function, paramsMap(args.optJSONObject("params")))
        }
        "directadmin_action" -> {
            val command = args.optString("command")
            if (!command.startsWith("CMD_")) {
                throw Exception(
                    "directadmin_action butuh command CMD_API_*.")
            }
            DirectAdminClient(profile).call(
                command, paramsMap(args.optJSONObject("params")))
        }
        "plesk_action" -> PleskClient(profile).call(
            args.optString("method", "GET"),
            args.optString("path", "/server"),
            bodyMap(args.optJSONObject("body")))
        else -> CloudflareClient(profile).call(
            args.optString("method", "GET"),
            args.optString("path", "/zones"),
            bodyMap(args.optJSONObject("body")))
    }
    return cpPretty(data).take(10000)
}
