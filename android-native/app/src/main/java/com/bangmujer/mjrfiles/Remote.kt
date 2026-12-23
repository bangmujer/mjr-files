package com.bangmujer.mjrfiles

import android.util.Base64
import com.jcraft.jsch.ChannelExec
import com.jcraft.jsch.ChannelSftp
import com.jcraft.jsch.ChannelShell
import com.jcraft.jsch.HostKey
import com.jcraft.jsch.HostKeyRepository
import com.jcraft.jsch.JSch
import com.jcraft.jsch.KeyPair
import com.jcraft.jsch.Session
import com.jcraft.jsch.UserInfo
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import org.json.JSONArray
import org.json.JSONObject
import java.io.ByteArrayOutputStream
import java.net.HttpURLConnection
import java.net.URL
import java.net.URLEncoder
import java.security.MessageDigest

class RemoteException(message: String) : Exception(message)

/** Jenis path yang wajib ada pada preflight [Remote.checkPath]. */
enum class PathKind { ANY, FILE, DIR }

/** Hasil preflight path di VM: ada/tidak, folder/bukan, ter-mount/bukan. */
data class PathCheckResult(
    val path: String,
    val exists: Boolean,
    val isDir: Boolean,
    val isFile: Boolean,
    val mounted: Boolean
) {
    fun satisfies(kind: PathKind): Boolean = when (kind) {
        PathKind.ANY -> exists
        PathKind.FILE -> isFile
        PathKind.DIR -> isDir
    }
}

val archiveExtensions = listOf(
    ".tar.gz", ".tar.xz", ".tar.bz2", ".tgz", ".zip", ".tar", ".gz", ".7z", ".rar"
)

fun isArchiveName(name: String): Boolean =
    archiveExtensions.any { name.lowercase().endsWith(it) }

fun archiveStem(name: String): String {
    val lower = name.lowercase()
    for (ext in archiveExtensions) {
        if (lower.endsWith(ext)) return name.dropLast(ext.length)
    }
    return name
}

private fun sha256Fingerprint(blob: ByteArray): String {
    val hash = MessageDigest.getInstance("SHA-256").digest(blob)
    return "SHA256:" + Base64.encodeToString(hash, Base64.NO_WRAP).trimEnd('=')
}

fun generateEd25519Key(name: String): SavedKey {
    val jsch = JSch()
    val pair = try {
        KeyPair.genKeyPair(jsch, KeyPair.ED25519)
    } catch (e: Exception) {
        KeyPair.genKeyPair(jsch, KeyPair.RSA, 3072)
    }
    val privOut = ByteArrayOutputStream()
    pair.writePrivateKey(privOut)
    val pubOut = ByteArrayOutputStream()
    pair.writePublicKey(pubOut, name)
    pair.dispose()
    return SavedKey(
        name = name,
        pem = privOut.toString("UTF-8"),
        publicKey = pubOut.toString("UTF-8").trim()
    )
}

class Remote(val profile: HostProfile, val store: AppStore? = null) {
    private var session: Session? = null

    private val cleanBase: String get() = profile.apiBase.trimEnd('/')

    private fun queryValue(value: String): String =
        URLEncoder.encode(value, "UTF-8").replace("+", "%20")

    private fun api(method: String, path: String, body: ByteArray? = null, isJson: Boolean = false): ByteArray {
        val conn = URL(cleanBase + path).openConnection() as HttpURLConnection
        conn.requestMethod = method
        conn.connectTimeout = 20000
        conn.readTimeout = 120000
        conn.setRequestProperty("Authorization", "Bearer ${profile.apiToken}")
        if (isJson) conn.setRequestProperty("Content-Type", "application/json")
        if (body != null) {
            conn.doOutput = true
            conn.outputStream.use { it.write(body) }
        }
        val code = conn.responseCode
        val data = try {
            (if (code >= 400) conn.errorStream else conn.inputStream)?.readBytes() ?: ByteArray(0)
        } catch (e: Exception) { ByteArray(0) }
        if (code >= 400) throw RemoteException("HTTP $code ${String(data, Charsets.UTF_8)}")
        return data
    }

    private fun apiJson(method: String, path: String, obj: JSONObject? = null): JSONObject {
        val data = api(method, path, obj?.toString()?.toByteArray(Charsets.UTF_8), obj != null)
        val text = String(data, Charsets.UTF_8).trim()
        return if (text.startsWith("{")) JSONObject(text) else JSONObject()
    }

    companion object {
        suspend fun pair(base: String, code: String): String = withContext(Dispatchers.IO) {
            val clean = base.trimEnd('/')
            val conn = URL("$clean/api/pair").openConnection() as HttpURLConnection
            conn.requestMethod = "POST"
            conn.connectTimeout = 20000
            conn.readTimeout = 30000
            conn.setRequestProperty("Content-Type", "application/json")
            conn.doOutput = true
            conn.outputStream.use {
                it.write(JSONObject().put("code", code).toString().toByteArray(Charsets.UTF_8))
            }
            val status = conn.responseCode
            val data = (if (status >= 400) conn.errorStream else conn.inputStream)
                ?.readBytes() ?: ByteArray(0)
            if (status >= 400) throw RemoteException("Pairing gagal HTTP $status")
            val token = JSONObject(String(data, Charsets.UTF_8)).optString("token")
            if (token.isEmpty()) throw RemoteException("Token tidak ada di respons")
            token
        }
    }

    // ---------- SSH ----------

    @Synchronized
    private fun sshSession(): Session {
        session?.let { if (it.isConnected) return it }
        val jsch = JSch()
        val key = profile.privateKey.trim()
        if (key.isNotEmpty()) {
            try {
                jsch.addIdentity("mjr", key.toByteArray(Charsets.UTF_8), null, null)
            } catch (e: Exception) {
                throw RemoteException("Private key tidak terbaca: pakai format OpenSSH ed25519/RSA tanpa passphrase")
            }
        }
        val pinned = profile.fingerprint.trim().ifEmpty {
            store?.hostKeyPin(profile.host, profile.port) ?: ""
        }
        jsch.hostKeyRepository = object : HostKeyRepository {
            override fun check(host: String?, key: ByteArray?): Int {
                if (key == null) return HostKeyRepository.NOT_INCLUDED
                val fp = sha256Fingerprint(key)
                if (pinned.isEmpty()) {
                    store?.setHostKeyPin(profile.host, profile.port, fp)
                    return HostKeyRepository.OK
                }
                return if (pinned == fp) HostKeyRepository.OK else HostKeyRepository.CHANGED
            }
            override fun add(hostkey: HostKey?, ui: UserInfo?) {}
            override fun remove(host: String?, type: String?) {}
            override fun remove(host: String?, type: String?, key: ByteArray?) {}
            override fun getHostKey(): Array<HostKey> = emptyArray()
            override fun getHostKey(host: String?, type: String?): Array<HostKey> = emptyArray()
            override fun getKnownHostsRepositoryID(): String = "mjr-tofu"
        }
        val s = jsch.getSession(profile.user, profile.host, profile.port)
        if (key.isEmpty()) s.setPassword(profile.password)
        s.setConfig("StrictHostKeyChecking", "yes")
        s.setConfig("PreferredAuthentications", "publickey,password,keyboard-interactive")
        s.timeout = 30000
        try {
            s.connect(30000)
        } catch (e: Exception) {
            val msg = e.message ?: "SSH gagal"
            if (msg.contains("HostKey", true) || msg.contains("host key", true)) {
                throw RemoteException(
                    "Host key server berubah. Kalau VM memang baru ter-replace, " +
                    "hapus pin lama di More > Known Hosts, lalu sambung lagi. ($msg)"
                )
            }
            throw RemoteException(msg)
        }
        session = s
        return s
    }

