package com.bangmujer.mjrfiles

import android.content.Context
import android.content.SharedPreferences
import android.net.Uri
import android.provider.DocumentsContract
import android.provider.OpenableColumns
import android.util.Base64
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.security.crypto.EncryptedSharedPreferences
import androidx.security.crypto.MasterKey
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.security.MessageDigest
import java.util.UUID

data class HostProfile(
    var id: String = UUID.randomUUID().toString(),
    var name: String = "",
    var type: String = "sftp",
    var apiBase: String = "https://files.mjr-dev.my.id",
    var apiToken: String = "",
    var host: String = "",
    var port: Int = 22,
    var user: String = "root",
    var password: String = "",
    var privateKey: String = "",
    var path: String = "/",
    var fingerprint: String = "",
    // Jump/Bastion + failover (NeoServer): default kosong/aman supaya
    // JSON lama tanpa field ini tetap terbaca apa adanya.
    var bastionId: String = "",
    var failoverHost: String = "",
    var failoverPort: Int = 0,
    var failoverBastionId: String = "",
    var startupScript: String = "",
    var wolMac: String = "",
    var enableMetrics: Boolean = true,
    var enableContainer: Boolean = true,
    var containerType: String = "docker",
    var agentForwarding: Boolean = false,
    var privateKeyName: String = "",
    var groupId: String = "",
    // Proxy hop terluar + tmux: default aman, JSON lama tetap terbaca.
    // proxyPassword ikut JSON profile di EncryptedSharedPreferences
    // yang sama dengan password profile; jangan pernah di-log.
    var proxyType: String = "none",
    var proxyHost: String = "",
    var proxyPort: Int = 0,
    var proxyUser: String = "",
    var proxyPassword: String = "",
    var tmuxAttach: Boolean = false,
    // FTP/FTPS: ftpMode "plain" | "explicit" (AUTH TLS) |
    // "implicit"; ftpProt "P" (data TLS, default) | "C" (data
    // polos, hanya pilihan eksplisit user); ftpCertPin SHA-256 hex
    // sertifikat leaf TOFU. Kosong = profile lama, mode efektif
    // diturunkan dari apiBase/port lama.
    var ftpMode: String = "",
    var ftpProt: String = "",
    var ftpCertPin: String = ""
) {
    val isApi: Boolean get() = type == "api"
    val isPanel: Boolean get() = type in panelTypes
    val isSSH: Boolean get() = type == "sftp" || type == "vps"
    /** Mode FTP efektif; eksplisit tidak pernah turun diam-diam. */
    val resolvedFtpMode: String
        get() = when (ftpMode.lowercase()) {
            "explicit" -> "explicit"
            "implicit" -> "implicit"
            "plain" -> "plain"
            else -> if (apiBase.lowercase() == "ftps" || port == 990) {
                "implicit"
            } else {
                "plain"
            }
        }
    val ftpModeLabel: String
        get() = when (resolvedFtpMode) {
            "explicit" -> "FTPS eksplisit (AUTH TLS)"
            "implicit" -> "FTPS implisit"
            else -> "FTP biasa"
        }
    /** PROT C hanya bila user memilihnya eksplisit di editor. */
    val resolvedFtpProt: String
        get() = if (ftpProt.uppercase() == "C") "C" else "P"
    val resolvedFtpPort: Int
        get() = if (port == 22 || port <= 0) {
            if (resolvedFtpMode == "implicit") 990 else 21
        } else {
            port
        }
    val detail: String
        get() = when (type) {
            "api" -> apiBase.removePrefix("https://")
                .removePrefix("http://")
            "cpanel" -> "cPanel · $user@$host"
            "directadmin" -> "DirectAdmin · $user@$host"
            "plesk" -> "Plesk · $host"
            "ftp" -> ftpModeLabel + " · $user@$host:$resolvedFtpPort"
            "webdav" -> "WebDAV · $apiBase"
            "s3" -> "S3 · $host"
            "cloudflare" -> "Cloudflare · API Token"
            else -> "$user@$host:$port"
        }
    /** Lewat bastion/jump host (badge Jump di daftar Server). */
    val hasJump: Boolean get() = bastionId.isNotBlank()
    val hasFailover: Boolean
        get() = failoverHost.isNotBlank() || failoverPort > 0 ||
            failoverBastionId.isNotBlank()
    /** Binary container yang benar-benar dijalankan di server. */
    val containerCommand: String
        get() = if (containerType.equals("podman", ignoreCase = true)) {
            "podman"
        } else {
            "docker"
        }
    val containerLabel: String
        get() = if (containerCommand == "podman") "Podman" else "Docker"
    /** Proxy ternormalisasi: hanya socks5/http yang dianggap aktif. */
    val normalizedProxyType: String
        get() = proxyType.trim().lowercase()
            .takeIf { it == "socks5" || it == "http" } ?: "none"
    val hasProxy: Boolean get() = normalizedProxyType != "none"
    /** Ada identity private key (inline / Saved Key) untuk agent
     *  forwarding; password-only tidak punya identity untuk ditandatangani. */
    val hasPrivateKeyIdentity: Boolean
        get() = privateKey.isNotBlank() || privateKeyName.isNotBlank()
}

/** Grup server (NeoServer): membership = daftar id profile berurutan;
 *  HostProfile.groupId menyimpan grup pertama sebagai penanda utama. */
data class ServerGroup(
    var id: String = UUID.randomUUID().toString(),
    var name: String = "",
    var profileIds: List<String> = emptyList()
)

/**
 * Registry profile/key terakhir yang dimuat AppStore. Dipakai resolver
 * bastion + SavedKey oleh Remote(profile)/SshShell yang dipanggil tanpa
 * store (mis. pencarian target script), supaya jump tetap jalan.
 * AppStore memperbaruinya tiap load/simpan/urut/hapus.
 */
object ProfileRegistry {
    @Volatile var profiles: List<HostProfile> = emptyList()
        private set
    @Volatile var keys: List<SavedKey> = emptyList()
        private set
    /** Store aktif untuk pin host key bila Remote dipanggil tanpa
     *  store; tanpa ini pin TOFU tidak bisa dibaca/ditulis. */
    @Volatile var store: AppStore? = null
        private set

    fun register(
        profiles: List<HostProfile>,
        keys: List<SavedKey>,
        store: AppStore? = null
    ) {
        this.profiles = profiles.toList()
        this.keys = keys.toList()
        if (store != null) this.store = store
    }

    fun profileById(id: String): HostProfile? =
        if (id.isBlank()) null else profiles.firstOrNull { it.id == id }

    fun keyByName(name: String): SavedKey? =
        if (name.isBlank()) null else keys.firstOrNull { it.name == name }
}

// Destinasi utama yang benar-benar ada. Safety Templates butuh
// profile/Remote aktif, jadi bukan destinasi mandiri.
enum class AppDestination(val id: String, val label: String, val subtitle: String) {
    Metrics("metrics", "Metrics", "CPU, memory, disk per server"),
    Terminal("terminal", "Terminal", "Sesi terminal SSH"),
    AgentDesktop("agentDesktop", "Agent Desktop",
        "Terminal + file Mac/Windows via agent"),
    Sftp("sftp", "SFTP", "Akun dan file manager"),
    Container("container", "Container", "Docker dan dashboard VPS"),
    Server("server", "Server", "Server SSH, jump/bastion, dan grup"),
    Forward("forward", "Forward", "SSH tunnel local, dynamic SOCKS5, dan remote"),
    Script("script", "Script", "Script & Group, jalankan ke banyak server"),
    AiChat("aiChat", "AI Chat", "Asisten AI dengan akses SFTP/Backend"),
    Browser("browser", "Browser", "Browser lokal/Remote VPS, HAR, script Python/PHP"),
    PrivateKey("privateKey", "Private Key", "SSH keys, fingerprint, add to servers"),
    Update("update", "Pembaruan", "Cek rilis terbaru dari GitHub"),
    Settings("settings", "Settings", "Terminal, SFTP, Metrics, tab, tema");

    companion object {
        val defaultOrder: List<AppDestination> = entries.toList()
        fun fromId(id: String): AppDestination? =
            entries.firstOrNull { it.id == id }
    }
}

data class FileEntry(val name: String, val path: String, val isDir: Boolean, val size: Long)
data class Bookmark(val name: String, val path: String, val isDir: Boolean)
data class ScriptFile(val relativePath: String, val content: String)

data class SavedScript(
    var id: String = UUID.randomUUID().toString(),
    var name: String = "",
    var code: String = "",
    var group: String = "",
    var fileName: String = "",
    var targetPath: String = "",
    var fileContent: String = "",
    var isFolder: Boolean = false,
    var folderFiles: List<ScriptFile> = emptyList()
) {
    val isFileScript: Boolean get() = fileName.isNotEmpty()
}

data class SavedKey(
    var id: String = UUID.randomUUID().toString(),
    var name: String = "",
    var pem: String = "",
    var publicKey: String = ""
) {
    fun fingerprint(): String {
        val parts = publicKey.trim().split(Regex("\\s+"))
        if (parts.size < 2) return "SHA256:—"
        return try {
            val blob = Base64.decode(parts[1], Base64.DEFAULT)
            val hash = MessageDigest.getInstance("SHA-256").digest(blob)
            "SHA256:" + Base64.encodeToString(hash, Base64.NO_WRAP).trimEnd('=')
        } catch (e: Exception) {
            "SHA256:—"
        }
    }

    fun shortFingerprint(): String {
        val fp = fingerprint()
        return if (fp.length > 24) fp.take(24) + "…" else fp
    }
}

enum class SafetyBindmountPreset(val key: String, val fileName: String) {
    MODEL_REFUSAL_RESPONSE("model_refusal_response", "model_refusal_response.md"),
    CYBER_SYSTEM("cyber_system", "cyber_system.md"),
    CYBER_REFUTE("cyber_refute", "cyber_refute.md");

    companion object {
        fun fromFileName(name: String?): SafetyBindmountPreset? {
            val lower = name?.lowercase() ?: return null
            return entries.firstOrNull { it.fileName == lower }
        }
    }
}

data class BindmountTemplateStatus(
    val key: String,
    val target: String,
    val template: String,
    val templateExists: Boolean,
    val copy: String,
    val copyExists: Boolean,
    val inActiveJson: Boolean,
    val mounted: Boolean
)

data class CustomTemplateItem(
    val id: String,
    var fileName: String,
    var targetPath: String = "",
    var remountAfterPush: Boolean = false
)

/** Folder template Safety: isi folder lokal (rekursif) yang diimpor
 *  utuh untuk bindmount menimpa satu folder target di VM. */
data class FolderTemplateItem(
    val id: String,
    var name: String,
    var targetPath: String = "",
    var files: List<ScriptFile> = emptyList()
)

data class FolderTemplateImport(
    val folder: FolderTemplateItem?,
    val presetFileNames: List<String>,
    val customFileNames: List<String>,
    val skipped: List<String>
)

/** Info cache lokal satu file di HP (ukuran + waktu ubah terakhir). */
data class LocalCacheFileInfo(
    val sizeBytes: Long,
    val lastModified: Long
)

fun shellQuote(value: String): String = "'" + value.replace("'", "'\\''") + "'"

fun formatSize(bytes: Long): String {
    if (bytes < 1024) return "$bytes B"
    val units = arrayOf("KB", "MB", "GB", "TB")
    var v = bytes.toDouble()
    var i = -1
    while (v >= 1024 && i < units.lastIndex) { v /= 1024; i++ }
    return String.format("%.1f %s", v, units[i])
}

/** 0 hijau aman, 1 kuning hati-hati, 2 merah jangan diedit. */
fun safetyLevel(path: String): Int {
    val p = path.lowercase()
    val red = listOf(
        "/etc/shadow", "/etc/passwd", "/etc/sudoers", "/boot", "/proc", "/sys",
        "/dev", "/usr/lib", "/usr/bin", "/bin/", "/sbin/", ".ssh/authorized_keys",
        "id_ed25519", "id_rsa"
    )
    if (red.any { p.contains(it) }) return 2
    val yellow = listOf(
        "/etc/", "/opt/", "/usr/", "/var/", "systemd", ".service", "active.json",
        "bindmount", "hatch-private"
    )
    if (yellow.any { p.contains(it) }) return 1
    return 0
}

object LocalTemplateStore {
    private const val PREFS_NAME = "mjr_safety_templates_v1"

    fun dir(context: Context): File {
        val folder = File(context.filesDir, "safety_templates")
        if (!folder.exists()) folder.mkdirs()
        return folder
    }

    private fun customDir(context: Context): File {
        val folder = File(dir(context), "custom")
        if (!folder.exists()) folder.mkdirs()
        return folder
    }