    private fun <T> sftp(block: (ChannelSftp) -> T): T {
        val channel = sshSession().openChannel("sftp") as ChannelSftp
        channel.connect(30000)
        try {
            return block(channel)
        } finally {
            try { channel.disconnect() } catch (e: Exception) {}
        }
    }

    private fun execRaw(command: String): String {
        val channel = sshSession().openChannel("exec") as ChannelExec
        channel.setCommand(command)
        channel.setErrStream(null)
        val input = channel.inputStream
        val err = channel.errStream
        channel.connect(30000)
        val out = ByteArrayOutputStream()
        val buf = ByteArray(8192)
        while (true) {
            var readAny = false
            while (input.available() > 0) {
                val n = input.read(buf, 0, minOf(buf.size, input.available()))
                if (n < 0) break
                out.write(buf, 0, n); readAny = true
            }
            while (err.available() > 0) {
                val n = err.read(buf, 0, minOf(buf.size, err.available()))
                if (n < 0) break
                out.write(buf, 0, n); readAny = true
            }
            if (channel.isClosed) {
                while (input.available() > 0) {
                    val n = input.read(buf); if (n < 0) break; out.write(buf, 0, n)
                }
                break
            }
            if (!readAny) Thread.sleep(30)
        }
        channel.disconnect()
        return out.toString("UTF-8")
    }

    suspend fun run(command: String): String = withContext(Dispatchers.IO) {
        if (profile.isApi) {
            val data = api("POST", "/api/exec",
                JSONObject().put("command", command).toString().toByteArray(Charsets.UTF_8), true)
            String(data, Charsets.UTF_8)
        } else {
            execRaw("{ $command\n} 2>&1; echo \"[exit \$?]\"")
        }
    }

    // ---------- Preflight path ----------

    /**
     * Cek path di VM lewat exec shell: test -e/-d/-f (+ symlink) dan
     * findmnt -rn -M untuk status mounted. Hasil ditandai marker
     * MJR_PATHCHECK supaya gampang diparse dari output exec apa pun
     * (SSH maupun API). Path kosong = tidak ada, tanpa exec.
     */
    suspend fun checkPath(path: String, kind: PathKind = PathKind.ANY): PathCheckResult {
        val clean = path.trim()
        if (clean.isEmpty()) return PathCheckResult(clean, false, false, false, false)
        // \$ di string Kotlin biasa = $ literal untuk shell.
        val cmd = "P=${shellQuote(clean)}; e=0; d=0; f=0; m=0; " +
            "[ -e \"\$P\" ] && e=1; [ -L \"\$P\" ] && e=1; " +
            "[ -d \"\$P\" ] && d=1; [ -f \"\$P\" ] && f=1; " +
            "if command -v findmnt >/dev/null 2>&1 && " +
            "findmnt -rn -M \"\$P\" >/dev/null 2>&1; then m=1; fi; " +
            "echo \"MJR_PATHCHECK exists=\$e isDir=\$d isFile=\$f mounted=\$m\""
        val out = run(cmd)
        val match = Regex(
            "MJR_PATHCHECK exists=([01]) isDir=([01]) isFile=([01]) mounted=([01])"
        ).find(out) ?: throw RemoteException(
            "Cek path $clean gagal (marker MJR_PATHCHECK tidak ada): ${out.trim().take(300)}"
        )
        return PathCheckResult(
            path = clean,
            exists = match.groupValues[1] == "1",
            isDir = match.groupValues[2] == "1",
            isFile = match.groupValues[3] == "1",
            mounted = match.groupValues[4] == "1"
        )
    }

    /** Preflight wajib: path (sesuai [kind]) tidak ada = batalkan operasi. */
    suspend fun requirePath(path: String, kind: PathKind = PathKind.ANY): PathCheckResult {
        val result = checkPath(path, kind)
        if (!result.satisfies(kind)) {
            throw RemoteException("Path TIDAK ADA di VM: ${path.trim()} — dibatalkan")
        }
        return result
    }

    // ---------- File ops ----------

    private fun joinPath(dir: String, name: String): String =
        if (dir.endsWith("/")) dir + name else "$dir/$name"

    private fun parentOf(path: String): String {
        val clean = path.trimEnd('/')
        val idx = clean.lastIndexOf('/')
        return if (idx <= 0) "/" else clean.substring(0, idx)
    }

    private fun baseOf(path: String): String = path.trimEnd('/').substringAfterLast('/')

    suspend fun list(path: String): List<FileEntry> = withContext(Dispatchers.IO) {
        if (profile.isApi) {
            val json = apiJson("GET", "/api/list?path=${queryValue(path)}")
            val items = json.optJSONArray("entries") ?: JSONArray()
            (0 until items.length()).map {
                val o = items.getJSONObject(it)
                FileEntry(
                    o.optString("name"), o.optString("path"),
                    o.optBoolean("isDir", o.optBoolean("isDirectory")),
                    o.optLong("size")
                )
            }
        } else {
            sftp { ch ->
                @Suppress("UNCHECKED_CAST")
                val entries = ch.ls(path) as java.util.Vector<ChannelSftp.LsEntry>
                entries.filter { it.filename != "." && it.filename != ".." }.map {
                    FileEntry(
                        it.filename, joinPath(path, it.filename),
                        it.attrs.isDir, it.attrs.size
                    )
                }
            }
        }
    }

    suspend fun readText(entry: FileEntry): String = withContext(Dispatchers.IO) {
        if (profile.isApi) {
            val json = apiJson("GET", "/api/read?path=${queryValue(entry.path)}")
            json.optString("content", String(api("GET", "/api/download?path=${queryValue(entry.path)}"), Charsets.UTF_8))
        } else {
            sftp { ch -> ch.get(entry.path).use { String(it.readBytes(), Charsets.UTF_8) } }
        }
    }

    suspend fun writeText(path: String, content: String) = withContext(Dispatchers.IO) {
        if (profile.isApi) {
            apiJson("PUT", "/api/write", JSONObject().put("path", path).put("content", content))
        } else {
            sftp { ch -> ch.put(content.byteInputStream(Charsets.UTF_8), path) }
        }
        Unit
    }

    suspend fun mkdir(path: String) = withContext(Dispatchers.IO) {
        if (profile.isApi) apiJson("POST", "/api/mkdir", JSONObject().put("path", path))
        else sftp { it.mkdir(path) }
        Unit
    }

    suspend fun createFile(path: String) = withContext(Dispatchers.IO) {
        if (profile.isApi) apiJson("POST", "/api/create", JSONObject().put("path", path))
        else sftp { ch -> ch.put(ByteArray(0).inputStream(), path) }
        Unit
    }

    suspend fun rename(from: String, to: String) = withContext(Dispatchers.IO) {
        if (profile.isApi) apiJson("POST", "/api/rename", JSONObject().put("from", from).put("to", to))
        else sftp { it.rename(from, to) }
        Unit
    }

    suspend fun delete(path: String) = withContext(Dispatchers.IO) {
        if (profile.isApi) {
            api("DELETE", "/api/delete?path=${queryValue(path)}")
        } else {
            execRaw("rm -rf -- ${shellQuote(path)}")
        }
        Unit
    }