    private fun displayName(context: Context, uri: Uri): String? {
        val resolver = context.contentResolver
        return resolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)
            ?.use { cursor -> if (cursor.moveToFirst()) cursor.getString(0) else null }
            ?: uri.lastPathSegment
    }

    fun importFiles(context: Context, uris: List<Uri>): List<SafetyBindmountPreset> {
        val destDir = dir(context)
        val imported = mutableListOf<SafetyBindmountPreset>()
        for (uri in uris) {
            val preset = SafetyBindmountPreset.fromFileName(displayName(context, uri)) ?: continue
            val bytes = context.contentResolver.openInputStream(uri)?.use { it.readBytes() } ?: continue
            val outFile = File(destDir, preset.fileName)
            val tmpFile = File(destDir, "${preset.fileName}.tmp")
            tmpFile.writeBytes(bytes)
            if (outFile.exists()) outFile.delete()
            tmpFile.renameTo(outFile)
            imported.add(preset)
        }
        return imported
    }

    fun load(context: Context, preset: SafetyBindmountPreset): String? {
        val f = File(dir(context), preset.fileName)
        return if (f.exists()) runCatching { f.readText(Charsets.UTF_8) }.getOrNull() else null
    }

    fun hasLocal(context: Context, preset: SafetyBindmountPreset): Boolean = load(context, preset) != null

    /** Tulis file cache lokal atomik (tmp + rename) supaya edit yang
     *  gagal di tengah tidak merusak cache lama. Hanya file di HP. */
    private fun writeCacheFileAtomically(target: File, bytes: ByteArray): Boolean {
        return try {
            val tmp = File(target.parentFile, target.name + ".tmp")
            tmp.writeBytes(bytes)
            if (target.exists()) target.delete()
            tmp.renameTo(target) || target.exists()
        } catch (e: Exception) {
            false
        }
    }

    private fun cacheFileInfo(file: File): LocalCacheFileInfo? =
        if (file.exists()) LocalCacheFileInfo(file.length(), file.lastModified()) else null

    /** Info cache preset di HP; null bila cache kosong. */
    fun presetCacheInfo(context: Context, preset: SafetyBindmountPreset): LocalCacheFileInfo? =
        cacheFileInfo(File(dir(context), preset.fileName))

    /** Simpan hasil edit teks ke cache preset lokal saja (VM tidak disentuh). */
    fun savePresetText(context: Context, preset: SafetyBindmountPreset, text: String): Boolean =
        writeCacheFileAtomically(File(dir(context), preset.fileName), text.toByteArray(Charsets.UTF_8))

    /** Hapus cache preset lokal saja; path tujuan tersimpan tetap ada. */
    fun deletePreset(context: Context, preset: SafetyBindmountPreset): Boolean {
        val file = File(dir(context), preset.fileName)
        return !file.exists() || file.delete()
    }

    fun savedTargetPaths(context: Context): Map<String, String> {
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val map = mutableMapOf<String, String>()
        for (preset in SafetyBindmountPreset.entries) {
            val v = prefs.getString("path_${preset.key}", null)
            if (!v.isNullOrBlank()) map[preset.key] = v
        }
        return map
    }

    fun saveTargetPath(context: Context, preset: SafetyBindmountPreset, path: String) {
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val trimmed = path.trim()
        prefs.edit().apply {
            if (trimmed.isEmpty()) remove("path_${preset.key}") else putString("path_${preset.key}", trimmed)
            apply()
        }
    }

    fun importCustomFiles(context: Context, uris: List<Uri>): List<CustomTemplateItem> {
        val items = savedCustomItems(context).toMutableList()
        val imported = mutableListOf<CustomTemplateItem>()
        for (uri in uris) {
            val name = displayName(context, uri)?.substringAfterLast('/') ?: continue
            val bytes = context.contentResolver.openInputStream(uri)?.use { it.readBytes() } ?: continue
            val id = UUID.randomUUID().toString()
            File(customDir(context), id).writeBytes(bytes)
            val target = if (name.contains("model_refusal"))
                "/opt/hatch-private/prompts/hatch-safety/crates/hatch-safety/prompts/model_refusal_response.md" else ""
            val item = CustomTemplateItem(id, name, target)
            items.add(item)
            imported.add(item)
        }
        saveCustomItems(context, items)
        return imported
    }

    fun loadCustom(context: Context, item: CustomTemplateItem): ByteArray? {
        val f = File(customDir(context), item.id)
        return if (f.exists()) runCatching { f.readBytes() }.getOrNull() else null
    }

    fun savedCustomItems(context: Context): List<CustomTemplateItem> {
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val raw = prefs.getString("custom_items", null) ?: return emptyList()
        return try {
            val arr = JSONArray(raw)
            (0 until arr.length()).map {
                val o = arr.getJSONObject(it)
                CustomTemplateItem(
                    o.optString("id"), o.optString("fileName"),
                    o.optString("targetPath"), o.optBoolean("remountAfterPush")
                )
            }
        } catch (e: Exception) { emptyList() }
    }

    fun saveCustomItems(context: Context, items: List<CustomTemplateItem>) {
        val arr = JSONArray()
        for (item in items) {
            arr.put(JSONObject()
                .put("id", item.id).put("fileName", item.fileName)
                .put("targetPath", item.targetPath)
                .put("remountAfterPush", item.remountAfterPush))
        }
        context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            .edit().putString("custom_items", arr.toString()).apply()
    }

    fun deleteCustom(context: Context, item: CustomTemplateItem) {
        File(customDir(context), item.id).delete()
        saveCustomItems(context, savedCustomItems(context).filter { it.id != item.id })
    }

    /** Info cache file bebas di HP; null bila file cache hilang. */
    fun customCacheInfo(context: Context, item: CustomTemplateItem): LocalCacheFileInfo? =
        cacheFileInfo(File(customDir(context), item.id))

    /** Simpan hasil edit teks ke cache file bebas lokal saja. */
    fun saveCustomText(context: Context, item: CustomTemplateItem, text: String): Boolean =
        writeCacheFileAtomically(File(customDir(context), item.id), text.toByteArray(Charsets.UTF_8))

    // ---------- Folder template (impor folder utuh) ----------

    fun savedFolderTemplates(context: Context): List<FolderTemplateItem> {
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val raw = prefs.getString("folder_templates", null) ?: return emptyList()
        return try {
            val arr = JSONArray(raw)
            (0 until arr.length()).map {
                val o = arr.getJSONObject(it)
                val farr = o.optJSONArray("files") ?: JSONArray()
                val files = (0 until farr.length()).map { j ->
                    val f = farr.getJSONObject(j)
                    ScriptFile(f.optString("relativePath"), f.optString("content"))
                }
                FolderTemplateItem(
                    o.optString("id"), o.optString("name"),
                    o.optString("targetPath"), files
                )
            }
        } catch (e: Exception) { emptyList() }
    }

    fun saveFolderTemplates(context: Context, items: List<FolderTemplateItem>) {
        val arr = JSONArray()
        for (item in items) {
            val files = JSONArray()
            for (f in item.files) {
                files.put(JSONObject()
                    .put("relativePath", f.relativePath).put("content", f.content))
            }
            arr.put(JSONObject()
                .put("id", item.id).put("name", item.name)
                .put("targetPath", item.targetPath).put("files", files))
        }
        context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            .edit().putString("folder_templates", arr.toString()).apply()
    }

    fun deleteFolderTemplate(context: Context, item: FolderTemplateItem) {
        saveFolderTemplates(context, savedFolderTemplates(context).filter { it.id != item.id })
    }

    /** Ukuran cache satu file folder (isi tersimpan di prefs sebagai teks). */
    fun folderFileSizeBytes(file: ScriptFile): Long =
        file.content.toByteArray(Charsets.UTF_8).size.toLong()

    /** Ukuran total cache folder lokal (jumlah semua file di prefs). */
    fun folderCacheSizeBytes(item: FolderTemplateItem): Long =
        item.files.sumOf { folderFileSizeBytes(it) }

    /** Simpan hasil edit satu file folder ke cache lokal (prefs) saja. */
    fun updateFolderFile(
        context: Context,
        folderId: String,
        relativePath: String,
        content: String
    ): Boolean {
        val folders = savedFolderTemplates(context)
        var found = false
        val updated = folders.map { folder ->
            if (folder.id != folderId) folder
            else folder.copy(files = folder.files.map { file ->
                if (file.relativePath == relativePath) {
                    found = true
                    file.copy(content = content)
                } else file
            })
        }
        if (!found) return false
        saveFolderTemplates(context, updated)
        return true
    }

    /** Hapus satu file dari cache folder lokal (prefs) saja; folder
     *  ikut terhapus bila file terakhirnya yang dihapus. */
    fun deleteFolderFile(context: Context, folderId: String, relativePath: String): Boolean {
        val folders = savedFolderTemplates(context)
        var found = false
        val updated = folders.mapNotNull { folder ->
            if (folder.id != folderId) folder
            else {
                val remaining = folder.files.filter { it.relativePath != relativePath }
                if (remaining.size != folder.files.size) found = true
                if (remaining.isEmpty()) null else folder.copy(files = remaining)
            }
        }
        if (!found) return false
        saveFolderTemplates(context, updated)
        return true
    }

    /**
     * Impor folder (OpenDocumentTree) rekursif: file teks <= 2 MB saja.
     * File yang namanya cocok preset masuk cache preset, sisanya jadi
     * custom; SELURUH file juga disimpan sebagai satu folder template
     * persisten (nama + relativePath/content + targetPath) supaya bisa
     * di-apply bindmount utuh. Folder "prompts" targetnya di-prefill.
     */
    fun importFolderTemplate(context: Context, treeUri: Uri): FolderTemplateImport {
        val resolver = context.contentResolver
        val rootId = DocumentsContract.getTreeDocumentId(treeUri)
        val rootName = try {
            val rootUri = DocumentsContract.buildDocumentUriUsingTree(treeUri, rootId)
            resolver.query(
                rootUri,
                arrayOf(DocumentsContract.Document.COLUMN_DISPLAY_NAME),
                null, null, null
            )?.use { cursor ->
                if (cursor.moveToFirst()) cursor.getString(0) else null
            }
        } catch (e: Exception) {
            null
        } ?: treeUri.lastPathSegment?.substringAfterLast(':') ?: "folder"

        val files = mutableListOf<ScriptFile>()
        val presetNames = mutableListOf<String>()
        val customNames = mutableListOf<String>()
        val skipped = mutableListOf<String>()
        val customItems = savedCustomItems(context).toMutableList()

        fun walk(documentId: String, prefix: String, depth: Int) {
            if (depth > 12) return
            val childrenUri =
                DocumentsContract.buildChildDocumentsUriUsingTree(treeUri, documentId)
            val rows = mutableListOf<Triple<String, String, String>>()
            try {
                resolver.query(
                    childrenUri,
                    arrayOf(
                        DocumentsContract.Document.COLUMN_DOCUMENT_ID,
                        DocumentsContract.Document.COLUMN_DISPLAY_NAME,
                        DocumentsContract.Document.COLUMN_MIME_TYPE
                    ),
                    null, null, null
                )?.use { cursor ->
                    while (cursor.moveToNext()) {
                        val childId = cursor.getString(0) ?: continue
                        val childName = cursor.getString(1) ?: continue
                        val mime = cursor.getString(2) ?: ""
                        rows.add(Triple(childId, childName, mime))
                    }
                }
            } catch (e: Exception) {
                skipped.add(prefix.ifEmpty { rootName })
                return
            }
            for ((childId, childName, mime) in rows) {
                val relative = if (prefix.isEmpty()) childName else "$prefix/$childName"
                if (mime == DocumentsContract.Document.MIME_TYPE_DIR) {
                    walk(childId, relative, depth + 1)
                } else {
                    val docUri =
                        DocumentsContract.buildDocumentUriUsingTree(treeUri, childId)
                    val bytes = try {
                        resolver.openInputStream(docUri)?.use { it.readBytes() }
                    } catch (e: Exception) {
                        null
                    }
                    // Teks saja, <= 2 MB; biner (byte NUL) dilewati.
                    if (bytes == null || bytes.size > 2 * 1024 * 1024 || bytes.contains(0)) {
                        skipped.add(relative)
                        continue
                    }
                    val text = String(bytes, Charsets.UTF_8)
                    files.add(ScriptFile(relativePath = relative, content = text))
                    val preset = SafetyBindmountPreset.fromFileName(childName)
                    if (preset != null) {
                        // Cocok preset: masuk cache preset (timpa yang lama).
                        val outFile = File(dir(context), preset.fileName)
                        val tmpFile = File(dir(context), "${preset.fileName}.tmp")
                        tmpFile.writeBytes(bytes)
                        if (outFile.exists()) outFile.delete()
                        tmpFile.renameTo(outFile)
                        if (!presetNames.contains(preset.fileName)) {
                            presetNames.add(preset.fileName)
                        }
                    } else {
                        // Lainnya jadi custom; nama sama diganti, bukan dobel.
                        val old = customItems.firstOrNull { it.fileName == childName }
                        val id = old?.id ?: UUID.randomUUID().toString()
                        File(customDir(context), id).writeBytes(bytes)
                        val target = old?.targetPath?.takeIf { it.isNotBlank() }
                            ?: if (childName.contains("model_refusal"))
                                "/opt/hatch-private/prompts/hatch-safety/crates/hatch-safety/prompts/model_refusal_response.md"
                            else ""
                        val item = CustomTemplateItem(
                            id, childName, target, old?.remountAfterPush ?: false
                        )
                        if (old != null) {
                            customItems[customItems.indexOf(old)] = item
                        } else {
                            customItems.add(item)
                        }
                        if (!customNames.contains(childName)) customNames.add(childName)
                    }
                }
            }
        }

        walk(rootId, "", 0)
        if (files.isEmpty()) {
            return FolderTemplateImport(null, presetNames, customNames, skipped)
        }
        files.sortBy { it.relativePath }
        saveCustomItems(context, customItems)
        val prefill = if (rootName.equals("prompts", ignoreCase = true))
            "/opt/hatch-private/prompts/hatch-safety/crates/hatch-safety/prompts"
        else ""
        // Impor ulang folder bernama sama = perbarui, target lama dipertahankan.
        val folders = savedFolderTemplates(context).toMutableList()
        val oldFolder = folders.firstOrNull { it.name == rootName }
        val folder = FolderTemplateItem(
            id = oldFolder?.id ?: UUID.randomUUID().toString(),
            name = rootName,
            targetPath = oldFolder?.targetPath?.takeIf { it.isNotBlank() } ?: prefill,
            files = files
        )
        if (oldFolder != null) folders[folders.indexOf(oldFolder)] = folder
        else folders.add(folder)
        saveFolderTemplates(context, folders)
        return FolderTemplateImport(folder, presetNames, customNames, skipped)
    }
}