    suspend fun compress(path: String, format: String): String = withContext(Dispatchers.IO) {
        requirePath(path, PathKind.ANY)
        if (profile.isApi) {
            val json = apiJson("POST", "/api/compress",
                JSONObject().put("path", path).put("format", format))
            json.optString("path", "$path.$format")
        } else {
            val parent = parentOf(path)
            val base = baseOf(path)
            // Folder apa pun bisa di-compress (termasuk /opt dan
            // subfolder EROFS); root "/" sendiri tidak.
            if (base.isEmpty() || path == "/")
                throw RemoteException("Folder root tidak bisa di-compress")
            val ext = if (format == "zip") "zip" else "tar.gz"
            // Folder EROFS: arsip di sebelah sumber gagal ditulis,
            // fallback ke ~/workspace/backup-erofs yang writable.
            val cmd = """
                PARENT=${shellQuote(parent)}; BASE=${shellQuote(base)}
                if [ -w "${'$'}PARENT" ]; then OUT="${'$'}PARENT/${'$'}BASE.$ext"; else
                  mkdir -p /home/hatch/workspace/backup-erofs
                  OUT="/home/hatch/workspace/backup-erofs/${'$'}BASE-$(date +%Y%m%d-%H%M%S).$ext"
                fi
                if [ "$ext" = "zip" ]; then
                  cd "${'$'}PARENT" && zip -qr "${'$'}OUT" "${'$'}BASE"
                else
                  tar -czf "${'$'}OUT" -C "${'$'}PARENT" "${'$'}BASE"
                fi && echo "${'$'}OUT"
            """.trimIndent()
            val out = execRaw(cmd).trim().lines().lastOrNull()?.trim().orEmpty()
            if (out.isEmpty()) throw RemoteException("Compress gagal")
            out
        }
    }

    // Decompress semua isi arsip ke folder di sebelahnya (nama arsip
    // tanpa ekstensi); induk EROFS -> fallback ~/workspace/decompress.
    suspend fun extract(path: String): String = withContext(Dispatchers.IO) {
        requirePath(path, PathKind.FILE)
        if (profile.isApi) {
            apiJson("POST", "/api/extract", JSONObject().put("path", path))
            val parent = parentOf(path)
            val stem = archiveStem(path.substringAfterLast('/'))
            if (parent == "/") "/$stem" else "$parent/$stem"
        } else {
            val script = """
                SRC=${shellQuote(path)}
                PARENT=${'$'}(dirname "${'$'}SRC"); BASE=${'$'}(basename "${'$'}SRC")
                STEM="${'$'}BASE"
                for ext in .tar.gz .tar.xz .tar.bz2 .tgz .zip .tar .gz .7z .rar; do
                  case "${'$'}(printf %s "${'$'}BASE" | tr '[:upper:]' '[:lower:]')" in
                    *${'$'}ext) STEM=${'$'}(printf %s "${'$'}BASE" | sed "s/${'$'}ext\${'$'}//I"); break;;
                  esac
                done
                DEST="${'$'}PARENT/${'$'}STEM"
                if [ ! -w "${'$'}PARENT" ]; then DEST="/home/hatch/workspace/decompress/${'$'}STEM"; fi
                mkdir -p "${'$'}DEST" || exit 1
                LOWER=${'$'}(printf %s "${'$'}BASE" | tr '[:upper:]' '[:lower:]')
                case "${'$'}LOWER" in
                  *.zip)
                    command -v unzip >/dev/null || { echo "Tool unzip tidak ada di server" >&2; exit 1; }
                    unzip -oq "${'$'}SRC" -d "${'$'}DEST" ;;
                  *.tar.gz|*.tgz|*.tar.xz|*.tar.bz2|*.tar)
                    tar -xf "${'$'}SRC" -C "${'$'}DEST" ;;
                  *.gz)
                    command -v gzip >/dev/null || { echo "Tool gzip tidak ada di server" >&2; exit 1; }
                    gzip -dc "${'$'}SRC" > "${'$'}DEST/${'$'}STEM" ;;
                  *.7z)
                    if command -v 7z >/dev/null; then 7z x -y -o"${'$'}DEST" "${'$'}SRC" >/dev/null
                    elif command -v 7za >/dev/null; then 7za x -y -o"${'$'}DEST" "${'$'}SRC" >/dev/null
                    else echo "Tool 7z tidak ada di server" >&2; exit 1; fi ;;
                  *.rar)
                    if command -v unrar >/dev/null; then unrar x -o+ "${'$'}SRC" "${'$'}DEST/" >/dev/null
                    elif command -v 7z >/dev/null; then 7z x -y -o"${'$'}DEST" "${'$'}SRC" >/dev/null
                    else echo "Tool unrar/7z tidak ada di server" >&2; exit 1; fi ;;
                  *) echo "Format arsip tidak dikenal: ${'$'}BASE" >&2; exit 1 ;;
                esac || exit 1
                echo "${'$'}DEST"
            """.trimIndent()
            val b64 = Base64.encodeToString(script.toByteArray(), Base64.NO_WRAP)
            val out = execRaw("{ echo $b64 | base64 -d | /bin/sh; } 2>&1; echo \"[exit \$?]\"")
            val lines = out.trim().lines()
            if (lines.lastOrNull()?.contains("[exit 0]") != true) {
                throw RemoteException(lines.dropLast(1).joinToString("\n").trim())
            }
            lines.dropLast(1).lastOrNull()?.trim().orEmpty()
        }
    }