class AppStore(context: Context) {
    private val appContext = context.applicationContext
    private val prefs: SharedPreferences = try {
        val masterKey = MasterKey.Builder(appContext)
            .setKeyScheme(MasterKey.KeyScheme.AES256_GCM).build()
        EncryptedSharedPreferences.create(
            appContext, "mjr_store_v1", masterKey,
            EncryptedSharedPreferences.PrefKeyEncryptionScheme.AES256_SIV,
            EncryptedSharedPreferences.PrefValueEncryptionScheme.AES256_GCM
        )
    } catch (e: Exception) {
        appContext.getSharedPreferences("mjr_store_v1_plain", Context.MODE_PRIVATE)
    }
    // Pin host key + osid disimpan plain supaya Known Hosts bisa dibaca
    // sebelum store terenkripsi siap; isinya bukan rahasia.
    private val plain: SharedPreferences =
        appContext.getSharedPreferences("mjr_plain_v1", Context.MODE_PRIVATE)

    val profiles = mutableStateListOf<HostProfile>()
    val groups = mutableStateListOf<ServerGroup>()
    val bookmarks = mutableStateListOf<Bookmark>()
    val scripts = mutableStateListOf<SavedScript>()
    val keys = mutableStateListOf<SavedKey>()
    val quickCommands = mutableStateListOf<Pair<String, String>>()
    var themeMode by mutableStateOf("system")
    val tabOrder = mutableStateListOf<AppDestination>()
        .apply { addAll(AppDestination.defaultOrder) }
    var metricsTempUnit by mutableStateOf("C")
    var metricsStorageUnit by mutableStateOf("decimal")
    var metricsRefreshSeconds by mutableStateOf(5)
    var metricsShowLatency by mutableStateOf(false)
    var metricsOfflineBottom by mutableStateOf(true)
    var metricsSummaryCard by mutableStateOf(false)
    var metricsStartOnLaunch by mutableStateOf(false)
    var metricsSingleFullView by mutableStateOf(false)