    // Restore/Timpa Folder EROFS: ekstrak arsip/folder copy ke copy
    // ~/workspace/bindmount/<nama-target>, active.json, mount --bind
    // menimpa folder target read-only. Mengembalikan log.
    suspend fun restoreArchive(path: String, target: String): String =
        withContext(Dispatchers.IO) {
            requirePath(path, PathKind.ANY)
            requirePath(target, PathKind.DIR)
            val b64 = "aW1wb3J0IGpzb24sIG9zLCBzaHV0aWwsIHN1YnByb2Nlc3MsIHN5cwpmcm9tIHBhdGhsaWIgaW1wb3J0IFBhdGgKCkFSQ0hJVkUgPSBQYXRoKHN5cy5hcmd2WzFdKTsgVEFSR0VUID0gUGF0aChzeXMuYXJndlsyXSkKSE9NRSA9IFBhdGgoIi9ob21lL2hhdGNoIikKU1RBVEUgPSBIT01FIC8gIndvcmtzcGFjZS9iaW5kbW91bnQiCkNPUFkgPSBTVEFURSAvIFRBUkdFVC5uYW1lCgpkZWYgZmFpbChtc2cpOgogICAgcHJpbnQoIlJFU1RPUkUgR0FHQUw6ICIgKyBtc2cpOyBzeXMuZXhpdCgxKQoKaWYgbm90IFRBUkdFVC5pc19hYnNvbHV0ZSgpOgogICAgZmFpbCgiUGF0aCBmb2xkZXIgdGFyZ2V0IGhhcnVzIGFic29sdXQ6ICVzIiAlIFRBUkdFVCkKaWYgbm90IFRBUkdFVC5pc19kaXIoKToKICAgIGZhaWwoIkZvbGRlciB0YXJnZXQgdGlkYWsgYWRhIGRpIFZNOiAlcyAoYmluZCBtb3VudCBidXR1aCBmb2xkZXIgdGFyZ2V0IHlhbmcgc3VkYWggYWRhOyBkaSBFUk9GUyB0aWRhayBiaXNhIGRpYnVhdCBiYXJ1KSIgJSBUQVJHRVQpCmlmIG5vdCBBUkNISVZFLmV4aXN0cygpOgogICAgZmFpbCgiQXJzaXAvZm9sZGVyIHN1bWJlciB0aWRhayBhZGE6ICVzIiAlIEFSQ0hJVkUpCmlmIEFSQ0hJVkUucmVzb2x2ZSgpID09IFRBUkdFVC5yZXNvbHZlKCkgb3IgQ09QWS5yZXNvbHZlKCkgPT0gVEFSR0VULnJlc29sdmUoKToKICAgIGZhaWwoIlN1bWJlci9jb3B5IHNhbWEgZGVuZ2FuIHRhcmdldCwgZGliYXRhbGthbi4iKQoKU1RBVEUubWtkaXIocGFyZW50cz1UcnVlLCBleGlzdF9vaz1UcnVlKQpzdGFnaW5nID0gU1RBVEUgLyAoIi5yZXN0b3JlLXN0YWdpbmctJXMtJWQiICUgKFRBUkdFVC5uYW1lLCBvcy5nZXRwaWQoKSkpCnNodXRpbC5ybXRyZWUoc3RhZ2luZywgaWdub3JlX2Vycm9ycz1UcnVlKQpzdGFnaW5nLm1rZGlyKHBhcmVudHM9VHJ1ZSkKCmRlZiBydW4oY21kKToKICAgIHIgPSBzdWJwcm9jZXNzLnJ1bihjbWQsIGNhcHR1cmVfb3V0cHV0PVRydWUsIHRleHQ9VHJ1ZSkKICAgIGlmIHIucmV0dXJuY29kZSAhPSAwOgogICAgICAgIGZhaWwoIlBlcmludGFoIGdhZ2FsOiAlc1xuJXMiICUgKCIgIi5qb2luKGNtZCksIChyLnN0ZG91dCArIHIuc3RkZXJyKS5zdHJpcCgpKSkKICAgIHJldHVybiByLnN0ZG91dAoKdHJ5OgogICAgaWYgQVJDSElWRS5pc19kaXIoKToKICAgICAgICBzaHV0aWwuY29weXRyZWUoQVJDSElWRSwgc3RhZ2luZywgZGlyc19leGlzdF9vaz1UcnVlKQogICAgZWxzZToKICAgICAgICBsb3dlciA9IEFSQ0hJVkUubmFtZS5sb3dlcigpCiAgICAgICAgaWYgbG93ZXIuZW5kc3dpdGgoIi56aXAiKToKICAgICAgICAgICAgaWYgbm90IHNodXRpbC53aGljaCgidW56aXAiKTogZmFpbCgiVG9vbCB1bnppcCB0aWRhayBhZGEgZGkgc2VydmVyIikKICAgICAgICAgICAgcnVuKFsidW56aXAiLCAiLW9xIiwgc3RyKEFSQ0hJVkUpLCAiLWQiLCBzdHIoc3RhZ2luZyldKQogICAgICAgIGVsaWYgbG93ZXIuZW5kc3dpdGgoKCIudGFyLmd6IiwgIi50Z3oiLCAiLnRhci54eiIsICIudGFyLmJ6MiIsICIudGFyIikpOgogICAgICAgICAgICBydW4oWyJ0YXIiLCAiLXhmIiwgc3RyKEFSQ0hJVkUpLCAiLUMiLCBzdHIoc3RhZ2luZyldKQogICAgICAgIGVsaWYgbG93ZXIuZW5kc3dpdGgoIi5neiIpOgogICAgICAgICAgICBpZiBub3Qgc2h1dGlsLndoaWNoKCJnemlwIik6IGZhaWwoIlRvb2wgZ3ppcCB0aWRhayBhZGEgZGkgc2VydmVyIikKICAgICAgICAgICAgb3V0ID0gc3RhZ2luZyAvIEFSQ0hJVkUubmFtZVs6LTNdCiAgICAgICAgICAgIHdpdGggb3BlbihvdXQsICJ3YiIpIGFzIGY6CiAgICAgICAgICAgICAgICByID0gc3VicHJvY2Vzcy5ydW4oWyJnemlwIiwgIi1kYyIsIHN0cihBUkNISVZFKV0sIHN0ZG91dD1mLCBzdGRlcnI9c3VicHJvY2Vzcy5QSVBFLCB0ZXh0PVRydWUpCiAgICAgICAgICAgIGlmIHIucmV0dXJuY29kZSAhPSAwOiBmYWlsKCJnemlwIGdhZ2FsOiAiICsgci5zdGRlcnIuc3RyaXAoKSkKICAgICAgICBlbGlmIGxvd2VyLmVuZHN3aXRoKCIuN3oiKToKICAgICAgICAgICAgdG9vbCA9IHNodXRpbC53aGljaCgiN3oiKSBvciBzaHV0aWwud2hpY2goIjd6YSIpCiAgICAgICAgICAgIGlmIG5vdCB0b29sOiBmYWlsKCJUb29sIDd6IHRpZGFrIGFkYSBkaSBzZXJ2ZXIiKQogICAgICAgICAgICBydW4oW3Rvb2wsICJ4IiwgIi15IiwgIi1vIiArIHN0cihzdGFnaW5nKSwgc3RyKEFSQ0hJVkUpXSkKICAgICAgICBlbGlmIGxvd2VyLmVuZHN3aXRoKCIucmFyIik6CiAgICAgICAgICAgIGlmIHNodXRpbC53aGljaCgidW5yYXIiKToKICAgICAgICAgICAgICAgIHJ1bihbInVucmFyIiwgIngiLCAiLW8rIiwgc3RyKEFSQ0hJVkUpLCBzdHIoc3RhZ2luZykgKyAiLyJdKQogICAgICAgICAgICBlbGlmIHNodXRpbC53aGljaCgiN3oiKToKICAgICAgICAgICAgICAgIHJ1bihbIjd6IiwgIngiLCAiLXkiLCAiLW8iICsgc3RyKHN0YWdpbmcpLCBzdHIoQVJDSElWRSldKQogICAgICAgICAgICBlbHNlOgogICAgICAgICAgICAgICAgZmFpbCgiVG9vbCB1bnJhci83eiB0aWRhayBhZGEgZGkgc2VydmVyIikKICAgICAgICBlbHNlOgogICAgICAgICAgICBmYWlsKCJGb3JtYXQgYXJzaXAgdGlkYWsgZGlrZW5hbDogIiArIEFSQ0hJVkUubmFtZSkKCiAgICAjIE5vcm1hbGlzYXNpIGZvbGRlciBwZW1idW5na3VzOiBhcnNpcCBiYWNrdXAgYmVyaXNpIHNhdHUgZm9sZGVyCiAgICAjIChtaXMuIHByb21wdHMvLi4uKSAtPiBpc2lueWEgeWFuZyBqYWRpIGlzaSBjb3B5LCBidWthbiBiZXJzYXJhbmcuCiAgICBlbnRyaWVzID0gW3AgZm9yIHAgaW4gc3RhZ2luZy5pdGVyZGlyKCkgaWYgcC5uYW1lICE9ICJfX01BQ09TWCJdCiAgICBpZiBsZW4oZW50cmllcykgPT0gMSBhbmQgZW50cmllc1swXS5pc19kaXIoKToKICAgICAgICB3cmFwcGVyID0gZW50cmllc1swXQogICAgICAgIHByaW50KCJGb2xkZXIgcGVtYnVuZ2t1cyAlcyBkaWJ1a2EgKG5vcm1hbGlzYXNpKS4iICUgd3JhcHBlci5uYW1lKQogICAgICAgIGlubmVyID0gU1RBVEUgLyAoIi5yZXN0b3JlLWlubmVyLSVkIiAlIG9zLmdldHBpZCgpKQogICAgICAgIHNodXRpbC5ybXRyZWUoaW5uZXIsIGlnbm9yZV9lcnJvcnM9VHJ1ZSkKICAgICAgICBzaHV0aWwubW92ZShzdHIod3JhcHBlciksIHN0cihpbm5lcikpCiAgICAgICAgc2h1dGlsLnJtdHJlZShzdGFnaW5nKQogICAgICAgIHNodXRpbC5tb3ZlKHN0cihpbm5lciksIHN0cihzdGFnaW5nKSkKCiAgICBkZWYgcHJpdmlsZWdlZChjbWQpOgogICAgICAgIGlmIG9zLmdldHVpZCgpID09IDA6CiAgICAgICAgICAgIHJldHVybiBydW4oY21kKQogICAgICAgIGlmIHNodXRpbC53aGljaCgic3VkbyIpOgogICAgICAgICAgICByZXR1cm4gcnVuKFsic3VkbyIsICItbiJdICsgY21kKQogICAgICAgIGZhaWwoIkJ1dHVoIHJvb3Qvc3VkbyB1bnR1ayBtb3VudCwgdXNlciBpbmkgYnVrYW4gcm9vdCBkYW4gc3VkbyB0aWRhayBhZGEuIikKCiAgICBtb3VudGVkID0gc3VicHJvY2Vzcy5ydW4oWyJmaW5kbW50IiwgIi1ybiIsICItTSIsIHN0cihUQVJHRVQpXSwKICAgICAgICAgICAgICAgICAgICAgICAgICAgICBjYXB0dXJlX291dHB1dD1UcnVlLCB0ZXh0PVRydWUpLnJldHVybmNvZGUgPT0gMAogICAgaWYgbW91bnRlZDoKICAgICAgICBwcml2aWxlZ2VkKFsidW1vdW50Iiwgc3RyKFRBUkdFVCldKQogICAgICAgIHByaW50KCJNb3VudCBsYW1hIGRpICVzIGRpbGVwYXMuIiAlIFRBUkdFVCkKCiAgICBzaHV0aWwucm10cmVlKENPUFksIGlnbm9yZV9lcnJvcnM9VHJ1ZSkKICAgIGlmIENPUFkuZXhpc3RzKCkgb3IgQ09QWS5pc19zeW1saW5rKCk6CiAgICAgICAgQ09QWS51bmxpbmsoKQogICAgc2h1dGlsLm1vdmUoc3RyKHN0YWdpbmcpLCBzdHIoQ09QWSkpCgogICAgc3RhdGVfanNvbiA9IFNUQVRFIC8gImFjdGl2ZS5qc29uIgogICAgaXRlbXMgPSBbXQogICAgaWYgc3RhdGVfanNvbi5leGlzdHMoKToKICAgICAgICB0cnk6CiAgICAgICAgICAgIGl0ZW1zID0ganNvbi5sb2FkcyhzdGF0ZV9qc29uLnJlYWRfdGV4dCgpKQogICAgICAgIGV4Y2VwdCBFeGNlcHRpb246CiAgICAgICAgICAgIGl0ZW1zID0gW10KICAgIGl0ZW1zID0gW2kgZm9yIGkgaW4gaXRlbXMgaWYgaXNpbnN0YW5jZShpLCBkaWN0KQogICAgICAgICAgICAgYW5kICJcXCIgbm90IGluIHN0cihpLmdldCgicGF0aCIsICIiKSkKICAgICAgICAgICAgIGFuZCBpLmdldCgicGF0aCIpICE9IHN0cihUQVJHRVQpXQogICAgaXRlbXMuYXBwZW5kKHsicGF0aCI6IHN0cihUQVJHRVQpLCAiY29weSI6IHN0cihDT1BZKX0pCiAgICBzdGF0ZV9qc29uLndyaXRlX3RleHQoanNvbi5kdW1wcyhpdGVtcywgaW5kZW50PTIpKQoKICAgIHByaXZpbGVnZWQoWyJtb3VudCIsICItLWJpbmQiLCBzdHIoQ09QWSksIHN0cihUQVJHRVQpXSkKICAgIGZtID0gcnVuKFsiZmluZG1udCIsICItcm4iLCAiLU0iLCBzdHIoVEFSR0VUKV0pLnN0cmlwKCkKICAgIGNvdW50ID0gc3VtKGxlbihmaWxlcykgZm9yIF8sIF8sIGZpbGVzIGluIG9zLndhbGsoVEFSR0VUKSkKICAgIHByaW50KCJSRVNUT1JFIE9LOiAlcyAtPiAlcyIgJSAoQVJDSElWRSwgVEFSR0VUKSkKICAgIHByaW50KCJjb3B5PSVzIiAlIENPUFkpCiAgICBwcmludCgiZmlsZXM9JWQiICUgY291bnQpCiAgICBwcmludChmbSkKZmluYWxseToKICAgIHNodXRpbC5ybXRyZWUoc3RhZ2luZywgaWdub3JlX2Vycm9ycz1UcnVlKQo="
            val cmd = "echo $b64 | base64 -d > /tmp/mjr_restore.py && " +
                "python3 /tmp/mjr_restore.py ${shellQuote(path)} ${shellQuote(target)}; " +
                "echo \"[exit \$?]\""
            val out = if (profile.isApi) {
                apiJson("POST", "/api/exec", JSONObject().put("command", cmd)).toString()
            } else {
                execRaw(cmd)
            }
            val log = out.lines().filter { !it.contains("[exit ") }
                .joinToString("\n").trim()
            if (!log.contains("RESTORE OK")) {
                throw RemoteException(log.ifEmpty { "Restore gagal tanpa log." })
            }
            log
        }