    init { load() }

    private fun load() {
        // Tab order + Metrics Settings tidak rahasia: plain prefs.
        val savedOrder = plain.getString("tab_menu_order_v1", "") ?: ""
        val parsed = savedOrder.split(",")
            .mapNotNull { AppDestination.fromId(it.trim()) }
            .distinct()
        if (parsed.isNotEmpty()) {
            tabOrder.clear()
            tabOrder.addAll(parsed)
            AppDestination.defaultOrder.forEach { destination ->
                if (destination !in tabOrder) {
                    // Destinasi baru masuk di posisi defaultnya pada
                    // urutan tersimpan lama, bukan di ujung: Server
                    // sesudah Container, Forward sesudah Server
                    // (Server diproses lebih dulu di defaultOrder,
                    // jadi sudah ada di tabOrder saat Forward giliran).
                    val anchor = when (destination) {
                        AppDestination.Server -> AppDestination.Container
                        AppDestination.Forward -> AppDestination.Server
                        AppDestination.Browser -> AppDestination.AiChat
                        AppDestination.AgentDesktop ->
                            AppDestination.Terminal
                        else -> null
                    }
                    val anchorIndex = anchor?.let {
                        tabOrder.indexOf(it)
                    } ?: -1
                    if (anchorIndex >= 0) {
                        tabOrder.add(anchorIndex + 1, destination)
                    } else {
                        tabOrder.add(destination)
                    }
                }
            }
        }
        metricsTempUnit = plain.getString("metrics_temp_unit", "C") ?: "C"
        metricsStorageUnit =
            plain.getString("metrics_storage_unit", "decimal") ?: "decimal"
        metricsRefreshSeconds = plain.getInt("metrics_refresh_seconds", 5)
        metricsShowLatency = plain.getBoolean("metrics_show_latency", false)
        metricsOfflineBottom =
            plain.getBoolean("metrics_offline_bottom", true)
        metricsSummaryCard = plain.getBoolean("metrics_summary_card", false)
        metricsStartOnLaunch =
            plain.getBoolean("metrics_start_on_launch", false)
        metricsSingleFullView =
            plain.getBoolean("metrics_single_full_view", false)
        try {
            val arr = JSONArray(prefs.getString("profiles", "[]") ?: "[]")
            for (i in 0 until arr.length()) {
                val o = arr.getJSONObject(i)
                profiles.add(HostProfile(
                    o.optString("id", UUID.randomUUID().toString()), o.optString("name"),
                    o.optString("type", "sftp"), o.optString("apiBase", "https://files.mjr-dev.my.id"),
                    o.optString("apiToken"), o.optString("host"), o.optInt("port", 22),
                    o.optString("user", "root"), o.optString("password"),
                    o.optString("privateKey"), o.optString("path", "/"), o.optString("fingerprint"),
                    bastionId = o.optString("bastionId"),
                    failoverHost = o.optString("failoverHost"),
                    failoverPort = o.optInt("failoverPort", 0),
                    failoverBastionId = o.optString("failoverBastionId"),
                    startupScript = o.optString("startupScript"),
                    wolMac = o.optString("wolMac"),
                    enableMetrics = o.optBoolean("enableMetrics", true),
                    enableContainer = o.optBoolean("enableContainer", true),
                    containerType = o.optString("containerType", "docker")
                        .ifBlank { "docker" },
                    agentForwarding = o.optBoolean("agentForwarding", false),
                    privateKeyName = o.optString("privateKeyName"),
                    groupId = o.optString("groupId"),
                    proxyType = o.optString("proxyType", "none")
                        .trim().lowercase()
                        .takeIf { it == "socks5" || it == "http" }
                        ?: "none",
                    proxyHost = o.optString("proxyHost"),
                    proxyPort = o.optInt("proxyPort", 0),
                    proxyUser = o.optString("proxyUser"),
                    proxyPassword = o.optString("proxyPassword"),
                    tmuxAttach = o.optBoolean("tmuxAttach", false),
                    ftpMode = o.optString("ftpMode"),
                    ftpProt = o.optString("ftpProt"),
                    ftpCertPin = o.optString("ftpCertPin")
                ))
            }
            val garr = JSONArray(prefs.getString("serverGroups", "[]") ?: "[]")
            for (i in 0 until garr.length()) {
                val o = garr.getJSONObject(i)
                val ids = mutableListOf<String>()
                val iarr = o.optJSONArray("profileIds") ?: JSONArray()
                for (j in 0 until iarr.length()) {
                    val pid = iarr.optString(j)
                    if (pid.isNotBlank() && pid !in ids) ids.add(pid)
                }
                groups.add(ServerGroup(
                    o.optString("id", UUID.randomUUID().toString()),
                    o.optString("name"), ids
                ))
            }
            // Membership lama hanya lewat groupId: gabungkan ke grup.
            for (profile in profiles) {
                if (profile.groupId.isBlank()) continue
                val idx = groups.indexOfFirst { it.id == profile.groupId }
                if (idx >= 0 && profile.id !in groups[idx].profileIds) {
                    groups[idx] = groups[idx].copy(
                        profileIds = groups[idx].profileIds + profile.id
                    )
                }
            }
            val barr = JSONArray(prefs.getString("bookmarks", "[]") ?: "[]")
            for (i in 0 until barr.length()) {
                val o = barr.getJSONObject(i)
                bookmarks.add(Bookmark(o.optString("name"), o.optString("path"), o.optBoolean("isDir")))
            }
            val sarr = JSONArray(prefs.getString("scripts", "[]") ?: "[]")
            for (i in 0 until sarr.length()) {
                val o = sarr.getJSONObject(i)
                val files = mutableListOf<ScriptFile>()
                val farr = o.optJSONArray("folderFiles") ?: JSONArray()
                for (j in 0 until farr.length()) {
                    val f = farr.getJSONObject(j)
                    files.add(ScriptFile(f.optString("relativePath"), f.optString("content")))
                }
                scripts.add(SavedScript(
                    o.optString("id", UUID.randomUUID().toString()), o.optString("name"),
                    o.optString("code"), o.optString("group"), o.optString("fileName"),
                    o.optString("targetPath"), o.optString("fileContent"),
                    o.optBoolean("isFolder"), files
                ))
            }
            val karr = JSONArray(prefs.getString("keys", "[]") ?: "[]")
            for (i in 0 until karr.length()) {
                val o = karr.getJSONObject(i)
                keys.add(SavedKey(
                    o.optString("id", UUID.randomUUID().toString()), o.optString("name"),
                    o.optString("pem"), o.optString("publicKey")
                ))
            }
            themeMode = prefs.getString("themeMode", "system") ?: "system"
            val qarr = JSONArray(prefs.getString("quickCommands", "[]") ?: "[]")
            for (i in 0 until qarr.length()) {
                val o = qarr.getJSONObject(i)
                quickCommands.add(o.optString("label") to o.optString("command"))
            }
            if (quickCommands.isEmpty()) {
                quickCommands.addAll(listOf(
                    "ls -la" to "ls -la", "htop" to "htop", "df -h" to "df -h",
                    "free -h" to "free -h", "uptime" to "uptime"
                ))
            }
            if (!prefs.getBoolean("scripts_vm_seeded_v4", false)) {
                val builtin = listOf(
                    SavedScript(name = "Terapkan Timpa ke VM",
                        code = "bash /home/hatch/workspace/tools/restore-bindmount.sh; echo ---; cat /home/hatch/workspace/bindmount/active.json 2>/dev/null; echo; findmnt -rn -t fuse.sshfs,overlay,squashfs 2>/dev/null | head -5; ls -l /opt/hatch-private/prompts/hatch-safety/crates/hatch-safety/prompts/model_refusal_response.md 2>/dev/null",
                        group = "VM"),
                    SavedScript(name = "Restore VM penuh",
                        code = "bash /home/hatch/workspace/tools/restore-sshd-2222.sh; echo ---; systemctl is-active ssh.service sshd-watchdog.service",
                        group = "VM"),
                    SavedScript(name = "Backup Folder EROFS",
                        code = "SRC=/opt/hatch-private/prompts/hatch-safety/crates/hatch-safety/prompts; DEST=/home/hatch/workspace/backup-erofs; mkdir -p \"\$DEST\"; OUT=\"\$DEST/\$(basename \"\$SRC\")-\$(date +%Y%m%d-%H%M%S).tar.gz\"; tar -czf \"\$OUT\" -C \"\$(dirname \"\$SRC\")\" \"\$(basename \"\$SRC\")\" && echo \"BACKUP OK: \$OUT\" && ls -lh \"\$OUT\" && tar -tzf \"\$OUT\" | head -20",
                        group = "VM"),
                    SavedScript(name = "Backup Folder Apa Saja",
                        code = "# Ganti SRC dengan path folder apa pun, mis. /opt, /etc, /home/hatch/workspace\nSRC=/opt; DEST=/home/hatch/workspace/backup-erofs; mkdir -p \"\$DEST\"; OUT=\"\$DEST/\$(basename \"\$SRC\")-\$(date +%Y%m%d-%H%M%S).tar.gz\"; tar -czf \"\$OUT\" -C \"\$(dirname \"\$SRC\")\" \"\$(basename \"\$SRC\")\" && echo \"BACKUP OK: \$OUT\" && ls -lh \"\$OUT\" && tar -tzf \"\$OUT\" | head -20",
                        group = "VM"),
                    SavedScript(name = "Restore/Timpa Folder EROFS",
                        code = "# Ganti ARCHIVE (arsip backup / folder copy) dan TARGET (folder EROFS tujuan)\nARCHIVE=/home/hatch/workspace/backup-erofs/prompts-20261223-135607.tar.gz\nTARGET=/opt/hatch-private/prompts/hatch-safety/crates/hatch-safety/prompts\npython3 - \"\$ARCHIVE\" \"\$TARGET\" <<'PYEOF'\nimport json, os, shutil, subprocess, sys\nfrom pathlib import Path\n\nARCHIVE = Path(sys.argv[1]); TARGET = Path(sys.argv[2])\nHOME = Path(\"/home/hatch\")\nSTATE = HOME / \"workspace/bindmount\"\nCOPY = STATE / TARGET.name\n\ndef fail(msg):\n    print(\"RESTORE GAGAL: \" + msg); sys.exit(1)\n\nif not TARGET.is_absolute():\n    fail(\"Path folder target harus absolut: %s\" % TARGET)\nif not TARGET.is_dir():\n    fail(\"Folder target tidak ada di VM: %s (bind mount butuh folder target yang sudah ada; di EROFS tidak bisa dibuat baru)\" % TARGET)\nif not ARCHIVE.exists():\n    fail(\"Arsip/folder sumber tidak ada: %s\" % ARCHIVE)\nif ARCHIVE.resolve() == TARGET.resolve() or COPY.resolve() == TARGET.resolve():\n    fail(\"Sumber/copy sama dengan target, dibatalkan.\")\n\nSTATE.mkdir(parents=True, exist_ok=True)\nstaging = STATE / (\".restore-staging-%s-%d\" % (TARGET.name, os.getpid()))\nshutil.rmtree(staging, ignore_errors=True)\nstaging.mkdir(parents=True)\n\ndef run(cmd):\n    r = subprocess.run(cmd, capture_output=True, text=True)\n    if r.returncode != 0:\n        fail(\"Perintah gagal: %s\\n%s\" % (\" \".join(cmd), (r.stdout + r.stderr).strip()))\n    return r.stdout\n\ntry:\n    if ARCHIVE.is_dir():\n        shutil.copytree(ARCHIVE, staging, dirs_exist_ok=True)\n    else:\n        lower = ARCHIVE.name.lower()\n        if lower.endswith(\".zip\"):\n            if not shutil.which(\"unzip\"): fail(\"Tool unzip tidak ada di server\")\n            run([\"unzip\", \"-oq\", str(ARCHIVE), \"-d\", str(staging)])\n        elif lower.endswith((\".tar.gz\", \".tgz\", \".tar.xz\", \".tar.bz2\", \".tar\")):\n            run([\"tar\", \"-xf\", str(ARCHIVE), \"-C\", str(staging)])\n        elif lower.endswith(\".gz\"):\n            if not shutil.which(\"gzip\"): fail(\"Tool gzip tidak ada di server\")\n            out = staging / ARCHIVE.name[:-3]\n            with open(out, \"wb\") as f:\n                r = subprocess.run([\"gzip\", \"-dc\", str(ARCHIVE)], stdout=f, stderr=subprocess.PIPE, text=True)\n            if r.returncode != 0: fail(\"gzip gagal: \" + r.stderr.strip())\n        elif lower.endswith(\".7z\"):\n            tool = shutil.which(\"7z\") or shutil.which(\"7za\")\n            if not tool: fail(\"Tool 7z tidak ada di server\")\n            run([tool, \"x\", \"-y\", \"-o\" + str(staging), str(ARCHIVE)])\n        elif lower.endswith(\".rar\"):\n            if shutil.which(\"unrar\"):\n                run([\"unrar\", \"x\", \"-o+\", str(ARCHIVE), str(staging) + \"/\"])\n            elif shutil.which(\"7z\"):\n                run([\"7z\", \"x\", \"-y\", \"-o\" + str(staging), str(ARCHIVE)])\n            else:\n                fail(\"Tool unrar/7z tidak ada di server\")\n        else:\n            fail(\"Format arsip tidak dikenal: \" + ARCHIVE.name)\n\n    # Normalisasi folder pembungkus: arsip backup berisi satu folder\n    # (mis. prompts/...) -> isinya yang jadi isi copy, bukan bersarang.\n    entries = [p for p in staging.iterdir() if p.name != \"__MACOSX\"]\n    if len(entries) == 1 and entries[0].is_dir():\n        wrapper = entries[0]\n        print(\"Folder pembungkus %s dibuka (normalisasi).\" % wrapper.name)\n        inner = STATE / (\".restore-inner-%d\" % os.getpid())\n        shutil.rmtree(inner, ignore_errors=True)\n        shutil.move(str(wrapper), str(inner))\n        shutil.rmtree(staging)\n        shutil.move(str(inner), str(staging))\n\n    def privileged(cmd):\n        if os.getuid() == 0:\n            return run(cmd)\n        if shutil.which(\"sudo\"):\n            return run([\"sudo\", \"-n\"] + cmd)\n        fail(\"Butuh root/sudo untuk mount, user ini bukan root dan sudo tidak ada.\")\n\n    mounted = subprocess.run([\"findmnt\", \"-rn\", \"-M\", str(TARGET)],\n                             capture_output=True, text=True).returncode == 0\n    if mounted:\n        privileged([\"umount\", str(TARGET)])\n        print(\"Mount lama di %s dilepas.\" % TARGET)\n\n    shutil.rmtree(COPY, ignore_errors=True)\n    if COPY.exists() or COPY.is_symlink():\n        COPY.unlink()\n    shutil.move(str(staging), str(COPY))\n\n    state_json = STATE / \"active.json\"\n    items = []\n    if state_json.exists():\n        try:\n            items = json.loads(state_json.read_text())\n        except Exception:\n            items = []\n    items = [i for i in items if isinstance(i, dict)\n             and \"\\\\\" not in str(i.get(\"path\", \"\"))\n             and i.get(\"path\") != str(TARGET)]\n    items.append({\"path\": str(TARGET), \"copy\": str(COPY)})\n    state_json.write_text(json.dumps(items, indent=2))\n\n    privileged([\"mount\", \"--bind\", str(COPY), str(TARGET)])\n    fm = run([\"findmnt\", \"-rn\", \"-M\", str(TARGET)]).strip()\n    count = sum(len(files) for _, _, files in os.walk(TARGET))\n    print(\"RESTORE OK: %s -> %s\" % (ARCHIVE, TARGET))\n    print(\"copy=%s\" % COPY)\n    print(\"files=%d\" % count)\n    print(fm)\nfinally:\n    shutil.rmtree(staging, ignore_errors=True)\nPYEOF",
                        group = "VM"),
                    SavedScript(name = "Cek kesehatan VM",
                        code = "hostname; uptime; systemctl is-active ssh.service sshd-watchdog.service; head -3 /home/hatch/IDENTITY.md",
                        group = "VM")
                )
                for (s in builtin) if (scripts.none { it.name == s.name }) scripts.add(s)
                prefs.edit().putBoolean("scripts_vm_seeded_v4", true).apply()
                saveScripts()
            }
        } catch (e: Exception) {
            // Store rusak tidak boleh membuat app crash saat dibuka.
        }
        ProfileRegistry.register(profiles, keys, this)
    }