    // Lihat isi arsip TANPA decompress.
    suspend fun listArchive(path: String): String = withContext(Dispatchers.IO) {
        requirePath(path, PathKind.FILE)
        if (profile.isApi) {
            throw RemoteException(
                "Lihat isi arsip lewat API belum didukung, pakai profil SFTP/SSH."
            )
        }
        val script = """
            SRC=${shellQuote(path)}
            LOWER=${'$'}(printf %s "${'$'}SRC" | tr '[:upper:]' '[:lower:]')
            case "${'$'}LOWER" in
              *.zip)
                command -v unzip >/dev/null || { echo "Tool unzip tidak ada di server" >&2; exit 1; }
                unzip -l "${'$'}SRC" ;;
              *.tar.gz|*.tgz|*.tar.xz|*.tar.bz2|*.tar)
                tar -tvf "${'$'}SRC" ;;
              *.gz)
                command -v gzip >/dev/null || { echo "Tool gzip tidak ada di server" >&2; exit 1; }
                gzip -lv "${'$'}SRC" ;;
              *.7z)
                if command -v 7z >/dev/null; then 7z l "${'$'}SRC"
                elif command -v 7za >/dev/null; then 7za l "${'$'}SRC"
                else echo "Tool 7z tidak ada di server" >&2; exit 1; fi ;;
              *.rar)
                if command -v unrar >/dev/null; then unrar l "${'$'}SRC"
                elif command -v 7z >/dev/null; then 7z l "${'$'}SRC"
                else echo "Tool unrar/7z tidak ada di server" >&2; exit 1; fi ;;
              *) echo "Format arsip tidak dikenal" >&2; exit 1 ;;
            esac
        """.trimIndent()
        val b64 = Base64.encodeToString(script.toByteArray(), Base64.NO_WRAP)
        val out = execRaw("{ echo $b64 | base64 -d | /bin/sh; } 2>&1; echo \"[exit \$?]\"")
        val lines = out.trim().lines()
        if (lines.lastOrNull()?.contains("[exit 0]") != true) {
            throw RemoteException(lines.dropLast(1).joinToString("\n").trim())
        }
        lines.dropLast(1).joinToString("\n")
    }

    suspend fun moveCopy(path: String, dest: String, move: Boolean) = withContext(Dispatchers.IO) {
        if (profile.isApi) {
            apiJson("POST", if (move) "/api/move" else "/api/copy",
                JSONObject().put("path", path).put("dest", dest))
        } else {
            execRaw("${if (move) "mv" else "cp -a"} -- ${shellQuote(path)} ${shellQuote(dest)}")
        }
        Unit
    }