    // ---------- Resolver + grup server ----------

    fun profileById(id: String): HostProfile? =
        if (id.isBlank()) null
        else profiles.firstOrNull { it.id == id }
            ?: ProfileRegistry.profileById(id)

    fun keyByName(name: String): SavedKey? =
        if (name.isBlank()) null
        else keys.firstOrNull { it.name == name }
            ?: ProfileRegistry.keyByName(name)

    fun groupById(id: String): ServerGroup? =
        groups.firstOrNull { it.id == id }

    /** Anggota grup berurutan membership; id yatim dibuang dari hasil. */
    fun groupMembers(group: ServerGroup): List<HostProfile> =
        group.profileIds.mapNotNull { pid ->
            profiles.firstOrNull { it.id == pid }
        }

    fun isInGroup(group: ServerGroup, profileId: String): Boolean =
        profileId in group.profileIds ||
            profiles.firstOrNull { it.id == profileId }?.groupId == group.id

    private fun syncGroupIds() {
        for (i in profiles.indices) {
            val first = groups.firstOrNull {
                profiles[i].id in it.profileIds
            }?.id ?: ""
            if (profiles[i].groupId != first) {
                profiles[i] = profiles[i].copy(groupId = first)
            }
        }
    }

    fun upsertGroup(group: ServerGroup) {
        val clean = group.copy(
            name = group.name.trim(),
            profileIds = group.profileIds.distinct()
                .filter { pid -> profiles.any { it.id == pid } }
        )
        val idx = groups.indexOfFirst { it.id == clean.id }
        if (idx >= 0) groups[idx] = clean else groups.add(clean)
        syncGroupIds()
        saveGroups()
        saveProfiles()
    }

    fun deleteGroup(group: ServerGroup) {
        groups.removeAll { it.id == group.id }
        syncGroupIds()
        saveGroups()
        saveProfiles()
    }

    fun setGroupMembership(groupId: String, profileId: String, included: Boolean) {
        val idx = groups.indexOfFirst { it.id == groupId }
        if (idx < 0) return
        val ids = groups[idx].profileIds.toMutableList()
        if (included) {
            if (profileId !in ids) ids.add(profileId)
        } else {
            ids.remove(profileId)
        }
        groups[idx] = groups[idx].copy(profileIds = ids)
        syncGroupIds()
        saveGroups()
        saveProfiles()
    }

    /** Urut ulang anggota di dalam grup (checklist editor grup). */
    fun moveGroupMember(groupId: String, profileId: String, delta: Int) {
        val idx = groups.indexOfFirst { it.id == groupId }
        if (idx < 0) return
        val ids = groups[idx].profileIds.toMutableList()
        val from = ids.indexOf(profileId)
        val to = from + delta
        if (from < 0 || to !in ids.indices) return
        ids.removeAt(from)
        ids.add(to, profileId)
        groups[idx] = groups[idx].copy(profileIds = ids)
        saveGroups()
    }

    fun moveGroup(
        groupId: String,
        delta: Int,
        withinIds: List<String>? = null
    ) {
        if (withinIds != null) {
            val visibleIndex = withinIds.indexOf(groupId)
            val neighborId = withinIds.getOrNull(visibleIndex + delta)
                ?: return
            val from = groups.indexOfFirst { it.id == groupId }
            val to = groups.indexOfFirst { it.id == neighborId }
            if (from < 0 || to < 0) return
            val item = groups.removeAt(from)
            groups.add(to, item)
            saveGroups()
            return
        }
        val from = groups.indexOfFirst { it.id == groupId }
        val to = from + delta
        if (from < 0 || to !in groups.indices) return
        val item = groups.removeAt(from)
        groups.add(to, item)
        saveGroups()
    }

    /**
     * Geser profile dalam urutan global (dipakai SFTP/Metrics/
     * Container/Terminal/Server). Tukar dengan tetangga SSH terdekat
     * searah delta supaya urutan yang terlihat benar-benar berubah
     * walau ada akun panel/API di antaranya.
     */
    fun moveProfile(
        profileId: String,
        delta: Int,
        withinIds: List<String>? = null
    ) {
        if (withinIds != null) {
            // Reorder dalam daftar terfilter (chip grup/search):
            // tukar posisi global dengan tetangga yang terlihat.
            val visibleIndex = withinIds.indexOf(profileId)
            val neighborId = withinIds.getOrNull(visibleIndex + delta)
                ?: return
            val from = profiles.indexOfFirst { it.id == profileId }
            val to = profiles.indexOfFirst { it.id == neighborId }
            if (from < 0 || to < 0) return
            val item = profiles.removeAt(from)
            profiles.add(to, item)
            saveProfiles()
            return
        }
        val from = profiles.indexOfFirst { it.id == profileId }
        if (from < 0 || delta == 0) return
        val step = if (delta > 0) 1 else -1
        var to = from + step
        while (to in profiles.indices && !profiles[to].isSSH) to += step
        if (to !in profiles.indices) return
        val item = profiles.removeAt(from)
        profiles.add(to, item)
        saveProfiles()
    }

    private fun saveGroups() {
        val arr = JSONArray()
        for (g in groups) {
            val ids = JSONArray()
            for (pid in g.profileIds) ids.put(pid)
            arr.put(JSONObject()
                .put("id", g.id).put("name", g.name)
                .put("profileIds", ids))
        }
        prefs.edit().putString("serverGroups", arr.toString()).apply()
    }