    suspend fun duplicate(path: String) = withContext(Dispatchers.IO) {
        val dest = path.trimEnd('/') + " copy"
        if (profile.isApi) {
            apiJson("POST", "/api/copy", JSONObject().put("path", path).put("dest", dest))
        } else {
            execRaw("cp -a -- ${shellQuote(path)} ${shellQuote(dest)}")
        }
        Unit
    }

    suspend fun downloadData(path: String): ByteArray = withContext(Dispatchers.IO) {
        if (profile.isApi) api("GET", "/api/download?path=${queryValue(path)}")
        else sftp { ch -> ch.get(path).use { it.readBytes() } }
    }

    suspend fun searchFiles(root: String, query: String): List<FileEntry> = withContext(Dispatchers.IO) {
        if (profile.isApi) {
            val json = apiJson("GET", "/api/search?path=${queryValue(root)}&q=${queryValue(query)}")
            val items = json.optJSONArray("entries") ?: json.optJSONArray("results") ?: JSONArray()
            (0 until items.length()).map {
                val o = items.getJSONObject(it)
                FileEntry(o.optString("name"), o.optString("path"), o.optBoolean("isDir"), o.optLong("size"))
            }
        } else {
            val out = execRaw(
                "find ${shellQuote(root)} -maxdepth 6 -iname ${shellQuote("*$query*")} " +
                "-printf '%y\\t%s\\t%p\\n' 2>/dev/null | head -200"
            )
            parseFind(out)
        }
    }

    suspend fun grepFiles(root: String, query: String): List<Pair<FileEntry, String>> =
        withContext(Dispatchers.IO) {
            if (profile.isApi) {
                val json = apiJson("GET", "/api/grep?path=${queryValue(root)}&q=${queryValue(query)}")
                val items = json.optJSONArray("results") ?: JSONArray()
                (0 until items.length()).map {
                    val o = items.getJSONObject(it)
                    val p = o.optString("path")
                    FileEntry(baseOf(p), p, false, o.optLong("size")) to o.optString("snippet", o.optString("line"))
                }
            } else {
                val out = execRaw(
                    "grep -rIn --max-count=1 -e ${shellQuote(query)} ${shellQuote(root)} 2>/dev/null | head -100"
                )
                out.lines().filter { it.contains(':') }.map {
                    val parts = it.split(":", limit = 3)
                    val p = parts[0]
                    FileEntry(baseOf(p), p, false, 0) to (parts.getOrNull(2)?.trim() ?: "")
                }
            }
        }

    private fun parseFind(out: String): List<FileEntry> =
        out.lines().mapNotNull { line ->
            val parts = line.split("\t", limit = 3)
            if (parts.size < 3) null
            else FileEntry(baseOf(parts[2]), parts[2], parts[0] == "d", parts[1].toLongOrNull() ?: 0)
        }

    suspend fun info(path: String): String = withContext(Dispatchers.IO) {
        if (profile.isApi) {
            String(api("GET", "/api/info?path=${queryValue(path)}"), Charsets.UTF_8)
        } else {
            execRaw("ls -lad -- ${shellQuote(path)}; du -sh -- ${shellQuote(path)} 2>/dev/null; stat -- ${shellQuote(path)} 2>/dev/null")
        }
    }

    suspend fun chmod(path: String, mode: String) = withContext(Dispatchers.IO) {
        if (profile.isApi) {
            apiJson("POST", "/api/chmod", JSONObject().put("path", path).put("mode", mode))
        } else {
            execRaw("chmod ${shellQuote(mode)} -- ${shellQuote(path)}")
        }
        Unit
    }

    suspend fun upload(data: ByteArray, path: String) = withContext(Dispatchers.IO) {
        if (profile.isApi) {
            api("PUT", "/api/upload?path=${queryValue(path)}", data)
        } else {
            sftp { ch -> ch.put(data.inputStream(), path) }
        }
        Unit
    }

    // ---------- Bind mount / Timpa ----------

    suspend fun bindMounts(): List<String> = withContext(Dispatchers.IO) {
        if (profile.isApi) {
            val json = apiJson("GET", "/api/bindmounts")
            val arr = json.optJSONArray("mounts") ?: JSONArray()
            (0 until arr.length()).map {
                val o = arr.optJSONObject(it)
                o?.optString("path") ?: arr.optString(it)
            }
        } else {
            execRaw("cat /home/hatch/workspace/bindmount/active.json 2>/dev/null")
                .let { text ->
                    try {
                        val arr = JSONArray(text.trim())
                        (0 until arr.length()).map { arr.getJSONObject(it).optString("path") }
                    } catch (e: Exception) { emptyList() }
                }
        }
    }

    suspend fun bindMount(path: String): String = withContext(Dispatchers.IO) {
        if (profile.isApi) {
            val json = apiJson("POST", "/api/bindmount", JSONObject().put("path", path))
            "Terpasang. Salinan persisten: ${json.optString("copy", "-")}"
        } else {
            val base = baseOf(path)
            execRaw(
                "mkdir -p /home/hatch/workspace/bindmount && " +
                "cp -a -- ${shellQuote(path)} ${shellQuote("/home/hatch/workspace/bindmount/$base")} && " +
                "mount --bind ${shellQuote("/home/hatch/workspace/bindmount/$base")} ${shellQuote(path)} && " +
                "findmnt -rn -T ${shellQuote(path)}"
            )
        }
    }

    suspend fun unbind(path: String) = withContext(Dispatchers.IO) {
        if (profile.isApi) apiJson("POST", "/api/unbind", JSONObject().put("path", path))
        else execRaw("umount -- ${shellQuote(path)}")
        Unit
    }

    private fun pythonString(value: String): String {
        // JSONObject.quote meng-escape / menjadi \/ di sebagian impl;
        // di literal Python itu mempertahankan backslash. Kembalikan.
        return JSONObject.quote(value).replace("\\/", "/")
    }