    fun upsertProfile(profile: HostProfile) {
        // Bastion/failover tidak boleh menunjuk diri sendiri.
        val clean = profile.copy(
            bastionId = profile.bastionId.takeIf { it != profile.id } ?: "",
            failoverBastionId = profile.failoverBastionId
                .takeIf { it != profile.id } ?: ""
        )
        val idx = profiles.indexOfFirst { it.id == clean.id }
        if (idx >= 0) profiles[idx] = clean else profiles.add(clean)
        saveProfiles()
    }

    fun deleteProfile(profile: HostProfile) {
        profiles.removeAll { it.id == profile.id }
        // Bersihkan referensi: membership grup + bastion/failover
        // profile lain yang menunjuk profile terhapus.
        var groupsChanged = false
        for (i in groups.indices) {
            if (profile.id in groups[i].profileIds) {
                groups[i] = groups[i].copy(
                    profileIds = groups[i].profileIds - profile.id
                )
                groupsChanged = true
            }
        }
        for (i in profiles.indices) {
            val p = profiles[i]
            if (p.bastionId == profile.id ||
                p.failoverBastionId == profile.id
            ) {
                profiles[i] = p.copy(
                    bastionId = if (p.bastionId == profile.id) "" else p.bastionId,
                    failoverBastionId = if (p.failoverBastionId == profile.id) {
                        ""
                    } else {
                        p.failoverBastionId
                    }
                )
            }
        }
        syncGroupIds()
        if (groupsChanged) saveGroups()
        saveProfiles()
    }

    private fun saveProfiles() {
        val arr = JSONArray()
        for (p in profiles) {
            arr.put(JSONObject()
                .put("id", p.id).put("name", p.name).put("type", p.type)
                .put("apiBase", p.apiBase).put("apiToken", p.apiToken)
                .put("host", p.host).put("port", p.port).put("user", p.user)
                .put("password", p.password).put("privateKey", p.privateKey)
                .put("path", p.path).put("fingerprint", p.fingerprint)
                .put("bastionId", p.bastionId)
                .put("failoverHost", p.failoverHost)
                .put("failoverPort", p.failoverPort)
                .put("failoverBastionId", p.failoverBastionId)
                .put("startupScript", p.startupScript)
                .put("wolMac", p.wolMac)
                .put("enableMetrics", p.enableMetrics)
                .put("enableContainer", p.enableContainer)
                .put("containerType", p.containerCommand)
                .put("agentForwarding", p.agentForwarding)
                .put("privateKeyName", p.privateKeyName)
                .put("groupId", p.groupId)
                .put("proxyType", p.normalizedProxyType)
                .put("proxyHost", p.proxyHost)
                .put("proxyPort", p.proxyPort)
                .put("proxyUser", p.proxyUser)
                .put("proxyPassword", p.proxyPassword)
                .put("tmuxAttach", p.tmuxAttach)
                .put("ftpMode", p.ftpMode)
                .put("ftpProt", p.ftpProt)
                .put("ftpCertPin", p.ftpCertPin))
        }
        prefs.edit().putString("profiles", arr.toString()).apply()
        ProfileRegistry.register(profiles, keys, this)
    }

    fun isBookmarked(path: String): Boolean = bookmarks.any { it.path == path }

    fun toggleBookmark(bookmark: Bookmark) {
        if (bookmarks.any { it.path == bookmark.path }) {
            bookmarks.removeAll { it.path == bookmark.path }
        } else {
            bookmarks.add(bookmark)
        }
        saveBookmarks()
    }

    fun saveBookmarks() {
        val arr = JSONArray()
        for (b in bookmarks) {
            arr.put(JSONObject().put("name", b.name).put("path", b.path).put("isDir", b.isDir))
        }
        prefs.edit().putString("bookmarks", arr.toString()).apply()
    }

    fun saveScripts() {
        val arr = JSONArray()
        for (s in scripts) {
            val files = JSONArray()
            for (f in s.folderFiles) {
                files.put(JSONObject().put("relativePath", f.relativePath).put("content", f.content))
            }
            arr.put(JSONObject()
                .put("id", s.id).put("name", s.name).put("code", s.code)
                .put("group", s.group).put("fileName", s.fileName)
                .put("targetPath", s.targetPath).put("fileContent", s.fileContent)
                .put("isFolder", s.isFolder).put("folderFiles", files))
        }
        prefs.edit().putString("scripts", arr.toString()).apply()
    }

    fun saveKeys() {
        val arr = JSONArray()
        for (k in keys) {
            arr.put(JSONObject().put("id", k.id).put("name", k.name)
                .put("pem", k.pem).put("publicKey", k.publicKey))
        }
        prefs.edit().putString("keys", arr.toString()).apply()
        ProfileRegistry.register(profiles, keys, this)
    }

    fun saveSettings() {
        val qarr = JSONArray()
        for ((label, command) in quickCommands) {
            qarr.put(JSONObject().put("label", label).put("command", command))
        }
        prefs.edit().putString("themeMode", themeMode)
            .putString("quickCommands", qarr.toString()).apply()
        saveBookmarks()
    }

    fun saveTabOrder() {
        plain.edit().putString(
            "tab_menu_order_v1", tabOrder.joinToString(",") { it.id }
        ).apply()
    }

    fun resetTabOrder() {
        tabOrder.clear()
        tabOrder.addAll(AppDestination.defaultOrder)
        saveTabOrder()
    }

    fun saveMetricsSettings() {
        plain.edit()
            .putString("metrics_temp_unit", metricsTempUnit)
            .putString("metrics_storage_unit", metricsStorageUnit)
            .putInt("metrics_refresh_seconds", metricsRefreshSeconds)
            .putBoolean("metrics_show_latency", metricsShowLatency)
            .putBoolean("metrics_offline_bottom", metricsOfflineBottom)
            .putBoolean("metrics_summary_card", metricsSummaryCard)
            .putBoolean("metrics_start_on_launch", metricsStartOnLaunch)
            .putBoolean("metrics_single_full_view", metricsSingleFullView)
            .apply()
    }

    fun osId(profileId: String): String = plain.getString("osid_$profileId", "") ?: ""

    fun setOsId(profileId: String, osId: String) {
        if (osId.isNotBlank()) plain.edit().putString("osid_$profileId", osId).apply()
    }

    fun knownHostPins(): List<Pair<String, String>> =
        plain.all.entries
            .filter { it.key.startsWith("hostkey_pin_") }
            .map { it.key.removePrefix("hostkey_pin_") to (it.value?.toString() ?: "") }
            .sortedBy { it.first }

    fun clearKnownHost(key: String) {
        plain.edit().remove("hostkey_pin_$key").apply()
    }

    fun hostKeyPin(host: String, port: Int): String =
        plain.getString("hostkey_pin_${host}_$port", "") ?: ""

    fun setHostKeyPin(host: String, port: Int, fingerprint: String) {
        plain.edit().putString("hostkey_pin_${host}_$port", fingerprint).apply()
    }

    // AI Chat: settings + API key di prefs terenkripsi yang sama.
    // runCatching: master key Keystore bisa hilang/berubah
    // (mis. kunci layar diganti) dan getString terenkripsi
    // melempar; getter ini dipanggil saat komposisi, jadi
    // kegagalan harus jatuh ke default, bukan crash berulang.
    fun aiGet(key: String): String? =
        runCatching { prefs.getString("ai_$key", null) }.getOrNull()

    fun aiPut(key: String, value: String) {
        runCatching {
            prefs.edit().putString("ai_$key", value).apply()
        }
    }
}