    suspend fun patchBindmountFile(
        targetPath: String, content: String,
        homeDir: String = "", remount: Boolean = true
    ): String = withContext(Dispatchers.IO) {
        var cleanTarget = targetPath.trim()
        if (!cleanTarget.startsWith("/") && cleanTarget.isNotEmpty()) cleanTarget = "/$cleanTarget"
        if (!cleanTarget.startsWith("/")) throw RemoteException("Target path harus diawali '/'")
        val home = homeDir.trim().ifEmpty { "/home/hatch" }
        val baseName = baseOf(cleanTarget)
        val stem = baseName.substringBeforeLast('.', baseName)
        val ext = baseName.substringAfterLast('.', "")
        val backupName = stem + "ori" + (if (ext.isEmpty()) "" else ".$ext") + ".orig"
        val b64 = Base64.encodeToString(content.toByteArray(Charsets.UTF_8), Base64.NO_WRAP)
        val script = """
cat > /tmp/mjr_patch_bindmount.py <<'PYEOF'
import base64, hashlib, json, os, socket, subprocess, sys
from pathlib import Path
TARGET = Path(${pythonString(cleanTarget)})
HOME_DIR = Path(sys.argv[1] if len(sys.argv) > 1 else "/home/hatch")
STATE_DIR = HOME_DIR / "workspace" / "bindmount"
STATE_JSON = STATE_DIR / "active.json"
COPY = STATE_DIR / ${pythonString(baseName)}
BACKUP = HOME_DIR / "workspace" / "hatch-patch-backup" / ${pythonString(backupName)}
STATE_DIR.mkdir(parents=True, exist_ok=True)
BACKUP.parent.mkdir(parents=True, exist_ok=True)
if not BACKUP.exists() and TARGET.exists() and TARGET.is_file():
    BACKUP.write_bytes(TARGET.read_bytes())
TEXT = base64.b64decode(${pythonString(b64)}).decode("utf-8")
COPY.write_text(TEXT.lstrip())
assert TARGET.is_absolute(), "TARGET harus path absolut: " + str(TARGET)
try:
    raw_items = json.loads(STATE_JSON.read_text())
except Exception:
    raw_items = []
items = []
for i in raw_items:
    if not isinstance(i, dict):
        continue
    old = str(i.get("path", ""))
    if chr(92) in old:
        stray = Path(old)
        if not stray.is_absolute():
            stray = Path.cwd() / stray
        subprocess.run(["umount", str(stray)], capture_output=True)
        try:
            stray.unlink()
        except Exception:
            pass
        continue
    if old != str(TARGET):
        items.append(i)
items.append({"path": str(TARGET), "copy": str(COPY)})
STATE_JSON.write_text(json.dumps(items, indent=2) + "\n")
if ${if (remount) "True" else "False"}:
    TARGET.parent.mkdir(parents=True, exist_ok=True)
    if not TARGET.exists():
        TARGET.touch()
    if subprocess.run(["findmnt", "-rn", "-M", str(TARGET)], capture_output=True).returncode == 0:
        subprocess.run(["umount", str(TARGET)], check=False)
    subprocess.run(["mount", "--bind", str(COPY), str(TARGET)], check=True)
    print(subprocess.check_output(["findmnt", "-rn", "-T", str(TARGET)], text=True).strip())
else:
    print("Copy tertulis, mount dilewati: " + str(COPY))
try:
    ns = os.readlink("/proc/self/ns/mnt")
except Exception:
    ns = "?"
def sha(path):
    try:
        return hashlib.sha256(path.read_bytes()).hexdigest()[:12]
    except Exception:
        return "-"
print("MJR_DIAG host=" + socket.gethostname() + " uid=" + str(os.getuid()) +
      " home=" + str(HOME_DIR) + " ns=" + ns + " target=" + str(TARGET) +
      " copy=" + str(COPY) +
      " target_size=" + str(TARGET.stat().st_size if TARGET.exists() else -1) +
      " copy_size=" + str(COPY.stat().st_size if COPY.exists() else -1) +
      " target_sha=" + sha(TARGET) + " copy_sha=" + sha(COPY))
print("MJR_PATCH_OK")
PYEOF
if [ "${'$'}(id -u)" = "0" ]; then
  python3 /tmp/mjr_patch_bindmount.py ${shellQuote(home)}
else
  sudo -n python3 /tmp/mjr_patch_bindmount.py ${shellQuote(home)}
fi
""".trimIndent()
        val output = if (profile.isApi) {
            val data = api("POST", "/api/exec",
                JSONObject().put("command", script).toString().toByteArray(Charsets.UTF_8), true)
            String(data, Charsets.UTF_8)
        } else {
            val encoded = Base64.encodeToString(script.toByteArray(Charsets.UTF_8), Base64.NO_WRAP)
            execRaw("echo $encoded | base64 -d | /bin/sh")
        }
        if (!output.contains("MJR_PATCH_OK")) {
            throw RemoteException("Patch bindmount gagal: ${output.trim()}")
        }
        output.replace("MJR_PATCH_OK", "").trim()
    }

    suspend fun patchBindmountFolder(script: SavedScript): String = withContext(Dispatchers.IO) {
        // Bindmount folder hanya bila target sudah ada di VM (di EROFS
        // folder target tidak bisa dibuat baru).
        requirePath(script.targetPath, PathKind.DIR)
        val payload = JSONObject()
            .put("folder", script.fileName)
            .put("target", script.targetPath.trim())
            .put("files", JSONArray().also { arr ->
                for (f in script.folderFiles) {
                    arr.put(JSONObject().put("relativePath", f.relativePath).put("content", f.content))
                }
            })
        val b64 = Base64.encodeToString(payload.toString().toByteArray(Charsets.UTF_8), Base64.NO_WRAP)
        val cmd = """
cat > /tmp/mjr_patch_folder.py <<'PYEOF'
import base64, json, subprocess
from pathlib import Path
P = json.loads(base64.b64decode("$b64"))
HOME = Path("/home/hatch")
STATE = HOME / "workspace" / "bindmount"
COPY = STATE / P["folder"]
TARGET = Path(P["target"])
assert TARGET.is_absolute(), "TARGET harus path absolut"
for f in P["files"]:
    dest = COPY / f["relativePath"]
    dest.parent.mkdir(parents=True, exist_ok=True)
    dest.write_text(f["content"])
STATE.mkdir(parents=True, exist_ok=True)
sj = STATE / "active.json"
try:
    items = json.loads(sj.read_text())
except Exception:
    items = []
items = [i for i in items if i.get("path") != str(TARGET) and chr(92) not in i.get("path", "")]
items.append({"path": str(TARGET), "copy": str(COPY)})
sj.write_text(json.dumps(items, indent=2) + "\n")
if not TARGET.exists():
    TARGET.mkdir(parents=True, exist_ok=True)
mounted = subprocess.run(["findmnt", "-rn", "-M", str(TARGET)], capture_output=True, text=True)
if mounted.stdout.strip():
    subprocess.run(["umount", str(TARGET)], check=True)
subprocess.run(["mount", "--bind", str(COPY), str(TARGET)], check=True)
out = subprocess.run(["findmnt", "-rn", "-T", str(TARGET)], capture_output=True, text=True)
print(out.stdout.strip())
print("MJR_FOLDER_OK files=%d target=%s" % (len(P["files"]), TARGET))
for f in P["files"]:
    print(" -", f["relativePath"])
PYEOF
if [ "${'$'}(id -u)" = "0" ]; then python3 /tmp/mjr_patch_folder.py; else sudo -n python3 /tmp/mjr_patch_folder.py; fi
""".trimIndent()
        val output = if (profile.isApi) {
            val data = api("POST", "/api/exec",
                JSONObject().put("command", cmd).toString().toByteArray(Charsets.UTF_8), true)
            String(data, Charsets.UTF_8)
        } else {
            val encoded = Base64.encodeToString(cmd.toByteArray(Charsets.UTF_8), Base64.NO_WRAP)
            execRaw("echo $encoded | base64 -d | /bin/sh")
        }
        if (!output.contains("MJR_FOLDER_OK")) {
            throw RemoteException("Timpa folder gagal: ${output.trim()}")
        }
        output.trim()
    }

    // ---------- Safety templates ----------

    suspend fun fetchTemplates(): List<BindmountTemplateStatus> = withContext(Dispatchers.IO) {
        if (profile.isApi) {
            val json = apiJson("GET", "/api/bindmount/templates")
            val arr = json.optJSONArray("templates") ?: json.optJSONArray("items") ?: JSONArray()
            (0 until arr.length()).map {
                val o = arr.getJSONObject(it)
                BindmountTemplateStatus(
                    o.optString("key"), o.optString("target"), o.optString("template"),
                    o.optBoolean("templateExists"), o.optString("copy"),
                    o.optBoolean("copyExists"), o.optBoolean("inActiveJson"),
                    o.optBoolean("mounted")
                )
            }
        } else {
            emptyList()
        }
    }

    suspend fun applyTemplates(
        presets: List<SafetyBindmountPreset>, remount: Boolean = true
    ): Int = withContext(Dispatchers.IO) {
        if (profile.isApi) {
            val body = JSONObject()
                .put("presets", JSONArray(presets.map { it.key }))
                .put("remount", remount)
            val json = apiJson("POST", "/api/bindmount/templates", body)
            json.optInt("applied", presets.size)
        } else {
            execRaw("bash /home/hatch/workspace/tools/restore-bindmount.sh")
            presets.size
        }
    }

    suspend fun revertTemplates(presets: List<SafetyBindmountPreset>): Int =
        withContext(Dispatchers.IO) {
            if (profile.isApi) {
                val body = JSONObject().put("presets", JSONArray(presets.map { it.key }))
                val json = apiJson("POST", "/api/bindmount/templates/revert", body)
                json.optInt("reverted", presets.size)
            } else {
                for (preset in presets) {
                    execRaw(
                        "python3 -c \"import json,subprocess; " +
                        "items=json.load(open('/home/hatch/workspace/bindmount/active.json')); " +
                        "[subprocess.run(['umount',i['path']]) for i in items if i['path'].endswith('${preset.fileName}')]; " +
                        "items=[i for i in items if not i['path'].endswith('${preset.fileName}')]; " +
                        "json.dump(items,open('/home/hatch/workspace/bindmount/active.json','w'),indent=2)\" 2>/dev/null; true"
                    )
                }
                presets.size
            }
        }

    suspend fun syncSafetyCacheToPersistentDir(
        cacheBase: String, customFiles: List<CustomTemplateItem>
    ): Int = withContext(Dispatchers.IO) {
        // Isi cache lokal tidak tersedia di Remote; sinkronisasi nyata
        // dilakukan UI lewat patchBindmountFile per file. Di sini cukup
        // pastikan folder cache ada di server.
        run("mkdir -p ${shellQuote(cacheBase)} && ls ${shellQuote(cacheBase)} | wc -l")
            .trim().lines().lastOrNull()?.trim()?.toIntOrNull() ?: customFiles.size
    }

    suspend fun installRestoreService(
        serviceName: String, cacheBase: String,
        entries: List<Pair<String, String>>
    ): String = withContext(Dispatchers.IO) {
        val lines = entries.joinToString("\n") { (copy, target) ->
            "mkdir -p \"$(dirname ${shellQuote(target)})\"; " +
            "[ -e ${shellQuote(target)} ] || touch ${shellQuote(target)}; " +
            "mountpoint -q ${shellQuote(target)} || mount --bind ${shellQuote(copy)} ${shellQuote(target)}"
        }
        val script = """
cat > /usr/local/bin/mjr-restore-safety.sh <<'SHEOF'
#!/bin/sh
$lines
SHEOF
chmod +x /usr/local/bin/mjr-restore-safety.sh
cat > /etc/systemd/system/${shellQuote(serviceName).trim('\'')} <<'UNITEOF'
[Unit]
Description=MJR Safety Templates restore (bind mount)
After=local-fs.target
[Service]
Type=oneshot
ExecStart=/usr/local/bin/mjr-restore-safety.sh
RemainAfterExit=yes
[Install]
WantedBy=multi-user.target
UNITEOF
systemctl daemon-reload
systemctl enable ${shellQuote(serviceName)}
systemctl restart ${shellQuote(serviceName)} || true
systemctl is-enabled ${shellQuote(serviceName)}
""".trimIndent()
        run(script)
    }

    suspend fun restoreServiceStatus(serviceName: String): String =
        run("systemctl is-enabled ${shellQuote(serviceName)} 2>&1; " +
            "systemctl status ${shellQuote(serviceName)} --no-pager 2>&1 | head -n 12")
}

class SshShell(private val profile: HostProfile, private val store: AppStore? = null) {
    private val remote = Remote(profile, store)
    private var channel: ChannelShell? = null
    private var session: com.jcraft.jsch.Session? = null
    @Volatile private var closed = false

    // onStage: 0 Network, 1 Auth, 2 Shell, 3 Initialize (prompt pertama
    // ditandai pemanggil saat data pertama tiba).
    suspend fun connect(
        cols: Int,
        rows: Int,
        onStage: (Int, String) -> Unit = { _, _ -> },
        onData: (ByteArray) -> Unit
    ) {
        withContext(Dispatchers.IO) {
            onStage(0, "Connecting to ${profile.host}:${profile.port}")
            // Cek TCP mentah supaya tahap Network nyata, terpisah dari Auth.
            java.net.Socket().use { socket ->
                socket.connect(
                    java.net.InetSocketAddress(profile.host, profile.port), 10000
                )
            }
            onStage(1, "Network reachable")
            onStage(1, if (profile.privateKey.trim().isEmpty()) {
                "Authenticating (Password)"
            } else {
                "Authenticating (Key)"
            })
            // Pakai session Remote lewat refleksi internal: buat session sendiri
            // dengan kredensial sama supaya channel shell terpisah.
            val jsch = JSch()
            val key = profile.privateKey.trim()
            if (key.isNotEmpty()) {
                jsch.addIdentity("mjr", key.toByteArray(Charsets.UTF_8), null, null)
            }
            val pinned = profile.fingerprint.trim().ifEmpty {
                store?.hostKeyPin(profile.host, profile.port) ?: ""
            }
            jsch.hostKeyRepository = object : HostKeyRepository {
                override fun check(host: String?, key: ByteArray?): Int {
                    if (key == null) return HostKeyRepository.NOT_INCLUDED
                    val fp = sha256Fingerprint(key)
                    if (pinned.isEmpty()) {
                        store?.setHostKeyPin(profile.host, profile.port, fp)
                        return HostKeyRepository.OK
                    }
                    return if (pinned == fp) HostKeyRepository.OK else HostKeyRepository.CHANGED
                }
                override fun add(hostkey: HostKey?, ui: UserInfo?) {}
                override fun remove(host: String?, type: String?) {}
                override fun remove(host: String?, type: String?, key: ByteArray?) {}
                override fun getHostKey(): Array<HostKey> = emptyArray()
                override fun getHostKey(host: String?, type: String?): Array<HostKey> = emptyArray()
                override fun getKnownHostsRepositoryID(): String = "mjr-tofu"
            }
            // Nama lokal sess: this di dalam withContext adalah
            // CoroutineScope, jadi this.session tidak ter-resolve dan
            // properti session tidak pernah terisi untuk close().
            val sess = jsch.getSession(profile.user, profile.host, profile.port)
            if (key.isEmpty()) sess.setPassword(profile.password)
            sess.setConfig("StrictHostKeyChecking", "yes")
            sess.timeout = 30000
            sess.connect(30000)
            session = sess
            onStage(2, "Authenticated")
            onStage(2, "Opening shell channel")
            val ch = sess.openChannel("shell") as ChannelShell
            ch.setPtyType("xterm-256color")
            ch.setPtySize(cols, rows, cols * 8, rows * 16)
            val input = ch.inputStream
            ch.connect(30000)
            channel = ch
            onStage(3, "Shell PTY open (${cols}x${rows})")
            onStage(3, "Initializing shell")
            Thread {
                val buf = ByteArray(8192)
                try {
                    while (!closed) {
                        val n = input.read(buf)
                        if (n < 0) break
                        if (n > 0) onData(buf.copyOf(n))
                    }
                } catch (e: Exception) {
                    // Sesi ditutup.
                }
            }.apply { isDaemon = true }.start()
        }
    }

    fun send(bytes: ByteArray) {
        try {
            channel?.outputStream?.let { it.write(bytes); it.flush() }
        } catch (e: Exception) {}
    }

    fun resize(cols: Int, rows: Int) {
        try { channel?.setPtySize(cols, rows, cols * 8, rows * 16) } catch (e: Exception) {}
    }

    fun close() {
        closed = true
        try { channel?.disconnect() } catch (e: Exception) {}
        channel = null
        try { session?.disconnect() } catch (e: Exception) {}
        session = null
    }
}
