package com.bangmujer.mjrfiles

import android.content.ContentValues
import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.net.Uri
import android.provider.MediaStore
import android.provider.OpenableColumns
import android.speech.tts.TextToSpeech
import android.speech.tts.UtteranceProgressListener
import android.util.Base64
import android.webkit.WebResourceError
import android.webkit.WebResourceRequest
import android.webkit.WebView
import android.webkit.WebViewClient
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.animation.core.RepeatMode
import androidx.compose.animation.core.animateFloat
import androidx.compose.animation.core.infiniteRepeatable
import androidx.compose.animation.core.rememberInfiniteTransition
import androidx.compose.animation.core.tween
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.verticalScroll
import androidx.compose.foundation.text.selection.SelectionContainer
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.graphics.BlendMode
import androidx.compose.ui.graphics.CompositingStrategy
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.ExperimentalFoundationApi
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
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.*
import androidx.compose.material.icons.automirrored.outlined.Send
import androidx.compose.material.icons.outlined.Add
import androidx.compose.material.icons.outlined.AttachFile
import androidx.compose.material.icons.outlined.Close
import androidx.compose.material.icons.outlined.Dns
import androidx.compose.material.icons.outlined.Image
import androidx.compose.material.icons.outlined.PhotoCamera
import androidx.compose.material.icons.outlined.Videocam
import androidx.compose.material.icons.outlined.Check
import androidx.compose.material.icons.outlined.ContentCopy
import androidx.compose.material.icons.outlined.Delete
import androidx.compose.material.icons.outlined.Edit
import androidx.compose.material.icons.outlined.History
import androidx.compose.material.icons.outlined.Groups
import androidx.compose.material.icons.outlined.Language
import androidx.compose.material.icons.outlined.KeyboardArrowDown
import androidx.compose.material.icons.outlined.KeyboardArrowUp
import androidx.compose.material.icons.outlined.MoreVert
import androidx.compose.material.icons.outlined.Menu
import androidx.compose.material.icons.outlined.PushPin
import androidx.compose.material.icons.outlined.Search
import androidx.compose.material.icons.outlined.Warning
import androidx.compose.material.icons.filled.Stop
import androidx.compose.material.icons.outlined.Terminal
import androidx.compose.material.icons.outlined.MoreHoriz
import androidx.compose.material.icons.outlined.Refresh
import androidx.compose.material.icons.outlined.Share
import androidx.compose.material.icons.filled.ThumbDown
import androidx.compose.material.icons.filled.ThumbUp
import androidx.compose.material.icons.outlined.VolumeUp
import androidx.compose.material.icons.automirrored.outlined.ArrowBack
import androidx.compose.material.icons.automirrored.outlined.KeyboardArrowRight
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.Card
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.CardDefaults
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.DrawerValue
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.ModalDrawerSheet
import androidx.compose.material3.ModalNavigationDrawer
import androidx.compose.material3.rememberDrawerState
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.material3.darkColorScheme
import androidx.compose.material3.lightColorScheme
import androidx.compose.ui.graphics.Brush
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Surface
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.snapshotFlow
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.isActive
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.CancellableContinuation
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlinx.coroutines.withTimeoutOrNull
import kotlin.coroutines.resume
import kotlin.coroutines.resumeWithException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import org.json.JSONArray
import org.json.JSONObject
import androidx.core.content.FileProvider
import java.io.ByteArrayOutputStream
import java.io.File
import java.util.Locale
import java.net.HttpURLConnection
import java.net.URL
import java.util.UUID

// AI Chat bawaan gaya NeoServer: agen OpenAI-compatible dengan alat
// run_script lewat Remote(profile target) + alat browser
// web_search/web_fetch dari HP. API key di
// EncryptedSharedPreferences (AppStore.aiGet/aiPut), tidak di-log.

data class AIItem(
    val id: String = UUID.randomUUID().toString(),
    val kind: String, // user | assistant | tool | error | reasoning
    val tool: String = "run_script", // run_script | web_search | web_fetch | browser_action
    val text: String = "",
    val script: String = "",
    val output: String = "",
    val duration: Double = 0.0,
    val state: String = "done",
    // Gambar lampiran foto (data URL) tampil di bubble user.
    val images: List<String> = emptyList(),
    // Bar aksi jawaban AI: "like" | "dislike" | "" (eksklusif)
    // dan reaksi emoji pilihan user ("" = tidak ada).
    val feedback: String = "",
    val reaction: String = "",
    // Checkpoint/retry kartu tool: callId mengikat kartu ke
    // entri hasil tool di history API.
    val callId: String = "",
    val argsJson: String = "",
    val retryCount: Int = 0,
    val failureKind: String = "", // exit | network | error
    // save_file: content URI file tersimpan (Buka/Bagikan).
    val savedPath: String = "",
    // save_script: id script di menu Script.
    val savedScriptId: String = "",
    // Multi Agent: label segmen "Perencana · model" dsb.
    // "" = chat satu model / sesi lama, tampil seperti dulu.
    val roleLabel: String = "",
    // Exit code asli run_script (null = tidak diketahui /
    // bukan perintah shell / sesi lama). Nonzero = perintah
    // selesai jalan tapi gagal di shell: chip amber
    // "selesai · exit N", bukan merah. Sesi lama tanpa
    // field ini tetap terbaca (null, chip menebak dari
    // marker [exit N] di output bila ada).
    val exitCode: Int? = null,
    // Waktu mulai eksekusi tool (epoch ms, 0 = tidak tahu);
    // chip running menampilkan elapsed dari sini.
    val startedAt: Long = 0L,
    // Environment run_script kartu ini: "" = server target
    // (termasuk sesi lama tanpa field ini), "normal" =
    // Local Normal, "embedded" = Termux Tertanam,
    // "fdroid" = Termux F-Droid. Retry memakai environment
    // asal kartu ini, bukan target chat saat ini.
    val environment: String = ""
)

// Tool yang diminta model tapi hasilnya belum masuk history.
// state: pending | running | unknown (proses mati di tengah).
data class AIPendingTool(
    val callId: String,
    val tool: String,
    val detail: String,
    val argsJson: String,
    var state: String = "pending",
    val mutating: Boolean = true,
    // Environment run_script saat tool diminta ("" = server,
    // normal|embedded|fdroid lokal). Checkpoint lama tanpa
    // field ini = server, persis perilaku dulu. Lanjutkan
    // menjalankan pending di environment asalnya walau chip
    // target sudah diganti user.
    val environment: String = ""
) {
    fun toJson(): JSONObject = JSONObject()
        .put("callId", callId).put("tool", tool)
        .put("detail", detail).put("argsJson", argsJson)
        .put("state", state).put("mutating", mutating)
        .put("environment", environment)
    companion object {
        fun fromJson(o: JSONObject) = AIPendingTool(
            o.optString("callId"), o.optString("tool"),
            o.optString("detail"), o.optString("argsJson", "{}"),
            o.optString("state", "pending"),
            o.optBoolean("mutating", true),
            o.optString("environment"))
    }
}

data class AISession(
    val id: String = UUID.randomUUID().toString(),
    var title: String = "Chat baru",
    var serverId: String = "",
    var serverName: String = "",
    var model: String = "",
    val items: MutableList<AIItem> = mutableListOf(),
    val history: MutableList<String> = mutableListOf(),
    // Skill aktif khusus chat ini; null = ikut enabled global.
    var skillIds: MutableList<String>? = null,
    // Token chat ini dari usage resmi server per request:
    // [total,input,cached,output,requests,context,unreported].
    // null = sesi lama/belum ada data server.
    var usage: LongArray? = null,
    // Checkpoint loop AI persisten tiap langkah: "" = tidak ada
    // (selesai), running, interrupted. App dibunuh/background/
    // network putus -> Lanjutkan dari langkah terakhir, tool
    // selesai tidak dijalankan ulang.
    var cpStatus: String = "",
    var cpStep: Int = 0,
    var cpPhase: String = "model",
    var cpPending: MutableList<AIPendingTool> = mutableListOf(),
    var cpError: String = "",
    // --- Multi Agent (v0.3.64) ---
    // Per chat, persisten. Sesi lama JSON tanpa field ini =
    // false (satu model persis dulu). Provider/model peran
    // "" = mengikuti provider/model chat saat ini; picker
    // Chat Settings menulis eksplisit. Eksekutor tidak bisa
    // dimatikan (tidak ada field on/off untuknya).
    var multiAgent: Boolean = false,
    var maPlannerOn: Boolean = true,
    var maReviewerOn: Boolean = true,
    var maPlannerProvider: String = "",
    var maPlannerModel: String = "",
    var maExecutorProvider: String = "",
    var maExecutorModel: String = "",
    var maReviewerProvider: String = "",
    var maReviewerModel: String = "",
    // Usage server per peran+provider+model chat ini.
    var maUsage: MutableList<AIRoleUsage> = mutableListOf(),
    // Checkpoint peran: cpRole = peran yang sedang/berikutnya
    // jalan (planner|executor|reviewer, "" = satu model /
    // belum mulai). Resume/Lanjutkan meneruskan peran itu
    // saja. cpPlan/cpReviewNote/cpExecutorAnswer disimpan
    // supaya resume tidak mengulang peran sebelumnya dan
    // tidak masuk history API (hemat token, history utuh).
    var cpRole: String = "",
    var cpReviewRound: Int = 0,
    var cpTask: String = "",
    var cpPlan: String = "",
    var cpReviewNote: String = "",
    var cpExecutorAnswer: String = "",
    // Jawaban Eksekutor yang terakhir dinilai Reviewer:
    // mendeteksi putaran identik (catatan + jawaban sama
    // persis) supaya Eksekutor diberi catatan sistem
    // untuk mengubah pendekatan, bukan hard stop.
    var cpLastReviewedAnswer: String = "",
    // Catatan sistem untuk Eksekutor saat putaran review
    // identik tanpa perubahan ("" = tidak ada). Disuntik
    // terpisah dari catatan Reviewer supaya tidak terpotong
    // hemat token; bukan hard stop.
    var cpLoopNote: String = "",
    // Drawer riwayat: waktu aktivitas terakhir (epoch ms,
    // 0 = sesi lama tidak tahu) untuk grup Hari ini /
    // Kemarin / Lebih lama + label waktu, dan pin.
    // Sesi lama tanpa field = 0 / false.
    var updatedAt: Long = System.currentTimeMillis(),
    var pinned: Boolean = false,
    // Target run_script chat ini, persisten per chat:
    // "" = server target (serverId/serverName), "normal" =
    // Local Normal, "embedded" = Termux Tertanam,
    // "fdroid" = Termux F-Droid, "none" = Tanpa Target
    // (Chat Saja, tanpa run_script/panel). Sesi lama JSON
    // tanpa field
    // ini = "" (server, persis dulu). Pilih profil server
    // di picker mengosongkan field ini kembali.
    // "agent:<deviceId>" = MJR Agent Desktop (Mac/Windows
    // via relay); agentName/agentShell di bawah persisten
    // per chat untuk label + shell run_script chat ini.
    var localTarget: String = "",
    var agentName: String = "",
    var agentShell: String = ""
)

// Usage resmi server satu peran pada satu provider+model:
// usage = [total,input,cached,output,requests,context,
// unreported], bentuk sama dengan usage chat. Request gagal /
// tanpa field usage hanya menaikkan unreported, token tidak
// ditebak dan tidak dihitung dobel.
data class AIRoleUsage(
    val role: String,
    val provider: String,
    val model: String,
    val usage: LongArray = LongArray(7)
) {
    fun toJson(): JSONObject {
        val arr = JSONArray()
        for (v in usage) arr.put(v)
        return JSONObject().put("role", role)
            .put("provider", provider).put("model", model)
            .put("usage", arr)
    }
    companion object {
        fun fromJson(o: JSONObject): AIRoleUsage {
            val arr = o.optJSONArray("usage")
            return AIRoleUsage(
                o.optString("role"), o.optString("provider"),
                o.optString("model"),
                LongArray(7) { arr?.optLong(it) ?: 0L })
        }
    }
}

fun aiRoleName(roleId: String): String = when (roleId) {
    "planner" -> "Perencana"
    "executor" -> "Eksekutor"
    "reviewer" -> "Reviewer"
    else -> "Model"
}

// Label segmen di atas jawaban peran: "Perencana · model".
fun aiRoleLabel(roleId: String, model: String): String =
    aiRoleName(roleId) + " · " + model.ifBlank { "model belum diisi" }

// --- Target lokal run_script (v0.3.70) ---
// Kode target: "" = server, normal|embedded|fdroid lokal.
fun aiLocalTargetName(target: String): String = when {
    target == "none" -> "Tanpa Target"
    target == "normal" -> "Local Normal"
    target == "embedded" -> "Termux Tertanam"
    target == "fdroid" -> "Termux F-Droid"
    isAgentTarget(target) -> agentTargetLabel(target)
    else -> ""
}

// Nama target tampil (header/chip/approval/kartu): lokal
// memakai nama environment-nya, server memakai nama profil.
fun aiTargetDisplayName(
    localTarget: String, serverName: String?,
    agentName: String = ""
): String = if (isAgentTarget(localTarget)) {
    agentTargetLabel(localTarget, agentName)
} else {
    aiLocalTargetName(localTarget).ifEmpty {
        serverName?.ifBlank { "Server" } ?: "Belum ada server"
    }
}

// Environment aktif + batasnya untuk system prompt dan
// planner prompt: model wajib menulis perintah yang cocok
// dengan environment ini, bukan mengarang pkg di Normal
// atau menganggap lokal itu server.
fun aiEnvironmentPrompt(
    localTarget: String, serverName: String?,
    serverDetail: String?,
    agentName: String = "", agentShell: String = ""
): String = when (localTarget) {
    "normal" ->
        "Environment aktif run_script: Local Normal di HP " +
            "user, BUKAN server. Shell-nya /system/bin/sh " +
            "(mksh Android) sebagai user app, cwd folder app " +
            "filesDir/MJR Files, tool sistem Android/toybox " +
            "terbatas, tanpa root. TIDAK ada pkg/apt dan " +
            "tidak ada bash/python kecuali binary sistem " +
            "Android memang menyediakannya; jangan pakai " +
            "pkg install, apt, atau bash-ism. Tiap " +
            "run_script proses one-shot baru: cd/export/" +
            "variabel tidak persisten antar panggilan, file " +
            "di folder app persisten. Perintah harus " +
            "non-interaktif dan selesai sendiri."
    "embedded" ->
        "Environment aktif run_script: Termux Tertanam di " +
            "dalam MJR Files di HP user, BUKAN server. " +
            "bash + pkg dari bootstrap Termux resmi jalan " +
            "lewat proot dengan prefix " +
            "/data/data/com.termux/files/usr dan home " +
            "/data/data/com.termux/files/home (bind ke " +
            "folder app; ~/MJRFiles folder bersama bila " +
            "ter-bind). proot lebih lambat dari Termux asli " +
            "dan sebagian syscall dibatasi Android, jadi " +
            "perintah berat/pkg install bisa lama: pakai " +
            "pkg install -y, batasi output, timeout " +
            "run_script 300 detik lalu proses dibunuh. " +
            "Bootstrap harus sudah terinstall dulu; bila " +
            "hasil tool bilang bootstrap belum terinstall, " +
            "sampaikan langkah Local Terminal > Tertanam > " +
            "Install Bootstrap ke user, jangan anggap " +
            "sudah jalan dan jangan pindah target sendiri. " +
            "Tiap run_script one-shot bash -lc baru: cd/" +
            "export tidak persisten antar panggilan, file " +
            "di home/prefix persisten. Non-interaktif."
    "fdroid" ->
        "Environment aktif run_script: Termux F-Droid " +
            "(app Termux resmi di HP user) lewat " +
            "RUN_COMMAND background, BUKAN server dan bukan " +
            "bootstrap di dalam MJR. Perintah jalan sh -lc " +
            "di home Termux; bash/pkg/python tersedia " +
            "sesuai paket Termux user. Batas keras: MJR " +
            "menunggu hasil maks 180 detik (sesudah timeout " +
            "perintah bisa saja masih jalan di Termux dan " +
            "tidak bisa dibunuh dari MJR, hasil telat " +
            "diabaikan) dan output dipotong Termux sekitar " +
            "100KB, jadi batasi output head/tail/grep dan " +
            "hindari perintah >180 detik. Wajib " +
            "allow-external-apps=true di " +
            "~/.termux/termux.properties + izin RUN_COMMAND " +
            "untuk MJR Files; bila hasil tool error setup, " +
            "sampaikan langkah itu ke user, jangan pindah " +
            "target sendiri. Tiap run_script one-shot: cd/" +
            "export tidak persisten antar panggilan, file " +
            "di home Termux persisten. Non-interaktif, " +
            "pkg install pakai -y."
    "none" ->
        "Mode Tanpa Target (Chat Saja): chat ini TIDAK " +
            "punya environment run_script dan TIDAK punya " +
            "profil panel. run_script dan panel action " +
            "(cpanel_action/directadmin_action/" +
            "plesk_action/cloudflare_action) TIDAK " +
            "tersedia di chat ini dan tidak boleh " +
            "dialihkan diam-diam ke server/lokal mana " +
            "pun; bila user minta menjalankan perintah " +
            "shell atau aksi panel, jelaskan harus ganti " +
            "target dulu dari chip target. Yang tetap " +
            "bisa dipakai: chat biasa, web_search, " +
            "web_fetch, browser_* (browser gabungan " +
            "lokal/Remote VPS), save_file, save_script."
    else -> if (isAgentTarget(localTarget)) {
        "Environment aktif run_script: MJR Agent Desktop " +
            "di komputer user sendiri (" +
            agentTargetLabel(localTarget, agentName) +
            "), shell " +
            agentShell.ifBlank { "bawaan device" } +
            ", lewat agent outbound + relay VPS, BUKAN " +
            "server dan bukan HP. Perintah jalan sebagai " +
            "user desktop itu (Mac: zsh/bash login shell; " +
            "Windows: PowerShell/cmd/WSL sesuai shell " +
            "terpilih), jadi tulis perintah yang cocok " +
            "dengan OS + shell itu. Akses file + shell " +
            "penuh setingkat user desktop, tanpa batas " +
            "folder (tetap bukan root/admin). Jangan " +
            "pakai pkg/apt " +
            "kecuali memang ada di komputer itu. Tiap " +
            "run_script one-shot baru: cd/export/variabel " +
            "tidak persisten antar panggilan, file di " +
            "komputer persisten. Timeout 300 detik lalu " +
            "job dibunuh. Bila hasil tool bilang device " +
            "offline, sampaikan agent di desktop harus " +
            "dinyalakan; jangan pindah target sendiri dan " +
            "jangan mengarang hasil perintah. " +
            "Non-interaktif, selesai sendiri."
    } else {
        "Environment aktif run_script: server target " +
            (serverName ?: "-") + " (" +
            (serverDetail ?: "-") + "). Perintah shell jalan " +
            "di server itu, bukan di HP."
    }
}

// Heuristik nama model yang dikenal BUKAN model chat tool
// calling (embedding/tts/gambar/base/instruct lama dsb).
// Hanya peringatan untuk Eksekutor, tidak pernah memblokir:
// nama model saja tidak membuktikan kemampuan provider, dan
// model tak dikenal tidak diperingatkan.
fun aiExecutorToolWarning(provider: String, model: String): String? {
    val m = model.lowercase()
    if (m.isBlank()) return null
    val knownNoTool = listOf(
        "embedding", "whisper", "tts", "dall-e", "dalle",
        "stable-diffusion", "flux", "moderation", "rerank",
        "bge-", "llama-guard", "guard-", "gpt-3.5-turbo-instruct",
        "davinci", "babbage", "o1-preview", "o1-mini",
        "imagen", "sora", "veo-", "lyria", "chirp",
        "text-embedding", "image-generation"
    ).any { m.contains(it) } || m.endsWith("-base") ||
        m.contains("-base-")
    if (!knownNoTool) return null
    return "Model ini dikenal kemungkinan tidak mendukung " +
        "tool calling (heuristik nama model). Eksekutor " +
        "butuh tool calling untuk run_script/save_file/" +
        "save_script/web/panel; kalau provider menolak " +
        "tools atau model tidak pernah memanggil tool, " +
        "ganti model Eksekutor. Tetap bisa dipilih, " +
        "tidak diblokir."
}

// Konfigurasi efektif satu peran untuk satu request:
// settings tampilan provider peran itu + key provider itu
// (hanya di memori selama request, tidak ditampilkan/dilog).
data class AIRoleConfig(
    val roleId: String,
    val provider: String,
    val model: String,
    val settings: AISettings,
    val key: String
)

data class AISkill(
    val id: String = UUID.randomUUID().toString(),
    val name: String,
    val instruction: String,
    var enabled: Boolean = true
)

// --- Hemat Token ---
// Kartu tool di layar selalu output utuh. Yang dipotong hanya
// salinan yang dikirim ke model: head+tail (awal+akhir, tengah
// dibuang) dengan penanda jelas supaya model minta potongan
// spesifik (head/tail/grep/sed rentang), bukan dump ulang.
fun aiHeadTailTruncate(text: String, limit: Int): String {
    if (limit <= 0 || text.length <= limit) return text
    val marker = "\n[output dipotong: $limit dari " +
        "${text.length} karakter, pakai head/tail/grep " +
        "untuk bagian lain]\n"
    val keep = maxOf(0, limit - marker.length)
    val headCount = keep * 2 / 3
    val tailCount = keep - headCount
    return text.take(headCount) + marker +
        text.takeLast(tailCount)
}

fun aiGroupedNumber(value: Int): String {
    val digits = kotlin.math.abs(value).toString()
    val out = StringBuilder()
    for ((i, ch) in digits.withIndex()) {
        if (i > 0 && (digits.length - i) % 3 == 0) out.append('.')
        out.append(ch)
    }
    return (if (value < 0) "-" else "") + out.toString()
}

private fun aiHistoryPlainText(message: JSONObject): String {
    val content = message.opt("content")
    if (content is String) return content
    if (content is JSONArray) {
        val parts = mutableListOf<String>()
        for (i in 0 until content.length()) {
            val part = content.optJSONObject(i) ?: continue
            val text = part.optString("text")
            if (text.isNotEmpty()) parts.add(text)
        }
        return parts.joinToString(" ")
    }
    return ""
}

private fun aiFlatShort(text: String, max: Int): String {
    val flat = text.split(Regex("\\s+"))
        .filter { it.isNotEmpty() }.joinToString(" ")
    return if (flat.length <= max) flat
        else flat.take(max) + "…"
}

// Ringkasan mekanis lokal pesan lama yang tidak dikirim:
// daftar tool yang sudah dijalankan + hasil akhirnya pendek,
// supaya model tidak mengulang tool. TIDAK memanggil model
// (itu bakar token); ini perkiraan lokal, disebut apa adanya.
private fun aiLocalHistorySummary(
    dropped: List<JSONObject>
): String {
    val lines = mutableListOf<String>()
    for (message in dropped) {
        when (message.optString("role")) {
            "user" -> {
                val text = aiFlatShort(
                    aiHistoryPlainText(message), 140)
                if (text.isNotEmpty()) lines.add("- User: $text")
            }
            "assistant" -> {
                val calls = message.optJSONArray("tool_calls")
                if (calls != null && calls.length() > 0) {
                    for (i in 0 until calls.length()) {
                        val fn = calls.optJSONObject(i)
                            ?.optJSONObject("function")
                        val name = fn?.optString("name")
                            ?.ifEmpty { "tool" } ?: "tool"
                        val args = fn?.optString("arguments") ?: ""
                        lines.add("- Tool $name: " +
                            aiFlatShort(args, 140))
                    }
                } else {
                    val text = aiFlatShort(
                        aiHistoryPlainText(message), 140)
                    if (text.isNotEmpty()) {
                        lines.add("- AI: $text")
                    }
                }
            }
            "tool" -> {
                val text = aiFlatShort(
                    aiHistoryPlainText(message), 180)
                if (text.isNotEmpty()) {
                    lines.add("- Hasil tool: $text")
                }
            }
        }
    }
    // Ambil yang paling baru, total dibatasi supaya ringkasan
    // sendiri tidak jadi beban token.
    val kept = mutableListOf<String>()
    var total = 0
    for (line in lines.takeLast(30).reversed()) {
        if (total + line.length > 3000) break
        kept.add(0, line)
        total += line.length
    }
    return "[Ringkasan lokal otomatis ${dropped.size} pesan lama " +
        "yang tidak dikirim demi hemat token. Ini ringkasan " +
        "mekanis lokal (perkiraan), bukan dari model. Tool " +
        "berikut sudah dijalankan, jangan ulangi tanpa alasan " +
        "baru; minta potongan spesifik bila perlu detail:]\n" +
        kept.joinToString("\n")
}

// History yang benar-benar dikirim ke model request ini:
// terakhir N pesan (batas aman: tidak mulai dari pesan tool
// yatim tanpa tool_calls pasangannya, provider menolak itu),
// pesan lama diganti ringkasan lokal, output tool lama
// dipotong maks 1.000 karakter kecuali tool terakhir yang
// mengikuti batas output tool. Argumen besar tool lama
// (content/code save_file/save_script) juga dipotong supaya
// tidak terkirim ulang utuh tiap request.
fun aiHistoryForModel(
    history: List<String>, settings: AISettings,
    toolLimit: Int = settings.toolOutputLimit,
    historyLimit: Int = settings.historyLimit
): List<JSONObject> {
    val all = mutableListOf<JSONObject>()
    for (raw in history) {
        try { all.add(JSONObject(raw)) } catch (e: Exception) { }
    }
    val limit = historyLimit
    var start = 0
    if (limit > 0 && all.size > limit) {
        start = all.size - limit
        while (start < all.size &&
            all[start].optString("role") == "tool"
        ) start++
    }
    val out = mutableListOf<JSONObject>()
    if (start > 0) {
        out.add(JSONObject().put("role", "user").put(
            "content",
            aiLocalHistorySummary(all.subList(0, start))))
    }
    val kept = all.subList(start, all.size)
    val lastToolIndex = kept.indexOfLast {
        it.optString("role") == "tool"
    }
    val lastAssistantIndex = kept.indexOfLast {
        it.optString("role") == "assistant"
    }
    for ((index, original) in kept.withIndex()) {
        // Salin supaya history tersimpan tidak ikut terpotong.
        val msg = JSONObject(original.toString())
        when (msg.optString("role")) {
            "tool" -> {
                val content = msg.optString("content")
                if (content.isNotEmpty()) {
                    val cap = if (index == lastToolIndex)
                        toolLimit else 1000
                    msg.put("content",
                        aiHeadTailTruncate(content, cap))
                }
            }
            "assistant" -> if (index != lastAssistantIndex) {
                val calls = msg.optJSONArray("tool_calls")
                if (calls != null) {
                    for (i in 0 until calls.length()) {
                        val fn = calls.optJSONObject(i)
                            ?.optJSONObject("function") ?: continue
                        val argsText = fn.optString("arguments")
                        if (argsText.length <= 1000) continue
                        val args = try {
                            JSONObject(argsText)
                        } catch (e: Exception) { continue }
                        for (key in listOf(
                            "content", "code", "script")) {
                            val value = args.optString(key)
                            if (value.length > 1000) {
                                args.put(key, aiHeadTailTruncate(
                                    value, 1000))
                            }
                        }
                        fn.put("arguments", args.toString())
                    }
                }
            }
        }
        out.add(msg)
    }
    return out
}

// Perkiraan kasar ukuran request berikutnya (karakter history
// terkirim + system prompt). Labelnya perkiraan lokal di UI;
// usage resmi tetap hanya angka server.
fun aiNextRequestChars(
    history: List<String>, settings: AISettings,
    systemChars: Int,
    toolLimit: Int = settings.toolOutputLimit,
    historyLimit: Int = settings.historyLimit
): Int = systemChars + aiHistoryForModel(
    history, settings, toolLimit, historyLimit
).sumOf { it.toString().length }

// providerOverride/modelOverride: tampilan settings untuk
// satu peran Multi Agent pada provider lain TANPA mengubah
// provider/model chat utama. Base URL/model/key tetap dibaca
// dari slot per-provider yang sama (encrypted prefs), jadi
// key tiap provider dipakai apa adanya dan tidak ditampilkan.
class AISettings(
    private val store: AppStore,
    private val providerOverride: String? = null,
    private val modelOverride: String? = null
) {
    // Provider preset (ArxPays default lama / ChatGPT OpenAI /
    // Gemini / Claude / Custom). Base URL/model/key per provider
    // terpisah; ArxPays memakai kunci legacy supaya data lama utuh.
    var provider: String
        get() = providerOverride ?: store.aiGet("provider")
            ?: "arxpays"
        set(v) {
            // Instance peran tidak boleh mengganti provider
            // chat utama; hanya settings utama yang menulis.
            if (providerOverride == null) {
                store.aiPut("provider", v)
            }
        }
    private fun scoped(field: String): String =
        if (provider == "arxpays") field else "${field}_$provider"
    private val preset: AIProviderPreset
        get() = AI_PROVIDERS.firstOrNull { it.id == provider }
            ?: AI_PROVIDERS[0]
    var baseUrl: String
        get() = store.aiGet(scoped("base_url")) ?: preset.defaultBase
        set(v) = store.aiPut(scoped("base_url"), v)
    var model: String
        get() = modelOverride?.takeIf { it.isNotBlank() }
            ?: store.aiGet(scoped("model")) ?: preset.defaultModel
        set(v) {
            if (modelOverride == null) {
                store.aiPut(scoped("model"), v)
            }
        }
    var models: List<String>
        get() = (store.aiGet(scoped("models"))
            ?: preset.defaultModels.joinToString("\n"))
            .split("\n").filter { it.isNotBlank() }
        set(v) = store.aiPut(scoped("models"), v.joinToString("\n"))
    var apiKey: String
        get() = store.aiGet(scoped("api_key")) ?: ""
        set(v) = store.aiPut(scoped("api_key"), v)
    var approvalMode: String
        get() = store.aiGet("approval_mode") ?: "ask"
        set(v) = store.aiPut("approval_mode", v)
    // Hemat Token (Chat Settings > Hemat Token). Default hemat
    // berlaku juga untuk user lama yang belum pernah mengatur:
    // output tool ke model maks 4.000 karakter, perintah hemat
    // output ON, history terkirim terakhir 20 pesan.
    var toolOutputLimit: Int
        get() = store.aiGet("tool_output_limit")?.toIntOrNull()
            ?.takeIf { it in listOf(2000, 4000, 12000, 30000) }
            ?: 4000
        set(v) = store.aiPut("tool_output_limit", v.toString())
    var frugalCommands: Boolean
        get() = store.aiGet("frugal_commands")?.let { it == "1" }
            ?: true
        set(v) = store.aiPut("frugal_commands", if (v) "1" else "0")
    // 0 = semua pesan dikirim.
    var historyLimit: Int
        get() = store.aiGet("history_limit")?.toIntOrNull()
            ?.takeIf { it in listOf(0, 10, 20, 40) } ?: 20
        set(v) = store.aiPut("history_limit", v.toString())
    // Batas langkah tool satu loop model (chat satu model
    // + Eksekutor Multi Agent). 0 = Tanpa batas (default,
    // termasuk user lama yang belum pernah mengatur):
    // loop jalan sampai model selesai / user Stop.
    // 25/50/100 = berhenti di batas itu + banner
    // Lanjutkan. Mode tanpa batas juga melepas batas
    // 2 putaran Reviewer Multi Agent.
    var toolStepLimit: Int
        get() = store.aiGet("tool_step_limit")?.toIntOrNull()
            ?.takeIf { it in listOf(0, 25, 50, 100) } ?: 0
        set(v) = store.aiPut("tool_step_limit", v.toString())
    // Tool "Selalu izinkan tool ini": tool itu saja tidak ditanya
    // lagi selamanya; tool lain tetap tanya setiap kali (default).
    var alwaysAllowedTools: List<String>
        get() = (store.aiGet("always_allowed_tools") ?: "")
            .split("\n").filter { it.isNotBlank() }
        set(v) = store.aiPut("always_allowed_tools", v.joinToString("\n"))
    // Target terakhir yang dipilih user = default chat
    // baru, persisten antar buka app (termasuk Tanpa
    // Target "none"). Belum pernah memilih = "" (server
    // profil pertama, perilaku lama).
    var lastLocalTarget: String
        get() = store.aiGet("last_local_target") ?: ""
        set(v) = store.aiPut("last_local_target", v)
    var lastServerId: String
        get() = store.aiGet("last_server_id") ?: ""
        set(v) = store.aiPut("last_server_id", v)

    fun saveLastTarget(localTarget: String, serverId: String) {
        lastLocalTarget = localTarget
        if (serverId.isNotEmpty()) lastServerId = serverId
    }

    // Nama + shell device agent terakhir: default chat baru
    // yang targetnya agent (device id-nya di lastLocalTarget).
    var lastAgentName: String
        get() = store.aiGet("last_agent_name") ?: ""
        set(v) = store.aiPut("last_agent_name", v)
    var lastAgentShell: String
        get() = store.aiGet("last_agent_shell") ?: ""
        set(v) = store.aiPut("last_agent_shell", v)

    val providerHost: String
        get() = try { URL(baseUrl).host } catch (e: Exception) { baseUrl }

    // Settings untuk peran pada provider+model tertentu.
    // model "" = model tersimpan provider itu.
    fun forRole(providerId: String, model: String): AISettings =
        AISettings(store, providerId.ifBlank { provider }, model)

    // Default Multi Agent untuk chat baru: toggle + konfigurasi
    // peran terakhir yang dipilih user (prefs). Belum pernah
    // diatur = off, Perencana/Reviewer on, peran mengikuti
    // provider/model chat saat ini (field kosong).
    var multiAgentDefault: Boolean
        get() = store.aiGet("multi_agent_default") == "1"
        set(v) = store.aiPut("multi_agent_default",
            if (v) "1" else "0")

    fun saveMultiDefaults(session: AISession) {
        multiAgentDefault = session.multiAgent
        store.aiPut("multi_def_planner_on",
            if (session.maPlannerOn) "1" else "0")
        store.aiPut("multi_def_reviewer_on",
            if (session.maReviewerOn) "1" else "0")
        store.aiPut("multi_def_planner_provider",
            session.maPlannerProvider)
        store.aiPut("multi_def_planner_model",
            session.maPlannerModel)
        store.aiPut("multi_def_executor_provider",
            session.maExecutorProvider)
        store.aiPut("multi_def_executor_model",
            session.maExecutorModel)
        store.aiPut("multi_def_reviewer_provider",
            session.maReviewerProvider)
        store.aiPut("multi_def_reviewer_model",
            session.maReviewerModel)
    }

    fun applyMultiDefaults(session: AISession) {
        session.multiAgent = multiAgentDefault
        store.aiGet("multi_def_planner_on")?.let {
            session.maPlannerOn = it == "1"
        }
        store.aiGet("multi_def_reviewer_on")?.let {
            session.maReviewerOn = it == "1"
        }
        session.maPlannerProvider =
            store.aiGet("multi_def_planner_provider") ?: ""
        session.maPlannerModel =
            store.aiGet("multi_def_planner_model") ?: ""
        session.maExecutorProvider =
            store.aiGet("multi_def_executor_provider") ?: ""
        session.maExecutorModel =
            store.aiGet("multi_def_executor_model") ?: ""
        session.maReviewerProvider =
            store.aiGet("multi_def_reviewer_provider") ?: ""
        session.maReviewerModel =
            store.aiGet("multi_def_reviewer_model") ?: ""
    }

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
                    val imgs = mutableListOf<String>()
                    val imgArr = it.optJSONArray("images")
                    if (imgArr != null) {
                        for (k in 0 until imgArr.length()) {
                            imgs.add(imgArr.optString(k))
                        }
                    }
                    session.items.add(AIItem(
                        it.optString("id", UUID.randomUUID().toString()),
                        it.optString("kind"), it.optString("tool", "run_script"),
                        it.optString("text"),
                        it.optString("script"), it.optString("output"),
                        it.optDouble("duration", 0.0),
                        it.optString("state", "done"), imgs,
                        it.optString("feedback"),
                        it.optString("reaction"),
                        it.optString("callId"),
                        it.optString("argsJson"),
                        it.optInt("retryCount"),
                        it.optString("failureKind"),
                        it.optString("savedPath"),
                        it.optString("savedScriptId"),
                        it.optString("roleLabel"),
                        if (it.has("exitCode") &&
                            !it.isNull("exitCode")
                        ) it.optInt("exitCode") else null,
                        it.optLong("startedAt"),
                        it.optString("environment")))
                }
                val history = o.optJSONArray("history") ?: JSONArray()
                for (j in 0 until history.length()) {
                    session.history.add(history.optString(j))
                }
                val usageArr = o.optJSONArray("usage")
                if (usageArr != null) {
                    session.usage = LongArray(7) {
                        usageArr.optLong(it)
                    }
                }
                session.cpStatus = o.optString("cpStatus")
                session.cpStep = o.optInt("cpStep")
                session.cpPhase = o.optString("cpPhase", "model")
                session.cpError = o.optString("cpError")
                // Multi Agent; sesi lama tanpa field = off,
                // peran mengikuti chat saat ini.
                session.multiAgent = o.optBoolean("multiAgent", false)
                session.maPlannerOn = o.optBoolean("maPlannerOn", true)
                session.maReviewerOn =
                    o.optBoolean("maReviewerOn", true)
                session.maPlannerProvider =
                    o.optString("maPlannerProvider")
                session.maPlannerModel = o.optString("maPlannerModel")
                session.maExecutorProvider =
                    o.optString("maExecutorProvider")
                session.maExecutorModel =
                    o.optString("maExecutorModel")
                session.maReviewerProvider =
                    o.optString("maReviewerProvider")
                session.maReviewerModel =
                    o.optString("maReviewerModel")
                val maUsageArr = o.optJSONArray("maUsage")
                if (maUsageArr != null) {
                    for (j in 0 until maUsageArr.length()) {
                        maUsageArr.optJSONObject(j)?.let {
                            session.maUsage.add(
                                AIRoleUsage.fromJson(it))
                        }
                    }
                }
                session.cpRole = o.optString("cpRole")
                session.cpReviewRound = o.optInt("cpReviewRound")
                session.cpTask = o.optString("cpTask")
                session.cpPlan = o.optString("cpPlan")
                session.cpReviewNote = o.optString("cpReviewNote")
                session.cpExecutorAnswer =
                    o.optString("cpExecutorAnswer")
                session.cpLastReviewedAnswer =
                    o.optString("cpLastReviewedAnswer")
                session.cpLoopNote = o.optString("cpLoopNote")
                session.updatedAt = o.optLong("updatedAt")
                session.pinned = o.optBoolean("pinned", false)
                // Sesi lama tanpa field = server ("").
                session.localTarget = o.optString("localTarget")
                    .takeIf {
                        it in listOf(
                            "none", "normal", "embedded",
                            "fdroid") || isAgentTarget(it)
                    } ?: ""
                session.agentName = o.optString("agentName")
                session.agentShell = o.optString("agentShell")
                val pendingArr = o.optJSONArray("cpPending")
                if (pendingArr != null) {
                    for (j in 0 until pendingArr.length()) {
                        pendingArr.optJSONObject(j)?.let {
                            session.cpPending.add(
                                AIPendingTool.fromJson(it))
                        }
                    }
                }
                val skillArr = o.optJSONArray("skillIds")
                if (skillArr != null) {
                    val ids = mutableListOf<String>()
                    for (j in 0 until skillArr.length()) {
                        ids.add(skillArr.optString(j))
                    }
                    session.skillIds = ids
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
            for (it in s.items) {
                val obj = JSONObject().put("id", it.id)
                    .put("kind", it.kind).put("tool", it.tool)
                    .put("text", it.text)
                    .put("script", it.script).put("output", it.output)
                    .put("duration", it.duration).put("state", it.state)
                    .put("feedback", it.feedback)
                    .put("reaction", it.reaction)
                    .put("callId", it.callId)
                    .put("argsJson", it.argsJson)
                    .put("retryCount", it.retryCount)
                    .put("failureKind", it.failureKind)
                    .put("savedPath", it.savedPath)
                    .put("savedScriptId", it.savedScriptId)
                    .put("roleLabel", it.roleLabel)
                    .put("startedAt", it.startedAt)
                    .put("environment", it.environment)
                it.exitCode?.let { code ->
                    obj.put("exitCode", code)
                }
                if (it.images.isNotEmpty()) {
                    val imgs = JSONArray()
                    for (img in it.images) imgs.put(img)
                    obj.put("images", imgs)
                }
                items.put(obj)
            }
            val history = JSONArray()
            for (h in s.history) history.put(h)
            val sessionObj = JSONObject().put("id", s.id)
                .put("title", s.title)
                .put("serverId", s.serverId).put("serverName", s.serverName)
                .put("model", s.model).put("items", items)
                .put("history", history)
            s.usage?.let { u ->
                val usageArr = JSONArray()
                for (v in u) usageArr.put(v)
                sessionObj.put("usage", usageArr)
            }
            sessionObj.put("updatedAt", s.updatedAt)
                .put("pinned", s.pinned)
                .put("localTarget", s.localTarget)
                .put("agentName", s.agentName)
                .put("agentShell", s.agentShell)
                .put("multiAgent", s.multiAgent)
                .put("maPlannerOn", s.maPlannerOn)
                .put("maReviewerOn", s.maReviewerOn)
                .put("maPlannerProvider", s.maPlannerProvider)
                .put("maPlannerModel", s.maPlannerModel)
                .put("maExecutorProvider", s.maExecutorProvider)
                .put("maExecutorModel", s.maExecutorModel)
                .put("maReviewerProvider", s.maReviewerProvider)
                .put("maReviewerModel", s.maReviewerModel)
            if (s.maUsage.isNotEmpty()) {
                val maArr = JSONArray()
                for (entry in s.maUsage) maArr.put(entry.toJson())
                sessionObj.put("maUsage", maArr)
            }
            if (s.cpStatus.isNotEmpty() || s.cpRole.isNotEmpty()) {
                val pending = JSONArray()
                for (pt in s.cpPending) pending.put(pt.toJson())
                sessionObj.put("cpStatus", s.cpStatus)
                    .put("cpStep", s.cpStep)
                    .put("cpPhase", s.cpPhase)
                    .put("cpError", s.cpError)
                    .put("cpPending", pending)
                    .put("cpRole", s.cpRole)
                    .put("cpReviewRound", s.cpReviewRound)
                    .put("cpTask", s.cpTask)
                    .put("cpPlan", s.cpPlan)
                    .put("cpReviewNote", s.cpReviewNote)
                    .put("cpExecutorAnswer", s.cpExecutorAnswer)
                    .put("cpLastReviewedAnswer",
                        s.cpLastReviewedAnswer)
                    .put("cpLoopNote", s.cpLoopNote)
            }
            s.skillIds?.let { ids ->
                val skillArr = JSONArray()
                for (id in ids) skillArr.put(id)
                sessionObj.put("skillIds", skillArr)
            }
            arr.put(sessionObj)
        }
        store.aiPut("sessions", arr.toString())
    }

    // Total semua chat:
    // total,input,cached,output,requests,context,unreported
    // (data lama 6 angka tetap terbaca, unreported mulai 0).
    fun usage(): LongArray {
        val raw = store.aiGet("usage") ?: return LongArray(7)
        val parts = raw.split(",").map { it.toLongOrNull() ?: 0L }
        return LongArray(7) { parts.getOrElse(it) { 0L } }
    }

    fun saveUsage(u: LongArray) = store.aiPut("usage", u.joinToString(","))
}

// Chip token chat ini: belum ada data server = —.
fun aiUsageChipText(u: LongArray): String =
    if (u.size > 4 && u[4] > 0) aiShortNumber(u[0]) else "—"

fun aiFullNumber(n: Long): String =
    java.text.NumberFormat.getIntegerInstance(
        java.util.Locale("in", "ID")).format(n)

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


// MARK: alat browser AI (web_search / web_fetch), dijalankan dari HP
// langsung via HttpURLConnection tanpa API key dan tanpa kredensial
// server. web_search memakai DuckDuckGo Lite (tanpa key).

private fun aiDecodeEntities(text: String): String {
    var out = Regex("&#(\\d+);").replace(text) { m ->
        val code = m.groupValues[1].toIntOrNull()
        if (code != null && code in 1..0x10FFFF) {
            String(Character.toChars(code))
        } else m.value
    }
    for ((entity, ch) in listOf("&nbsp;" to " ", "&lt;" to "<",
        "&gt;" to ">", "&quot;" to "\"", "&#39;" to "'",
        "&apos;" to "'", "&amp;" to "&")) {
        out = out.replace(entity, ch)
    }
    return out
}

private fun aiHTMLClean(html: String): String {
    val opts = setOf(RegexOption.IGNORE_CASE, RegexOption.DOT_MATCHES_ALL)
    var text = Regex("<(script|style|noscript|svg|head)[^>]*>.*?</\\1>", opts)
        .replace(html, " ")
    text = Regex("(?i)<br\\s*/?>|</(p|div|li|tr|h[1-6]|section|article)>")
        .replace(text, "\n")
    text = Regex("<[^>]+>").replace(text, " ")
    text = aiDecodeEntities(text)
    val out = mutableListOf<String>()
    var blank = false
    for (raw in text.split("\n")) {
        val line = raw.split(Regex("[ \\t]+"))
            .filter { it.isNotEmpty() }.joinToString(" ")
        if (line.isEmpty()) {
            if (!blank && out.isNotEmpty()) out.add("")
            blank = true
        } else {
            out.add(line); blank = false
        }
    }
    return out.joinToString("\n").trim()
}

private data class AIWebResult(
    val code: Int, val text: String, val finalUrl: String, val mime: String
)

private fun aiWebGet(startUrl: String): AIWebResult {
    var url = startUrl
    var redirects = 0
    while (true) {
        val conn = URL(url).openConnection() as HttpURLConnection
        conn.instanceFollowRedirects = false
        conn.connectTimeout = 30000
        conn.readTimeout = 30000
        conn.setRequestProperty("User-Agent",
            "Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 " +
            "(KHTML, like Gecko) Chrome/120.0 Mobile Safari/537.36")
        conn.setRequestProperty("Accept",
            "text/html,application/xhtml+xml,text/plain;q=0.9,*/*;q=0.5")
        // Sengaja tanpa Authorization/cookie: tidak ada key atau
        // kredensial server yang dikirim ke web.
        val code = conn.responseCode
        val location = conn.getHeaderField("Location")
        if (code in 301..308 && location != null && redirects < 5) {
            url = URL(URL(url), location).toString()
            redirects++
            conn.disconnect()
            continue
        }
        val mime = conn.contentType ?: ""
        val charset = Regex("charset=([A-Za-z0-9._-]+)", RegexOption.IGNORE_CASE)
            .find(mime)?.groupValues?.get(1) ?: "UTF-8"
        val stream = if (code >= 400) conn.errorStream else conn.inputStream
        val bytes = ByteArrayOutputStream()
        stream?.use { input ->
            val buf = ByteArray(16384)
            while (bytes.size() < 2_000_000) {
                val n = input.read(buf)
                if (n < 0) break
                bytes.write(buf, 0, minOf(n, 2_000_000 - bytes.size()))
            }
        }
        val text = try {
            String(bytes.toByteArray(), charset(charset))
        } catch (e: Exception) {
            String(bytes.toByteArray(), Charsets.UTF_8)
        }
        return AIWebResult(code, text, url, mime)
    }
}

private suspend fun aiWebSearch(query: String): String =
    withContext(Dispatchers.IO) {
        val q = query.trim()
        if (q.isEmpty()) throw RemoteException("Query pencarian kosong.")
        val url = "https://lite.duckduckgo.com/lite/?q=" +
            java.net.URLEncoder.encode(q, "UTF-8")
        val res = aiWebGet(url)
        if (res.code >= 400) throw RemoteException(
            "HTTP ${res.code} dari DuckDuckGo saat mencari \"$q\".")
        val opts = setOf(RegexOption.IGNORE_CASE, RegexOption.DOT_MATCHES_ALL)
        var links = Regex(
            "<a[^>]+href=[\"']([^\"']+)[\"'][^>]*class=['\"]result-link['\"][^>]*>(.*?)</a>",
            opts).findAll(res.text).toList()
        if (links.isEmpty()) {
            links = Regex(
                "<a[^>]+class=['\"]result-link['\"][^>]*href=[\"']([^\"']+)[\"'][^>]*>(.*?)</a>",
                opts).findAll(res.text).toList()
        }
        val snippets = Regex(
            "class=['\"]result-snippet['\"][^>]*>(.*?)</td>", opts)
            .findAll(res.text).toList()
        if (links.isEmpty()) throw RemoteException(
            "Tidak ada hasil untuk \"$q\" (atau DuckDuckGo " +
            "memblokir permintaan). Coba query lain.")
        val out = StringBuilder("Hasil pencarian web: $q\n")
        for ((i, link) in links.take(8).withIndex()) {
            var href = link.groupValues[1].replace("&amp;", "&")
            if (href.startsWith("//")) href = "https:$href"
            val uddg = Regex("[?&]uddg=([^&]+)").find(href)?.groupValues?.get(1)
            if (uddg != null) {
                href = java.net.URLDecoder.decode(uddg, "UTF-8")
            }
            out.append("\n${i + 1}. ${aiHTMLClean(link.groupValues[2])}\n   $href")
            val snippet = snippets.getOrNull(i)
                ?.let { aiHTMLClean(it.groupValues[1]) } ?: ""
            if (snippet.isNotEmpty()) {
                out.append("\n   " + snippet.take(300))
            }
            out.append("\n")
        }
        out.toString().trim()
    }


// MARK: sesi browser WebView ber-JavaScript (web_fetch/browser_action)
//
// Satu WebView persisten (di luar layar) menjalankan JavaScript
// halaman/SPA sungguhan. Tanpa login otomatis dan tanpa menyuntikkan
// API key/kredensial server. Captcha/OTP tidak diselesaikan alat ini;
// type menolak field password/kartu/OTP.

fun aiBrowserURL(rawUrl: String): String {
    var text = rawUrl.trim()
    if (!text.contains("://")) text = "https://$text"
    val parsed = try { URL(text) } catch (e: Exception) { null }
    if (parsed == null ||
        (parsed.protocol != "http" && parsed.protocol != "https") ||
        parsed.host.isNullOrEmpty()) {
        throw RemoteException(
            "URL tidak valid / hanya http(s) yang bisa dibuka: $rawUrl")
    }
    return text
}

fun aiBrowserActionDetail(args: JSONObject): String {
    val parts = mutableListOf(args.optString("action", "extract"))
    for (key in listOf("url", "text", "selector", "value", "direction")) {
        val v = args.optString(key)
        if (v.isNotEmpty()) parts.add("$key=$v")
    }
    if (args.has("amount")) parts.add("amount=${args.optInt("amount")}")
    return parts.joinToString(" ")
}

class AIBrowserSession(private val context: Context) {
    private var webView: WebView? = null
    private var navCont: CancellableContinuation<Unit>? = null

    private fun view(): WebView {
        webView?.let { return it }
        val created = WebView(context)
        created.settings.javaScriptEnabled = true
        created.settings.domStorageEnabled = true
        created.settings.userAgentString =
            "Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 " +
            "(KHTML, like Gecko) Chrome/120.0 Mobile Safari/537.36"
        created.webViewClient = object : WebViewClient() {
            override fun onPageFinished(view: WebView?, url: String?) {
                val cont = navCont
                navCont = null
                cont?.resume(Unit)
            }
            override fun onReceivedError(
                view: WebView?, request: WebResourceRequest?,
                error: WebResourceError?
            ) {
                if (request?.isForMainFrame == true) {
                    val cont = navCont
                    navCont = null
                    cont?.resumeWithException(RemoteException(
                        "Browser gagal memuat halaman: " +
                        (error?.description?.toString() ?: "error jaringan")))
                }
            }
        }
        webView = created
        return created
    }

    fun cancel() {
        val view = webView ?: return
        view.post {
            view.stopLoading()
            val cont = navCont
            navCont = null
            cont?.resumeWithException(
                RemoteException("Browser dibatalkan user."))
        }
    }

    private suspend fun waitNavigation(start: () -> Unit) {
        val done = withTimeoutOrNull(25_000) {
            suspendCancellableCoroutine<Unit> { cont ->
                navCont = cont
                cont.invokeOnCancellation {
                    webView?.stopLoading()
                    if (navCont === cont) navCont = null
                }
                start()
            }
        }
        if (done == null) {
            webView?.stopLoading()
            navCont = null
            throw RemoteException(
                "Timeout 25 detik menunggu halaman browser.")
        }
    }

    private suspend fun evaluate(js: String): String =
        suspendCancellableCoroutine { cont ->
            view().evaluateJavascript(js) { value ->
                if (!cont.isActive) return@evaluateJavascript
                val text = when {
                    value == null || value == "null" -> ""
                    value.startsWith("\"") -> try {
                        JSONObject("{\"v\":$value}").optString("v")
                    } catch (e: Exception) { value }
                    else -> value
                }
                cont.resume(text)
            }
        }

    private suspend fun settle() {
        for (i in 0 until 8) {
            delay(500)
            val ready = try { evaluate("document.readyState") }
                catch (e: Exception) { "" }
            if (ready == "complete") break
        }
        delay(700)
    }

    suspend fun open(rawUrl: String): String = withContext(Dispatchers.Main) {
        val url = aiBrowserURL(rawUrl)
        waitNavigation { view().loadUrl(url) }
        settle()
        extract()
    }

    suspend fun extract(): String = withContext(Dispatchers.Main) {
        if (view().url.isNullOrEmpty()) {
            throw RemoteException(
                "Browser belum membuka halaman. Pakai " +
                "browser_action open dulu.")
        }
        val js = """
            (function(){
              const clean=s=>(s||'').replace(/[ \t]+/g,' ')
                .replace(/\n{3,}/g,'\n\n').trim();
              const text=clean(document.body?document.body.innerText:'');
              const seen=new Set(),links=[];
              document.querySelectorAll('a[href]').forEach(a=>{
                const href=a.href;
                const label=clean(a.innerText
                  ||a.getAttribute('aria-label')||'');
                if(!href||!/^https?:/.test(href)||seen.has(href))return;
                seen.add(href);
                if(links.length<40)
                  links.push({text:label.slice(0,120),href:href});
              });
              const controls=[];
              document.querySelectorAll(
                'button,input,textarea,select,[role=button]')
                .forEach(el=>{
                  if(controls.length>=30)return;
                  const label=clean(el.innerText||el.value
                    ||el.placeholder||el.getAttribute('aria-label')
                    ||el.name||el.type||el.tagName);
                  if(label)controls.push(label.slice(0,100));
                });
              return JSON.stringify({title:document.title||'',
                url:location.href,text:text.slice(0,30000),
                total:text.length,links:links,controls:controls});
            })()
        """.trimIndent()
        val raw = evaluate(js)
        val obj = try { JSONObject(raw) } catch (e: Exception) {
            throw RemoteException("Gagal membaca isi halaman dari WebView.")
        }
        val title = obj.optString("title")
        val url = obj.optString("url")
        var text = obj.optString("text")
        val total = obj.optInt("total", text.length)
        if (text.isEmpty()) {
            text = "(halaman tidak menampilkan teks; mungkin " +
                "butuh login/captcha yang diselesaikan user)"
        }
        val out = StringBuilder()
        if (title.isNotEmpty()) out.append("Judul: $title\n")
        out.append("URL: $url\n\n")
        if (text.length > 10000) {
            out.append(text.take(10000))
                .append("\n\n[…dipotong, total $total karakter]")
        } else {
            out.append(text)
        }
        val links = obj.optJSONArray("links")
        if (links != null && links.length() > 0) {
            out.append("\n\nLink penting:")
            for (i in 0 until links.length()) {
                val link = links.getJSONObject(i)
                val label = link.optString("text")
                val href = link.optString("href")
                out.append("\n- ${label.ifEmpty { href }} — $href")
            }
        }
        val controls = obj.optJSONArray("controls")
        if (controls != null && controls.length() > 0) {
            val labels = (0 until controls.length())
                .map { controls.optString(it) }
            out.append("\n\nKontrol: " + labels.joinToString(" | "))
        }
        out.toString()
    }

    suspend fun perform(args: JSONObject): String =
        withContext(Dispatchers.Main) {
            when (val action = args.optString("action", "extract")
                .lowercase()) {
                "open" -> open(args.optString("url"))
                "extract" -> extract()
                "back" -> {
                    if (!view().canGoBack()) {
                        "Tidak ada halaman sebelumnya.\n\n" + extract()
                    } else {
                        waitNavigation { view().goBack() }
                        settle()
                        extract()
                    }
                }
                "scroll" -> {
                    val amount = args.optInt("amount", 800)
                        .coerceIn(100, 5000)
                    val delta = if (args.optString("direction", "down")
                            .lowercase() == "up") -amount else amount
                    evaluate("window.scrollBy(0,$delta); 'ok'")
                    delay(600)
                    extract()
                }
                "click" -> {
                    val selector = args.optString("selector")
                    val text = args.optString("text")
                    if (selector.isEmpty() && text.isEmpty()) {
                        throw RemoteException(
                            "click butuh text (label tombol/link) " +
                            "atau selector CSS.")
                    }
                    val js = """
                        (function(){
                          const sel=${JSONObject.quote(selector)};
                          const wanted=${JSONObject.quote(text)}
                            .toLowerCase();
                          let el=null;
                          if(sel){try{el=document.querySelector(sel);}
                            catch(e){return JSON.stringify({ok:false,
                              msg:'Selector tidak valid: '+sel});}}
                          if(!el&&wanted){
                            const all=[...document.querySelectorAll(
                              'a,button,[role=button],'
                              +'input[type=submit],input[type=button]')];
                            const visible=all.filter(e=>{
                              const r=e.getBoundingClientRect();
                              return r.width>0&&r.height>0;});
                            const label=e=>(e.innerText||e.value
                              ||e.getAttribute('aria-label')||'')
                              .trim().toLowerCase();
                            el=visible.find(e=>label(e)===wanted)
                              ||visible.find(e=>label(e).includes(wanted));
                          }
                          if(!el)return JSON.stringify({ok:false,
                            msg:'Elemen klik tidak ditemukan.'});
                          el.scrollIntoView({block:'center'});
                          const desc=(el.innerText||el.value||el.href
                            ||el.tagName||'').trim().slice(0,120);
                          el.click();
                          return JSON.stringify({ok:true,msg:desc});
                        })()
                    """.trimIndent()
                    val obj = try { JSONObject(evaluate(js)) }
                        catch (e: Exception) { JSONObject() }
                    if (!obj.optBoolean("ok")) {
                        throw RemoteException(obj.optString("msg")
                            .ifEmpty { "Elemen klik tidak ditemukan." })
                    }
                    delay(1500)
                    settle()
                    "Klik: ${obj.optString("msg")}\n\n" + extract()
                }
                "type" -> {
                    val selector = args.optString("selector")
                    val value = args.optString("value")
                        .ifEmpty { args.optString("text") }
                    if (selector.isEmpty()) {
                        throw RemoteException(
                            "type butuh selector CSS field-nya.")
                    }
                    val js = """
                        (function(){
                          const sel=${JSONObject.quote(selector)};
                          const value=${JSONObject.quote(value)};
                          let el=null;
                          try{el=document.querySelector(sel);}
                          catch(e){return JSON.stringify({ok:false,
                            msg:'Selector tidak valid: '+sel});}
                          if(!el)return JSON.stringify({ok:false,
                            msg:'Field tidak ditemukan: '+sel});
                          const type=(el.type||'').toLowerCase();
                          const auto=(el.autocomplete||'').toLowerCase();
                          if(type==='password'
                            ||auto.includes('password')
                            ||auto.includes('cc-')
                            ||auto.includes('one-time-code'))
                            return JSON.stringify({ok:false,
                              msg:'Field password/kartu/OTP ditolak: '
                                +'kredensial tidak dimasukkan AI.'});
                          el.focus();
                          if(el.isContentEditable){
                            el.innerText=value;
                          }else{
                            const proto=el.tagName==='TEXTAREA'
                              ?HTMLTextAreaElement.prototype
                              :HTMLInputElement.prototype;
                            const setter=Object
                              .getOwnPropertyDescriptor(proto,'value');
                            if(setter&&setter.set)
                              setter.set.call(el,value);
                            else el.value=value;
                          }
                          el.dispatchEvent(
                            new Event('input',{bubbles:true}));
                          el.dispatchEvent(
                            new Event('change',{bubbles:true}));
                          return JSON.stringify({ok:true,
                            msg:'Terisi: '
                              +(el.name||el.placeholder||sel)});
                        })()
                    """.trimIndent()
                    val obj = try { JSONObject(evaluate(js)) }
                        catch (e: Exception) { JSONObject() }
                    if (!obj.optBoolean("ok")) {
                        throw RemoteException(obj.optString("msg")
                            .ifEmpty { "Field tidak ditemukan." })
                    }
                    delay(800)
                    "${obj.optString("msg", "Terisi")}\n\n" + extract()
                }
                else -> throw RemoteException(
                    "action browser tidak dikenal: $action. Pakai " +
                    "open/click/type/scroll/back/extract.")
            }
        }
}

// web_fetch: WebView ber-JS dulu; gagal/timeout jatuh ke fetch biasa.
private suspend fun aiWebFetch(rawUrl: String,
                               browser: AIBrowserSession): String {
    return try {
        browser.open(rawUrl)
    } catch (e: CancellationException) {
        throw e
    } catch (e: Exception) {
        val plain = aiWebFetchPlain(rawUrl)
        "(WebView gagal: ${e.message} — fallback fetch biasa " +
            "tanpa JS)\n\n" + plain
    }
}

private suspend fun aiWebFetchPlain(rawUrl: String): String =
    withContext(Dispatchers.IO) {
        var text = rawUrl.trim()
        if (!text.contains("://")) text = "https://$text"
        val parsed = try { URL(text) } catch (e: Exception) { null }
        if (parsed == null ||
            (parsed.protocol != "http" && parsed.protocol != "https") ||
            parsed.host.isNullOrEmpty()) {
            throw RemoteException(
                "URL tidak valid / hanya http(s) yang bisa dibuka: $rawUrl")
        }
        val res = aiWebGet(text)
        if (res.code >= 400) throw RemoteException(
            "HTTP ${res.code} saat membuka ${res.finalUrl}")
        val mime = res.mime.lowercase()
        if (mime.isNotEmpty() && !mime.contains("text/") &&
            !mime.contains("json") && !mime.contains("xml") &&
            !mime.contains("javascript")) {
            throw RemoteException(
                "Konten bukan teks (${res.mime}) di ${res.finalUrl}, " +
                "tidak bisa dibaca sebagai teks.")
        }
        val opts = setOf(RegexOption.IGNORE_CASE, RegexOption.DOT_MATCHES_ALL)
        val title = Regex("<title[^>]*>(.*?)</title>", opts)
            .find(res.text)?.groupValues?.get(1)
            ?.let { aiHTMLClean(it) } ?: ""
        val isHTML = mime.contains("html") ||
            res.text.lowercase().contains("<html")
        var cleaned = if (isHTML) aiHTMLClean(res.text) else res.text.trim()
        if (cleaned.isEmpty()) {
            cleaned = "(halaman kosong atau isinya butuh JavaScript)"
        }
        val out = StringBuilder()
        if (title.isNotEmpty()) out.append("Judul: $title\n")
        out.append("URL: ${res.finalUrl}\n\n")
        if (cleaned.length > 10000) {
            out.append(cleaned.take(10000))
                .append("\n\n[…dipotong, total ${cleaned.length} karakter]")
        } else {
            out.append(cleaned)
        }
        out.toString()
    }

// Lampiran composer (tombol +): file/foto/video/kamera dari HP,
// diupload ke ~/workspace/ai-workdir/ di server target saat kirim.
data class AIAttachment(
    val id: String = UUID.randomUUID().toString(),
    val name: String,
    val kind: String, // file | photo | video
    val mime: String,
    val data: ByteArray
)

fun aiWorkdirName(raw: String): String {
    val clean = raw.map {
        if (it.isLetterOrDigit() || it == '.' || it == '-' || it == '_') it
        else '-'
    }.joinToString("").trim('-', '.')
    return clean.ifEmpty { "lampiran" }
}

fun aiSizeText(bytes: Int): String = when {
    bytes >= 1024 * 1024 -> "%.1f MB".format(bytes / 1048576.0)
    bytes >= 1024 -> "%.0f KB".format(bytes / 1024.0)
    else -> "$bytes B"
}


// Permintaan approval tool: nama tool + detail + label
// environment/target tempat tool akan jalan (server profil
// / Local Normal / Termux Tertanam / Termux F-Droid /
// Browser / Files) supaya user menyetujui dengan tahu
// persis perintahnya jalan di mana.
// Hasil run_script lokal: output gabung + exit code asli
// (null = timeout/tidak diketahui). Marker [exit N]
// ditambah lewat CapturedOutput.displayText supaya format
// ke model sama dengan server.
data class AILocalRunResult(
    val output: String, val exitCode: Int?,
    val timedOut: Boolean = false
)

data class AIApprovalRequest(
    val toolName: String,
    val detail: String,
    val environmentLabel: String,
    val deferred: CompletableDeferred<Boolean>
)

// Runtime AI Chat bersama, TIDAK terikat lifecycle composable:
// scope + state hidup di object ini, jadi pindah tab/layar atau
// app background tidak membatalkan loop model/tool yang jalan.
// Foreground service (AIChatService) menopang prosesnya.
object AIChatRuntime {
    val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main)
    var settings: AISettings? = null
    var sessions: MutableList<AISession> = mutableListOf()
    val sessionState = mutableStateOf(AISession())
    val items = mutableStateListOf<AIItem>()
    val serverIdState = mutableStateOf("")
    // Target lokal chat aktif ("" = server); cermin
    // session.localTarget supaya header/chip recompose.
    val localTargetState = mutableStateOf("")
    val thinkingState = mutableStateOf(false)
    val streamingTextState = mutableStateOf("")
    val streamingReasoningState = mutableStateOf("")
    // Label peran yang sedang streaming (Multi Agent);
    // "" = satu model.
    val streamingLabelState = mutableStateOf("")
    val planModeState = mutableStateOf(false)
    val liveToolState = mutableStateOf<AIItem?>(null)
    val liveStateState = mutableStateOf("")
    val modelNameState = mutableStateOf("")
    val usageState = mutableStateOf(LongArray(7))
    val allUsageState = mutableStateOf(LongArray(7))
    val approvalState =
        mutableStateOf<AIApprovalRequest?>(null)
    // Konfirmasi rerun tool mutasi unknown:
    // Triple(detail, label environment asal, deferred)
    val rerunState = mutableStateOf<Triple<String, String,
        CompletableDeferred<Boolean>>?>(null)
    val jobState = mutableStateOf<Job?>(null)
    val loopActiveState = mutableStateOf(false)
    var browser: AIBrowserSession? = null
    val attachments = mutableStateListOf<AIAttachment>()
    var initialized = false
    // Diisi composable: stop bersih (approval/rerun ditolak,
    // browser dibatalkan, checkpoint ditandai terputus).
    var stopHook: (() -> Unit)? = null

    fun requestStop() {
        val hook = stopHook
        if (hook != null) hook() else jobState.value?.cancel()
    }
}

// --- save_file ke Documents/MJR Files/AI (MediaStore) ---
// API 29+: MediaStore Files RELATIVE_PATH Documents/MJR Files/AI,
// terlihat di Files > Documents. API 26-28: folder eksternal
// khusus app (Documents/MJR Files/AI) karena MediaStore
// RELATIVE_PATH belum ada. Nama sudah ada tidak ditimpa:
// suffix (2), (3), dst.

fun aiSanitizeFileComponent(raw: String): String {
    val name = raw.trim()
    require(name.isNotEmpty() && name != "." && name != ".." &&
        !name.contains("..") &&
        name.none { it in "/\\:*?\"<>|" || it.code < 32 }) {
        "Nama file/folder tidak valid: $raw. Pakai nama " +
            "sederhana tanpa / atau .."
    }
    return name
}

fun aiFileSizeText(bytes: Int): String = when {
    bytes >= 1024 * 1024 ->
        "%.1f MB".format(bytes / 1048576.0)
    bytes >= 1024 -> "%.1f KB".format(bytes / 1024.0)
    else -> "$bytes B"
}

private fun aiMimeForName(name: String): String =
    when (name.substringAfterLast('.', "").lowercase()) {
        "md", "markdown" -> "text/markdown"
        "json" -> "application/json"
        "html", "htm" -> "text/html"
        "csv" -> "text/csv"
        "xml" -> "text/xml"
        else -> "text/plain"
    }

// Mengembalikan Pair(uriString untuk Buka/Bagikan, path tampil).
fun aiSaveFileToDocuments(
    context: Context, name: String, content: String,
    folder: String
): Pair<String, String> {
    val bytes = content.toByteArray(Charsets.UTF_8)
    require(bytes.size <= 5 * 1024 * 1024) {
        "Isi file ${bytes.size} byte melebihi batas 5 MB."
    }
    val cleanName = aiSanitizeFileComponent(name)
    val folderParts = folder.trim().split('/')
        .filter { it.isNotBlank() }
        .map { aiSanitizeFileComponent(it) }
    val relativeDir = (listOf("Documents", "MJR Files", "AI") +
        folderParts).joinToString("/")
    if (android.os.Build.VERSION.SDK_INT >= 29) {
        val resolver = context.contentResolver
        val collection = MediaStore.Files
            .getContentUri(MediaStore.VOLUME_EXTERNAL_PRIMARY)
        fun exists(candidate: String): Boolean {
            resolver.query(
                collection, arrayOf(MediaStore.MediaColumns._ID),
                "${MediaStore.MediaColumns.RELATIVE_PATH}=? AND " +
                    "${MediaStore.MediaColumns.DISPLAY_NAME}=?",
                arrayOf("$relativeDir/", candidate), null
            )?.use { return it.moveToFirst() }
            return false
        }
        var finalName = cleanName
        var n = 2
        while (exists(finalName)) {
            val base = cleanName.substringBeforeLast('.', cleanName)
            val ext = cleanName.substringAfterLast('.', "")
            finalName = if (ext.isEmpty() || base == cleanName) {
                "$cleanName ($n)"
            } else {
                "$base ($n).$ext"
            }
            n++
        }
        val values = ContentValues().apply {
            put(MediaStore.MediaColumns.DISPLAY_NAME, finalName)
            put(MediaStore.MediaColumns.MIME_TYPE,
                aiMimeForName(finalName))
            put(MediaStore.MediaColumns.RELATIVE_PATH, relativeDir)
            put(MediaStore.MediaColumns.IS_PENDING, 1)
        }
        val uri = resolver.insert(collection, values)
            ?: throw Exception("MediaStore menolak membuat file")
        try {
            resolver.openOutputStream(uri)?.use { it.write(bytes) }
                ?: throw Exception("Tidak bisa membuka file tujuan")
            values.clear()
            values.put(MediaStore.MediaColumns.IS_PENDING, 0)
            resolver.update(uri, values, null, null)
        } catch (e: Exception) {
            resolver.delete(uri, null, null)
            throw e
        }
        return uri.toString() to "$relativeDir/$finalName"
    }
    val baseDir = context.getExternalFilesDir(
        android.os.Environment.DIRECTORY_DOCUMENTS)
        ?: context.filesDir
    var dir = File(baseDir, "MJR Files/AI")
    for (part in folderParts) dir = File(dir, part)
    dir.mkdirs()
    var target = File(dir, cleanName)
    var n = 2
    while (target.exists()) {
        val base = cleanName.substringBeforeLast('.', cleanName)
        val ext = cleanName.substringAfterLast('.', "")
        target = File(dir, if (ext.isEmpty() || base == cleanName) {
            "$cleanName ($n)"
        } else {
            "$base ($n).$ext"
        })
        n++
    }
    target.writeBytes(bytes)
    return Uri.fromFile(target).toString() to
        "Documents/MJR Files/AI/" +
        (folderParts + target.name).joinToString("/")
}

@OptIn(ExperimentalFoundationApi::class)
@Composable
fun AIChatScreen(store: AppStore, onBack: () -> Unit) {
    val context = LocalContext.current
    // State + scope dari AIChatRuntime: keluar layar/tab atau
    // app background tidak membatalkan loop yang jalan.
    if (!AIChatRuntime.initialized) {
        val rtSettings = AISettings(store)
        AIChatRuntime.settings = rtSettings
        AIChatRuntime.sessions = rtSettings.sessions()
        val first = AIChatRuntime.sessions.firstOrNull()
            ?: AISession(
                serverId = rtSettings.lastServerId,
                localTarget = rtSettings.lastLocalTarget
            ).also {
                rtSettings.applyMultiDefaults(it)
            }
        AIChatRuntime.sessionState.value = first
        AIChatRuntime.items.clear()
        AIChatRuntime.items.addAll(first.items)
        AIChatRuntime.serverIdState.value = first.serverId
        AIChatRuntime.localTargetState.value = first.localTarget
        AIChatRuntime.modelNameState.value = rtSettings.model
        AIChatRuntime.usageState.value =
            first.usage?.copyOf() ?: LongArray(7)
        AIChatRuntime.allUsageState.value = rtSettings.usage()
        AIChatRuntime.browser = AIBrowserSession(
            context.applicationContext)
        // Browser gabungan (tab lokal/Remote VPS/HAR):
        // store diteruskan supaya make_python_script bisa
        // save_script ke menu Script.
        BrowserStore.init(context, store)
        AgentDesktopStore.init(context)
        // Checkpoint running saat proses baru naik = proses lama
        // mati di tengah: tandai terputus + kartu unknown.
        if (first.cpStatus == "running") {
            first.cpStatus = "interrupted"
            for (pt in first.cpPending) {
                if (pt.state == "running") pt.state = "unknown"
            }
            if (first.cpError.isEmpty()) {
                first.cpError = if (first.cpRole.isNotEmpty()) {
                    "Terputus saat peran " +
                        aiRoleName(first.cpRole) +
                        " di langkah ${first.cpStep}. " +
                        "Checkpoint tersimpan; Lanjutkan " +
                        "meneruskan peran itu saja."
                } else {
                    "Terputus di langkah ${first.cpStep}. " +
                        "Hasil tool yang sudah selesai " +
                        "tersimpan."
                }
            }
            for (pt in first.cpPending.filter {
                it.state == "unknown"
            }) {
                if (AIChatRuntime.items.none {
                        it.callId == pt.callId
                    }) {
                    AIChatRuntime.items.add(AIItem(
                        kind = "tool", tool = pt.tool,
                        script = pt.detail,
                        output = "Terputus di tengah jalan " +
                            "(app keluar/dibunuh). Hasil tool " +
                            "ini tidak diketahui; ketuk Retry " +
                            "untuk menjalankan ulang, atau " +
                            "Lanjutkan untuk konfirmasi dulu.",
                        state = "failed", callId = pt.callId,
                        argsJson = pt.argsJson,
                        failureKind = "network",
                        environment = pt.environment))
                }
            }
            first.items.clear()
            first.items.addAll(AIChatRuntime.items)
            val idx = AIChatRuntime.sessions.indexOfFirst {
                it.id == first.id
            }
            if (idx >= 0) {
                AIChatRuntime.sessions[idx] = first
            } else {
                AIChatRuntime.sessions.add(0, first)
            }
            rtSettings.saveSessions(AIChatRuntime.sessions)
        }
        AIChatRuntime.initialized = true
    }
    val settings = AIChatRuntime.settings!!
    val scope = AIChatRuntime.scope
    val sessions = AIChatRuntime.sessions
    var session by AIChatRuntime.sessionState
    val items = AIChatRuntime.items
    var serverId by AIChatRuntime.serverIdState
    var localTarget by AIChatRuntime.localTargetState
    var input by remember { mutableStateOf("") }
    var thinking by AIChatRuntime.thinkingState
    var streamingText by AIChatRuntime.streamingTextState
    var streamingReasoning by AIChatRuntime.streamingReasoningState
    var streamingLabel by AIChatRuntime.streamingLabelState
    // Session bukan snapshot state: naikkan ini tiap toggle /
    // konfigurasi Multi Agent berubah supaya header + settings
    // membaca ulang field sesi.
    var multiTick by remember { mutableStateOf(0) }
    var skillsVersion by remember { mutableStateOf(0) }
    fun activeSkills(): List<AISkill> {
        skillsVersion
        val all = settings.skills()
        val ids = session.skillIds
        return if (ids != null) all.filter { it.id in ids }
            else all.filter { it.enabled }
    }
    var planMode by AIChatRuntime.planModeState
    var liveTool by AIChatRuntime.liveToolState
    var liveState by AIChatRuntime.liveStateState
    var modelName by AIChatRuntime.modelNameState
    var usage by AIChatRuntime.usageState
    var allUsage by AIChatRuntime.allUsageState
    var dialog by remember { mutableStateOf("") }
    var showBrowser by remember { mutableStateOf(false) }
    // Drawer riwayat kiri gaya macOS (ModalNavigationDrawer:
    // scrim + gestur tepi). State di sini, isi drawer di
    // AIHistoryDrawer; buka/tutup lewat scope UI lokal
    // (bukan scope runtime loop).
    val drawerState = rememberDrawerState(DrawerValue.Closed)
    val uiScope = rememberCoroutineScope()
    fun openHistoryDrawer() {
        uiScope.launch { drawerState.open() }
    }
    fun closeHistoryDrawer() {
        uiScope.launch { drawerState.close() }
    }
    // Banner chat panjang ditutup per sesi, tidak memaksa.
    var longBannerDismissedFor by remember { mutableStateOf("") }
    // Naik sesudah Chat Settings ditutup supaya perkiraan
    // request dihitung ulang dengan setting hemat terbaru.
    var settingsVersion by remember { mutableStateOf(0) }
    var approval by AIChatRuntime.approvalState
    var rerunConfirm by AIChatRuntime.rerunState
    var job by AIChatRuntime.jobState
    val listState = rememberLazyListState()
    // Tombol lompat ke bawah + auto-scroll sopan: hanya
    // auto-scroll bila user memang sedang di bawah
    // (stickToBottom). User membaca riwayat di atas =
    // pesan baru tidak memaksa scroll, tombol melayang
    // muncul dengan badge jumlah pesan baru.
    val stickToBottomState = remember { mutableStateOf(true) }
    val newSinceBottomState = remember { mutableStateOf(0) }
    val prevItemCountState = remember { mutableStateOf(0) }
    val jumpingToBottomState = remember { mutableStateOf(false) }
    val isAtBottom by remember {
        derivedStateOf {
            val info = listState.layoutInfo
            val total = info.totalItemsCount
            val last = info.visibleItemsInfo.lastOrNull()
            total == 0 || (last != null &&
                last.index >= total - 1 &&
                last.offset + last.size <=
                    info.viewportEndOffset + 8)
        }
    }
    // Muncul hanya bila jarak ke bawah berarti: minimal
    // 2 item dari terbawah, atau sisa scroll > 300px.
    val showJumpButton by remember {
        derivedStateOf {
            val info = listState.layoutInfo
            val total = info.totalItemsCount
            val last = info.visibleItemsInfo.lastOrNull()
            if (total == 0 || last == null || isAtBottom) {
                false
            } else {
                val remainingPx =
                    if (last.index >= total - 1) {
                        (last.offset + last.size) -
                            info.viewportEndOffset
                    } else {
                        Int.MAX_VALUE
                    }
                total - 1 - last.index >= 2 ||
                    remainingPx > 300
            }
        }
    }
    val browser = AIChatRuntime.browser!!
    // Cache device Agent Desktop untuk picker target; relay
    // belum dikonfigurasi = diam (refreshDevices no-op).
    LaunchedEffect(Unit) {
        AgentDesktopStore.init(context)
        AgentDesktopStore.refreshDevices()
    }
    val attachments = AIChatRuntime.attachments
    var attachError by remember { mutableStateOf("") }
    var uploading by remember { mutableStateOf(false) }
    var editTarget by remember {
        mutableStateOf<Pair<String, String>?>(null)
    }
    var editText by remember { mutableStateOf("") }
    var pendingVideoUri by remember { mutableStateOf<Uri?>(null) }
    // Izin notifikasi foreground service AI (Android 13+);
    // ditolak pun loop tetap jalan, hanya tanpa notifikasi.
    val notifLauncher = rememberLauncherForActivityResult(
        ActivityResultContracts.RequestPermission()
    ) { }
    fun ensureNotificationPermission() {
        if (android.os.Build.VERSION.SDK_INT >= 33 &&
            context.checkSelfPermission(
                android.Manifest.permission.POST_NOTIFICATIONS
            ) != android.content.pm.PackageManager
                .PERMISSION_GRANTED
        ) {
            notifLauncher.launch(
                android.Manifest.permission.POST_NOTIFICATIONS)
        }
    }

    fun addAttachment(att: AIAttachment) {
        if (att.data.size > 100 * 1024 * 1024) {
            attachError = "${att.name} terlalu besar " +
                "(${aiSizeText(att.data.size)}, maks 100 MB)."
            return
        }
        attachments.add(att)
    }

    fun readUri(uri: Uri, kindHint: String) {
        scope.launch {
            try {
                val att = withContext(Dispatchers.IO) {
                    val resolver = context.contentResolver
                    var name = ""
                    resolver.query(uri, null, null, null, null)?.use { c ->
                        val idx = c.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                        if (idx >= 0 && c.moveToFirst()) {
                            name = c.getString(idx) ?: ""
                        }
                    }
                    val mime = resolver.getType(uri)
                        ?: "application/octet-stream"
                    val bytes = resolver.openInputStream(uri)?.use {
                        it.readBytes()
                    } ?: throw Exception("file kosong/tidak terbaca")
                    val kind = when {
                        mime.startsWith("image/") -> "photo"
                        mime.startsWith("video/") -> "video"
                        else -> kindHint
                    }
                    if (name.isBlank()) {
                        val ext = mime.substringAfter('/', "bin")
                            .substringBefore(';')
                        name = "$kind-${System.currentTimeMillis() / 1000}.$ext"
                    }
                    if (kind == "photo") {
                        val bmp = android.graphics.BitmapFactory
                            .decodeByteArray(bytes, 0, bytes.size)
                        if (bmp != null) {
                            val maxSide = 1568
                            val scale = minOf(1f, maxSide.toFloat() /
                                maxOf(bmp.width, bmp.height))
                            val scaled = if (scale < 1f) {
                                Bitmap.createScaledBitmap(bmp,
                                    (bmp.width * scale).toInt(),
                                    (bmp.height * scale).toInt(), true)
                            } else bmp
                            val out = ByteArrayOutputStream()
                            scaled.compress(Bitmap.CompressFormat.JPEG, 82, out)
                            val base = name.substringBeforeLast('.', name)
                            return@withContext AIAttachment(
                                name = "$base.jpg", kind = kind,
                                mime = "image/jpeg", data = out.toByteArray())
                        }
                    }
                    AIAttachment(name = name, kind = kind, mime = mime,
                        data = bytes)
                }
                addAttachment(att)
            } catch (e: Exception) {
                attachError = "Gagal membaca lampiran: ${e.message}"
            }
        }
    }

    val fileLauncher = rememberLauncherForActivityResult(
        ActivityResultContracts.OpenMultipleDocuments()
    ) { uris -> uris.forEach { readUri(it, "file") } }
    val photoLauncher = rememberLauncherForActivityResult(
        ActivityResultContracts.GetContent()
    ) { uri -> uri?.let { readUri(it, "photo") } }
    val videoLauncher = rememberLauncherForActivityResult(
        ActivityResultContracts.GetContent()
    ) { uri -> uri?.let { readUri(it, "video") } }
    val cameraPhotoLauncher = rememberLauncherForActivityResult(
        ActivityResultContracts.TakePicturePreview()
    ) { bmp ->
        if (bmp != null) {
            val out = ByteArrayOutputStream()
            bmp.compress(Bitmap.CompressFormat.JPEG, 85, out)
            addAttachment(AIAttachment(
                name = "camera-${System.currentTimeMillis() / 1000}.jpg",
                kind = "photo", mime = "image/jpeg",
                data = out.toByteArray()))
        }
    }
    val cameraVideoLauncher = rememberLauncherForActivityResult(
        ActivityResultContracts.CaptureVideo()
    ) { ok ->
        val uri = pendingVideoUri
        pendingVideoUri = null
        if (ok && uri != null) readUri(uri, "video")
    }

    val server = store.profiles.firstOrNull { it.id == serverId }
        ?: store.profiles.firstOrNull()
    val running = thinking || liveTool != null

    fun persist() {
        session.updatedAt = System.currentTimeMillis()
        session.items.clear(); session.items.addAll(items)
        val idx = sessions.indexOfFirst { it.id == session.id }
        if (idx >= 0) sessions[idx] = session else sessions.add(0, session)
        settings.saveSessions(sessions)
    }

    // Like/dislike + reaksi emoji per pesan, tersimpan di sesi.
    fun updateItemFeedback(id: String, feedback: String) {
        val idx = items.indexOfFirst { it.id == id }
        if (idx < 0) return
        items[idx] = items[idx].copy(feedback = feedback)
        persist()
    }

    fun updateItemReaction(id: String, reaction: String) {
        val idx = items.indexOfFirst { it.id == id }
        if (idx < 0) return
        items[idx] = items[idx].copy(reaction = reaction)
        persist()
    }

    fun loadSession(picked: AISession) {
        if (thinking || liveTool != null) return
        session = picked
        items.clear(); items.addAll(picked.items)
        serverId = picked.serverId
        localTarget = picked.localTarget
        stickToBottomState.value = true
        newSinceBottomState.value = 0
        prevItemCountState.value = picked.items.size
        usage = picked.usage?.copyOf() ?: LongArray(7)
        if (picked.cpStatus == "running") {
            picked.cpStatus = "interrupted"
            for (pt in picked.cpPending) {
                if (pt.state == "running") pt.state = "unknown"
            }
            persist()
        }
    }
    // Indeks item terbawah LazyColumn termasuk streaming /
    // live tool / thinking / spacer bawah.
    fun bottomItemIndex(): Int {
        var total = items.size + 1 // spacer bawah
        if (items.isEmpty() && !running) total += 1
        if (streamingLabel.isNotEmpty() &&
            (streamingText.isNotEmpty() ||
                streamingReasoning.isNotEmpty())) total += 1
        if (streamingReasoning.isNotEmpty()) total += 1
        if (streamingText.isNotEmpty()) total += 1
        if (liveTool != null) total += 1
        if (thinking && streamingText.isEmpty() &&
            streamingReasoning.isEmpty()) total += 1
        // Hanya hitungan struktur saat ini: layoutInfo bisa
        // basi lebih besar sesudah item dibuang (regenerate/
        // edit) dan indeks di luar item count tidak aman.
        return maxOf(total - 1, 0)
    }

    // Lompat ke chat paling bawah. Animator duration scale
    // 0 (animasi dimatikan) = lompat langsung tanpa animasi.
    suspend fun scrollToBottom() {
        val target = bottomItemIndex()
        jumpingToBottomState.value = true
        try {
            val animatorScale = try {
                android.provider.Settings.Global.getFloat(
                    context.contentResolver,
                    android.provider.Settings.Global
                        .ANIMATOR_DURATION_SCALE, 1f)
            } catch (e: Exception) {
                1f
            }
            if (animatorScale == 0f) {
                listState.scrollToItem(target)
            } else {
                listState.animateScrollToItem(target)
            }
        } finally {
            jumpingToBottomState.value = false
        }
        stickToBottomState.value = true
        newSinceBottomState.value = 0
    }

    // User scroll manual: sampai bawah = stick + badge
    // reset; menjauh dari bawah saat scroll = lepas stick
    // (pesan baru berikutnya tidak memaksa scroll).
    // Transisi layout karena item baru / lompat programatik
    // tidak melepas stick.
    LaunchedEffect(listState) {
        snapshotFlow { isAtBottom }.collect { atBottom ->
            if (atBottom) {
                stickToBottomState.value = true
                newSinceBottomState.value = 0
            } else if (listState.isScrollInProgress &&
                !jumpingToBottomState.value) {
                stickToBottomState.value = false
            }
        }
    }

    // Pesan/tool/streaming baru: auto-scroll HANYA bila
    // user sedang di bawah; bila membaca riwayat, hitung
    // badge pesan baru sejak meninggalkan bawah.
    LaunchedEffect(
        session.id, items.size, thinking,
        streamingText.isNotEmpty(), liveTool != null
    ) {
        val added = items.size - prevItemCountState.value
        prevItemCountState.value = items.size
        if (stickToBottomState.value) {
            if (items.isNotEmpty() || thinking ||
                liveTool != null) {
                scrollToBottom()
            }
        } else if (added > 0) {
            newSinceBottomState.value += added
        }
    }

    // --- Multi Agent: konfigurasi per chat ---
    // Chat baru mengikuti default terakhir (prefs): toggle +
    // konfigurasi peran terakhir; belum pernah diatur =
    // off dan peran mengikuti provider/model chat saat ini.
    fun newSession(): AISession {
        // Chat baru mengikuti target terakhir yang dipilih
        // user (persisten, termasuk Tanpa Target), bukan
        // target chat lama yang sedang dibuka. Belum
        // pernah memilih = target aktif saat ini.
        val defaultLocal = settings.lastLocalTarget
        val defaultServer = store.profiles.firstOrNull {
            it.id == settings.lastServerId
        }
        val created = AISession(
            serverId = defaultServer?.id ?: server?.id ?: "",
            serverName = defaultServer?.name
                ?: server?.name ?: "",
            model = settings.model)
        created.localTarget =
            if (defaultLocal.isNotEmpty() ||
                defaultServer != null
            ) {
                defaultLocal
            } else {
                localTarget
            }
        if (isAgentTarget(created.localTarget)) {
            created.agentName = settings.lastAgentName
                .ifBlank { session.agentName }
            created.agentShell = settings.lastAgentShell
                .ifBlank { session.agentShell }
        }
        settings.applyMultiDefaults(created)
        return created
    }

    // Ganti target run_script chat ini + persisten per chat.
    // Pilih lokal: serverId profil tetap disimpan (panel
    // action/lampiran + kembali ke server tidak hilang).
    // Pilih server: localTarget dikosongkan, run_script
    // kembali ke server itu.
    fun setLocalTarget(target: String) {
        localTarget = target
        session.localTarget = target
        // Pilihan terakhir = default chat baru (persisten).
        settings.saveLastTarget(target, serverId)
        persist()
    }

    fun setServerTarget(profile: HostProfile) {
        serverId = profile.id
        session.serverId = profile.id
        session.serverName = profile.name
        localTarget = ""
        session.localTarget = ""
        settings.saveLastTarget("", profile.id)
        persist()
    }

    // Pilih device Agent Desktop: localTarget =
    // "agent:<id>", nama + shell persisten per chat dan
    // jadi default chat baru. Profil server tetap disimpan
    // (panel action/lampiran), sama seperti target lokal.
    fun setAgentTarget(device: AgentDevice) {
        val code = agentTargetCode(device.id)
        localTarget = code
        session.localTarget = code
        session.agentName = device.displayName
        if (device.shells.none { it.id == session.agentShell }) {
            session.agentShell =
                device.shells.firstOrNull()?.id ?: ""
        }
        settings.lastAgentName = session.agentName
        settings.lastAgentShell = session.agentShell
        settings.saveLastTarget(code, serverId)
        persist()
    }

    // Shell run_script chat ini (target agent), persisten.
    fun setAgentShell(shell: String) {
        session.agentShell = shell
        settings.lastAgentShell = shell
        persist()
    }

    // Environment run_script yang dicatat di kartu/pending:
    // agent membawa device+shell+nama asal; selain itu kode
    // target apa adanya ("" = server, normal/embedded/
    // fdroid/none).
    fun environmentCode(): String =
        if (isAgentTarget(localTarget)) {
            agentEnvironmentCode(
                agentDeviceIdOf(localTarget),
                session.agentShell, session.agentName)
        } else {
            localTarget
        }

    // Nama target aktif untuk header/chip/placeholder.
    fun targetName(): String =
        aiTargetDisplayName(
            localTarget, server?.name, session.agentName)

    // Toggle on/off tengah chat: hanya field sesi + default
    // chat baru yang berubah. Checkpoint, history, rencana,
    // dan putaran review utuh; loop yang sedang jalan tidak
    // berubah, berlaku mulai loop berikutnya.
    fun setMultiAgent(on: Boolean) {
        session.multiAgent = on
        settings.saveMultiDefaults(session)
        persist()
        multiTick++
    }

    // Konfigurasi peran berubah di Chat Settings (termasuk
    // saat checkpoint terputus): simpan ke sesi + default
    // chat baru, checkpoint tidak disentuh. Lanjutkan akan
    // memakai provider/model peran yang baru.
    fun multiConfigChanged() {
        settings.saveMultiDefaults(session)
        persist()
        multiTick++
    }

    // Provider+model efektif satu peran: field kosong =
    // mengikuti provider/model chat saat ini; provider
    // eksplisit tanpa model = model tersimpan provider itu.
    fun effectiveRole(roleId: String): Pair<String, String> {
        val stored = when (roleId) {
            "planner" -> session.maPlannerProvider to
                session.maPlannerModel
            "reviewer" -> session.maReviewerProvider to
                session.maReviewerModel
            else -> session.maExecutorProvider to
                session.maExecutorModel
        }
        val provider = stored.first.ifBlank { settings.provider }
        val model = stored.second.ifBlank {
            if (provider == settings.provider) settings.model
            else settings.forRole(provider, "").model
        }
        return provider to model
    }

    fun roleProviderName(providerId: String): String =
        AI_PROVIDERS.firstOrNull { it.id == providerId }?.name
            ?: providerId

    // Tugas terakhir user dari history API (untuk checkpoint
    // yang dimulai tanpa cpTask, mis. toggle on di tengah
    // checkpoint satu model).
    fun lastUserTaskText(): String {
        for (raw in session.history.reversed()) {
            try {
                val obj = JSONObject(raw)
                if (obj.optString("role") == "user") {
                    val text = aiHistoryPlainText(obj)
                    if (!text.startsWith("[Ringkasan lokal") &&
                        !text.startsWith("[Konteks Multi Agent")
                    ) return text
                }
            } catch (e: Exception) { }
        }
        return items.lastOrNull { it.kind == "user" }?.text ?: ""
    }

    // Tugas baru (kirim/edit/regenerate): checkpoint peran
    // dimulai bersih dari Perencana (atau Eksekutor bila
    // Perencana off). History + cpPending tidak disentuh di
    // sini; semantik tool pending lama tetap seperti dulu.
    fun resetMultiCheckpoint(task: String) {
        session.cpTask = task
        session.cpPlan = ""
        session.cpReviewNote = ""
        session.cpExecutorAnswer = ""
        session.cpLastReviewedAnswer = ""
        session.cpLoopNote = ""
        session.cpReviewRound = 0
        session.cpRole = if (!session.multiAgent) ""
            else if (session.maPlannerOn) "planner"
            else "executor"
    }

    fun systemPrompt(): String {
        var text = "Kamu asisten di aplikasi MJR Files. " +
            aiEnvironmentPrompt(
                localTarget, server?.name, server?.detail,
                session.agentName, session.agentShell) +
            " Kamu punya alat " +
            "run_script untuk menjalankan perintah shell di " +
            "environment aktif itu, " +
            "save_file untuk menulis file teks langsung ke Files di HP " +
            "(Documents/MJR Files/AI), save_script untuk menyimpan " +
            "script ke menu Script app (kind shell/python/timpa, tidak " +
            "auto-run). Jangan campur ketiganya. Plus " +
            "alat browser web_search (mencari web), web_fetch (membuka URL " +
            "di WebView ber-JavaScript dan membaca teks + linknya), dan " +
            "browser_action (navigasi sesi browser yang sama: " +
            "open/click/type/scroll/back/extract untuk halaman JS/SPA " +
            "langkah demi langkah) yang dijalankan dari HP untuk info " +
            "terkini. Plus browser gabungan yang sama dengan " +
            "menu Browser app (mode Lokal WebView HP atau " +
            "Remote VPS Chromium, mengikuti mode aktif user, " +
            "tidak pindah mode sendiri): browser_open, " +
            "browser_list_tabs, browser_close_tab, " +
            "browser_click, browser_type (menolak field " +
            "password/kartu/OTP), browser_scroll, " +
            "browser_extract, browser_screenshot (PNG " +
            "tersimpan + path), browser_har_start/" +
            "browser_har_stop/browser_har_export (HAR 1.2 " +
            "dari hook JS fetch/XHR lokal atau server " +
            "remote; batasnya disampaikan jujur di hasil " +
            "tool), browser_make_python_script language " +
            "python/php atau browser_make_php_script " +
            "(script Python requests / PHP cURL dari " +
            "entri HAR, tersimpan ke menu Script + file " +
            ".py/.php, TIDAK auto-run; bisa " +
            "berisi header rahasia jadi peringatkan user " +
            "jangan membagikannya tanpa menyensor). " +
            "Batas browser: tidak ada login otomatis, captcha/OTP harus " +
            "diselesaikan user sendiri, dan jangan pernah memasukkan " +
            "kredensial, password, atau kode OTP ke halaman web. " +
            "Panel action tetap memakai profil server yang " +
            "terpilih (bukan environment lokal): bila target " +
            "profil cPanel pakai cpanel_action " +
            "(module+function UAPI+params), DirectAdmin pakai " +
            "directadmin_action (command CMD_API_*+params), Plesk " +
            "pakai plesk_action (method+path /api/v2), Cloudflare " +
            "pakai cloudflare_action (method+path API v4, mencakup " +
            "zona/DNS/cache/SSL/speed/rules/email routing/workers/" +
            "R2/KV/analytics/registrar sesuai izin token). " +
            "dokumentasi, atau halaman web. Pakai alat-alat itu untuk " +
            "memeriksa dan mengerjakan permintaan user, jangan " +
            "mengarang isi file atau hasil perintah. Perintah harus " +
            "non-interaktif dan selesai sendiri. " +
            (if (localTarget == "none") {
                "Lampiran user tersimpan di folder " +
                    "internal app/foto dikirim sebagai " +
                    "gambar ke model; tidak ada " +
                    "run_script untuk membacanya di chat " +
                    "Tanpa Target ini. " +
                "INGAT: run_script dan panel action " +
                    "tidak tersedia di chat ini dan tidak " +
                    "disediakan sebagai tool; jangan " +
                    "mengarang hasil perintah shell. "
            } else if (localTarget.isEmpty()) {
                "Lampiran user ada di " +
                    "/home/hatch/workspace/ai-workdir/ (AI " +
                    "workdir server), baca lewat run_script " +
                    "bila perlu. "
            } else if (isAgentTarget(localTarget)) {
                "Lampiran user TIDAK otomatis ada di " +
                    "komputer agent (lampiran file diupload " +
                    "ke AI workdir server profil/folder " +
                    "internal app, foto dikirim sebagai " +
                    "gambar ke model); jangan mengarang isi " +
                    "lampiran yang tidak terbaca dari " +
                    "komputer itu. "
            } else {
                "Lampiran user TIDAK otomatis terbaca " +
                    "run_script lokal (lampiran file diupload " +
                    "ke AI workdir server / folder internal " +
                    "app, foto dikirim sebagai gambar ke " +
                    "model); jangan mengarang isi lampiran " +
                    "yang tidak terbaca dari environment " +
                    "lokal ini. "
            }) +
            "Jawab dalam bahasa yang dipakai user, " +
            "ringkas dan jelas. Jangan menulis reasoning, monolog " +
            "internal, atau rencana berpikir (\"The user says...\", " +
            "\"Let me check...\") di jawaban akhir; langsung " +
            "sampaikan hasil atau tindakanmu."
        if (settings.frugalCommands) {
            text += "\n\nHemat token: selalu batasi output " +
                "perintah. Pakai head/tail/grep -n/wc -l/" +
                "sed -n rentang baris, cek ukuran/jumlah " +
                "baris dulu (wc -l, ls -la, du -sh) sebelum " +
                "membaca isi. Hindari cat file besar, " +
                "journalctl tanpa -n, find tanpa head, dan " +
                "dump direktori/log utuh. Bila output " +
                "ditandai dipotong, minta potongan spesifik " +
                "berikutnya, jangan ulangi dump yang sama."
        }
        val active = activeSkills()
        if (active.isNotEmpty()) {
            text += "\n\nSkills aktif:\n" + active.joinToString("\n") {
                "- ${it.name}: ${it.instruction}"
            }
        }
        if (planMode) text += "\n\nMode Plan: susun rencana langkah saja, " +
            "jangan menjalankan alat apa pun."
        return text
    }

    // --- Checkpoint / resume / retry tool ---
    fun updateCheckpoint(block: (AISession) -> Unit) {
        block(session)
        persist()
    }

    fun toolDetail(toolName: String, args: JSONObject): String =
        when (toolName) {
            "web_search" -> args.optString("query")
            "web_fetch" -> args.optString("url")
            "browser_action" -> aiBrowserActionDetail(args)
            "browser_open", "browser_list_tabs",
            "browser_close_tab", "browser_click",
            "browser_type", "browser_scroll",
            "browser_extract", "browser_screenshot",
            "browser_har_start", "browser_har_stop",
            "browser_har_export",
            "browser_make_python_script",
            "browser_make_php_script" ->
                browserToolDetail(toolName, args)
            "cpanel_action", "directadmin_action",
            "plesk_action", "cloudflare_action" ->
                aiPanelActionDetail(toolName, args)
            "save_file" -> {
                val name = args.optString("name", "file.txt")
                val folder = args.optString("folder")
                val bytes = args.optString("content")
                    .toByteArray(Charsets.UTF_8).size
                name + " · " + aiFileSizeText(bytes) +
                    " · Documents/MJR Files/AI" +
                    if (folder.isNotEmpty()) "/$folder" else ""
            }
            "save_script" -> {
                val name = args.optString("name", "Script")
                val kind = args.optString("kind", "shell")
                val group = args.optString("group")
                val preview = args.optString("code")
                    .lines().take(6).joinToString("\n")
                var text = name + " · grup " +
                    group.ifEmpty {
                        if (kind == "python") "Python" else "VM"
                    } + " · " + kind
                if (args.optBoolean("update_existing") &&
                    store.scripts.any { it.name == name }
                ) {
                    text += " · TIMPA script lama"
                }
                text + "\n" + preview
            }
            else -> args.optString("script")
        }

    // Tool baca-saja boleh rerun otomatis sesudah terputus;
    // sisanya mutasi: unknown wajib konfirmasi, tidak ada
    // auto-retry tool mutasi.
    fun toolIsMutating(toolName: String, args: JSONObject): Boolean =
        when (toolName) {
            "web_search", "web_fetch" -> false
            "browser_action" -> args.optString("action") !in
                listOf("open", "scroll", "back", "extract")
            "browser_open", "browser_list_tabs",
            "browser_close_tab", "browser_click",
            "browser_type", "browser_scroll",
            "browser_extract", "browser_screenshot",
            "browser_har_start", "browser_har_stop",
            "browser_har_export",
            "browser_make_python_script",
            "browser_make_php_script" ->
                browserToolIsMutating(toolName, args)
            "cloudflare_action", "plesk_action" ->
                args.optString("method", "GET")
                    .uppercase() != "GET"
            "cpanel_action" -> {
                val fn = args.optString("function").lowercase()
                !(fn.startsWith("list") || fn.startsWith("get"))
            }
            "directadmin_action" -> {
                val cmd = args.optString("command").lowercase()
                !(cmd.contains("list") || cmd.contains("show"))
            }
            else -> true
        }

    fun historyHasToolResult(callId: String): Boolean =
        session.history.any { raw ->
            try {
                val o = JSONObject(raw)
                o.optString("role") == "tool" &&
                    o.optString("tool_call_id") == callId
            } catch (e: Exception) { false }
        }

    // Hasil tool di history diganti satu entri terbaru (retry
    // kartu), hasil gagal lama tidak terkirim dobel.
    fun upsertToolHistory(callId: String, output: String) {
        // Disimpan lebih longgar dari batas kirim supaya
        // menaikkan batas di setting berlaku untuk output
        // baru; pemotongan ke model terjadi di
        // aiHistoryForModel, kartu layar tetap utuh.
        val content = aiHeadTailTruncate(output, 60000)
        for (i in session.history.indices) {
            try {
                val o = JSONObject(session.history[i])
                if (o.optString("role") == "tool" &&
                    o.optString("tool_call_id") == callId
                ) {
                    o.put("content", content)
                    session.history[i] = o.toString()
                    return
                }
            } catch (e: Exception) { }
        }
        session.history.add(JSONObject().put("role", "tool")
            .put("tool_call_id", callId)
            .put("content", content).toString())
    }

    fun isNetworkError(e: Exception): Boolean {
        if (e is java.io.IOException) return true
        val text = (e.message ?: "").lowercase()
        return listOf(
            "unable to resolve host", "failed to connect",
            "connection reset", "network is unreachable",
            "timed out", "timeout", "connection refused",
            "software caused connection abort",
            "network connection was lost"
        ).any { text.contains(it) }
    }

    fun failureKindOf(e: Exception): String =
        if (isNetworkError(e)) "network" else "error"

    // --- Multi Agent: request per peran ---
    fun resolveRoleConfig(roleId: String): AIRoleConfig {
        val (provider, model) = effectiveRole(roleId)
        val roleSettings = settings.forRole(provider, model)
        return AIRoleConfig(roleId, provider, model,
            roleSettings, roleSettings.apiKey.trim())
    }

    // Key/model peran belum siap: checkpoint berhenti di
    // peran itu saja, peran sebelumnya tidak diulang.
    // Ganti provider/model peran di Chat Settings atau isi
    // key provider itu di Model Settings, lalu Lanjutkan.
    fun roleConfigOrInterrupt(roleId: String): AIRoleConfig? {
        val config = resolveRoleConfig(roleId)
        val problem = when {
            config.model.isBlank() ->
                "model provider ini belum diisi. Pilih model " +
                    "peran ini di Chat Settings, lalu Lanjutkan."
            config.key.isEmpty() ->
                "API key provider ini belum diisi. Isi di " +
                    "Model Settings (pilih provider " +
                    roleProviderName(config.provider) +
                    ") atau ganti provider/model peran ini di " +
                    "Chat Settings, lalu Lanjutkan."
            else -> ""
        }
        if (problem.isEmpty()) return config
        val message = aiRoleName(roleId) + " (" +
            roleProviderName(config.provider) + " · " +
            config.model.ifBlank { "model kosong" } + "): " +
            problem + " Peran sebelumnya tidak diulang."
        updateCheckpoint {
            it.cpStatus = "interrupted"
            it.cpPhase = "model"
            it.cpRole = roleId
            it.cpError = message
        }
        items.add(AIItem(kind = "error", text = message,
            roleLabel = aiRoleLabel(roleId, config.model)))
        persist()
        return null
    }

    // Catat usage resmi server sekali per request selesai /
    // gagal: total chat + semua chat + rincian peran (bila
    // Multi Agent). Tanpa field usage = tidak dilaporkan,
    // token tidak ditebak. Resume/retry tidak dobel karena
    // hanya dipanggil sesudah request itu benar-benar jalan.
    fun recordModelUsage(
        roleId: String, provider: String, model: String,
        u: JSONObject?
    ) {
        val hasUsage = u != null && listOf(
            "prompt_tokens", "completion_tokens",
            "total_tokens", "promptTokenCount",
            "candidatesTokenCount", "totalTokenCount"
        ).any { u.has(it) && !u.isNull(it) }
        var inp = 0L
        var out = 0L
        var cached = 0L
        var total = 0L
        if (hasUsage && u != null) {
            inp = if (u.has("prompt_tokens"))
                u.optLong("prompt_tokens")
                else u.optLong("promptTokenCount")
            out = if (u.has("completion_tokens"))
                u.optLong("completion_tokens")
                else u.optLong("candidatesTokenCount")
            cached = u.optJSONObject("prompt_tokens_details")
                ?.optLong("cached_tokens")
                ?: if (u.has("cached_tokens"))
                    u.optLong("cached_tokens")
                    else u.optLong("cachedContentTokenCount")
            total = when {
                u.has("total_tokens") -> u.optLong("total_tokens")
                u.has("totalTokenCount") ->
                    u.optLong("totalTokenCount")
                else -> inp + out
            }
        }
        val next = usage.copyOf()
        val nextAll = allUsage.copyOf()
        for (arr in listOf(next, nextAll)) {
            if (hasUsage) {
                arr[1] += inp; arr[3] += out
                arr[2] += cached; arr[0] += total
                arr[4] += 1; arr[5] = inp
            } else {
                arr[6] += 1
            }
        }
        usage = next
        session.usage = next.copyOf()
        allUsage = nextAll
        settings.saveUsage(nextAll)
        if (roleId.isNotEmpty()) {
            var entry = session.maUsage.firstOrNull {
                it.role == roleId && it.provider == provider &&
                    it.model == model
            }
            if (entry == null) {
                entry = AIRoleUsage(roleId, provider, model)
                session.maUsage.add(entry)
            }
            if (hasUsage) {
                entry.usage[1] += inp; entry.usage[3] += out
                entry.usage[2] += cached; entry.usage[0] += total
                entry.usage[4] += 1; entry.usage[5] = inp
            } else {
                entry.usage[6] += 1
            }
        }
        persist()
    }

    // Satu request model dengan backoff network terbatas
    // (3x), dipakai loop Eksekutor/satu model dan request
    // Perencana/Reviewer. toolsArray null = field tools
    // TIDAK dikirim sama sekali (provider menolak tools
    // kosong); lihat aiCallProvider di AIProviders.kt.
    suspend fun callModelWithBackoff(
        callSettings: AISettings, system: String,
        historyMsgs: List<JSONObject>, toolsArray: JSONArray?,
        key: String
    ): JSONObject {
        var attempt = 0
        while (true) {
            try {
                return aiCallProvider(
                    callSettings, system, historyMsgs,
                    toolsArray, key,
                    onText = { text -> streamingText = text },
                    onReasoning = { text ->
                        streamingReasoning = text
                    })
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                attempt++
                if (!isNetworkError(e) || attempt > 3) throw e
                updateCheckpoint {
                    it.cpError = "Koneksi terputus, " +
                        "mencoba lagi request model " +
                        "($attempt/3)… hasil tool " +
                        "sebelumnya tersimpan."
                }
                delay(listOf(2000L, 5000L, 10000L)[attempt - 1])
            }
        }
    }

    // Satu request Perencana/Reviewer tanpa tool. Hasilnya
    // segmen berlabel di chat, TIDAK masuk history API
    // (rencana/catatan disimpan di checkpoint dan disuntik
    // hemat token ke Eksekutor/Reviewer). Null = berhenti
    // di peran ini (checkpoint interrupted, error tampil);
    // exception request diteruskan ke penangkap loop yang
    // mencatat tidak-dilaporkan + banner peran+provider.
    suspend fun runRoleOnce(
        config: AIRoleConfig, system: String,
        historyMsgs: List<JSONObject>, label: String
    ): String? {
        val roleId = config.roleId
        val prefix = aiRoleName(roleId) + " (" +
            roleProviderName(config.provider) + " · " +
            config.model + ")"
        thinking = true
        streamingText = ""
        streamingReasoning = ""
        streamingLabel = label
        updateCheckpoint {
            it.cpStatus = "running"
            it.cpPhase = "model"
            it.cpRole = roleId
            it.cpStep += 1
            it.cpError = ""
        }
        val step = session.cpStep
        val callStart = System.currentTimeMillis()
        val replyObj = callModelWithBackoff(
            config.settings, system, historyMsgs, null,
            config.key)
        val reasoningSecs =
            (System.currentTimeMillis() - callStart) / 1000.0
        streamingText = ""
        streamingReasoning = ""
        thinking = false
        recordModelUsage(roleId, config.provider, config.model,
            replyObj.optJSONObject("usage"))
        val message = replyObj.optJSONArray("choices")
            ?.optJSONObject(0)?.optJSONObject("message")
        if (message == null) {
            val text = prefix + ": respons API tidak berisi " +
                "choices/message di langkah $step. Cek Base " +
                "URL dan nama model peran ini, lalu ketuk " +
                "Lanjutkan untuk mengulang peran ini saja."
            updateCheckpoint {
                it.cpStatus = "interrupted"
                it.cpPhase = "model"
                it.cpRole = roleId
                it.cpError = text
            }
            items.add(AIItem(kind = "error", text = text,
                roleLabel = label))
            persist()
            return null
        }
        val reasoningText = replyObj.optString("reasoning")
            .ifBlank { aiMessageReasoningText(message) }
        if (reasoningText.isNotBlank()) {
            items.add(AIItem(kind = "reasoning",
                text = reasoningText, duration = reasoningSecs,
                roleLabel = label))
        }
        val content = aiMessageContentText(message)
        if (content.isBlank()) {
            val text = prefix + ": menjawab kosong di " +
                "langkah $step. Ketuk Lanjutkan untuk " +
                "mengulang peran ini saja, atau ganti " +
                "model peran ini di Chat Settings."
            updateCheckpoint {
                it.cpStatus = "interrupted"
                it.cpPhase = "model"
                it.cpRole = roleId
                it.cpError = text
            }
            items.add(AIItem(kind = "error", text = text,
                roleLabel = label))
            persist()
            return null
        }
        items.add(AIItem(kind = "assistant", text = content,
            roleLabel = label))
        persist()
        return content
    }

    fun plannerSystemPrompt(): String {
        var text = "Kamu Perencana dalam mode Multi Agent di " +
            "aplikasi MJR Files. " +
            aiEnvironmentPrompt(
                localTarget, server?.name, server?.detail,
                session.agentName, session.agentShell) +
            " Tugasmu hanya " +
            "menyusun rencana, kamu TIDAK punya tool dan " +
            "tidak menjalankan apa pun. Eksekutor sesudahmu " +
            "punya tool run_script (di environment aktif di " +
            "atas, rencanakan perintah yang cocok dengan " +
            "batas environment itu), save_file, save_script, " +
            "web_search, web_fetch, browser_action, " +
            "browser_* gabungan (open/list_tabs/" +
            "close_tab/click/type/scroll/extract/" +
            "screenshot/har_start/har_stop/har_export/" +
            "make_python_script/make_php_script), dan " +
            "panel action " +
            "(profil server)" +
            (if (localTarget == "none") {
                ". PENTING: chat Tanpa Target — " +
                    "Eksekutor TIDAK punya run_script " +
                    "dan panel action; rencanakan hanya " +
                    "chat/web/browser/save_file/" +
                    "save_script"
            } else {
                ""
            }) +
            ". Jawab dalam " +
            "bahasa user, hemat " +
            "token. Jangan menulis reasoning internal."
        val active = activeSkills()
        if (active.isNotEmpty()) {
            text += "\n\nSkills aktif:\n" +
                active.joinToString("\n") {
                    "- ${it.name}: ${it.instruction}"
                }
        }
        return text
    }

    // Konteks Perencana: history hemat token (maks 10 pesan
    // terakhir + ringkasan lokal pesan lama, output tool
    // dipotong 1.000) + instruksi rencana. Protokol tool
    // (tool_calls/hasil tool) diubah jadi teks ringkas:
    // request tanpa tool tidak boleh membawa blok tool
    // mentah, sebagian provider menolaknya, dan Perencana
    // cukup tahu ringkasannya.
    fun plannerHistoryMsgs(
        config: AIRoleConfig
    ): List<JSONObject> {
        val limit = if (settings.historyLimit == 0) 10
            else minOf(settings.historyLimit, 10)
        val rawMsgs = aiHistoryForModel(
            session.history, config.settings,
            toolLimit = 1000, historyLimit = limit)
        val msgs = mutableListOf<JSONObject>()
        for (msg in rawMsgs) {
            when (msg.optString("role")) {
                "tool" -> msgs.add(JSONObject()
                    .put("role", "user")
                    .put("content",
                        "[Hasil tool sebelumnya] " +
                            aiFlatShort(
                                msg.optString("content"),
                                300)))
                "assistant" -> {
                    val calls = msg.optJSONArray("tool_calls")
                    if (calls == null || calls.length() == 0) {
                        msgs.add(msg)
                    } else {
                        val names = mutableListOf<String>()
                        for (i in 0 until calls.length()) {
                            val name = calls.optJSONObject(i)
                                ?.optJSONObject("function")
                                ?.optString("name") ?: ""
                            if (name.isNotEmpty()) {
                                names.add(name)
                            }
                        }
                        val text = aiMessageContentText(msg)
                        msgs.add(JSONObject()
                            .put("role", "assistant")
                            .put("content",
                                if (text.isNotBlank()) text
                                else "[Memanggil tool: " +
                                    names.joinToString(", ") +
                                    "]"))
                    }
                }
                else -> msgs.add(msg)
            }
        }
        msgs.add(JSONObject().put("role", "user").put(
            "content",
            "[Instruksi Perencana] Susun rencana bernomor " +
                "untuk tugas user terakhir di atas, maks " +
                "sekitar 12 langkah singkat. Tiap langkah: " +
                "tindakan konkret + tool yang dipakai " +
                "Eksekutor bila perlu + cara verifikasi " +
                "hasilnya. Sebut risiko/izin yang mungkin " +
                "dibutuhkan. Jangan mengklaim sudah " +
                "menjalankan apa pun, jangan menjawab " +
                "tugasnya langsung."))
        return msgs
    }

    // Konteks suntikan Eksekutor (tidak disimpan di history
    // API, dikirim ulang tiap request Eksekutor karena di
    // situlah rencana hidup): tugas + rencana + catatan
    // Reviewer, semua dipotong hemat token. Tanpa rencana
    // dan tanpa catatan = kosong, tugas sudah di history.
    fun executorEphemeralContext(): String {
        if (session.cpPlan.isBlank() &&
            session.cpReviewNote.isBlank() &&
            session.cpLoopNote.isBlank()
        ) return ""
        var text = "[Konteks Multi Agent — bukan pesan " +
            "user baru]\nTugas user:\n" +
            aiHeadTailTruncate(session.cpTask, 2000)
        if (session.cpPlan.isNotBlank()) {
            text += "\n\nRencana Perencana:\n" +
                aiHeadTailTruncate(session.cpPlan, 4000)
        }
        if (session.cpLoopNote.isNotBlank()) {
            text += "\n\n" + session.cpLoopNote
        }
        if (session.cpReviewNote.isNotBlank()) {
            text += "\n\nCatatan Reviewer (perlu " +
                "perbaikan):\n" +
                aiHeadTailTruncate(session.cpReviewNote, 3000) +
                "\nPerbaiki hanya yang disebut Reviewer, " +
                "verifikasi ulang hasilnya, jangan ulangi " +
                "tool yang sudah berhasil tanpa alasan baru."
        }
        return text
    }

    fun reviewerSystemPrompt(): String =
        "Kamu Reviewer dalam mode Multi Agent di aplikasi " +
            "MJR Files. Kamu TIDAK punya tool. Nilai hasil " +
            "Eksekutor hanya dari bukti yang diberikan: " +
            "apakah tugas user benar-benar selesai sesuai " +
            "rencana, ada klaim tanpa bukti, error tool " +
            "diabaikan, atau langkah penting terlewat. " +
            "Jawab dalam bahasa user, hemat token. Baris " +
            "pertama WAJIB persis LOLOS atau PERLU " +
            "PERBAIKAN, sesudahnya alasan singkat; bila " +
            "perlu perbaikan, daftar perbaikan konkret " +
            "yang harus dikerjakan Eksekutor. Jangan " +
            "mengarang hasil tool di luar bukti."

    // Ringkasan mekanis lokal tool yang sudah dijalankan
    // untuk Reviewer (hemat token, dibuat di HP).
    fun reviewerToolSummary(): String {
        val lines = mutableListOf<String>()
        for (raw in session.history) {
            val obj = try { JSONObject(raw) }
                catch (e: Exception) { continue }
            when (obj.optString("role")) {
                "assistant" -> {
                    val calls = obj.optJSONArray("tool_calls")
                    if (calls != null && calls.length() > 0) {
                        val names = mutableListOf<String>()
                        for (i in 0 until calls.length()) {
                            val name = calls.optJSONObject(i)
                                ?.optJSONObject("function")
                                ?.optString("name") ?: ""
                            if (name.isNotEmpty()) names.add(name)
                        }
                        if (names.isNotEmpty()) {
                            lines.add("- Tool dipanggil: " +
                                names.joinToString(", "))
                        }
                    }
                }
                "tool" -> {
                    val text = aiFlatShort(
                        obj.optString("content"), 220)
                    if (text.isNotEmpty()) {
                        lines.add("- Hasil tool: $text")
                    }
                }
            }
        }
        if (lines.isEmpty()) {
            return "(tidak ada tool yang dijalankan)"
        }
        return lines.takeLast(12).joinToString("\n")
    }

    // Konteks Reviewer satu pesan user sintetis (tidak masuk
    // history API): tugas + rencana + jawaban Eksekutor +
    // ringkasan tool, dipotong hemat token.
    fun reviewerHistoryMsgs(): List<JSONObject> {
        val planText = if (session.cpPlan.isBlank()) {
            "(tanpa rencana)"
        } else {
            aiHeadTailTruncate(session.cpPlan, 3000)
        }
        val content = "Tugas user:\n" +
            aiHeadTailTruncate(
                session.cpTask.ifBlank { lastUserTaskText() },
                3000) +
            "\n\nRencana Perencana:\n" + planText +
            "\n\nJawaban/hasil Eksekutor:\n" +
            aiHeadTailTruncate(session.cpExecutorAnswer, 6000) +
            "\n\nRingkasan lokal tool yang sudah " +
            "dijalankan (mekanis, dari HP, bukan dari " +
            "model):\n" + reviewerToolSummary() +
            "\n\nNilai sekarang. Baris pertama persis " +
            "LOLOS atau PERLU PERBAIKAN."
        return listOf(JSONObject().put("role", "user")
            .put("content", content))
    }

    // Local Normal one-shot: /system/bin/sh -c script, cwd
    // filesDir/MJR Files (sama panel Normal di Terminal.kt),
    // stdout+stderr gabung streaming, exit asli. Stop user
    // (cancellation) membunuh prosesnya.
    suspend fun runNormalLocalScript(
        script: String
    ): AILocalRunResult {
        val home = File(context.filesDir, "MJR Files")
        home.mkdirs()
        val builder = ProcessBuilder(
            "/system/bin/sh", "-c", script)
            .directory(home)
            .redirectErrorStream(true)
        builder.environment()["HOME"] = home.absolutePath
        builder.environment()["PWD"] = home.absolutePath
        builder.environment()["TERM"] = "xterm-256color"
        val process = try {
            withContext(Dispatchers.IO) { builder.start() }
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            throw IllegalStateException(
                "Gagal spawn /system/bin/sh Local Normal: " +
                    "${e.javaClass.simpleName}: ${e.message}",
                e)
        }
        val captured = StringBuilder()
        var truncated = false
        val reader = Thread {
            try {
                val input = process.inputStream.bufferedReader()
                val buffer = CharArray(4096)
                while (true) {
                    val count = input.read(buffer)
                    if (count < 0) break
                    synchronized(captured) {
                        if (captured.length < 8_000_000) {
                            captured.append(buffer, 0, count)
                        } else {
                            truncated = true
                        }
                    }
                }
            } catch (e: Exception) {
                // Proses dibunuh / stream ditutup.
            }
        }
        reader.isDaemon = true
        reader.start()
        try {
            while (process.isAlive) delay(100)
        } catch (e: CancellationException) {
            try {
                process.destroy()
                if (process.isAlive) process.destroyForcibly()
            } catch (ignored: Exception) {
            }
            throw e
        }
        withContext(Dispatchers.IO) { reader.join(2_000L) }
        var output = synchronized(captured) { captured.toString() }
        val wasTruncated = synchronized(captured) { truncated }
        if (wasTruncated) {
            output += (if (output.endsWith("\n") ||
                output.isEmpty()) "" else "\n") +
                "[output dipotong di 8.000.000 karakter " +
                "oleh MJR; persempit dengan head/tail/grep]\n"
        }
        val exitCode = try {
            process.exitValue()
        } catch (e: Exception) {
            null
        }
        return AILocalRunResult(output, exitCode)
    }

    // Termux F-Droid one-shot lewat RUN_COMMAND background
    // (runTermuxCommand, sh -lc di home Termux, timeout
    // tunggu 180 detik, output dipotong Termux ~100KB).
    // Setup belum siap = error jujur dengan langkahnya,
    // target tidak dipindah diam-diam.
    suspend fun runFdroidScript(
        script: String
    ): AILocalRunResult {
        val status = termuxStatus(context)
        if (!status.installed) {
            throw IllegalStateException(
                "Termux belum terpasang di HP ini. Install " +
                    "Termux dari F-Droid/GitHub releases " +
                    "(bukan Play Store lama), buka sekali " +
                    "sampai bootstrap selesai, lalu setup di " +
                    "Local Terminal > F-Droid. Target tetap " +
                    "Termux F-Droid, tidak dipindah ke server."
            )
        }
        if (!status.permissionGranted) {
            throw IllegalStateException(
                "Izin RUN_COMMAND belum diberikan ke MJR " +
                    "Files. Buka Local Terminal > F-Droid > " +
                    "Minta Izin (atau Settings > Apps > MJR " +
                    "Files > Permissions > Additional " +
                    "permissions > Run commands in Termux " +
                    "environment), pastikan juga " +
                    "allow-external-apps=true di " +
                    "~/.termux/termux.properties lalu restart " +
                    "Termux. Target tetap Termux F-Droid."
            )
        }
        val result = runTermuxCommand(
            context, script, TERMUX_HOME)
        if (result.timedOut) {
            return AILocalRunResult(
                "[timeout menunggu hasil 180 detik dari " +
                    "Termux F-Droid — perintah bisa saja " +
                    "masih jalan di Termux dan tidak bisa " +
                    "dibunuh dari MJR; hasil telat diabaikan. " +
                    "Cek allow-external-apps=true + izin " +
                    "RUN_COMMAND + Termux sudah direstart " +
                    "sesudah setup bila ini perintah ringan.]\n",
                null, timedOut = true)
        }
        if (result.err != null && result.err != -1) {
            // err -1 = Activity.RESULT_OK, bukan error.
            throw IllegalStateException(
                "Termux F-Droid menolak/gagal menjalankan " +
                    "perintah (err=${result.err}): " +
                    result.errmsg.ifEmpty { "tanpa errmsg" } +
                    ". Cek allow-external-apps=true di " +
                    "~/.termux/termux.properties, izin " +
                    "RUN_COMMAND untuk MJR Files, dan restart " +
                    "Termux sesudah setup (panduan: Local " +
                    "Terminal > F-Droid). Target tetap " +
                    "Termux F-Droid."
            )
        }
        var output = result.stdout
        if (result.stderr.isNotEmpty()) {
            if (output.isNotEmpty() &&
                !output.endsWith("\n")) output += "\n"
            output += result.stderr
        }
        val truncated =
            (result.stdoutOriginalLength ?: 0) >
                result.stdout.length ||
                (result.stderrOriginalLength ?: 0) >
                result.stderr.length
        if (truncated) {
            if (output.isNotEmpty() &&
                !output.endsWith("\n")) output += "\n"
            output += "[output dipotong Termux sekitar " +
                "100KB; panjang asli stdout=" +
                "${result.stdoutOriginalLength} stderr=" +
                "${result.stderrOriginalLength} karakter. " +
                "Persempit dengan head/tail/grep.]\n"
        }
        if (output.isEmpty() && result.exitCode == null) {
            output = "[hasil kosong tanpa exit code dari " +
                "Termux F-Droid — cek allow-external-apps=" +
                "true, izin RUN_COMMAND, restart Termux " +
                "sesudah setup; panduan Local Terminal > " +
                "F-Droid]\n"
        }
        return AILocalRunResult(output, result.exitCode)
    }

    // Eksekusi satu tool (approval kecuali bypass). Kartu hasil
    // menggantikan kartu unknown ber-callId sama bila ada.
    // environmentOverride: environment asal kartu/pending
    // untuk Retry/checkpoint ("" = server eksplisit); null =
    // target chat saat ini. Hanya berlaku run_script.
    suspend fun executeTool(
        toolName: String, detail: String, args: JSONObject,
        callId: String, argsJson: String,
        bypassApproval: Boolean,
        existing: AIItem? = null,
        environmentOverride: String? = null
    ): AIItem {
        val effectiveEnvironment =
            if (toolName == "run_script") {
                environmentOverride ?: environmentCode()
            } else {
                existing?.environment ?: ""
            }
        var item = (existing ?: AIItem(
            kind = "tool", tool = toolName, script = detail,
            callId = callId, argsJson = argsJson
        )).copy(script = detail, callId = callId,
            argsJson = argsJson,
            environment = effectiveEnvironment)
        liveTool = item
        var approved = true
        if (!bypassApproval && settings.approvalMode != "auto" &&
            toolName !in settings.alwaysAllowedTools
        ) {
            liveState = "waiting"
            val deferred = CompletableDeferred<Boolean>()
            val environmentLabel = when {
                toolName == "run_script" ->
                    aiTargetDisplayName(
                        effectiveEnvironment, server?.name,
                        session.agentName)
                toolName.startsWith("web_") ->
                    "Browser (dari HP)"
                toolName == "browser_action" ||
                    toolName.startsWith("browser_") ->
                    if (BrowserStore.isRemote) {
                        "Browser Remote VPS"
                    } else {
                        "Browser Lokal (HP)"
                    }
                toolName == "save_file" -> "Files (di HP)"
                toolName == "save_script" -> "Menu Script"
                else -> server?.name ?: "Belum ada server"
            }
            approval = AIApprovalRequest(
                toolName, detail, environmentLabel, deferred)
            approved = deferred.await()
            approval = null
        }
        if (!approved) {
            item = item.copy(
                output = "Dibatalkan user. Jangan ulangi yang " +
                    "sama; tanya atau usulkan cara lain.",
                state = "cancelled", failureKind = "",
                exitCode = null)
        } else {
            liveState = "running"
            val startMs = System.currentTimeMillis()
            item = item.copy(startedAt = startMs,
                exitCode = null)
            liveTool = item
            item = try {
                when (toolName) {
                    "web_search" -> item.copy(
                        output = aiWebSearch(detail),
                        state = "done", failureKind = "")
                    "web_fetch" -> item.copy(
                        output = aiWebFetch(detail, browser),
                        state = "done", failureKind = "")
                    "browser_action", "browser_open",
                    "browser_list_tabs",
                    "browser_close_tab", "browser_click",
                    "browser_type", "browser_scroll",
                    "browser_extract",
                    "browser_screenshot",
                    "browser_har_start",
                    "browser_har_stop",
                    "browser_har_export",
                    "browser_make_python_script",
                    "browser_make_php_script" ->
                        item.copy(
                            output = browserToolPerform(
                                toolName, args),
                            state = "done", failureKind = "")
                    "cpanel_action", "directadmin_action",
                    "plesk_action", "cloudflare_action" -> {
                        if (localTarget == "none") {
                            throw RemoteException(
                                "Panel action tidak " +
                                    "tersedia di chat " +
                                    "Tanpa Target (Chat " +
                                    "Saja) dan tidak " +
                                    "dialihkan ke profil " +
                                    "server mana pun. Ganti " +
                                    "target dari chip di " +
                                    "bawah composer dulu " +
                                    "bila memang mau aksi " +
                                    "panel.")
                        }
                        item.copy(
                            output = aiPanelAction(
                                toolName, server, args),
                            state = "done", failureKind = "")
                    }
                    "save_file" -> {
                        val (uri, path) = aiSaveFileToDocuments(
                            context,
                            args.optString("name"),
                            args.optString("content"),
                            args.optString("folder"))
                        val bytes = args.optString("content")
                            .toByteArray(Charsets.UTF_8).size
                        item.copy(
                            output = "Tersimpan: $path · " +
                                aiFileSizeText(bytes),
                            state = "done", failureKind = "",
                            savedPath = uri)
                    }
                    "save_script" -> {
                        val saved = aiSaveScriptToLibrary(
                            store,
                            args.optString("name"),
                            args.optString("code"),
                            args.optString("group"),
                            args.optString("kind", "shell"),
                            args.optBoolean("update_existing"))
                        item.copy(
                            output = "Tersimpan di menu Script: " +
                                "${saved.name} · grup " +
                                "${saved.group} · " +
                                args.optString("kind", "shell") +
                                " · id ${saved.id}. " +
                                "Tidak dijalankan.",
                            state = "done", failureKind = "",
                            savedScriptId = saved.id)
                    }
                    else -> {
                        if (localTarget == "none" ||
                            effectiveEnvironment == "none"
                        ) {
                            throw RemoteException(
                                "run_script tidak tersedia " +
                                    "di chat Tanpa Target " +
                                    "(Chat Saja) dan tidak " +
                                    "dialihkan ke server/" +
                                    "lokal mana pun. Browser, " +
                                    "web, save_file, dan " +
                                    "save_script tetap bisa. " +
                                    "Ganti target dari chip " +
                                    "di bawah composer bila " +
                                    "memang mau menjalankan " +
                                    "perintah shell.")
                        }
                        // run_script: routing per environment
                        // efektif kartu ini. Lokal tidak pernah
                        // diam-diam jatuh ke server; setup
                        // lokal belum siap = error jujur dari
                        // runner-nya.
                        val localResult = when {
                            isAgentTarget(
                                effectiveEnvironment) -> {
                                // Agent Desktop: streaming
                                // chunk relay ke kartu tool
                                // yang sedang jalan. Offline/
                                // relay gagal = error jujur
                                // dari agentRunForChat, tidak
                                // pernah jatuh ke server/lokal.
                                val baseItem = item
                                val agentResult =
                                    agentRunForChat(
                                        effectiveEnvironment,
                                        session.agentShell,
                                        session.agentName,
                                        detail
                                    ) { streamed ->
                                        liveTool = baseItem.copy(
                                            output = streamed,
                                            state = "running")
                                    }
                                AILocalRunResult(
                                    agentResult.output,
                                    agentResult.exitCode,
                                    agentResult.timedOut)
                            }
                            effectiveEnvironment == "normal" ->
                                runNormalLocalScript(detail)
                            effectiveEnvironment ==
                                "embedded" -> {
                                val embedded =
                                    runEmbeddedTermuxScript(
                                        context, detail)
                                AILocalRunResult(
                                    embedded.output,
                                    embedded.exitCode,
                                    embedded.timedOut)
                            }
                            effectiveEnvironment == "fdroid" ->
                                runFdroidScript(detail)
                            else -> null
                        }
                        val captured = if (localResult != null) {
                            // displayText menambah marker
                            // [exit N] persis format server.
                            CapturedOutput(
                                localResult.output,
                                localResult.exitCode)
                        } else {
                            val target = server
                                ?: throw RemoteException(
                                    "Belum ada server target. " +
                                        "Pilih server atau " +
                                        "target lokal (Local " +
                                        "Normal / Termux " +
                                        "Tertanam / Termux " +
                                        "F-Droid) dari chip " +
                                        "target di bawah " +
                                        "composer.")
                            Remote(target, store)
                                .runCaptured(detail)
                        }
                        val code = captured.exitCode
                        if (localResult?.timedOut == true) {
                            item.copy(
                                output = captured.output,
                                state = "failed",
                                failureKind = "network",
                                exitCode = null)
                        } else if (code != null && code != 0) {
                            // Perintah selesai jalan, shell
                            // yang gagal: state tetap failed
                            // supaya Retry + alur checkpoint
                            // sama, tapi chip amber
                            // "selesai · exit N" (bukan
                            // merah). Output + [exit N] ke
                            // model tidak berubah.
                            item.copy(
                                output = captured.displayText,
                                state = "failed",
                                failureKind = "exit",
                                exitCode = code)
                        } else {
                            item.copy(
                                output = captured.displayText,
                                state = "done", failureKind = "",
                                exitCode = code)
                        }
                    }
                }
            } catch (e: CancellationException) {
                item.copy(
                    output = "Terputus di tengah jalan. Hasil " +
                        "tool tidak diketahui.",
                    state = "failed", failureKind = "network",
                    exitCode = null)
            } catch (e: Exception) {
                item.copy(output = "GAGAL: ${e.message}",
                    state = "failed",
                    failureKind = failureKindOf(e),
                    exitCode = null)
            }
            item = item.copy(duration =
                (System.currentTimeMillis() - startMs) / 1000.0)
        }
        if (existing == null) {
            val idx = items.indexOfFirst {
                it.kind == "tool" && it.callId == callId &&
                    callId.isNotEmpty()
            }
            if (idx >= 0) {
                item = item.copy(id = items[idx].id,
                    retryCount = items[idx].retryCount)
                items[idx] = item
            } else {
                items.add(item)
            }
        }
        liveTool = null
        liveState = ""
        persist()
        return item
    }

    // Selesaikan tool pending checkpoint (resume). False =
    // dibatalkan/di-stop di tengah.
    suspend fun runPendingTools(): Boolean {
        while (session.cpPending.isNotEmpty()) {
            val pending = session.cpPending.first()
            if (historyHasToolResult(pending.callId)) {
                updateCheckpoint {
                    it.cpPending.removeAll { pt ->
                        pt.callId == pending.callId
                    }
                }
                continue
            }
            val args = try { JSONObject(pending.argsJson) }
                catch (e: Exception) { JSONObject() }
            if (pending.state == "unknown" && pending.mutating) {
                val deferred = CompletableDeferred<Boolean>()
                rerunConfirm = Triple(
                    pending.detail,
                    if (pending.tool == "run_script") {
                        aiTargetDisplayName(
                            pending.environment, server?.name,
                            session.agentName)
                    } else {
                        ""
                    },
                    deferred)
                val ok = deferred.await()
                rerunConfirm = null
                if (!ok) {
                    upsertToolHistory(pending.callId,
                        "Tool terputus di tengah dan user " +
                            "memilih tidak menjalankan ulang. " +
                            "Hasilnya tidak diketahui; jangan " +
                            "anggap berhasil.")
                    updateCheckpoint {
                        it.cpPending.removeAll { pt ->
                            pt.callId == pending.callId
                        }
                    }
                    continue
                }
            }
            updateCheckpoint {
                it.cpPhase = "tool"
                it.cpPending.firstOrNull { pt ->
                    pt.callId == pending.callId
                }?.state = "running"
            }
            val item = executeTool(
                pending.tool, pending.detail, args,
                pending.callId, pending.argsJson,
                bypassApproval = pending.state != "pending",
                environmentOverride =
                    if (pending.tool == "run_script") {
                        pending.environment
                    } else {
                        null
                    })
            if (!currentCoroutineContext().isActive) {
                // Stop di tengah tool: pending unknown, history
                // belum ditulis, Lanjutkan minta konfirmasi.
                updateCheckpoint {
                    it.cpStatus = "interrupted"
                    it.cpPending.firstOrNull { pt ->
                        pt.callId == pending.callId
                    }?.state = "unknown"
                }
                throw CancellationException()
            }
            upsertToolHistory(pending.callId,
                item.output.ifEmpty { "(tidak ada output)" })
            updateCheckpoint {
                it.cpPending.removeAll { pt ->
                    pt.callId == pending.callId
                }
            }
        }
        return true
    }

    fun stopAgent() {
        // Job Agent Desktop yang jalan dibunuh di relay/
        // desktop, bukan cuma polling lokal yang berhenti.
        AgentDesktopStore.killActiveJob()
        approval?.deferred?.complete(false)
        rerunConfirm?.third?.complete(false)
        browser.cancel()
        BrowserStore.aiStopRequested = true
        BrowserStore.aiActive = false
        BrowserStore.aiStepText = ""
        updateCheckpoint {
            if (it.cpStatus.isNotEmpty()) {
                it.cpStatus = "interrupted"
                for (pt in it.cpPending) {
                    if (pt.state == "running") pt.state = "unknown"
                }
                it.cpError = if (it.cpRole.isNotEmpty()) {
                    "Dihentikan saat peran " +
                        aiRoleName(it.cpRole) + " di langkah " +
                        "${it.cpStep}. Checkpoint tersimpan; " +
                        "Lanjutkan meneruskan peran itu saja."
                } else {
                    "Dihentikan di langkah ${it.cpStep}. " +
                        "Checkpoint tersimpan."
                }
            }
        }
        job?.cancel()
        AIChatService.stop(context)
    }

    // Loop model+tool yang sudah ada, dipakai apa adanya
    // untuk chat satu model (Multi Agent OFF, roleId "",
    // finishCheckpoint true) dan untuk Eksekutor Multi
    // Agent (provider/model peran, label segmen, konteks
    // rencana/catatan Reviewer sebagai pesan suntikan yang
    // tidak disimpan di history). Mengembalikan jawaban
    // akhir Eksekutor/satu model, atau null bila berhenti
    // di tengah (checkpoint interrupted sudah ditulis;
    // Lanjutkan meneruskan dari sini). Exception request
    // diteruskan ke orkestrator launchAgentLoopBody.
    suspend fun runModelLoop(
        callSettings: AISettings, key: String,
        systemExtra: String, ephemeral: String,
        label: String, roleId: String,
        provider: String, model: String,
        finishCheckpoint: Boolean
    ): String? {
            val errorPrefix = if (roleId.isEmpty()) "" else {
                aiRoleName(roleId) + " (" +
                    roleProviderName(provider) + " · " +
                    model + "): "
            }
            if (session.cpPending.isNotEmpty()) {
                runPendingTools()
            }
            var steps = 0
            // Batas langkah tool (Chat Settings): 0 = Tanpa
            // batas (default) — loop hanya berhenti saat
            // model selesai, error/checkpoint, atau user
            // Stop. Dibaca ulang tiap langkah: ganti setting
            // di tengah loop berlaku langkah berikutnya.
            // Checkpoint tetap ditulis tiap langkah dan
            // loop tetap di scope runtime + FGS, jadi
            // background/Stop tidak berubah.
            while (true) {
                val stepLimit = settings.toolStepLimit
                if (stepLimit > 0 && steps >= stepLimit) break
                if (!currentCoroutineContext().isActive) {
                    throw CancellationException()
                }
                steps++
                thinking = true
                streamingLabel = label
                updateCheckpoint {
                    it.cpStatus = "running"
                    it.cpPhase = "model"
                    if (roleId.isNotEmpty()) it.cpRole = roleId
                    it.cpStep += 1
                    it.cpError = ""
                }
                val step = session.cpStep
                val baseHistory = aiHistoryForModel(
                    session.history, callSettings)
                val historyMsgs = if (ephemeral.isBlank()) {
                    baseHistory
                } else {
                    baseHistory + JSONObject()
                        .put("role", "user")
                        .put("content", ephemeral)
                }
                var toolsArray: JSONArray? = null
                if (!planMode) {
                    fun toolDef(name: String, desc: String,
                                arg: String, argDesc: String) =
                        JSONObject().put("type", "function")
                            .put("function", JSONObject()
                                .put("name", name)
                                .put("description", desc)
                                .put("parameters", JSONObject()
                                    .put("type", "object")
                                    .put("properties", JSONObject()
                                        .put(arg, JSONObject()
                                            .put("type", "string")
                                            .put("description",
                                                argDesc)))
                                    .put("required",
                                        JSONArray().put(arg))))
                    fun toolDefProps(
                        name: String, desc: String,
                        props: List<Pair<String, String>>,
                        required: List<String>
                    ): JSONObject {
                        val properties = JSONObject()
                        for ((prop, type) in props) {
                            properties.put(prop, JSONObject()
                                .put("type", type))
                        }
                        val req = JSONArray()
                        for (r in required) req.put(r)
                        return JSONObject().put("type", "function")
                            .put("function", JSONObject()
                                .put("name", name)
                                .put("description", desc)
                                .put("parameters", JSONObject()
                                    .put("type", "object")
                                    .put("properties", properties)
                                    .put("required", req)))
                    }
                    fun panelToolDef(
                        name: String, desc: String,
                        props: List<String>, required: List<String>
                    ): JSONObject {
                        val properties = JSONObject()
                        for (prop in props) {
                            properties.put(prop, JSONObject().put(
                                "type",
                                if (prop == "params" ||
                                    prop == "body"
                                ) "object" else "string"))
                        }
                        val req = JSONArray()
                        for (r in required) req.put(r)
                        return JSONObject().put("type", "function")
                            .put("function", JSONObject()
                                .put("name", name)
                                .put("description", desc)
                                .put("parameters", JSONObject()
                                    .put("type", "object")
                                    .put("properties", properties)
                                    .put("required", req)))
                    }
                    // Tanpa Target: run_script + panel
                    // tidak disediakan sama sekali ke
                    // model (dispatch juga menolak jujur
                    // untuk pending/retry lama).
                    toolsArray = JSONArray()
                    if (localTarget != "none") {
                        toolsArray.put(toolDef("run_script",
                            "Jalankan perintah shell di " +
                                targetName() +
                                " (environment aktif chat ini) " +
                                "dan kembalikan outputnya.",
                            "script",
                            "Perintah shell non-interaktif"))
                    }
                    toolsArray
                        .put(toolDefProps("save_file",
                            "Tulis file teks langsung ke Files " +
                                "di HP (Documents/MJR Files/AI). " +
                                "File sudah ada diberi suffix " +
                                "(2), tidak ditimpa. Hasil hanya " +
                                "nama+ukuran+path.",
                            listOf("name" to "string",
                                "content" to "string",
                                "folder" to "string"),
                            listOf("name", "content")))
                        .put(toolDefProps("save_script",
                            "Simpan script ke menu Script app " +
                                "(tidak auto-run). Nama duplikat " +
                                "suffix (2) kecuali " +
                                "update_existing true. Hasil " +
                                "hanya nama+grup+jenis+id.",
                            listOf("name" to "string",
                                "code" to "string",
                                "group" to "string",
                                "kind" to "string",
                                "update_existing" to "boolean"),
                            listOf("name", "code")))
                        .put(toolDef("web_search",
                            "Cari di web (DuckDuckGo, dari HP) " +
                                "untuk info terkini atau " +
                                "dokumentasi. Mengembalikan " +
                                "judul, URL, dan cuplikan hasil " +
                                "teratas.",
                            "query", "Kata kunci pencarian"))
                        .put(toolDef("web_fetch",
                            "Buka URL http(s) di WebView " +
                                "ber-JavaScript dari HP dan " +
                                "kembalikan judul + teks bersih " +
                                "+ link penting halamannya " +
                                "(dipotong wajar).",
                            "url", "URL halaman yang dibuka"))
                        .put(JSONObject().put("type", "function")
                            .put("function", JSONObject()
                                .put("name", "browser_action")
                                .put("description",
                                    "Navigasi sesi browser WebView " +
                                        "ber-JavaScript yang sama " +
                                        "langkah demi langkah. " +
                                        "action: open (url), click " +
                                        "(text tombol/link atau " +
                                        "selector CSS), type " +
                                        "(selector + value, bukan " +
                                        "password), scroll " +
                                        "(direction down/up + " +
                                        "amount px), back, extract. " +
                                        "Tanpa login otomatis; " +
                                        "captcha/OTP urusan user; " +
                                        "jangan masukkan " +
                                        "kredensial.")
                                .put("parameters", JSONObject()
                                    .put("type", "object")
                                    .put("properties", JSONObject()
                                        .put("action", JSONObject()
                                            .put("type", "string")
                                            .put("enum", JSONArray()
                                                .put("open")
                                                .put("click")
                                                .put("type")
                                                .put("scroll")
                                                .put("back")
                                                .put("extract")))
                                        .put("url", JSONObject()
                                            .put("type", "string"))
                                        .put("text", JSONObject()
                                            .put("type", "string"))
                                        .put("selector", JSONObject()
                                            .put("type", "string"))
                                        .put("value", JSONObject()
                                            .put("type", "string"))
                                        .put("direction", JSONObject()
                                            .put("type", "string")
                                            .put("enum", JSONArray()
                                                .put("down")
                                                .put("up")))
                                        .put("amount", JSONObject()
                                            .put("type", "integer")))
                                    .put("required",
                                        JSONArray().put("action")))))
                        .put(toolDefProps("browser_open",
                            "Buka URL/alamat/pencarian di " +
                                "browser gabungan (mode " +
                                "Lokal/Remote VPS aktif user). " +
                                "new_tab true = tab baru. " +
                                "Mengembalikan isi halaman.",
                            listOf("url" to "string",
                                "new_tab" to "boolean"),
                            listOf("url")))
                        .put(toolDefProps("browser_list_tabs",
                            "Daftar tab browser gabungan " +
                                "mode aktif.",
                            emptyList(), emptyList()))
                        .put(toolDefProps("browser_close_tab",
                            "Tutup tab browser (id dari " +
                                "browser_list_tabs; kosong = " +
                                "tab aktif).",
                            listOf("id" to "string"),
                            emptyList()))
                        .put(toolDefProps("browser_click",
                            "Klik elemen browser: text " +
                                "label tombol/link, selector " +
                                "CSS, atau x/y (remote).",
                            listOf("text" to "string",
                                "selector" to "string",
                                "x" to "integer",
                                "y" to "integer"),
                            emptyList()))
                        .put(toolDefProps("browser_type",
                            "Isi field browser: selector " +
                                "CSS + value. Field " +
                                "password/kartu/OTP ditolak.",
                            listOf("selector" to "string",
                                "value" to "string"),
                            listOf("selector", "value")))
                        .put(toolDefProps("browser_scroll",
                            "Scroll halaman browser: " +
                                "direction down/up, amount px.",
                            listOf("direction" to "string",
                                "amount" to "integer"),
                            emptyList()))
                        .put(toolDefProps("browser_extract",
                            "Baca judul/URL/teks/link/" +
                                "kontrol halaman browser aktif.",
                            emptyList(), emptyList()))
                        .put(toolDefProps("browser_screenshot",
                            "Screenshot halaman browser, " +
                                "PNG tersimpan, hasil = path.",
                            emptyList(), emptyList()))
                        .put(toolDefProps("browser_har_start",
                            "Mulai rekam HAR (lokal: hook " +
                                "JS fetch/XHR + navigasi; " +
                                "remote: server). Batas " +
                                "hook disampaikan di hasil.",
                            emptyList(), emptyList()))
                        .put(toolDefProps("browser_har_stop",
                            "Stop rekam HAR, hasil = " +
                                "jumlah entri.",
                            emptyList(), emptyList()))
                        .put(toolDefProps("browser_har_export",
                            "Export entri HAR ke file " +
                                ".har HAR 1.2 di Documents/" +
                                "MJR Files/AI/Browser. Bisa " +
                                "berisi header rahasia.",
                            listOf("name" to "string"),
                            emptyList()))
                        .put(toolDefProps(
                            "browser_make_python_script",
                            "Buat script dari entri HAR: " +
                                "language python (requests, " +
                                "file .py, default) atau php " +
                                "(cURL, file .php), filter " +
                                "all/xhr/successful/pick " +
                                "(pick butuh indices atau " +
                                "selected_ids), name opsional. " +
                                "Tersimpan ke menu Script + " +
                                "file mentah, tidak auto-run, " +
                                "bisa berisi header rahasia.",
                            listOf("language" to "string",
                                "filter" to "string",
                                "name" to "string",
                                "indices" to "array",
                                "selected_ids" to "array"),
                            emptyList()))
                        .put(toolDefProps(
                            "browser_make_php_script",
                            "Alias language=php: buat " +
                                "script PHP cURL dari entri " +
                                "HAR, filter " +
                                "all/xhr/successful/pick, " +
                                "name opsional. Tersimpan " +
                                "menu Script grup PHP + file " +
                                ".php, tidak auto-run, bisa " +
                                "berisi header rahasia.",
                            listOf("filter" to "string",
                                "name" to "string",
                                "indices" to "array",
                                "selected_ids" to "array"),
                            emptyList()))
                    if (localTarget != "none") {
                        toolsArray
                        .put(panelToolDef("cpanel_action",
                            "Panggil cPanel UAPI di profil " +
                                "cPanel target: module+function+" +
                                "params.",
                            listOf("module", "function", "params"),
                            listOf("module", "function")))
                        .put(panelToolDef("directadmin_action",
                            "Panggil DirectAdmin API: command " +
                                "CMD_API_* + params.",
                            listOf("command", "params"),
                            listOf("command")))
                        .put(panelToolDef("plesk_action",
                            "Panggil Plesk REST API: method + " +
                                "path /api/v2/... + body JSON " +
                                "opsional.",
                            listOf("method", "path", "body"),
                            listOf("method", "path")))
                        .put(panelToolDef("cloudflare_action",
                            "Panggil Cloudflare API v4: method " +
                                "+ path + body JSON opsional.",
                            listOf("method", "path", "body"),
                            listOf("method", "path")))
                    }
                }
                streamingText = ""
                streamingReasoning = ""
                val callStart = System.currentTimeMillis()
                // Backoff terbatas khusus network lost pada
                // request model; tool tidak di-retry otomatis.
                val replyObj = callModelWithBackoff(
                    callSettings, systemPrompt() + systemExtra,
                    historyMsgs, toolsArray, key)
                val reasoningSecs =
                    (System.currentTimeMillis() - callStart) / 1000.0
                streamingText = ""
                streamingReasoning = ""
                thinking = false
                // Hanya usage resmi server; resume/retry tidak
                // dobel karena dicatat sekali sesudah sukses.
                recordModelUsage(roleId, provider, model,
                    replyObj.optJSONObject("usage"))
                val message = replyObj.optJSONArray("choices")
                    ?.optJSONObject(0)?.optJSONObject("message")
                if (message == null) {
                    val lanjut = if (roleId.isEmpty()) "."
                    else " untuk mengulang peran ini saja, " +
                        "atau ganti model peran ini di Chat " +
                        "Settings."
                    val text = errorPrefix +
                        "Respons API tidak berisi " +
                        "choices/message di langkah $step. Cek " +
                        "Base URL dan nama model, lalu ketuk " +
                        "Lanjutkan" + lanjut
                    updateCheckpoint {
                        it.cpStatus = "interrupted"
                        it.cpPhase = "model"
                        if (roleId.isNotEmpty()) {
                            it.cpRole = roleId
                        }
                        it.cpError = text
                    }
                    items.add(AIItem(kind = "error", text = text,
                        roleLabel = label))
                    persist()
                    return null
                }
                val reasoningText = replyObj.optString("reasoning")
                    .ifBlank { aiMessageReasoningText(message) }
                for (k in listOf("reasoning_content", "reasoning",
                    "thinking")) {
                    message.remove(k)
                }
                session.history.add(message.toString())
                if (reasoningText.isNotBlank()) {
                    items.add(AIItem(kind = "reasoning",
                        text = reasoningText,
                        duration = reasoningSecs,
                        roleLabel = label))
                }
                val content = aiMessageContentText(message)
                val calls = message.optJSONArray("tool_calls")
                if (calls == null || calls.length() == 0 ||
                    planMode
                ) {
                    if (content.isNotBlank()) {
                        items.add(AIItem(kind = "assistant",
                            text = content, roleLabel = label))
                        if (finishCheckpoint) {
                            updateCheckpoint {
                                it.cpStatus = ""
                                it.cpPending.clear()
                                it.cpError = ""
                                it.cpRole = ""
                                it.cpTask = ""
                                it.cpPlan = ""
                                it.cpReviewNote = ""
                                it.cpExecutorAnswer = ""
                                it.cpLastReviewedAnswer = ""
                                it.cpLoopNote = ""
                                it.cpReviewRound = 0
                            }
                        } else {
                            // Eksekutor selesai; orkestrator
                            // yang transisi ke Reviewer/selesai.
                            updateCheckpoint {
                                it.cpPhase = "model"
                                it.cpError = ""
                            }
                        }
                        persist()
                        return content
                    } else if (calls == null ||
                        calls.length() == 0
                    ) {
                        val text = if (roleId.isEmpty()) {
                            "Model menjawab kosong di " +
                                "langkah $step. Ketuk " +
                                "Lanjutkan untuk mengulang " +
                                "request model terakhir, " +
                                "atau ganti model."
                        } else {
                            errorPrefix + "menjawab kosong " +
                                "di langkah $step. Ketuk " +
                                "Lanjutkan untuk mengulang " +
                                "peran ini saja, atau ganti " +
                                "model peran ini di Chat " +
                                "Settings."
                        }
                        updateCheckpoint {
                            it.cpStatus = "interrupted"
                            it.cpPhase = "model"
                            if (roleId.isNotEmpty()) {
                                it.cpRole = roleId
                            }
                            it.cpError = text
                        }
                        items.add(AIItem(kind = "error",
                            text = text, roleLabel = label))
                        persist()
                        return null
                    } else if (finishCheckpoint) {
                        // Satu model + Mode Plan + minta tool
                        // tanpa teks: perilaku lama.
                        updateCheckpoint {
                            it.cpStatus = ""
                            it.cpPending.clear()
                        }
                        persist()
                        return content
                    } else {
                        val text = errorPrefix + "hanya " +
                            "meminta tool tanpa jawaban teks " +
                            "di Mode Plan, langkah $step. " +
                            "Matikan Mode Plan atau ketuk " +
                            "Lanjutkan untuk mengulang peran " +
                            "ini saja."
                        updateCheckpoint {
                            it.cpStatus = "interrupted"
                            it.cpPhase = "model"
                            it.cpRole = roleId
                            it.cpError = text
                        }
                        items.add(AIItem(kind = "error",
                            text = text, roleLabel = label))
                        persist()
                        return null
                    }
                }
                if (content.isNotBlank()) {
                    items.add(AIItem(kind = "assistant",
                        text = content, roleLabel = label))
                }
                // Checkpoint pending SEBELUM tool pertama jalan.
                val pending = mutableListOf<AIPendingTool>()
                for (i in 0 until calls.length()) {
                    val call = calls.getJSONObject(i)
                    val callId = call.optString("id")
                        .ifEmpty { UUID.randomUUID().toString() }
                    val fn = call.optJSONObject("function")
                    val toolName = fn?.optString("name")
                        ?.ifBlank { "run_script" }
                        ?: "run_script"
                    val argsText = fn?.optString("arguments")
                        ?: "{}"
                    val args = try { JSONObject(argsText) }
                        catch (e: Exception) { JSONObject() }
                    pending.add(AIPendingTool(
                        callId = callId, tool = toolName,
                        detail = toolDetail(toolName, args),
                        argsJson = argsText, state = "pending",
                        mutating = toolIsMutating(toolName, args),
                        environment =
                            if (toolName == "run_script") {
                                environmentCode()
                            } else {
                                ""
                            }))
                }
                updateCheckpoint {
                    it.cpPhase = "tool"
                    if (roleId.isNotEmpty()) it.cpRole = roleId
                    it.cpPending = pending
                    it.cpError = ""
                }
                runPendingTools()
            }
            val lanjut = if (roleId.isEmpty()) {
                "meneruskan dari langkah terakhir."
            } else {
                "meneruskan peran " + aiRoleName(roleId) +
                    " saja dari langkah terakhir; rencana " +
                    "dan hasil tool tersimpan."
            }
            // Hanya tercapai di mode finite (25/50/100);
            // Tanpa batas tidak pernah sampai sini.
            val text = errorPrefix + "Berhenti: batas " +
                "${settings.toolStepLimit} langkah alat " +
                "tercapai. Hasil tool tersimpan; ketuk " +
                "Lanjutkan untuk " + lanjut
            updateCheckpoint {
                it.cpStatus = "interrupted"
                it.cpPhase = "model"
                if (roleId.isNotEmpty()) it.cpRole = roleId
                it.cpError = text
            }
            items.add(AIItem(kind = "error", text = text,
                roleLabel = label))
            persist()
            return null
    }

    // Orkestrator loop: Multi Agent OFF = satu model persis
    // perilaku lama. ON = Perencana (satu request tanpa
    // tool, bila on) -> Eksekutor (loop tool yang ada,
    // konteks tugas+rencana hemat token) -> Reviewer (satu
    // request tanpa tool, bila on; baris pertama LOLOS /
    // PERLU PERBAIKAN). PERLU PERBAIKAN kembali ke Eksekutor:
    // mode Tanpa batas = tanpa batas putaran sampai LOLOS
    // / vonis final / user Stop (putaran identik tanpa
    // perubahan diberi catatan sistem ke Eksekutor, bukan
    // hard stop); mode finite (25/50/100) = maks 2
    // putaran review seperti dulu. Checkpoint peran ditulis
    // sebelum tiap peran (putaran sesudah review selesai),
    // jadi Stop/error/app mati
    // -> Lanjutkan meneruskan peran itu saja. Konfigurasi
    // peran dibaca ulang di awal tiap peran: ganti model
    // peran di Chat Settings saat terputus berlaku untuk
    // resume peran itu tanpa menghilangkan checkpoint.
    // Toggle on/off di tengah jalan berlaku loop berikutnya
    // karena multiAgent dibaca sekali di awal loop ini.
    suspend fun launchAgentLoopBody() {
        var activeRoleId = ""
        var activeProvider = settings.provider
        var activeModel = settings.model
        var activeLabel = ""
        fun finishMultiCheckpoint() {
            updateCheckpoint {
                it.cpStatus = ""
                it.cpPending.clear()
                it.cpError = ""
                it.cpRole = ""
                it.cpTask = ""
                it.cpPlan = ""
                it.cpReviewNote = ""
                it.cpExecutorAnswer = ""
                it.cpLastReviewedAnswer = ""
                it.cpLoopNote = ""
                it.cpReviewRound = 0
            }
        }
        try {
            updateCheckpoint {
                it.cpStatus = "running"
                if (it.cpPending.isEmpty()) it.cpPhase = "model"
            }
            if (!session.multiAgent) {
                val key = settings.apiKey.trim()
                if (key.isEmpty()) {
                    val message = "API Key belum diisi. " +
                        "Buka menu … → Model Settings, isi " +
                        "Base URL + API Key, lalu ketuk " +
                        "Lanjutkan."
                    updateCheckpoint {
                        it.cpStatus = "interrupted"
                        it.cpError = message
                    }
                    items.add(AIItem(kind = "error",
                        text = message))
                    return
                }
                runModelLoop(settings, key, "", "", "", "",
                    settings.provider, settings.model, true)
                return
            }
            if (session.cpRole.isEmpty()) {
                // Toggle on di tengah checkpoint lama / belum
                // ada checkpoint peran: mulai dari Perencana,
                // kecuali pekerjaan tool sedang di tengah
                // (pending/hasil tool terakhir) — itu langsung
                // Eksekutor supaya tool tidak yatim dan
                // rencana tidak dibuat dari ekor tool.
                val lastObj = try {
                    JSONObject(session.history.lastOrNull()
                        ?: "{}")
                } catch (e: Exception) { JSONObject() }
                val midToolWork =
                    session.cpPending.isNotEmpty() ||
                        lastObj.optString("role") == "tool" ||
                        (lastObj.optString("role") ==
                            "assistant" &&
                            (lastObj.optJSONArray("tool_calls")
                                ?.length() ?: 0) > 0)
                if (session.cpTask.isBlank()) {
                    session.cpTask = lastUserTaskText()
                }
                if (!midToolWork) {
                    session.cpPlan = ""
                    session.cpReviewNote = ""
                    session.cpExecutorAnswer = ""
                    session.cpLastReviewedAnswer = ""
                    session.cpLoopNote = ""
                    session.cpReviewRound = 0
                }
                session.cpRole = if (midToolWork ||
                    !session.maPlannerOn
                ) "executor" else "planner"
                persist()
            }
            while (true) {
                when (session.cpRole) {
                    "planner" -> {
                        if (!session.maPlannerOn ||
                            session.cpPending.isNotEmpty()
                        ) {
                            if (session.maPlannerOn &&
                                session.cpPending.isNotEmpty()
                            ) {
                                items.add(AIItem(
                                    kind = "assistant",
                                    text = "Ada tool pending " +
                                        "dari checkpoint " +
                                        "sebelumnya, jadi " +
                                        "rencana dilewati " +
                                        "kali ini supaya " +
                                        "hasil tool tidak " +
                                        "yatim. Eksekutor " +
                                        "meneruskan dari " +
                                        "checkpoint.",
                                    roleLabel = aiRoleLabel(
                                        "planner",
                                        effectiveRole(
                                            "planner").second)))
                            }
                            session.cpRole = "executor"
                            persist()
                            continue
                        }
                        val config =
                            roleConfigOrInterrupt("planner")
                                ?: return
                        activeRoleId = "planner"
                        activeProvider = config.provider
                        activeModel = config.model
                        activeLabel = aiRoleLabel(
                            "planner", config.model)
                        val plan = runRoleOnce(config,
                            plannerSystemPrompt(),
                            plannerHistoryMsgs(config),
                            activeLabel) ?: return
                        session.cpPlan = plan
                        session.cpRole = "executor"
                        persist()
                    }
                    "reviewer" -> {
                        if (!session.maReviewerOn) {
                            finishMultiCheckpoint()
                            return
                        }
                        val config =
                            roleConfigOrInterrupt("reviewer")
                                ?: return
                        activeRoleId = "reviewer"
                        activeProvider = config.provider
                        activeModel = config.model
                        val round = session.cpReviewRound + 1
                        activeLabel = aiRoleLabel(
                            "reviewer", config.model) +
                            " · putaran $round"
                        val review = runRoleOnce(config,
                            reviewerSystemPrompt(),
                            reviewerHistoryMsgs(),
                            activeLabel) ?: return
                        session.cpReviewRound = round
                        persist()
                        val firstLine = review.lineSequence()
                            .map {
                                it.trim().trim(
                                    '#', '>', '*', '-', ' ')
                            }
                            .firstOrNull { it.isNotEmpty() }
                            ?.uppercase() ?: ""
                        when {
                            firstLine.startsWith(
                                "PERLU PERBAIKAN") -> {
                                // Putaran identik tanpa
                                // perubahan: catatan Reviewer
                                // + jawaban Eksekutor sama
                                // persis dengan putaran lalu.
                                val identicalLoop =
                                    session.cpReviewNote
                                        .isNotBlank() &&
                                        review.trim() ==
                                        session.cpReviewNote
                                            .trim() &&
                                        session
                                            .cpLastReviewedAnswer
                                            .isNotBlank() &&
                                        session.cpExecutorAnswer
                                            .trim() ==
                                        session
                                            .cpLastReviewedAnswer
                                            .trim()
                                session.cpLastReviewedAnswer =
                                    session.cpExecutorAnswer
                                if (settings.toolStepLimit >
                                        0 && round >= 2
                                ) {
                                    items.add(AIItem(
                                        kind = "assistant",
                                        text = "Sudah 2 " +
                                            "putaran review " +
                                            "dan Reviewer " +
                                            "masih meminta " +
                                            "perbaikan. " +
                                            "Berhenti di sini; " +
                                            "hasil Eksekutor " +
                                            "dan catatan " +
                                            "Reviewer di atas " +
                                            "apa adanya. " +
                                            "Kirim pesan baru " +
                                            "bila mau lanjut " +
                                            "memperbaiki.",
                                        roleLabel = activeLabel))
                                    finishMultiCheckpoint()
                                    return
                                }
                                session.cpReviewNote = review
                                session.cpLoopNote =
                                    if (identicalLoop) {
                                        "[Catatan sistem — " +
                                            "putaran identik] " +
                                            "Catatan Reviewer " +
                                            "dan jawabanmu sama " +
                                            "persis dengan " +
                                            "putaran sebelumnya; " +
                                            "mengulang langkah " +
                                            "yang sama tidak " +
                                            "akan mengubah " +
                                            "vonis. Ubah " +
                                            "pendekatan: " +
                                            "verifikasi bukti " +
                                            "yang diminta " +
                                            "Reviewer dengan " +
                                            "tool, perbaiki akar " +
                                            "masalahnya, atau " +
                                            "bila benar-benar " +
                                            "terhalang jelaskan " +
                                            "penghalang konkret " +
                                            "+ bukti pengecekanmu " +
                                            "supaya Reviewer bisa " +
                                            "menilai final."
                                    } else ""
                                session.cpRole = "executor"
                                persist()
                            }
                            firstLine.startsWith("LOLOS") -> {
                                session.cpLastReviewedAnswer =
                                    session.cpExecutorAnswer
                                finishMultiCheckpoint()
                                return
                            }
                            else -> {
                                items.add(AIItem(
                                    kind = "assistant",
                                    text = "Reviewer tidak " +
                                        "memberi vonis LOLOS / " +
                                        "PERLU PERBAIKAN yang " +
                                        "jelas di baris " +
                                        "pertama, jadi " +
                                        "berhenti tanpa " +
                                        "putaran perbaikan " +
                                        "otomatis. Hasil " +
                                        "Eksekutor dan review " +
                                        "di atas apa adanya.",
                                    roleLabel = activeLabel))
                                finishMultiCheckpoint()
                                return
                            }
                        }
                    }
                    else -> {
                        // Eksekutor wajib, tidak bisa off.
                        // Nilai cpRole tak dikenal juga ke sini.
                        val config =
                            roleConfigOrInterrupt("executor")
                                ?: return
                        activeRoleId = "executor"
                        activeProvider = config.provider
                        activeModel = config.model
                        activeLabel = aiRoleLabel(
                            "executor", config.model) +
                            if (session.cpReviewNote
                                    .isNotBlank()
                            ) {
                                " · perbaikan " +
                                    session.cpReviewRound
                            } else ""
                        val systemExtra = "\n\nMode Multi " +
                            "Agent: kamu Eksekutor. " +
                            "Kerjakan tugas user mengikuti " +
                            "rencana Perencana bila ada, " +
                            "pakai tool seperlunya, " +
                            "verifikasi hasil dengan bukti, " +
                            "lalu laporkan ringkas apa " +
                            "yang benar-benar dilakukan. " +
                            "Jangan mengklaim langkah " +
                            "rencana yang tidak dijalankan."
                        val answer = runModelLoop(
                            config.settings, config.key,
                            systemExtra,
                            executorEphemeralContext(),
                            activeLabel, "executor",
                            config.provider, config.model,
                            false) ?: return
                        session.cpExecutorAnswer = answer
                        if (!session.maReviewerOn) {
                            finishMultiCheckpoint()
                            return
                        }
                        session.cpRole = "reviewer"
                        persist()
                    }
                }
            }
        } catch (e: CancellationException) {
            updateCheckpoint {
                if (it.cpStatus.isNotEmpty()) {
                    it.cpStatus = "interrupted"
                    for (pt in it.cpPending) {
                        if (pt.state == "running") {
                            pt.state = "unknown"
                        }
                    }
                    if (it.cpError.isEmpty()) {
                        it.cpError = if (it.cpRole
                                .isNotEmpty()
                        ) {
                            "Dihentikan saat peran " +
                                aiRoleName(it.cpRole) +
                                " di langkah ${it.cpStep}. " +
                                "Checkpoint tersimpan; " +
                                "Lanjutkan meneruskan " +
                                "peran itu saja."
                        } else {
                            "Dihentikan di langkah " +
                                "${it.cpStep}. Checkpoint " +
                                "tersimpan."
                        }
                    }
                }
            }
        } catch (e: Exception) {
            // Request gagal tanpa usage: dicatat tidak
            // dilaporkan sekali (total + peran aktif), token
            // tidak ditebak. Banner menyebut peran+provider;
            // Lanjutkan mengulang peran aktif saja karena
            // cpRole tidak diubah dari peran itu.
            recordModelUsage(activeRoleId, activeProvider,
                activeModel, null)
            val step = session.cpStep
            val prefix = if (activeRoleId.isEmpty()) ""
            else aiRoleName(activeRoleId) + " (" +
                roleProviderName(activeProvider) + " · " +
                activeModel + "): "
            val lanjut = if (activeRoleId.isEmpty()) {
                "mengulang request model terakhir saja."
            } else {
                "mengulang peran " +
                    aiRoleName(activeRoleId) + " saja; " +
                    "peran sebelumnya dan hasil tool " +
                    "tersimpan tidak diulang."
            }
            val text = if (isNetworkError(e)) {
                prefix + "Koneksi terputus di langkah " +
                    "$step. Hasil tool sebelumnya tersimpan " +
                    "dan tidak dijalankan ulang. Ketuk " +
                    "Lanjutkan untuk " + lanjut
            } else {
                prefix + "Request model gagal di langkah " +
                    "$step: ${e.message}. Hasil tool " +
                    "sebelumnya tersimpan. Ketuk Lanjutkan " +
                    "untuk " + lanjut
            }
            updateCheckpoint {
                it.cpStatus = "interrupted"
                it.cpPhase = "model"
                if (activeRoleId.isNotEmpty()) {
                    it.cpRole = activeRoleId
                }
                it.cpError = text
            }
            items.add(AIItem(kind = "error", text = text,
                roleLabel = activeLabel))
        } finally {
            thinking = false
            streamingText = ""
            streamingReasoning = ""
            streamingLabel = ""
            liveTool = null
            liveState = ""
            approval = null
            rerunConfirm = null
            persist()
        }
    }



    // Loop agen: checkpoint tiap langkah, backoff network hanya
    // request model (3x), tool pending diselesaikan dulu saat
    // resume. Berjalan di scope runtime + foreground service.
    fun launchAgentLoop() {
        if (AIChatRuntime.loopActiveState.value) return
        ensureNotificationPermission()
        AIChatService.start(context)
        AIChatRuntime.loopActiveState.value = true
        job = scope.launch {
            try {
                launchAgentLoopBody()
            } finally {
                AIChatRuntime.loopActiveState.value = false
                AIChatService.stop(context)
            }
        }
    }

    // Lanjutkan dari checkpoint: hanya request model terakhir /
    // tool belum selesai, history tidak dipotong.
    fun resumeAgent() {
        if (running || session.cpStatus.isEmpty()) return
        stickToBottomState.value = true
        newSinceBottomState.value = 0
        if (items.lastOrNull()?.kind == "error") {
            items.removeAt(items.size - 1)
        }
        persist()
        launchAgentLoop()
    }

    // Retry per kartu tool gagal/terputus: tool + argumen sama,
    // TANPA request model (nol token). Hasil menggantikan kartu
    // + entri history. Loop terputus menunggu tool ini -> lanjut
    // otomatis sesudah berhasil; chat selesai -> kartu saja +
    // banner Lanjutkan. Tap manual = konfirmasi mutasi.
    fun retryTool(itemId: String) {
        if (running || AIChatRuntime.loopActiveState.value) return
        val idx = items.indexOfFirst {
            it.id == itemId && it.kind == "tool" &&
                (it.state == "failed" || it.state == "cancelled")
        }
        if (idx < 0) return
        val old = items[idx]
        val args = try { JSONObject(old.argsJson) }
            catch (e: Exception) { JSONObject() }
        val detail = if (old.tool == "save_file" ||
            old.tool == "save_script"
        ) {
            toolDetail(old.tool, args)
        } else {
            old.script
        }
        val callId = old.callId.ifEmpty {
            UUID.randomUUID().toString()
        }
        val item = old.copy(callId = callId,
            retryCount = old.retryCount + 1)
        items[idx] = item
        persist()
        ensureNotificationPermission()
        AIChatService.start(context)
        AIChatRuntime.loopActiveState.value = true
        job = scope.launch {
            try {
                val wasWaitingTool =
                    session.cpStatus == "interrupted" &&
                        session.cpPhase == "tool"
                thinking = true
                val result = executeTool(
                    old.tool, detail, args, callId,
                    old.argsJson, bypassApproval = true,
                    existing = item,
                    // Retry di environment asal kartu, bukan
                    // target chat saat ini ("" = server).
                    environmentOverride =
                        if (old.tool == "run_script") {
                            old.environment
                        } else {
                            null
                        })
                val i = items.indexOfFirst { it.id == itemId }
                if (i >= 0) items[i] = result
                upsertToolHistory(callId,
                    result.output.ifEmpty { "(tidak ada output)" })
                updateCheckpoint {
                    it.cpPending.removeAll { pt ->
                        pt.callId == callId
                    }
                }
                thinking = false
                when {
                    result.state == "done" && wasWaitingTool &&
                        session.cpPending.isEmpty() ->
                        launchAgentLoopBody()
                    result.state == "done" -> updateCheckpoint {
                        it.cpStatus = "interrupted"
                        it.cpPhase = if (it.cpPending.isEmpty()) {
                            "model"
                        } else {
                            "tool"
                        }
                        it.cpError = "Hasil tool diperbarui " +
                            "(retry ${result.retryCount}). Ketuk " +
                            "Lanjutkan untuk mengirim hasil " +
                            "terbaru ke model."
                    }
                    else -> updateCheckpoint {
                        it.cpStatus = "interrupted"
                        it.cpPhase = "tool"
                        it.cpError = "Retry tool gagal lagi. " +
                            "Ketuk Retry di kartu untuk mencoba " +
                            "lagi tanpa token model, atau " +
                            "Lanjutkan untuk mengirim hasil " +
                            "gagal ini ke model."
                    }
                }
            } catch (e: CancellationException) {
                updateCheckpoint {
                    if (it.cpStatus.isNotEmpty()) {
                        it.cpStatus = "interrupted"
                    }
                }
            } finally {
                thinking = false
                liveTool = null
                liveState = ""
                AIChatRuntime.loopActiveState.value = false
                persist()
                AIChatService.stop(context)
            }
        }
    }

    // Buat ulang jawaban AI terakhir: buang item sesudah pesan
    // user terakhir dan potong history API sampai pesan user
    // itu, lalu jalankan loop lagi dari prompt yang sama.
    fun regenerate() {
        if (running || uploading) return
        stickToBottomState.value = true
        newSinceBottomState.value = 0
        val lastUser = items.indexOfLast { it.kind == "user" }
        if (lastUser < 0) return
        if (items.drop(lastUser).none { it.kind == "assistant" }) return
        while (items.size > lastUser + 1) {
            items.removeAt(items.size - 1)
        }
        val lastUserHistory = session.history.indexOfLast { raw ->
            try {
                JSONObject(raw).optString("role") == "user"
            } catch (e: Exception) { false }
        }
        if (lastUserHistory >= 0) {
            while (session.history.size > lastUserHistory + 1) {
                session.history.removeAt(session.history.size - 1)
            }
        }
        session.cpStatus = ""
        session.cpPending.clear()
        session.cpError = ""
        resetMultiCheckpoint(items[lastUser].text)
        persist()
        launchAgentLoop()
    }

    // Indeks entri user ke-ordinal (0-based) di history API;
    // urutannya sama dengan urutan item user di sesi.
    fun historyUserIndex(ordinal: Int): Int {
        var seen = 0
        for ((i, raw) in session.history.withIndex()) {
            val role = try {
                JSONObject(raw).optString("role")
            } catch (e: Exception) { "" }
            if (role == "user") {
                if (seen == ordinal) return i
                seen++
            }
        }
        return -1
    }

    // Potong sesi sampai item user di userIndex: item sesudahnya
    // (jawaban/reasoning/alat/error lama) dibuang, history API
    // dipotong sampai entri user itu. editedText mengganti teks
    // item + content history (bagian gambar lampiran dipertahankan).
    fun truncateToUser(userIndex: Int, editedText: String?) {
        stickToBottomState.value = true
        newSinceBottomState.value = 0
        session.cpStatus = ""
        session.cpPending.clear()
        session.cpError = ""
        if (editedText != null) {
            items[userIndex] = items[userIndex].copy(text = editedText)
        }
        val ordinal = items.take(userIndex + 1)
            .count { it.kind == "user" } - 1
        val item = items[userIndex]
        resetMultiCheckpoint(editedText ?: item.text)
        while (items.size > userIndex + 1) {
            items.removeAt(items.size - 1)
        }
        val h = historyUserIndex(ordinal)
        if (h >= 0) {
            if (editedText != null) {
                try {
                    val obj = JSONObject(session.history[h])
                    val content = obj.opt("content")
                    if (content is JSONArray) {
                        var replaced = false
                        for (i in 0 until content.length()) {
                            val part = content.optJSONObject(i)
                            if (part != null &&
                                part.optString("type") == "text") {
                                part.put("text", editedText)
                                replaced = true
                                break
                            }
                        }
                        if (!replaced) {
                            val parts = JSONArray()
                            parts.put(JSONObject()
                                .put("type", "text")
                                .put("text", editedText))
                            for (i in 0 until content.length()) {
                                parts.put(content.get(i))
                            }
                            obj.put("content", parts)
                        }
                    } else {
                        obj.put("content", editedText)
                    }
                    session.history[h] = obj.toString()
                } catch (e: Exception) {
                    // History rusak: bangun ulang entri prompt ini.
                    session.history[h] = JSONObject()
                        .put("role", "user")
                        .put("content", editedText).toString()
                }
            }
            while (session.history.size > h + 1) {
                session.history.removeAt(session.history.size - 1)
            }
        } else {
            // Sesi lama tanpa entri history user yang cocok.
            session.history.clear()
            if (item.images.isEmpty()) {
                session.history.add(JSONObject().put("role", "user")
                    .put("content", item.text).toString())
            } else {
                val parts = JSONArray()
                parts.put(JSONObject().put("type", "text")
                    .put("text", item.text))
                for (url in item.images) {
                    parts.put(JSONObject().put("type", "image_url")
                        .put("image_url",
                            JSONObject().put("url", url)))
                }
                session.history.add(JSONObject().put("role", "user")
                    .put("content", parts).toString())
            }
        }
        persist()
    }

    // Coba lagi dari pesan user ini: prompt sama dikirim ulang,
    // error/jawaban lama sesudahnya dibuang supaya tidak menumpuk.
    fun retryFromUser(id: String) {
        if (running || uploading) return
        val idx = items.indexOfFirst {
            it.id == id && it.kind == "user"
        }
        if (idx < 0) return
        truncateToUser(idx, null)
        launchAgentLoop()
    }

    // Tombol "Coba lagi" bubble error: prompt user terakhir
    // sebelum error itu yang dikirim ulang.
    fun retryError(id: String) {
        if (running || uploading) return
        // Ada checkpoint: Lanjutkan dari langkah terakhir,
        // prompt tidak dikirim ulang dari awal.
        if (session.cpStatus.isNotEmpty()) {
            resumeAgent()
            return
        }
        val e = items.indexOfFirst {
            it.id == id && it.kind == "error"
        }
        if (e < 0) return
        val u = items.take(e).indexOfLast { it.kind == "user" }
        if (u < 0) return
        truncateToUser(u, null)
        launchAgentLoop()
    }

    // Edit pesan user lalu kirim ulang: teks diganti, semua item
    // sesudahnya dibuang, loop jalan dari prompt hasil edit.
    // Lampiran gambar pesan lama tetap ikut.
    fun editAndResend(id: String, newText: String) {
        if (running || uploading) return
        val idx = items.indexOfFirst {
            it.id == id && it.kind == "user"
        }
        if (idx < 0) return
        val text = newText.trim()
        if (text.isEmpty() && items[idx].images.isEmpty()) return
        truncateToUser(idx,
            if (text.isEmpty()) items[idx].text else text)
        launchAgentLoop()
    }

    fun send(raw: String) {
        val trimmed = raw.trim()
        if ((trimmed.isEmpty() && attachments.isEmpty()) || running ||
            uploading) return
        val pending = attachments.toList()
        val text = trimmed.ifEmpty { "Lihat lampiran ini." }
        when (if (pending.isEmpty()) text.lowercase() else "") {
            "/new" -> {
                loadSession(newSession())
                return
            }
            "/plan" -> { planMode = !planMode; return }
            "/model" -> { dialog = "model"; return }
            "/skills" -> { dialog = "skills"; return }
            "/usage" -> { dialog = "usage"; return }
        }
        if (pending.isNotEmpty() && server == null &&
            localTarget.isEmpty()) {
            attachError = "Pilih server target dulu dari chip di bawah " +
                "composer, lampiran diupload ke AI workdir server itu."
            return
        }
        // Kirim pesan sendiri: kembali stick ke bawah.
        stickToBottomState.value = true
        newSinceBottomState.value = 0
        if (items.isEmpty()) session.title = text.take(48)
        if (localTarget != "none") {
            session.serverId = server?.id ?: ""
            session.serverName = server?.name ?: ""
        }
        session.localTarget = localTarget
        session.model = settings.model
        job = scope.launch {
            try {
                // Upload lampiran ke AI workdir server target dulu;
                // gagal = pesan tidak dikirim, lampiran tetap di composer.
                val uploaded = mutableListOf<Triple<String, String, String>>()
                if (pending.isNotEmpty() &&
                    (localTarget == "none" ||
                        (localTarget.isNotEmpty() &&
                            server == null))) {
                    // Target lokal tanpa profil server: foto
                    // tetap ke model sebagai gambar, file
                    // disimpan di folder internal app
                    // (terbaca Local Normal dari cwd-nya;
                    // Tertanam/F-Droid mungkin tidak bisa
                    // membaca path internal ini).
                    uploading = true
                    try {
                        val dir = File(
                            File(context.filesDir, "MJR Files"),
                            "ai-attachments")
                        val saved = withContext(Dispatchers.IO) {
                            dir.mkdirs()
                            pending.map { att ->
                                val name = aiWorkdirName(att.name)
                                val file = File(dir, name)
                                file.writeBytes(att.data)
                                val dataUrl =
                                    if (att.kind == "photo") {
                                        "data:${att.mime};base64," +
                                            Base64.encodeToString(
                                                att.data,
                                                Base64.NO_WRAP)
                                    } else ""
                                Triple(name, file.absolutePath,
                                    dataUrl)
                            }
                        }
                        uploaded.addAll(saved)
                    } catch (e: CancellationException) {
                        throw e
                    } catch (e: Exception) {
                        attachError = "Simpan lampiran lokal " +
                            "gagal: ${e.message}. Lampiran " +
                            "tetap di composer, coba lagi."
                        return@launch
                    } finally {
                        uploading = false
                    }
                    attachments.clear()
                } else if (pending.isNotEmpty()) {
                    uploading = true
                    try {
                        val remote = Remote(server!!, store)
                        remote.run("mkdir -p /home/hatch/workspace/ai-workdir")
                        for (att in pending) {
                            val name = aiWorkdirName(att.name)
                            val path = "/home/hatch/workspace/ai-workdir/$name"
                            remote.upload(att.data, path)
                            val dataUrl = if (att.kind == "photo") {
                                "data:${att.mime};base64," + Base64.encodeToString(
                                    att.data, Base64.NO_WRAP)
                            } else ""
                            uploaded.add(Triple(name, path, dataUrl))
                        }
                    } catch (e: CancellationException) {
                        throw e
                    } catch (e: Exception) {
                        attachError = "Upload lampiran ke AI workdir " +
                            "gagal: ${e.message}. Lampiran tetap di " +
                            "composer, coba lagi."
                        return@launch
                    } finally {
                        uploading = false
                    }
                    attachments.clear()
                }
                var display = text
                if (uploaded.isNotEmpty()) {
                    display += if (localTarget == "none") {
                        "\n\nLampiran tersimpan di folder " +
                            "internal app (chat Tanpa " +
                            "Target, tidak diupload ke " +
                            "server mana pun):"
                    } else if (localTarget.isNotEmpty() &&
                        server == null) {
                        "\n\nLampiran lokal (path internal " +
                            "app; Local Normal membacanya dari " +
                            "ai-attachments/, Tertanam/F-Droid " +
                            "mungkin tidak bisa):"
                    } else {
                        "\n\nLampiran di AI workdir:"
                    } + uploaded.joinToString("") {
                        "\n- ${it.second}"
                    }
                }
                val images = uploaded.map { it.third }.filter { it.isNotEmpty() }
                items.add(AIItem(kind = "user", text = display,
                    images = images))
                if (images.isEmpty()) {
                    session.history.add(JSONObject().put("role", "user")
                        .put("content", display).toString())
                } else {
                    val parts = JSONArray()
                    parts.put(JSONObject().put("type", "text")
                        .put("text", display))
                    for (url in images) {
                        parts.put(JSONObject().put("type", "image_url")
                            .put("image_url",
                                JSONObject().put("url", url)))
                    }
                    session.history.add(JSONObject().put("role", "user")
                        .put("content", parts).toString())
                }
                resetMultiCheckpoint(display)
                persist()
                launchAgentLoop()
            } catch (e: CancellationException) {
                // Upload dibatalkan user.
            } catch (e: Exception) {
                attachError = "Error: ${e.message}"
            } finally {
                uploading = false
            }
        }
    }

    AIChatRuntime.stopHook = { stopAgent() }
    val darkTheme = isSystemInDarkTheme()
    MaterialTheme(colorScheme = if (darkTheme) darkColorScheme(
        primary = Color(0xFF6FB1F0),
        surface = Color(0xFF141A22),
        background = Color(0xFF0B0F14),
        surfaceVariant = Color(0xFF1E2733),
        onSurface = Color(0xFFE8EDF3),
        onSurfaceVariant = Color(0xFF9AA7B5)
    ) else lightColorScheme(
        primary = Color(0xFF2E7CD6),
        surface = Color.White,
        background = Color(0xFFF4F8FE),
        surfaceVariant = Color(0xFFEDF2F8),
        onSurface = Color(0xFF14181D),
        onSurfaceVariant = Color(0xFF5B6672)
    )) {
    ModalNavigationDrawer(
        drawerState = drawerState,
        // Gestur tepi kiri membuka drawer; scrim bawaan
        // menutup saat diketuk.
        gesturesEnabled = true,
        drawerContent = {
            // Responsif ramping seperti mockup: 74% lebar
            // layar, maks 300dp (tablet tidak melebar).
            val drawerWidth = minOf(
                300,
                (LocalConfiguration.current.screenWidthDp *
                    0.74f).toInt()).dp
            ModalDrawerSheet(
                modifier = Modifier.width(drawerWidth),
                drawerShape = RoundedCornerShape(
                    topEnd = 20.dp, bottomEnd = 20.dp),
                drawerContainerColor = MaterialTheme
                    .colorScheme.surface.copy(alpha = 0.96f)
            ) {
                AIHistoryDrawer(
                    sessions = sessions,
                    currentId = session.id,
                    onPick = { picked ->
                        loadSession(picked)
                        closeHistoryDrawer()
                    },
                    onNewChat = {
                        loadSession(newSession())
                        closeHistoryDrawer()
                    },
                    onRename = { target, title ->
                        target.title = title
                        settings.saveSessions(sessions)
                    },
                    onTogglePin = { target ->
                        target.pinned = !target.pinned
                        settings.saveSessions(sessions)
                    },
                    onDelete = { target ->
                        val wasCurrent =
                            target.id == session.id
                        sessions.removeAll {
                            it.id == target.id
                        }
                        settings.saveSessions(sessions)
                        if (wasCurrent && !running) {
                            loadSession(
                                sessions.firstOrNull()
                                    ?: newSession())
                        }
                    },
                )
            }
        }
    ) {
    Column(Modifier.fillMaxSize().background(
        Brush.verticalGradient(
            if (darkTheme) listOf(Color(0xFF0B0F14), Color(0xFF101823))
            else listOf(Color.White, Color(0xFFEAF2FD))))) {
        val multiOnUi = remember(multiTick, session.id) {
            session.multiAgent
        }
        val multiSummary = remember(
            multiTick, session.id, modelName
        ) {
            if (!session.multiAgent) {
                "Satu model: " +
                    roleProviderName(settings.provider) +
                    " · " + modelName
            } else {
                val planner = effectiveRole("planner")
                val executor = effectiveRole("executor")
                val reviewer = effectiveRole("reviewer")
                val plannerText = if (session.maPlannerOn) {
                    roleProviderName(planner.first) + "/" +
                        planner.second
                } else "off"
                val reviewerText = if (session.maReviewerOn) {
                    roleProviderName(reviewer.first) + "/" +
                        reviewer.second
                } else "off"
                "P: " + plannerText + " · E: " +
                    roleProviderName(executor.first) + "/" +
                    executor.second + " · R: " + reviewerText
            }
        }
        // Header: kembali, sidebar/riwayat, model satu
        // baris + titik hijau target, tombol Multi Agent
        // lingkaran ikon-saja, chat baru, menu. Tanpa ikon
        // provider/petir oranye dan tanpa baris pill Multi
        // terpisah; ringkasan peran ada di menu + Chat
        // Settings.
        Row(
            Modifier.fillMaxWidth()
                .padding(horizontal = 10.dp, vertical = 6.dp)
                .background(MaterialTheme.colorScheme.surface.copy(alpha = 0.82f),
                    RoundedCornerShape(28.dp))
                .padding(horizontal = 6.dp, vertical = 4.dp),
            verticalAlignment = Alignment.CenterVertically
        ) {
            IconButton(onClick = onBack) {
                Icon(Icons.AutoMirrored.Outlined.ArrowBack, contentDescription = "Kembali")
            }
            IconButton(onClick = { openHistoryDrawer() }) {
                Icon(Icons.Outlined.Menu,
                    contentDescription = "Riwayat chat")
            }
            Column(
                Modifier.weight(1f).clickable { dialog = "model" }
            ) {
                Text(modelName, fontWeight = FontWeight.Bold,
                    maxLines = 1, overflow = TextOverflow.Ellipsis)
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Box(Modifier.size(7.dp).background(
                        if (localTarget == "none") {
                            MJRAccent.Gray
                        } else {
                            Color(0xFF43A047)
                        },
                        CircleShape))
                    Spacer(Modifier.width(5.dp))
                    Text(targetName(),
                        style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis)
                }
            }
            // Multi Agent: lingkaran ikon Groups saja.
            // Ungu = aktif, abu = nonaktif. Ketuk =
            // on/off (berlaku loop berikutnya), tahan =
            // Chat Settings (konfigurasi peran).
            Box(
                Modifier.size(40.dp)
                    .background(
                        if (multiOnUi) {
                            MJRAccent.Purple
                        } else {
                            MaterialTheme.colorScheme
                                .surfaceVariant
                        },
                        CircleShape)
                    .combinedClickable(
                        onClick = { setMultiAgent(!multiOnUi) },
                        onLongClick = {
                            dialog = "chatSettings"
                        }),
                contentAlignment = Alignment.Center
            ) {
                Icon(
                    Icons.Outlined.Groups,
                    contentDescription = if (multiOnUi) {
                        "Multi Agent aktif. Ketuk untuk " +
                            "mematikan, tahan untuk " +
                            "pengaturan peran"
                    } else {
                        "Multi Agent nonaktif. Ketuk untuk " +
                            "mengaktifkan, tahan untuk " +
                            "pengaturan peran"
                    },
                    tint = if (multiOnUi) Color.White
                        else MJRAccent.Gray,
                    modifier = Modifier.size(21.dp))
            }
            IconButton(onClick = {
                loadSession(newSession())
            }) {
                Icon(
                    Icons.Outlined.ChatBubbleOutline,
                    contentDescription = "New Chat"
                )
            }
            Box {
                var menuOpen by remember { mutableStateOf(false) }
                IconButton(onClick = { menuOpen = true }) {
                    Icon(Icons.Outlined.MoreVert, contentDescription = "Menu")
                }
                DropdownMenu(expanded = menuOpen,
                    onDismissRequest = { menuOpen = false }) {
                    DropdownMenuItem(
leadingIcon = { MJRPlainIcon(Icons.Outlined.ChatBubbleOutline, MJRAccent.Purple) },text = { Text("New Chat") }, onClick = {
                        menuOpen = false
                        loadSession(newSession())
                    })
                    DropdownMenuItem(
leadingIcon = { MJRPlainIcon(Icons.Outlined.Menu, MJRAccent.Blue) },text = { Text("Riwayat Chat") },
                        onClick = {
                            menuOpen = false
                            openHistoryDrawer()
                        })
                    DropdownMenuItem(
leadingIcon = { MJRPlainIcon(Icons.AutoMirrored.Outlined.Send, MJRAccent.Teal) },text = { Text("Sent Messages") },
                        onClick = { menuOpen = false; dialog = "sent" })
                    HorizontalDivider()
                    DropdownMenuItem(
leadingIcon = { MJRPlainIcon(Icons.Outlined.Groups, if (multiOnUi) MJRAccent.Purple else MJRAccent.Gray) },
                        text = {
                            Column {
                                Text("Multi Agent: " +
                                    if (multiOnUi) "Aktif"
                                    else "Nonaktif")
                                Text(multiSummary,
                                    style = MaterialTheme.typography.bodySmall)
                            }
                        },
                        onClick = {
                            menuOpen = false
                            setMultiAgent(!multiOnUi)
                        })
                    DropdownMenuItem(
leadingIcon = { MJRPlainIcon(Icons.Outlined.Settings, MJRAccent.Gray) },text = { Text("Model Settings") },
                        onClick = { menuOpen = false; dialog = "modelSettings" })
                    DropdownMenuItem(
leadingIcon = { MJRPlainIcon(Icons.Outlined.Settings, MJRAccent.Gray) },text = { Text("Chat Settings") },
                        onClick = { menuOpen = false; dialog = "chatSettings" })
                    DropdownMenuItem(
leadingIcon = { MJRPlainIcon(Icons.Outlined.AutoAwesome, MJRAccent.Purple) },text = { Text("Skills") },
                        onClick = { menuOpen = false; dialog = "skills" })
                    HorizontalDivider()
                    DropdownMenuItem(
leadingIcon = { MJRPlainIcon(Icons.Outlined.BarChart, MJRAccent.Purple) },
                        text = { Text("Token Usage chat ini: " +
                            aiUsageChipText(usage)) },
                        onClick = { menuOpen = false; dialog = "usage" })
                }
            }
        }
        Spacer(Modifier.height(4.dp))
        Box(Modifier.weight(1f).fillMaxWidth()) {
        LazyColumn(
            state = listState,
            modifier = Modifier.fillMaxSize()
                .dismissKeyboardOnTap(),
            contentPadding = PaddingValues(14.dp),
            verticalArrangement = Arrangement.spacedBy(10.dp)
        ) {
            if (items.isEmpty() && !running) {
                item {
                    MJREmptyState(
                        "Mulai chat",
                        Icons.Outlined.AutoAwesome,
                        MJRAccent.Purple,
                        if (localTarget == "none") {
                            "Chat saja tanpa target — AI " +
                                "bisa chat, browsing " +
                                "(browser_*), cari web, " +
                                "dan simpan file/script. " +
                                "Tanpa run_script/panel."
                        } else {
                            "Tanya apa saja tentang " +
                                targetName() + " — AI bisa " +
                                (if (localTarget.isEmpty()) {
                                    "menjalankan perintah lewat " +
                                        "SFTP/Backend dengan " +
                                        "persetujuanmu."
                                } else if (isAgentTarget(
                                        localTarget)) {
                                    "menjalankan perintah di " +
                                        "komputer itu lewat agent " +
                                        "dengan persetujuanmu."
                                } else {
                                    "menjalankan perintah lokal di " +
                                        "HP ini dengan persetujuanmu."
                                })
                        }
                    )
                }
            }
            items(items.size, key = { items[it].id }) { idx ->
                val lastAssistant = items.indexOfLast {
                    it.kind == "assistant"
                }
                val lastUser = items.indexOfLast {
                    it.kind == "user"
                }
                val item = items[idx]
                // Retry bubble error + edit prompt sebelumnya;
                // edit bubble user dirinya sendiri.
                val retry: (() -> Unit)? = if (item.kind == "error") {
                    { retryError(item.id) }
                } else null
                val edit: (() -> Unit)? = when (item.kind) {
                    "user" -> {
                        {
                            editText = item.text
                            editTarget = item.id to item.text
                        }
                    }
                    "error" -> {
                        val u = items.take(idx)
                            .indexOfLast { it.kind == "user" }
                        if (u >= 0) {
                            val target = items[u]
                            {
                                editText = target.text
                                editTarget = target.id to target.text
                            }
                        } else null
                    }
                    else -> null
                }
                AIItemRow(item,
                    initiallyExpanded = idx == items.size - 1,
                    onFeedback = { value ->
                        updateItemFeedback(item.id, value)
                    },
                    onReaction = { value ->
                        updateItemReaction(item.id, value)
                    },
                    onRegenerate = if (idx == lastAssistant &&
                        !running) {
                        { regenerate() }
                    } else null,
                    onRetry = retry,
                    retryLabel = if (session.cpStatus
                        .isNotEmpty()
                    ) "Lanjutkan" else "Coba lagi",
                    onToolRetry = if (item.kind == "tool" &&
                        !running
                    ) {
                        { retryTool(item.id) }
                    } else null,
                    store = store,
                    onEdit = edit,
                    showEditIcon = item.kind == "user" &&
                        idx == lastUser && !running,
                    actionsEnabled = !running && !uploading)
            }
            if (streamingLabel.isNotEmpty() &&
                (streamingText.isNotEmpty() ||
                    streamingReasoning.isNotEmpty())
            ) {
                item(key = "streaming-label") {
                    AIRoleLabelChip(streamingLabel)
                }
            }
            if (streamingReasoning.isNotEmpty()) {
                item(key = "streaming-reasoning") {
                    AIReasoningView(streamingReasoning, 0.0, live = true)
                }
            }
            if (streamingText.isNotEmpty()) {
                item(key = "streaming") { AIMarkdownView(streamingText) }
            }
            liveTool?.let { live ->
                item(key = "live") { AIToolCard(live, liveState, null, store) }
            }
            if (thinking && streamingText.isEmpty() &&
                streamingReasoning.isEmpty()) {
                item(key = "thinking") {
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        MJRPlainIcon(
                            Icons.Outlined.AutoAwesome,
                            MJRAccent.Purple,
                            size = 16
                        )
                        Spacer(Modifier.width(6.dp))
                        repeat(3) {
                            Box(Modifier.size(7.dp)
                                .background(
                                    MaterialTheme.colorScheme.onSurface
                                        .copy(alpha = 0.55f),
                                    CircleShape
                                ))
                            Spacer(Modifier.width(4.dp))
                        }
                        Text(
                            if (streamingLabel.isNotEmpty()) {
                                streamingLabel + " berpikir..."
                            } else "Thinking...",
                            color = MaterialTheme.colorScheme.onSurfaceVariant)
                    }
                }
            }
            item(key = "bottom") { Spacer(Modifier.height(1.dp)) }
        }
        // Tombol melayang lompat ke pesan terbawah: hanya
        // saat scroll tidak di bawah (jarak berarti), di
        // atas composer jadi tidak menutup chip Hemat
        // Token / tombol kirim. Badge = pesan baru sejak
        // user meninggalkan bawah; klik lompat + reset.
        if (showJumpButton) {
            Box(
                Modifier.align(Alignment.BottomEnd)
                    .padding(end = 14.dp, bottom = 12.dp)
            ) {
                Surface(
                    shape = CircleShape,
                    color = MaterialTheme.colorScheme.surface,
                    shadowElevation = 6.dp,
                    border = androidx.compose.foundation
                        .BorderStroke(
                            1.dp,
                            MaterialTheme.colorScheme.onSurface
                                .copy(alpha = 0.14f)),
                    modifier = Modifier.size(44.dp)
                        .clickable {
                            scope.launch { scrollToBottom() }
                        }
                ) {
                    Box(contentAlignment = Alignment.Center) {
                        Icon(
                            Icons.Outlined.KeyboardArrowDown,
                            contentDescription =
                                "Ke pesan terbawah",
                            tint = MaterialTheme.colorScheme
                                .onSurface,
                            modifier = Modifier.size(24.dp))
                    }
                }
                if (newSinceBottomState.value > 0) {
                    Surface(
                        shape = CircleShape,
                        color = MaterialTheme.colorScheme.primary,
                        modifier = Modifier
                            .align(Alignment.TopEnd)
                    ) {
                        Text(
                            if (newSinceBottomState.value > 99) {
                                "99+"
                            } else {
                                newSinceBottomState.value
                                    .toString()
                            },
                            color = MaterialTheme.colorScheme
                                .onPrimary,
                            style = MaterialTheme.typography
                                .labelSmall,
                            fontWeight = FontWeight.Bold,
                            modifier = Modifier.padding(
                                horizontal = 5.dp, vertical = 1.dp))
                    }
                }
            }
        }
        }
        // Perkiraan request berikutnya (perkiraan lokal,
        // bukan angka server) + banner chat panjang.
        val nextChars = remember(
            session.id, session.history.size, items.size,
            settingsVersion
        ) {
            aiNextRequestChars(
                session.history, settings,
                systemPrompt().length)
        }
        if (nextChars > 60000 &&
            longBannerDismissedFor != session.id && !running
        ) {
            Row(
                Modifier.fillMaxWidth()
                    .background(Color(0xFFFF9800).copy(alpha = 0.12f))
                    .padding(horizontal = 14.dp, vertical = 8.dp),
                verticalAlignment = Alignment.CenterVertically
            ) {
                Icon(Icons.Outlined.BarChart,
                    contentDescription = null,
                    tint = Color(0xFFFB8C00),
                    modifier = Modifier.size(18.dp))
                Spacer(Modifier.width(8.dp))
                Text(
                    "Chat sudah panjang: request berikut ±" +
                        aiGroupedNumber(nextChars) +
                        " karakter. Pertimbangkan chat baru " +
                        "biar hemat token.",
                    style = MaterialTheme.typography.bodySmall,
                    modifier = Modifier.weight(1f))
                Spacer(Modifier.width(8.dp))
                Button(onClick = {
                    loadSession(newSession())
                }) { Text("Chat Baru") }
                IconButton(onClick = {
                    longBannerDismissedFor = session.id
                }) {
                    Icon(Icons.Outlined.Close,
                        contentDescription =
                            "Tutup pengingat chat panjang",
                        modifier = Modifier.size(16.dp))
                }
            }
        }
        // Banner checkpoint: berjalan di background (foreground
        // service) atau terputus + Lanjutkan dari langkah
        // terakhir, hasil tool tersimpan.
        if (running) {
            Row(
                Modifier.fillMaxWidth()
                    .padding(horizontal = 14.dp, vertical = 7.dp),
                verticalAlignment = Alignment.CenterVertically
            ) {
                CircularProgressIndicator(
                    modifier = Modifier.size(14.dp),
                    strokeWidth = 2.dp)
                Spacer(Modifier.width(8.dp))
                Text(
                    "Berjalan di background — aman pindah " +
                        "layar/tab, notifikasi tampil selama " +
                        "generasi. Checkpoint tersimpan tiap " +
                        "langkah.",
                    style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme
                        .onSurfaceVariant)
            }
        } else if (session.cpStatus == "interrupted") {
            Row(
                Modifier.fillMaxWidth()
                    .background(Color(0xFFFF9800).copy(alpha = 0.12f))
                    .padding(horizontal = 14.dp, vertical = 8.dp),
                verticalAlignment = Alignment.CenterVertically
            ) {
                Icon(Icons.Outlined.PauseCircle,
                    contentDescription = null,
                    tint = Color(0xFFFB8C00),
                    modifier = Modifier.size(18.dp))
                Spacer(Modifier.width(8.dp))
                Text(
                    session.cpError.ifEmpty {
                        "Terputus di langkah ${session.cpStep}. " +
                            "Hasil tool tersimpan."
                    },
                    style = MaterialTheme.typography.bodySmall,
                    modifier = Modifier.weight(1f))
                Spacer(Modifier.width(8.dp))
                Button(onClick = { resumeAgent() }) {
                    Text("Lanjutkan")
                }
            }
        }
        // Composer
        Surface(
            shape = RoundedCornerShape(26.dp),
            color = MaterialTheme.colorScheme.surface.copy(alpha = 0.94f),
            shadowElevation = 8.dp,
            modifier = Modifier.padding(horizontal = 10.dp, vertical = 8.dp)
        ) {
            Column(Modifier.padding(12.dp)) {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Text(
                        "Request berikut ±" +
                            aiGroupedNumber(nextChars) +
                            " karakter · ±" +
                            aiGroupedNumber((nextChars + 3) / 4) +
                            " token (perkiraan lokal, bukan " +
                            "angka server)",
                        style = MaterialTheme.typography.labelSmall,
                        color = MaterialTheme.colorScheme
                            .onSurfaceVariant,
                        maxLines = 1,
                        modifier = Modifier.weight(1f))
                    TextButton(onClick = {
                        dialog = "chatSettings"
                    }) { Text("Hemat Token") }
                }
                if (attachments.isNotEmpty() || uploading) {
                    Row(
                        Modifier.horizontalScroll(rememberScrollState()),
                        horizontalArrangement = Arrangement.spacedBy(8.dp),
                        verticalAlignment = Alignment.CenterVertically
                    ) {
                        for (att in attachments) {
                            Surface(
                                shape = RoundedCornerShape(50),
                                color = MaterialTheme.colorScheme.onSurface
                                    .copy(alpha = 0.06f)
                            ) {
                                Row(
                                    Modifier.padding(horizontal = 10.dp,
                                        vertical = 6.dp),
                                    verticalAlignment =
                                        Alignment.CenterVertically
                                ) {
                                    MJRPlainIcon(
                                        when (att.kind) {
                                            "photo" -> Icons.Outlined.Image
                                            "video" -> Icons.Outlined.Videocam
                                            else -> Icons.Outlined.AttachFile
                                        },
                                        when (att.kind) {
                                            "photo" -> MJRAccent.Green
                                            "video" -> MJRAccent.Purple
                                            else -> MJRAccent.Blue
                                        },
                                        size = 16
                                    )
                                    Spacer(Modifier.width(6.dp))
                                    Column {
                                        Text(att.name, maxLines = 1,
                                            style = MaterialTheme
                                                .typography.labelMedium,
                                            fontWeight = FontWeight.Bold)
                                        Text(aiSizeText(att.data.size),
                                            style = MaterialTheme
                                                .typography.labelSmall,
                                            color = MaterialTheme.colorScheme
                                                .onSurfaceVariant)
                                    }
                                    IconButton(
                                        onClick = { attachments.remove(att) },
                                        modifier = Modifier.size(24.dp)
                                    ) {
                                        Icon(Icons.Outlined.Close,
                                            contentDescription = "Hapus lampiran",
                                            modifier = Modifier.size(16.dp))
                                    }
                                }
                            }
                        }
                        if (uploading) {
                            MJRPlainIcon(
                                Icons.Outlined.Upload,
                                MJRAccent.Blue,
                                size = 15
                            )
                            Spacer(Modifier.width(5.dp))
                            Text("Mengupload ke AI workdir…",
                                style = MaterialTheme.typography.bodySmall,
                                color = MaterialTheme.colorScheme
                                    .onSurfaceVariant)
                        }
                    }
                    Spacer(Modifier.height(8.dp))
                }
                OutlinedTextField(
                    value = input, onValueChange = { input = it },
                    placeholder = {
                        Text("Ask about ${targetName()}...")
                    },
                    leadingIcon = {
                        MJRPlainIcon(
                            Icons.Outlined.AutoAwesome,
                            MJRAccent.Purple
                        )
                    },
                    modifier = Modifier.fillMaxWidth(),
                    maxLines = 5
                )
                Spacer(Modifier.height(8.dp))
                // + fixed kiri, kirim/stop fixed kanan; hanya
                // chip tengah yang scroll horizontal.
                Row(
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(8.dp)
                ) {
                    IconButton(onClick = { dialog = "attach" }) {
                        Icon(Icons.Outlined.Add,
                            contentDescription = "Lampiran")
                    }
                    Row(
                        Modifier.weight(1f)
                            .graphicsLayer {
                                compositingStrategy =
                                    CompositingStrategy.Offscreen
                            }
                            .drawWithContent {
                                drawContent()
                                drawRect(
                                    brush = Brush.horizontalGradient(
                                        colorStops = arrayOf(
                                            0f to Color.Transparent,
                                            0.04f to Color.Black,
                                            0.96f to Color.Black,
                                            1f to Color.Transparent)),
                                    blendMode = BlendMode.DstIn)
                            }
                            .horizontalScroll(rememberScrollState())
                            .padding(horizontal = 2.dp),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(8.dp)
                    ) {
                    Box {
                        var slashOpen by remember { mutableStateOf(false) }
                        AIChip("/") { slashOpen = true }
                        DropdownMenu(expanded = slashOpen,
                            onDismissRequest = { slashOpen = false }) {
                            DropdownMenuItem(
leadingIcon = { MJRPlainIcon(Icons.Outlined.ChatBubbleOutline, MJRAccent.Purple) },text = { Text("/new — chat baru") },
                                onClick = { slashOpen = false; send("/new") })
                            DropdownMenuItem(
leadingIcon = { MJRPlainIcon(Icons.Outlined.FormatListBulleted, MJRAccent.Indigo) },
                                text = { Text("/plan — mode rencana") },
                                onClick = { slashOpen = false; send("/plan") })
                            DropdownMenuItem(
leadingIcon = { MJRPlainIcon(Icons.Outlined.Memory, MJRAccent.Purple) },
                                text = { Text("/model — pilih model") },
                                onClick = { slashOpen = false; dialog = "model" })
                            DropdownMenuItem(
leadingIcon = { MJRPlainIcon(Icons.Outlined.AutoAwesome, MJRAccent.Purple) },
                                text = { Text("/skills — kelola skills") },
                                onClick = { slashOpen = false; dialog = "skills" })
                            DropdownMenuItem(
leadingIcon = { MJRPlainIcon(Icons.Outlined.BarChart, MJRAccent.Purple) },
                                text = { Text("/usage — token usage") },
                                onClick = { slashOpen = false; dialog = "usage" })
                        }
                    }
                    IconButton(
                        onClick = { showBrowser = true },
                        modifier = Modifier.size(40.dp)
                    ) {
                        Icon(
                            Icons.Outlined.Explore,
                            contentDescription = "Browser",
                            tint = MJRAccent.Teal,
                            modifier = Modifier.size(23.dp))
                    }
                    AIChip("Plan", active = planMode,
                        icon = Icons.Outlined.FormatListBulleted,
                        accent = MJRAccent.Indigo) {
                        planMode = !planMode
                    }
                    AIChip(
                        if (activeSkills().isEmpty()) "Skills"
                        else "Skills ${activeSkills().size}: " +
                            activeSkills().joinToString(", ") { it.name },
                        active = activeSkills().isNotEmpty(),
                        icon = Icons.Outlined.AutoAwesome,
                        accent = MJRAccent.Purple) {
                        dialog = "skills"
                    }
                    Box {
                        var serverOpen by remember { mutableStateOf(false) }
                        Surface(
                            shape = RoundedCornerShape(50),
                            color = MaterialTheme.colorScheme
                                .surfaceVariant,
                            modifier = Modifier.clickable {
                                serverOpen = true
                                scope.launch {
                                    AgentDesktopStore
                                        .refreshDevices()
                                }
                            }
                        ) {
                            Row(
                                Modifier.padding(horizontal = 12.dp,
                                    vertical = 8.dp),
                                verticalAlignment = Alignment.CenterVertically,
                                horizontalArrangement =
                                    Arrangement.spacedBy(5.dp)
                            ) {
                                MJRPlainIcon(
                                    when {
                                        localTarget == "none" ->
                                            Icons.Outlined
                                                .ChatBubbleOutline
                                        localTarget.isEmpty() ->
                                            Icons.Outlined.Dns
                                        isAgentTarget(localTarget) ->
                                            Icons.Outlined.Computer
                                        else ->
                                            Icons.Outlined
                                                .Terminal
                                    },
                                    MJRAccent.Teal,
                                    size = 16
                                )
                                Text(targetName(),
                                    fontWeight = FontWeight.Bold,
                                    maxLines = 1)
                                Icon(Icons.Outlined.KeyboardArrowDown,
                                    contentDescription = null,
                                    modifier = Modifier.size(16.dp))
                            }
                        }
                        DropdownMenu(expanded = serverOpen,
                            onDismissRequest = { serverOpen = false }) {
                            DropdownMenuItem(
                                text = {
                                    Text("Tanpa Target " +
                                        "(Chat Saja)")
                                },
                                leadingIcon = {
                                    if (localTarget == "none") {
                                        Icon(Icons.Outlined.Check,
                                            contentDescription = null)
                                    } else {
                                        MJRPlainIcon(
                                            Icons.Outlined
                                                .ChatBubbleOutline,
                                            MJRAccent.Gray)
                                    }
                                },
                                onClick = {
                                    setLocalTarget("none")
                                    serverOpen = false
                                })
                            HorizontalDivider()
                            // Target lokal di HP ini.
                            for ((code, label) in listOf(
                                "normal" to "Local Normal",
                                "embedded" to "Termux Tertanam",
                                "fdroid" to "Termux F-Droid"
                            )) {
                                DropdownMenuItem(
                                    text = { Text(label) },
                                    leadingIcon = {
                                        if (localTarget == code) {
                                            Icon(Icons.Outlined.Check,
                                                contentDescription = null)
                                        } else {
                                            MJRPlainIcon(
                                                Icons.Outlined.Terminal,
                                                MJRAccent.Teal)
                                        }
                                    },
                                    onClick = {
                                        setLocalTarget(code)
                                        serverOpen = false
                                    })
                            }
                            HorizontalDivider()
                            // Device MJR Agent Desktop
                            // (Mac/Windows via relay/langsung).
                            if (!AgentDesktopStore.configured &&
                                AgentDesktopStore.devices.isEmpty()) {
                                DropdownMenuItem(
                                    text = {
                                        Text("Agent Desktop belum " +
                                            "diatur — Settings > " +
                                            "MJR Agent Desktop")
                                    },
                                    leadingIcon = {
                                        MJRPlainIcon(
                                            Icons.Outlined.Computer,
                                            MJRAccent.Gray)
                                    },
                                    onClick = {
                                        serverOpen = false
                                    })
                            } else if (
                                AgentDesktopStore.devices
                                    .isEmpty()
                            ) {
                                DropdownMenuItem(
                                    text = {
                                        Text(
                                            if (AgentDesktopStore
                                                    .devicesLoading
                                            ) {
                                                "Memuat device agent…"
                                            } else {
                                                "Belum ada device " +
                                                    "agent (relay/langsung)"
                                            })
                                    },
                                    leadingIcon = {
                                        MJRPlainIcon(
                                            Icons.Outlined.Computer,
                                            MJRAccent.Gray)
                                    },
                                    onClick = {
                                        scope.launch {
                                            AgentDesktopStore
                                                .refreshDevices()
                                        }
                                    })
                            }
                            for (device in
                                AgentDesktopStore.devices
                            ) {
                                DropdownMenuItem(
                                    text = {
                                        Text(
                                            "${device.displayName} " +
                                                "· Agent" +
                                                if (!device.online) {
                                                    " (offline)"
                                                } else if (
                                                    device.path
                                                        .isNotBlank()
                                                ) {
                                                    " · " +
                                                        agentPathLabel(
                                                            device.path)
                                                } else {
                                                    ""
                                                })
                                    },
                                    leadingIcon = {
                                        if (localTarget ==
                                            agentTargetCode(
                                                device.id)
                                        ) {
                                            Icon(
                                                Icons.Outlined.Check,
                                                contentDescription =
                                                    null)
                                        } else {
                                            MJRPlainIcon(
                                                Icons.Outlined
                                                    .Computer,
                                                if (device.online) {
                                                    MJRAccent.Teal
                                                } else {
                                                    MJRAccent.Gray
                                                })
                                        }
                                    },
                                    onClick = {
                                        setAgentTarget(device)
                                        serverOpen = false
                                    })
                            }
                            HorizontalDivider()
                            if (store.profiles.isEmpty()) {
                                DropdownMenuItem(
leadingIcon = { MJRPlainIcon(Icons.Outlined.Dns, MJRAccent.Teal) },
                                    text = { Text("Belum ada profil server") },
                                    onClick = { serverOpen = false })
                            }
                            for (profile in store.profiles) {
                                DropdownMenuItem(
                                    text = { Text(profile.name) },
                                    leadingIcon = {
                                        if (localTarget.isEmpty() &&
                                            profile.id == server?.id) {
                                            Icon(Icons.Outlined.Check,
                                                contentDescription = null)
                                        } else {
                                            MJRPlainIcon(
                                                mjrProfileIconSpec(
                                                    profile.type
                                                ).first,
                                                mjrProfileIconSpec(
                                                    profile.type
                                                ).second
                                            )
                                        }
                                    },
                                    onClick = {
                                        // Pilih server: kembali
                                        // ke server, lokal lepas.
                                        setServerTarget(profile)
                                        serverOpen = false
                                    })
                            }
                        }
                    }
                    if (isAgentTarget(localTarget)) {
                        // Shell run_script chat ini
                        // (persisten per chat).
                        Box {
                            var shellOpen by remember {
                                mutableStateOf(false)
                            }
                            val agentDevice =
                                AgentDesktopStore.deviceById(
                                    agentDeviceIdOf(localTarget))
                            val shellOptions =
                                agentDevice?.shells
                                    ?.takeIf { it.isNotEmpty() }
                                    ?: listOf(AgentShell(
                                        session.agentShell
                                            .ifBlank { "default" },
                                        session.agentShell
                                            .ifBlank { "default" }))
                            Surface(
                                shape = RoundedCornerShape(50),
                                color = MaterialTheme.colorScheme
                                    .surfaceVariant,
                                modifier = Modifier.clickable {
                                    shellOpen = true
                                    scope.launch {
                                        AgentDesktopStore
                                            .refreshDevices()
                                    }
                                }
                            ) {
                                Row(
                                    Modifier.padding(
                                        horizontal = 12.dp,
                                        vertical = 8.dp),
                                    verticalAlignment =
                                        Alignment.CenterVertically,
                                    horizontalArrangement =
                                        Arrangement.spacedBy(5.dp)
                                ) {
                                    MJRPlainIcon(
                                        Icons.Outlined.Terminal,
                                        MJRAccent.Teal, size = 16)
                                    Text(
                                        shellOptions.firstOrNull {
                                            it.id ==
                                                session.agentShell
                                        }?.label
                                            ?: session.agentShell
                                                .ifBlank { "Shell" },
                                        maxLines = 1)
                                    Icon(
                                        Icons.Outlined
                                            .KeyboardArrowDown,
                                        contentDescription = null,
                                        modifier =
                                            Modifier.size(16.dp))
                                }
                            }
                            DropdownMenu(
                                expanded = shellOpen,
                                onDismissRequest = {
                                    shellOpen = false
                                }
                            ) {
                                for (shell in shellOptions) {
                                    DropdownMenuItem(
                                        text = { Text(shell.label) },
                                        leadingIcon = {
                                            if (shell.id ==
                                                session.agentShell
                                            ) {
                                                Icon(
                                                    Icons.Outlined
                                                        .Check,
                                                    contentDescription =
                                                        null)
                                            } else {
                                                MJRPlainIcon(
                                                    Icons.Outlined
                                                        .Terminal,
                                                    MJRAccent.Teal)
                                            }
                                        },
                                        onClick = {
                                            setAgentShell(shell.id)
                                            shellOpen = false
                                        })
                                }
                            }
                        }
                    }
                    AIChip(
                        aiUsageChipText(usage),
                        icon = Icons.Outlined.BarChart,
                        accent = MJRAccent.Purple) { dialog = "usage" }
                    }
                    if (running) {
                        IconButton(onClick = { stopAgent() }) {
                            Icon(
                                Icons.Filled.Stop,
                                contentDescription = "Stop",
                                tint = MaterialTheme.colorScheme.onSurface
                            )
                        }
                    } else {
                        val canSend = !uploading &&
                            (input.isNotBlank() || attachments.isNotEmpty())
                        IconButton(
                            onClick = { val t = input; input = ""; send(t) },
                            enabled = canSend,
                            modifier = Modifier.border(
                                1.dp,
                                MaterialTheme.colorScheme.onSurface.copy(
                                    alpha = if (canSend) 0.45f else 0.15f
                                ),
                                CircleShape
                            )
                        ) {
                            Box(contentAlignment = Alignment.BottomEnd) {
                                Icon(
                                    Icons.AutoMirrored.Outlined.Send,
                                    contentDescription = "Kirim",
                                    tint = if (canSend) {
                                        MaterialTheme.colorScheme.onSurface
                                    } else {
                                        MaterialTheme.colorScheme
                                            .onSurfaceVariant
                                    }
                                )
                                if (canSend) {
                                    Box(
                                        Modifier.size(6.dp)
                                            .background(
                                                MJRAccent.Purple,
                                                CircleShape
                                            )
                                    )
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    if (showBrowser) {
        Dialog(
            onDismissRequest = { showBrowser = false },
            properties = DialogProperties(
                usePlatformDefaultWidth = false)
        ) {
            Surface(Modifier.fillMaxSize()) {
                BrowserSheet(
                    onDone = { showBrowser = false },
                    store = store)
            }
        }
    }

    approval?.let { request ->
        val toolName = request.toolName
        val script = request.detail
        val deferred = request.deferred
        AlertDialog(
            onDismissRequest = { deferred.complete(false) },
            title = {
                Row(
                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    MJRPlainIcon(
                        mjrToolIconSpec(toolName).first,
                        mjrToolIconSpec(toolName).second
                    )
                    Text(when (toolName) {
                "web_search" -> "Search the web?"
                "web_fetch" -> "Fetch this URL?"
                "browser_action" -> "Browser action?"
                "browser_open" -> "Buka di Browser?"
                "browser_list_tabs" -> "Lihat tab Browser?"
                "browser_close_tab" -> "Tutup tab Browser?"
                "browser_click" -> "Klik di Browser?"
                "browser_type" -> "Ketik di Browser?"
                "browser_scroll" -> "Scroll Browser?"
                "browser_extract" -> "Baca halaman Browser?"
                "browser_screenshot" -> "Screenshot Browser?"
                "browser_har_start" -> "Mulai rekam HAR?"
                "browser_har_stop" -> "Stop rekam HAR?"
                "browser_har_export" -> "Export file HAR?"
                "browser_make_python_script" ->
                    "Buat script Python/PHP dari HAR?"
                "browser_make_php_script" ->
                    "Buat script PHP dari HAR?"
                "cpanel_action" -> "cPanel action?"
                "directadmin_action" -> "DirectAdmin action?"
                "plesk_action" -> "Plesk action?"
                "cloudflare_action" -> "Cloudflare action?"
                "save_file" -> "Simpan file ke Files?"
                "save_script" -> "Simpan ke menu Script?"
                else -> "Run this command?"
                    })
                }
            },
            text = {
                Column {
                    Row(
                        horizontalArrangement = Arrangement.spacedBy(6.dp),
                        verticalAlignment = Alignment.CenterVertically
                    ) {
                        MJRPlainIcon(
                            when {
                                toolName.startsWith("web_") ||
                                    toolName == "browser_action" ||
                                    toolName.startsWith("browser_") ->
                                    Icons.Outlined.Language
                                toolName == "run_script" &&
                                    request.environmentLabel in
                                    listOf(
                                        "Local Normal",
                                        "Termux Tertanam",
                                        "Termux F-Droid") ->
                                    Icons.Outlined.Terminal
                                else -> Icons.Outlined.Dns
                            },
                            MJRAccent.Teal,
                            size = 15
                        )
                        // Nama target/environment persis
                        // tempat tool ini akan jalan.
                        Text(request.environmentLabel,
                            fontWeight = FontWeight.Bold)
                    }
                    Spacer(Modifier.height(8.dp))
                    Text(script, fontFamily = FontFamily.Monospace,
                        style = MaterialTheme.typography.bodySmall)
                    if (toolName.startsWith("web_") ||
                        toolName == "browser_action" ||
                        toolName.startsWith("browser_")) {
                        Spacer(Modifier.height(8.dp))
                        Text(
                            if (toolName.startsWith("browser_") ||
                                toolName == "browser_action"
                            ) {
                                "Browser gabungan mode " +
                                    (if (BrowserStore.isRemote) {
                                        "Remote VPS (Chromium " +
                                            "di VPS)."
                                    } else {
                                        "Lokal (WebView HP, " +
                                            "cookie loginmu " +
                                            "persisten)."
                                    }) +
                                    " Tanpa login otomatis; " +
                                    "captcha/OTP diselesaikan " +
                                    "user, field password/" +
                                    "kartu/OTP ditolak AI." +
                                    (if (toolName ==
                                        "browser_har_export" ||
                                        toolName ==
                                        "browser_make_python_script" ||
                                        toolName ==
                                        "browser_make_php_script"
                                    ) {
                                        " Hasil bisa berisi " +
                                            "header rahasia " +
                                            "sesi login; jangan " +
                                            "dibagikan tanpa " +
                                            "menyensor."
                                    } else {
                                        ""
                                    })
                            } else {
                                "Dijalankan dari HP langsung, " +
                                    "tanpa API key dan tanpa " +
                                    "kredensial server."
                            },
                            style = MaterialTheme.typography.bodySmall)
                    }
                }
            },
            confirmButton = {
                Column(horizontalAlignment = Alignment.End) {
                    Button(onClick = { deferred.complete(true) }) {
                        Icon(
                            Icons.Outlined.PlayCircle,
                            contentDescription = null,
                            modifier = Modifier.size(16.dp)
                        )
                        Spacer(Modifier.width(6.dp))
                        Text(if (toolName == "run_script")
                            "Run (tanya setiap kali)"
                            else "Jalankan (tanya setiap kali)")
                    }
                    TextButton(onClick = {
                        if (toolName !in settings.alwaysAllowedTools) {
                            settings.alwaysAllowedTools =
                                settings.alwaysAllowedTools + toolName
                        }
                        deferred.complete(true)
                    }) {
                        Icon(
                            Icons.Outlined.VerifiedUser,
                            contentDescription = null,
                            modifier = Modifier.size(16.dp)
                        )
                        Spacer(Modifier.width(6.dp))
                        Text("Selalu izinkan tool ini ($toolName)")
                    }
                }
            },
            dismissButton = {
                TextButton(onClick = { deferred.complete(false) }) {
                    Icon(
                        Icons.Outlined.Close,
                        contentDescription = null,
                        modifier = Modifier.size(16.dp)
                    )
                    Spacer(Modifier.width(6.dp))
                    Text("Cancel")
                }
            }
        )
    }

    rerunConfirm?.let { (detail, environmentLabel, deferred) ->
        AlertDialog(
            onDismissRequest = { deferred.complete(false) },
            title = { Text("Jalankan ulang tool yang terputus?") },
            text = {
                Text(
                    "Tool ini terputus di tengah, hasilnya " +
                        "tidak diketahui dan bisa mengubah " +
                        "targetnya" +
                        (if (environmentLabel.isNotEmpty()) {
                            " (" + environmentLabel + ")"
                        } else {
                            ""
                        }) + ".\n\n" + detail,
                    fontFamily = FontFamily.Monospace,
                    style = MaterialTheme.typography.bodySmall)
            },
            confirmButton = {
                Button(onClick = { deferred.complete(true) }) {
                    Text("Jalankan ulang")
                }
            },
            dismissButton = {
                TextButton(
                    onClick = { deferred.complete(false) }
                ) {
                    Text("Jangan jalankan ulang")
                }
            }
        )
    }

    // Dialog edit pesan user: teks lama terisi, Kirim ulang
    // mengganti pesan itu + membuang item sesudahnya, Batal aman.
    editTarget?.let { target ->
        AlertDialog(
            onDismissRequest = { editTarget = null },
            title = {
                Row(
                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    MJRPlainIcon(Icons.Outlined.Edit, MJRAccent.Blue)
                    Text("Edit pesan")
                }
            },
            text = {
                Column(verticalArrangement =
                    Arrangement.spacedBy(10.dp)) {
                    Text("Pesan hasil edit dikirim ulang; jawaban " +
                        "dan error sesudah pesan ini dibuang. " +
                        "Lampiran pesan lama tetap ikut.",
                        style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme
                            .onSurfaceVariant)
                    OutlinedTextField(
                        value = editText,
                        onValueChange = { editText = it },
                        leadingIcon = {
                            MJRPlainIcon(
                                Icons.Outlined.ChatBubbleOutline,
                                MJRAccent.Purple
                            )
                        },
                        minLines = 3,
                        modifier = Modifier.fillMaxWidth())
                }
            },
            confirmButton = {
                TextButton(
                    onClick = {
                        val edited = editText
                        editTarget = null
                        editAndResend(target.first, edited)
                    },
                    enabled = editText.isNotBlank() && !running) {
                    Icon(
                        Icons.AutoMirrored.Outlined.Send,
                        contentDescription = null,
                        modifier = Modifier.size(16.dp)
                    )
                    Spacer(Modifier.width(6.dp))
                    Text("Kirim ulang")
                }
            },
            dismissButton = {
                TextButton(onClick = { editTarget = null }) {
                    Text("Batal")
                }
            }
        )
    }

    when (dialog) {
        "model" -> AIModelPopup(settings, modelName, targetName(),
            localTarget, server?.id ?: "", store.profiles, { picked ->
                settings.model = picked; modelName = picked; dialog = ""
            }, { profile -> setServerTarget(profile) },
            { code -> setLocalTarget(code) },
            { device -> setAgentTarget(device) },
            { dialog = "modelSettings" }, { dialog = "" })
        "sent" -> AISentDialog(sessions, { picked ->
            input = picked; dialog = ""
        }) { dialog = "" }
        "attach" -> AlertDialog(
            onDismissRequest = { dialog = "" },
            title = {
                Row(
                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    MJRPlainIcon(Icons.Outlined.Warning, MJRAccent.Red)
                    Text("Lampiran")
                }
            },
            text = {
                Column {
                    AIAttachRow(Icons.Outlined.Description, MJRAccent.Blue,
                        "File", "Copy a file into the AI workdir") {
                        dialog = ""
                        fileLauncher.launch(arrayOf("*/*"))
                    }
                    AIAttachRow(Icons.Outlined.Image, MJRAccent.Green,
                        "Photo", "Choose an image from Photos") {
                        dialog = ""
                        photoLauncher.launch("image/*")
                    }
                    AIAttachRow(Icons.Outlined.Videocam, MJRAccent.Purple,
                        "Video", "Choose a video from Photos") {
                        dialog = ""
                        videoLauncher.launch("video/*")
                    }
                    AIAttachRow(Icons.Outlined.PhotoCamera, MJRAccent.Orange,
                        "Camera", "Take a photo") {
                        dialog = ""
                        // Perangkat tanpa app kamera: launch melempar
                        // ActivityNotFoundException, jangan crash.
                        try {
                            cameraPhotoLauncher.launch(null)
                        } catch (e: Exception) {
                            attachError = "Tidak ada aplikasi kamera " +
                                "di perangkat ini."
                        }
                    }
                    AIAttachRow(Icons.Outlined.Videocam, MJRAccent.Orange,
                        "Camera Video", "Record a video") {
                        dialog = ""
                        val values = ContentValues().apply {
                            put(MediaStore.Video.Media.DISPLAY_NAME,
                                "camera-${System.currentTimeMillis() / 1000}.mp4")
                            put(MediaStore.Video.Media.MIME_TYPE, "video/mp4")
                        }
                        // API 26-28: insert MediaStore tanpa izin
                        // WRITE_EXTERNAL_STORAGE melempar
                        // SecurityException (scoped storage baru
                        // API 29+ yang mengizinkan media sendiri).
                        val uri = runCatching {
                            context.contentResolver.insert(
                                MediaStore.Video.Media
                                    .EXTERNAL_CONTENT_URI,
                                values)
                        }.getOrNull()
                        if (uri != null) {
                            pendingVideoUri = uri
                            try {
                                cameraVideoLauncher.launch(uri)
                            } catch (e: Exception) {
                                pendingVideoUri = null
                                attachError = "Tidak ada aplikasi " +
                                    "kamera di perangkat ini."
                            }
                        } else {
                            attachError = "Tidak bisa membuat file video " +
                                "di MediaStore."
                        }
                    }
                    HorizontalDivider(Modifier.padding(vertical = 6.dp))
                    AIAttachRow(Icons.Outlined.ChatBubbleOutline, MJRAccent.Teal,
                        "Sent Messages",
                        "Reuse a message you sent before") {
                        dialog = "sent"
                    }
                }
            },
            confirmButton = {
                TextButton(onClick = { dialog = "" }) { Text("Tutup") }
            }
        )
        "modelSettings" -> AIModelSettingsDialog(settings, { picked ->
            modelName = picked
        }) { dialog = "" }
        "chatSettings" -> AIChatSettingsDialog(
            settings, session,
            { on -> setMultiAgent(on) },
            { multiConfigChanged() },
            session.history,
            systemPrompt().length) {
            allUsage = settings.usage(); dialog = ""
            settingsVersion++
        }
        "skills" -> AISkillsDialog(
            settings,
            session.skillIds ?: settings.skills()
                .filter { it.enabled }.map { it.id },
            { ids ->
                session.skillIds = ids.toMutableList()
                persist()
                skillsVersion++
            }) { dialog = ""; skillsVersion++ }
        "usage" -> AIUsageDialog(
            usage, allUsage, session.maUsage.toList()
        ) { dialog = "" }
    }

    if (attachError.isNotEmpty()) {
        AlertDialog(
            onDismissRequest = { attachError = "" },
            title = { Text("Lampiran") },
            text = { Text(attachError) },
            confirmButton = {
                TextButton(onClick = { attachError = "" }) { Text("OK") }
            }
        )
    }
    }
    }
}

@Composable
private fun AIAttachRow(
    icon: androidx.compose.ui.graphics.vector.ImageVector,
    color: Color, title: String, subtitle: String, onClick: () -> Unit
) {
    Row(
        Modifier.fillMaxWidth().clickable { onClick() }
            .padding(vertical = 8.dp),
        verticalAlignment = Alignment.CenterVertically
    ) {
        MJRIconTile(icon, color, size = 44)
        Spacer(Modifier.width(14.dp))
        Column {
            Text(title, fontWeight = FontWeight.Bold)
            Text(subtitle,
                style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant)
        }
    }
}

@Composable
private fun AIChip(
    text: String, active: Boolean = false,
    icon: androidx.compose.ui.graphics.vector.ImageVector? = null,
    accent: Color = MJRAccent.Purple,
    onClick: () -> Unit
) {
    Surface(
        shape = RoundedCornerShape(50),
        color = if (active) {
            MaterialTheme.colorScheme.onSurface.copy(alpha = 0.12f)
        } else {
            MaterialTheme.colorScheme.surfaceVariant
        },
        border = androidx.compose.foundation.BorderStroke(
            1.dp,
            MaterialTheme.colorScheme.onSurface.copy(
                alpha = if (active) 0.45f else 0.12f
            )
        ),
        modifier = Modifier.clickable(onClick = onClick)
    ) {
        Row(
            Modifier.padding(horizontal = 12.dp, vertical = 8.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(5.dp)
        ) {
            if (icon != null) {
                MJRPlainIcon(icon, accent, size = 16)
            }
            Text(text,
                color = MaterialTheme.colorScheme.onSurface)
        }
    }
}

// Label segmen Multi Agent: "Perencana · model" dsb.
// Item lama/satu model roleLabel kosong, chip tidak tampil.
@Composable
private fun AIRoleLabelChip(label: String) {
    Surface(
        shape = RoundedCornerShape(50),
        color = MaterialTheme.colorScheme.surfaceVariant
            .copy(alpha = 0.9f)
    ) {
        Row(
            Modifier.padding(horizontal = 9.dp, vertical = 3.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(5.dp)
        ) {
            MJRPlainIcon(
                Icons.Outlined.Groups, MJRAccent.Purple,
                size = 13
            )
            Text(label,
                style = MaterialTheme.typography.labelSmall,
                fontWeight = FontWeight.Bold,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis)
        }
    }
}

@OptIn(ExperimentalFoundationApi::class)
@Composable
private fun AIItemRow(item: AIItem,
                      initiallyExpanded: Boolean = false,
                      onFeedback: (String) -> Unit = {},
                      onReaction: (String) -> Unit = {},
                      onRegenerate: (() -> Unit)? = null,
                      onRetry: (() -> Unit)? = null,
                      retryLabel: String = "Coba lagi",
                      onToolRetry: (() -> Unit)? = null,
                      store: AppStore? = null,
                      onEdit: (() -> Unit)? = null,
                      showEditIcon: Boolean = false,
                      actionsEnabled: Boolean = true) {
    val rowContext = LocalContext.current
    var userMenu by remember(item.id) { mutableStateOf(false) }
    when (item.kind) {
        "user" -> Row(Modifier.fillMaxWidth(),
            horizontalArrangement = Arrangement.End) {
            Column(horizontalAlignment = Alignment.End,
                verticalArrangement = Arrangement.spacedBy(8.dp)) {
                for (url in item.images) {
                    AIChatImageView(url, "Lampiran")
                }
                Box {
                Surface(shape = RoundedCornerShape(20.dp),
                    color = if (isSystemInDarkTheme())
                        Color(0xFF1D3A5F) else Color(0xFFCFE4FD),
                    shadowElevation = 3.dp,
                    modifier = Modifier.combinedClickable(
                        onClick = {},
                        onLongClick = { userMenu = true })) {
                    val userLong = item.text.length > 900 ||
                        item.text.count { it == '\n' } >= 12
                    var userExpanded by remember(item.id) {
                        mutableStateOf(initiallyExpanded)
                    }
                    Column(
                        verticalArrangement = Arrangement.spacedBy(6.dp),
                        modifier = Modifier.padding(
                            horizontal = 14.dp, vertical = 11.dp)) {
                        Text(if (userLong && !userExpanded)
                                aiTruncateWords(item.text, 700)
                             else item.text,
                            color = MaterialTheme.colorScheme.onSurface)
                        if (userLong) {
                            TextButton(
                                onClick = {
                                    userExpanded = !userExpanded
                                },
                                contentPadding =
                                    androidx.compose.foundation.layout
                                        .PaddingValues(0.dp)) {
                                Text(if (userExpanded) "Sembunyikan"
                                     else "Lihat selengkapnya",
                                    fontWeight = FontWeight.SemiBold)
                                Icon(
                                    if (userExpanded) {
                                        Icons.Outlined.KeyboardArrowUp
                                    } else {
                                        Icons.Outlined.KeyboardArrowDown
                                    },
                                    contentDescription = null,
                                    modifier = Modifier.size(16.dp)
                                )
                            }
                        }
                    }
                }
                DropdownMenu(expanded = userMenu,
                    onDismissRequest = { userMenu = false }) {
                    if (onEdit != null) {
                        DropdownMenuItem(
leadingIcon = { MJRPlainIcon(Icons.Outlined.Edit, MJRAccent.Blue) },
                            text = { Text("Edit pesan") },
                            enabled = actionsEnabled,
                            onClick = {
                                userMenu = false
                                onEdit()
                            })
                    }
                    DropdownMenuItem(
leadingIcon = { MJRPlainIcon(Icons.Outlined.ContentCopy, MJRAccent.Gray) },
                        text = { Text("Salin") },
                        onClick = {
                            userMenu = false
                            val cm = rowContext.getSystemService(
                                Context.CLIPBOARD_SERVICE)
                                as ClipboardManager
                            cm.setPrimaryClip(ClipData.newPlainText(
                                "pesan", item.text))
                        })
                    for (emoji in AI_REACTION_EMOJIS) {
                        DropdownMenuItem(
leadingIcon = { MJRPlainIcon(Icons.Outlined.SentimentSatisfied, MJRAccent.Amber) },
                            text = { Text("Reaksi $emoji") },
                            onClick = {
                                userMenu = false
                                onReaction(
                                    if (item.reaction == emoji) ""
                                    else emoji)
                            })
                    }
                    if (item.reaction.isNotEmpty()) {
                        DropdownMenuItem(
leadingIcon = { MJRPlainIcon(Icons.Outlined.Delete, MJRAccent.Red) },
                            text = { Text("Hapus reaksi") },
                            onClick = {
                                userMenu = false
                                onReaction("")
                            })
                    }
                }
                }
                Row(verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement =
                        Arrangement.spacedBy(6.dp)) {
                    if (showEditIcon && onEdit != null) {
                        IconButton(onClick = onEdit,
                            enabled = actionsEnabled,
                            modifier = Modifier.size(28.dp)) {
                            Icon(Icons.Outlined.Edit,
                                contentDescription = "Edit pesan",
                                tint = MaterialTheme.colorScheme
                                    .onSurfaceVariant,
                                modifier = Modifier.size(15.dp))
                        }
                    }
                    if (item.reaction.isNotEmpty()) {
                        AIReactionChip(item.reaction) {
                            onReaction("")
                        }
                    }
                }
            }
        }
        "tool" -> AIToolCard(item, "", onToolRetry, store)
        "reasoning" -> Column(
            verticalArrangement = Arrangement.spacedBy(6.dp)) {
            if (item.roleLabel.isNotEmpty()) {
                AIRoleLabelChip(item.roleLabel)
            }
            AIReasoningView(item.text, item.duration,
                live = false)
        }
        "error" -> Surface(shape = RoundedCornerShape(14.dp),
            color = Color(0xFFD64545).copy(alpha = 0.12f),
            modifier = Modifier.fillMaxWidth()) {
            Column(Modifier.padding(11.dp),
                verticalArrangement = Arrangement.spacedBy(9.dp)) {
                if (item.roleLabel.isNotEmpty()) {
                    AIRoleLabelChip(item.roleLabel)
                }
                Row(
                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    MJRPlainIcon(Icons.Outlined.Warning, MJRAccent.Red)
                    Text(
                        item.text,
                        color = Color(0xFFD64545),
                        modifier = Modifier.weight(1f)
                    )
                }
                if (onRetry != null || onEdit != null) {
                    Row(horizontalArrangement =
                        Arrangement.spacedBy(8.dp),
                        verticalAlignment =
                            Alignment.CenterVertically) {
                        if (onRetry != null) {
                            Button(onClick = onRetry,
                                enabled = actionsEnabled) {
                                Icon(Icons.Outlined.Refresh,
                                    contentDescription = null,
                                    modifier = Modifier.size(16.dp))
                                Spacer(Modifier.width(6.dp))
                                Text(retryLabel)
                            }
                        }
                        if (onEdit != null) {
                            TextButton(onClick = onEdit,
                                enabled = actionsEnabled) {
                                Icon(Icons.Outlined.Edit,
                                    contentDescription = null,
                                    tint = Color(0xFFD64545),
                                    modifier = Modifier.size(16.dp))
                                Spacer(Modifier.width(6.dp))
                                Text("Edit pesan",
                                    color = Color(0xFFD64545))
                            }
                        }
                    }
                }
            }
        }
        else -> Column(
            verticalArrangement = Arrangement.spacedBy(6.dp)) {
            if (item.roleLabel.isNotEmpty()) {
                AIRoleLabelChip(item.roleLabel)
            }
            AICollapsibleMarkdownView(item.text,
                initiallyExpanded = initiallyExpanded)
            if (item.reaction.isNotEmpty()) {
                AIReactionChip(item.reaction) { onReaction("") }
            }
            AIAssistantActionBar(item, onFeedback, onReaction,
                onRegenerate)
        }
    }
}

// Reaksi emoji yang bisa dipilih dari menu titik 3 / long-press.
val AI_REACTION_EMOJIS = listOf("👍", "❤️", "😂", "😮", "😢", "🔥")

// Chip reaksi terpasang di pesan; tap = hapus reaksi.
@Composable
private fun AIReactionChip(emoji: String, onTap: () -> Unit) {
    Surface(shape = RoundedCornerShape(50),
        color = MaterialTheme.colorScheme.surfaceVariant
            .copy(alpha = 0.9f),
        modifier = Modifier.clickable { onTap() }) {
        Text(emoji, modifier = Modifier.padding(
            horizontal = 9.dp, vertical = 3.dp))
    }
}

// Teks jawaban dibersihkan untuk dibacakan speaker: blok kode
// diganti sebutan, simbol markdown/link dibuang, dipotong wajar.
fun aiSpeechText(markdown: String): String {
    var text = markdown
    while (true) {
        val open = text.indexOf("```")
        if (open < 0) break
        val close = text.indexOf("```", open + 3)
        text = if (close < 0) {
            text.substring(0, open) + " blok kode. "
        } else {
            text.substring(0, open) + " blok kode. " +
                text.substring(close + 3)
        }
        if (close < 0) break
    }
    text = text.replace(Regex("!\\[([^\\]]*)\\]\\([^)]*\\)"), "$1")
    text = text.replace(Regex("\\[([^\\]]*)\\]\\([^)]*\\)"), "$1")
    for (ch in listOf("#", "*", "_", "`", ">", "|", "~")) {
        text = text.replace(ch, " ")
    }
    text = text.replace(Regex("\\s+"), " ").trim()
    return text.take(4000)
}

// Speaker TTS bawaan; satu suara pada satu waktu, tap lagi stop.
object AISpeaker {
    var speakingId by mutableStateOf<String?>(null)
    private var tts: TextToSpeech? = null
    private var ready = false

    fun toggle(context: Context, id: String, markdown: String) {
        if (speakingId == id) {
            tts?.stop()
            speakingId = null
            return
        }
        val speakNow = {
            val engine = tts
            if (engine != null && ready) {
                // Bahasa Indonesia bila tersedia, selain itu default.
                val idLocale = Locale("id", "ID")
                if (engine.isLanguageAvailable(idLocale) >=
                    TextToSpeech.LANG_AVAILABLE) {
                    engine.language = idLocale
                }
                speakingId = id
                engine.speak(aiSpeechText(markdown),
                    TextToSpeech.QUEUE_FLUSH, null, id)
            }
        }
        if (tts == null) {
            tts = TextToSpeech(context.applicationContext) { status ->
                ready = status == TextToSpeech.SUCCESS
                if (ready) {
                    tts?.setOnUtteranceProgressListener(
                        object : UtteranceProgressListener() {
                            override fun onStart(utteranceId: String?) {}
                            override fun onDone(utteranceId: String?) {
                                speakingId = null
                            }
                            @Deprecated("deprecated")
                            override fun onError(utteranceId: String?) {
                                speakingId = null
                            }
                        })
                    speakNow()
                }
            }
        } else {
            tts?.stop()
            speakNow()
        }
    }
}

// Nama usulan simpan jawaban: slug heading pertama, else
// jawaban-ai.md.
fun aiAnswerFileName(text: String): String {
    for (line in text.lines()) {
        val trimmed = line.trim()
        if (!trimmed.startsWith("#")) continue
        val slug = trimmed.trimStart('#', ' ').lowercase()
            .split(Regex("[^a-z0-9]+"))
            .filter { it.isNotEmpty() }
            .joinToString("-")
        if (slug.isNotEmpty()) return slug.take(48) + ".md"
        break
    }
    return "jawaban-ai.md"
}

// Bar aksi di bawah jawaban AI selesai, gaya ChatGPT: salin,
// like/dislike, speaker, bagikan, titik 3 (reaksi emoji, buat
// ulang, salin markdown, ekspor .md).
@Composable
private fun AIAssistantActionBar(
    item: AIItem,
    onFeedback: (String) -> Unit,
    onReaction: (String) -> Unit,
    onRegenerate: (() -> Unit)?
) {
    val context = LocalContext.current
    val saveAnswerLauncher = rememberLauncherForActivityResult(
        ActivityResultContracts.CreateDocument("text/markdown")
    ) { uri ->
        if (uri != null) {
            try {
                context.contentResolver.openOutputStream(uri)
                    ?.use {
                        it.write(item.text
                            .toByteArray(Charsets.UTF_8))
                    }
            } catch (e: Exception) { }
        }
    }
    var copied by remember(item.id) { mutableStateOf(false) }
    var menuOpen by remember(item.id) { mutableStateOf(false) }
    val gray = MaterialTheme.colorScheme.onSurfaceVariant
    val blue = MaterialTheme.colorScheme.onSurface
    fun copyText() {
        val cm = context.getSystemService(
            Context.CLIPBOARD_SERVICE) as ClipboardManager
        cm.setPrimaryClip(ClipData.newPlainText("jawaban", item.text))
        copied = true
    }
    LaunchedEffect(copied) {
        if (copied) {
            delay(1600)
            copied = false
        }
    }
    Row(verticalAlignment = Alignment.CenterVertically) {
        IconButton(onClick = { copyText() },
            modifier = Modifier.size(32.dp)) {
            Icon(if (copied) Icons.Outlined.Check
                 else Icons.Outlined.ContentCopy,
                contentDescription = "Salin jawaban",
                tint = if (copied) blue else gray,
                modifier = Modifier.size(18.dp))
        }
        IconButton(
            onClick = {
                onFeedback(if (item.feedback == "like") "" else "like")
            },
            modifier = Modifier.size(32.dp)) {
            Icon(if (item.feedback == "like") Icons.Filled.ThumbUp
                 else Icons.Outlined.ThumbUp,
                contentDescription = "Suka",
                tint = if (item.feedback == "like") blue else gray,
                modifier = Modifier.size(18.dp))
        }
        IconButton(
            onClick = {
                onFeedback(
                    if (item.feedback == "dislike") "" else "dislike")
            },
            modifier = Modifier.size(32.dp)) {
            Icon(if (item.feedback == "dislike")
                     Icons.Filled.ThumbDown
                 else Icons.Outlined.ThumbDown,
                contentDescription = "Tidak suka",
                tint = if (item.feedback == "dislike") blue else gray,
                modifier = Modifier.size(18.dp))
        }
        val speaking = AISpeaker.speakingId == item.id
        IconButton(
            onClick = { AISpeaker.toggle(context, item.id, item.text) },
            modifier = Modifier.size(32.dp)) {
            Icon(if (speaking) Icons.Filled.Stop
                 else Icons.Outlined.VolumeUp,
                contentDescription = if (speaking)
                    "Berhenti membaca" else "Dengarkan jawaban",
                tint = if (speaking) blue else gray,
                modifier = Modifier.size(18.dp))
        }
        IconButton(
            onClick = {
                val send = Intent(Intent.ACTION_SEND).apply {
                    type = "text/plain"
                    putExtra(Intent.EXTRA_TEXT, item.text)
                }
                context.startActivity(
                    Intent.createChooser(send, "Bagikan jawaban"))
            },
            modifier = Modifier.size(32.dp)) {
            Icon(Icons.Outlined.Share,
                contentDescription = "Bagikan jawaban",
                tint = gray, modifier = Modifier.size(18.dp))
        }
        Box {
            IconButton(onClick = { menuOpen = true },
                modifier = Modifier.size(32.dp)) {
                Icon(Icons.Outlined.MoreHoriz,
                    contentDescription = "Menu jawaban",
                    tint = gray, modifier = Modifier.size(18.dp))
            }
            DropdownMenu(expanded = menuOpen,
                onDismissRequest = { menuOpen = false }) {
                for (emoji in AI_REACTION_EMOJIS) {
                    DropdownMenuItem(
leadingIcon = { MJRPlainIcon(Icons.Outlined.SentimentSatisfied, MJRAccent.Amber) },
                        text = {
                            Text(if (item.reaction == emoji)
                                "Reaksi $emoji ✓" else "Reaksi $emoji")
                        },
                        onClick = {
                            menuOpen = false
                            onReaction(
                                if (item.reaction == emoji) ""
                                else emoji)
                        })
                }
                if (item.reaction.isNotEmpty()) {
                    DropdownMenuItem(
leadingIcon = { MJRPlainIcon(Icons.Outlined.Delete, MJRAccent.Red) },
                        text = { Text("Hapus reaksi") },
                        onClick = {
                            menuOpen = false
                            onReaction("")
                        })
                }
                HorizontalDivider()
                if (onRegenerate != null) {
                    DropdownMenuItem(
leadingIcon = { MJRPlainIcon(Icons.Outlined.Refresh, MJRAccent.Gray) },
                        text = { Text("Buat ulang jawaban") },
                        onClick = {
                            menuOpen = false
                            onRegenerate()
                        })
                }
                DropdownMenuItem(
leadingIcon = { MJRPlainIcon(Icons.Outlined.ContentCopy, MJRAccent.Gray) },
                    text = { Text("Salin markdown") },
                    onClick = {
                        menuOpen = false
                        copyText()
                    })
                DropdownMenuItem(
leadingIcon = { MJRPlainIcon(Icons.Outlined.Download, MJRAccent.Green) },
                    text = { Text("Simpan ke Files (.md)") },
                    onClick = {
                        menuOpen = false
                        saveAnswerLauncher.launch(
                            aiAnswerFileName(item.text))
                    })
                DropdownMenuItem(
leadingIcon = { MJRPlainIcon(Icons.Outlined.IosShare, MJRAccent.Indigo) },
                    text = { Text("Ekspor .md") },
                    onClick = {
                        menuOpen = false
                        try {
                            val file = File(context.cacheDir,
                                "jawaban-ai.md")
                            file.writeText(item.text)
                            val uri = FileProvider.getUriForFile(
                                context,
                                context.packageName + ".fileprovider",
                                file)
                            val send = Intent(Intent.ACTION_SEND)
                                .apply {
                                    type = "text/markdown"
                                    putExtra(Intent.EXTRA_STREAM, uri)
                                    addFlags(Intent
                                        .FLAG_GRANT_READ_URI_PERMISSION)
                                }
                            context.startActivity(Intent.createChooser(
                                send, "Ekspor jawaban .md"))
                        } catch (e: Exception) {
                            // FileProvider belum siap: bagikan teks.
                            val send = Intent(Intent.ACTION_SEND)
                                .apply {
                                    type = "text/plain"
                                    putExtra(Intent.EXTRA_TEXT, item.text)
                                }
                            context.startActivity(Intent.createChooser(
                                send, "Ekspor jawaban .md"))
                        }
                    })
            }
        }
        // Ikon retry langsung, hanya jawaban AI terakhir
        // (onRegenerate hanya terisi untuk itu).
        if (onRegenerate != null) {
            IconButton(onClick = onRegenerate,
                modifier = Modifier.size(32.dp)) {
                Icon(Icons.Outlined.Refresh,
                    contentDescription =
                        "Kirim ulang, buat ulang jawaban",
                    tint = gray, modifier = Modifier.size(18.dp))
            }
        }
    }
}

// Reasoning model: pill ringkas abu terlipat default
// ("Thinking 3.2s · n baris"), tap expand, tap lagi lipat.
@Composable
private fun AIReasoningView(text: String, duration: Double,
                            live: Boolean) {
    var expanded by remember(text) { mutableStateOf(false) }
    val lines = if (text.isEmpty()) 0 else text.count { it == '\n' } + 1
    val label = when {
        live -> "Thinking… · $lines baris"
        duration > 0 -> String.format("Thinking %.1fs · %d baris",
            duration, lines)
        else -> "Reasoning · $lines baris"
    }
    Column(verticalArrangement = Arrangement.spacedBy(6.dp),
        modifier = Modifier.fillMaxWidth(0.92f)) {
        Surface(shape = RoundedCornerShape(50),
            color = MaterialTheme.colorScheme.surfaceVariant
                .copy(alpha = 0.85f),
            modifier = Modifier.clickable { expanded = !expanded }) {
            Row(Modifier.padding(horizontal = 11.dp, vertical = 6.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                MJRPlainIcon(
                    Icons.Outlined.Psychology,
                    MJRAccent.Purple,
                    size = 15
                )
                Text(label,
                    style = MaterialTheme.typography.labelMedium,
                    fontWeight = FontWeight.SemiBold,
                    color = MaterialTheme.colorScheme.onSurfaceVariant)
                Icon(
                    if (expanded) Icons.Outlined.KeyboardArrowDown
                    else Icons.AutoMirrored.Outlined.KeyboardArrowRight,
                    contentDescription = null,
                    tint = MaterialTheme.colorScheme.onSurfaceVariant,
                    modifier = Modifier.size(16.dp))
            }
        }
        if (expanded) {
            Surface(shape = RoundedCornerShape(14.dp),
                color = MaterialTheme.colorScheme.surfaceVariant
                    .copy(alpha = 0.55f),
                modifier = Modifier.fillMaxWidth()) {
                SelectionContainer {
                    Text(text,
                        style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme
                            .onSurfaceVariant,
                        modifier = Modifier.padding(
                            horizontal = 12.dp, vertical = 10.dp))
                }
            }
        }
    }
}

// Kartu alat gaya Terminal Mini (opsi B): gelap, lebar maks 85% rata
// kiri, header tiga titik + judul + status, isi maks 3 baris hijau,
// footer Tool output + Copy. Tap header/footer: expand penuh
// (script + output lengkap), tap lagi lipat ke mini. Mode gelap:
// kartu sedikit lebih terang dari latar chat + tepi lebih terang.
// Exit code kartu tool: field tersimpan dulu; sesi lama
// tanpa field dibaca dari marker [exit N] di akhir output.
private fun aiToolExitCode(item: AIItem): Int? =
    item.exitCode ?: Regex("""\[exit (-?\d+)\]\s*$""")
        .find(item.output.trimEnd())
        ?.groupValues?.getOrNull(1)?.toIntOrNull()

private fun aiElapsedText(totalSeconds: Long): String =
    if (totalSeconds < 60) "${totalSeconds}s"
    else "${totalSeconds / 60}m " +
        "${(totalSeconds % 60).toString().padStart(2, '0')}s"

@Composable
private fun AIToolCard(
    item: AIItem, liveState: String,
    onRetry: (() -> Unit)? = null,
    store: AppStore? = null
) {
    var expanded by remember(item.id) { mutableStateOf(false) }
    var copied by remember(item.id) { mutableStateOf(false) }
    var editingScript by remember(item.id) {
        mutableStateOf<SavedScript?>(null)
    }
    var runningScript by remember(item.id) {
        mutableStateOf<SavedScript?>(null)
    }
    val context = LocalContext.current
    val dark = isSystemInDarkTheme()
    // Chip running: elapsed hidup dari startedAt (kalau
    // ada) + denyut halus titik/teks chip saja. Skala
    // animator sistem 0 (animasi dimatikan / reduce
    // motion) = statis penuh; skala lain menyesuaikan
    // durasi denyut.
    var nowMs by remember(item.id) {
        mutableStateOf(System.currentTimeMillis())
    }
    LaunchedEffect(liveState, item.startedAt) {
        while (liveState == "running") {
            nowMs = System.currentTimeMillis()
            delay(500)
        }
    }
    val animatorScale = remember(context) {
        try {
            android.provider.Settings.Global.getFloat(
                context.contentResolver,
                android.provider.Settings.Global
                    .ANIMATOR_DURATION_SCALE, 1f)
        } catch (e: Exception) { 1f }
    }
    val pulseTransition = rememberInfiniteTransition(
        label = "tool-chip-pulse")
    val pulseAlpha by pulseTransition.animateFloat(
        initialValue = 0.35f, targetValue = 1f,
        animationSpec = infiniteRepeatable(
            animation = tween(
                durationMillis = (900f /
                    animatorScale.coerceAtLeast(0.1f))
                    .toInt().coerceIn(150, 3000)),
            repeatMode = RepeatMode.Reverse),
        label = "tool-chip-pulse-alpha")
    val chipPulse = if (liveState == "running" &&
        animatorScale > 0f
    ) pulseAlpha else 1f
    // Perintah selesai jalan tapi exit nonzero: amber
    // peringatan, bukan merah. Merah hanya transport /
    // timeout / tool tidak jalan (failureKind network /
    // error); cancelled tetap abu.
    val exitCode = aiToolExitCode(item)
    val exitNonzero = liveState.isEmpty() &&
        item.state == "failed" &&
        item.failureKind == "exit"
    val status = when {
        liveState == "waiting" -> "waiting"
        liveState == "running" -> {
            val elapsed = if (item.startedAt > 0L) {
                " · " + aiElapsedText(
                    ((nowMs - item.startedAt) / 1000L)
                        .coerceAtLeast(0L))
            } else ""
            "running" + elapsed
        }
        item.state == "cancelled" -> "cancelled"
        exitNonzero -> {
            var text = "selesai · exit " +
                (exitCode?.toString() ?: "nonzero") +
                String.format(" · %.1fs", item.duration)
            if (item.retryCount > 0) {
                text += " · retry ${item.retryCount}"
            }
            text
        }
        item.state == "failed" -> {
            val kind = when (item.failureKind) {
                "network" -> "terputus"
                else -> "gagal"
            }
            var text = String.format(
                "%s · %.1fs", kind, item.duration)
            if (item.retryCount > 0) {
                text += " · retry ${item.retryCount}"
            }
            text
        }
        item.retryCount > 0 ->
            String.format("%.1fs · retry %d",
                item.duration, item.retryCount)
        else -> String.format("%.1fs", item.duration)
    }
    val statusColor = when {
        liveState == "waiting" -> Color(0xFFFB8C00)
        liveState == "running" -> Color(0xFF64B5F6)
        exitNonzero -> Color(0xFFFFB300)
        item.state == "done" -> Color(0xFF66BB6A)
        item.state == "cancelled" -> Color(0xFF9AA7B5)
        else -> Color(0xFFEF5350)
    }
    val title = when (item.tool) {
        "web_search" -> "Browser"
        "web_fetch" -> "Fetch URL"
        "browser_action" -> "Browser"
        "browser_open" -> "Browser · Buka"
        "browser_list_tabs" -> "Browser · Tab"
        "browser_close_tab" -> "Browser · Tutup Tab"
        "browser_click" -> "Browser · Klik"
        "browser_type" -> "Browser · Ketik"
        "browser_scroll" -> "Browser · Scroll"
        "browser_extract" -> "Browser · Baca"
        "browser_screenshot" -> "Browser · Screenshot"
        "browser_har_start" -> "HAR · Mulai Rekam"
        "browser_har_stop" -> "HAR · Stop Rekam"
        "browser_har_export" -> "HAR · Export"
        "browser_make_python_script" ->
            "HAR · Script Python/PHP"
        "browser_make_php_script" ->
            "HAR · Script PHP"
        "cpanel_action" -> "cPanel"
        "directadmin_action" -> "DirectAdmin"
        "plesk_action" -> "Plesk"
        "cloudflare_action" -> "Cloudflare"
        "save_file" -> "Simpan file"
        "save_script" -> "Simpan script"
        else -> "Run script"
    }
    val detailLabel = when (item.tool) {
        "web_search" -> "Query"
        "web_fetch" -> "URL"
        "browser_action", "cpanel_action", "directadmin_action",
        "plesk_action", "cloudflare_action",
        "browser_open", "browser_list_tabs",
        "browser_close_tab", "browser_click",
        "browser_type", "browser_scroll",
        "browser_extract", "browser_screenshot",
        "browser_har_start", "browser_har_stop",
        "browser_har_export",
        "browser_make_python_script",
        "browser_make_php_script" -> "Aksi"
        "save_file" -> "File"
        else -> "Script"
    }
    val lines = if (item.output.isEmpty()) 0
        else item.output.count { it == '\n' } + 1
    val termGreen = Color(0xFF4CE07A)
    val preview = item.script.trim().let {
        if (item.tool == "run_script" && it.isNotEmpty()) "$ $it" else it
    }
    Card(
        shape = RoundedCornerShape(16.dp),
        colors = CardDefaults.cardColors(
            containerColor = if (dark) Color(0xFF161E29)
                else Color(0xFF0D1117)),
        border = androidx.compose.foundation.BorderStroke(
            1.dp,
            if (liveState == "running") Color(0xFF2E7CD6)
                .copy(alpha = 0.7f)
            else if (dark) Color.White.copy(alpha = 0.28f)
            else Color.White.copy(alpha = 0.08f)),
        elevation = CardDefaults.cardElevation(defaultElevation = 4.dp),
        modifier = Modifier.fillMaxWidth(0.85f)
    ) {
        Column {
            // Header: tiga titik + judul alat + status/durasi.
            Row(
                Modifier.fillMaxWidth()
                    .clickable { expanded = !expanded }
                    .padding(horizontal = 12.dp, vertical = 10.dp),
                verticalAlignment = Alignment.CenterVertically
            ) {
                Box(Modifier.size(11.dp).background(
                    Color(0xFFFF5F57), CircleShape))
                Spacer(Modifier.width(7.dp))
                Box(Modifier.size(11.dp).background(
                    Color(0xFFFEBC2E), CircleShape))
                Spacer(Modifier.width(7.dp))
                Box(Modifier.size(11.dp).background(
                    Color(0xFF28C840), CircleShape))
                Spacer(Modifier.width(12.dp))
                Icon(
                    mjrToolIconSpec(item.tool ?: "run_script").first, contentDescription = null,
                    tint = Color.White.copy(alpha = 0.75f),
                    modifier = Modifier.size(16.dp))
                Spacer(Modifier.width(6.dp))
                Text(title, color = Color.White,
                    fontWeight = FontWeight.SemiBold, maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                    modifier = Modifier.weight(1f, fill = false))
                // Label environment run_script: lokal tampil
                // namanya; server/sesi lama (environment "")
                // tidak menambah chip (judul sudah Run script).
                val environmentLabel =
                    if (item.environment == "none") {
                        ""
                    } else {
                        aiLocalTargetName(item.environment)
                    }
                if (item.tool == "run_script" &&
                    environmentLabel.isNotEmpty()) {
                    Spacer(Modifier.width(6.dp))
                    Surface(
                        shape = RoundedCornerShape(50),
                        color = Color(0xFF2E7CD6)
                            .copy(alpha = 0.22f)
                    ) {
                        Row(
                            Modifier.padding(
                                horizontal = 7.dp, vertical = 3.dp),
                            verticalAlignment =
                                Alignment.CenterVertically
                        ) {
                            Icon(
                                Icons.Outlined.Terminal,
                                contentDescription = null,
                                tint = Color(0xFF8FC3F5),
                                modifier = Modifier.size(11.dp))
                            Spacer(Modifier.width(4.dp))
                            Text(
                                environmentLabel,
                                color = Color(0xFF8FC3F5),
                                maxLines = 1,
                                style = MaterialTheme.typography
                                    .labelSmall,
                                fontWeight = FontWeight.Bold)
                        }
                    }
                }
                Spacer(Modifier.weight(1f))
                Surface(shape = RoundedCornerShape(50),
                    color = statusColor.copy(alpha = 0.16f)) {
                    Row(
                        Modifier.padding(horizontal = 8.dp, vertical = 3.dp),
                        verticalAlignment = Alignment.CenterVertically
                    ) {
                        if (liveState == "running") {
                            // Titik berdenyut halus; hanya
                            // chip ini yang beranimasi.
                            Box(Modifier.size(7.dp)
                                .background(
                                    statusColor.copy(
                                        alpha = chipPulse),
                                    CircleShape))
                        } else {
                            Icon(when {
                                liveState == "waiting" ->
                                    Icons.Outlined.Schedule
                                exitNonzero ->
                                    Icons.Outlined.Warning
                                item.state == "done" ->
                                    Icons.Outlined.Check
                                else -> Icons.Outlined.Close
                            }, contentDescription = null,
                                tint = statusColor,
                                modifier = Modifier.size(12.dp))
                        }
                        Spacer(Modifier.width(4.dp))
                        Text(status,
                            color = statusColor.copy(
                                alpha = if (liveState ==
                                        "running"
                                ) {
                                    0.55f + 0.45f * chipPulse
                                } else 1f),
                            maxLines = 1,
                            style = MaterialTheme.typography
                                .labelMedium)
                    }
                }
            }
            // Isi: mini maks 3 baris, expand script + output lengkap.
            if (expanded) {
                Column(Modifier.padding(
                    start = 12.dp, end = 12.dp, bottom = 10.dp)) {
                    Text(detailLabel,
                        color = Color.White.copy(alpha = 0.45f),
                        style = MaterialTheme.typography.labelSmall,
                        fontWeight = FontWeight.SemiBold)
                    Text(item.script.ifEmpty { "—" },
                        fontFamily = FontFamily.Monospace,
                        style = MaterialTheme.typography.bodySmall,
                        color = termGreen)
                    Spacer(Modifier.height(8.dp))
                    HorizontalDivider(
                        color = Color.White.copy(alpha = 0.12f))
                    Spacer(Modifier.height(8.dp))
                    Text("Tool output · $lines baris",
                        color = Color.White.copy(alpha = 0.45f),
                        style = MaterialTheme.typography.labelSmall,
                        fontWeight = FontWeight.SemiBold)
                    Text(item.output.ifEmpty { "(tidak ada output)" },
                        fontFamily = FontFamily.Monospace,
                        style = MaterialTheme.typography.bodySmall,
                        color = Color.White.copy(alpha = 0.85f))
                }
            } else {
                Text(preview.ifEmpty { "—" },
                    fontFamily = FontFamily.Monospace,
                    style = MaterialTheme.typography.bodySmall,
                    color = termGreen, maxLines = 3,
                    overflow = TextOverflow.Ellipsis,
                    modifier = Modifier.fillMaxWidth()
                        .clickable { expanded = true }
                        .padding(start = 12.dp, end = 12.dp, bottom = 10.dp))
            }
            HorizontalDivider(color = Color.White.copy(alpha = 0.12f))
            // Footer: Tool output n baris + chevron + Copy.
            Row(
                Modifier.fillMaxWidth()
                    .clickable { expanded = !expanded }
                    .padding(horizontal = 12.dp, vertical = 9.dp),
                verticalAlignment = Alignment.CenterVertically
            ) {
                Icon(Icons.Outlined.FormatListBulleted,
                    contentDescription = null,
                    tint = Color.White.copy(alpha = 0.65f),
                    modifier = Modifier.size(16.dp))
                Spacer(Modifier.width(7.dp))
                Text("Tool output", color = Color.White,
                    fontWeight = FontWeight.SemiBold,
                    style = MaterialTheme.typography.bodySmall)
                Spacer(Modifier.width(6.dp))
                Text("$lines baris",
                    color = Color.White.copy(alpha = 0.5f),
                    style = MaterialTheme.typography.bodySmall)
                Spacer(Modifier.weight(1f))
                Icon(if (expanded) Icons.Outlined.KeyboardArrowDown
                    else Icons.AutoMirrored.Outlined.KeyboardArrowRight,
                    contentDescription = null,
                    tint = Color.White.copy(alpha = 0.65f),
                    modifier = Modifier.size(18.dp))
                if (liveState.isEmpty() &&
                    (item.state == "failed" ||
                        item.state == "cancelled") &&
                    onRetry != null
                ) {
                    TextButton(
                        contentPadding = PaddingValues(
                            horizontal = 4.dp, vertical = 0.dp),
                        onClick = onRetry
                    ) {
                        Icon(Icons.Outlined.Refresh,
                            contentDescription = null,
                            tint = Color(0xFFFF9800),
                            modifier = Modifier.size(15.dp))
                        Spacer(Modifier.width(4.dp))
                        Text("Retry", color = Color(0xFFFF9800),
                            fontWeight = FontWeight.SemiBold,
                            style = MaterialTheme.typography
                                .bodySmall)
                    }
                }
                if (liveState.isEmpty() &&
                    item.savedPath.isNotEmpty()
                ) {
                    TextButton(
                        contentPadding = PaddingValues(
                            horizontal = 4.dp, vertical = 0.dp),
                        onClick = {
                            try {
                                val uri = Uri.parse(item.savedPath)
                                val view = Intent(
                                    Intent.ACTION_VIEW).apply {
                                    setDataAndType(uri,
                                        context.contentResolver
                                            .getType(uri)
                                            ?: "text/plain")
                                    addFlags(Intent
                                        .FLAG_GRANT_READ_URI_PERMISSION)
                                }
                                context.startActivity(view)
                            } catch (e: Exception) { }
                        }
                    ) {
                        Text("Buka", color = Color.White,
                            fontWeight = FontWeight.SemiBold,
                            style = MaterialTheme.typography
                                .bodySmall)
                    }
                    TextButton(
                        contentPadding = PaddingValues(
                            horizontal = 4.dp, vertical = 0.dp),
                        onClick = {
                            try {
                                val uri = Uri.parse(item.savedPath)
                                val send = Intent(
                                    Intent.ACTION_SEND).apply {
                                    type = context.contentResolver
                                        .getType(uri)
                                        ?: "text/plain"
                                    putExtra(Intent.EXTRA_STREAM,
                                        uri)
                                    addFlags(Intent
                                        .FLAG_GRANT_READ_URI_PERMISSION)
                                }
                                context.startActivity(
                                    Intent.createChooser(
                                        send, "Bagikan file"))
                            } catch (e: Exception) { }
                        }
                    ) {
                        Text("Bagikan", color = Color.White,
                            fontWeight = FontWeight.SemiBold,
                            style = MaterialTheme.typography
                                .bodySmall)
                    }
                }
                if (liveState.isEmpty() &&
                    item.savedScriptId.isNotEmpty() &&
                    store != null
                ) {
                    TextButton(
                        contentPadding = PaddingValues(
                            horizontal = 4.dp, vertical = 0.dp),
                        onClick = {
                            editingScript = store.scripts
                                .firstOrNull {
                                    it.id == item.savedScriptId
                                }
                        }
                    ) {
                        Text("Buka di Script", color = Color.White,
                            fontWeight = FontWeight.SemiBold,
                            style = MaterialTheme.typography
                                .bodySmall)
                    }
                    TextButton(
                        contentPadding = PaddingValues(
                            horizontal = 4.dp, vertical = 0.dp),
                        onClick = {
                            // Run hanya membuka sheet Set & Run.
                            runningScript = store.scripts
                                .firstOrNull {
                                    it.id == item.savedScriptId
                                }
                        }
                    ) {
                        Text("Run", color = Color(0xFF66BB6A),
                            fontWeight = FontWeight.SemiBold,
                            style = MaterialTheme.typography
                                .bodySmall)
                    }
                }
                Spacer(Modifier.width(8.dp))
                TextButton(contentPadding = PaddingValues(
                    horizontal = 4.dp, vertical = 0.dp), onClick = {
                    val cm = context.getSystemService(
                        Context.CLIPBOARD_SERVICE) as ClipboardManager
                    cm.setPrimaryClip(ClipData.newPlainText(
                        "tool-output",
                        item.output.ifEmpty { item.script }))
                    copied = true
                }) {
                    Icon(if (copied) Icons.Outlined.Check
                        else Icons.Outlined.ContentCopy,
                        contentDescription = null,
                        tint = Color.White,
                        modifier = Modifier.size(15.dp))
                    Spacer(Modifier.width(4.dp))
                    Text(if (copied) "Disalin" else "Copy",
                        color = Color.White,
                        fontWeight = FontWeight.SemiBold,
                        style = MaterialTheme.typography.bodySmall)
                }
            }
        }
    }
    editingScript?.let { script ->
        Dialog(
            onDismissRequest = { editingScript = null },
            properties = DialogProperties(
                usePlatformDefaultWidth = false)
        ) {
            Surface(Modifier.fillMaxSize()) {
                ScriptEditorScreen(
                    initial = script, isNew = false,
                    searchProfiles = store?.profiles ?: emptyList(),
                    onBack = { editingScript = null },
                    onSave = { saved ->
                        if (store != null) {
                            val i = store.scripts.indexOfFirst {
                                it.id == saved.id
                            }
                            if (i >= 0) {
                                store.scripts[i] = saved
                            } else {
                                store.scripts.add(saved)
                            }
                            store.saveScripts()
                        }
                        editingScript = null
                    })
            }
        }
    }
    runningScript?.let { script ->
        if (store != null) {
            Dialog(
                onDismissRequest = { runningScript = null },
                properties = DialogProperties(
                    usePlatformDefaultWidth = false)
            ) {
                Surface(Modifier.fillMaxSize()) {
                    ScriptRunScreen(store, script) {
                        runningScript = null
                    }
                }
            }
        }
    }
}

@Composable
private fun AIModelPopup(
    settings: AISettings, current: String, targetName: String,
    localTarget: String, currentServerId: String,
    profiles: List<HostProfile>, onPick: (String) -> Unit,
    onServer: (HostProfile) -> Unit,
    onLocalTarget: (String) -> Unit,
    onAgentTarget: (AgentDevice) -> Unit,
    onSettings: () -> Unit,
    onDismiss: () -> Unit
) {
    AlertDialog(
        onDismissRequest = onDismiss,
        title = {
            Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(10.dp)
            ) {
                MJRProviderTile(
                    settings.provider, aiPreset(settings).name,
                    size = 36
                )
                Text("${aiPreset(settings).name} · " +
                    settings.providerHost)
            }
        },
        text = {
            Column {
                for (name in settings.models) {
                    Row(
                        Modifier.fillMaxWidth()
                            .clickable { onPick(name) }
                            .padding(vertical = 10.dp),
                        verticalAlignment = Alignment.CenterVertically
                    ) {
                        MJRPlainIcon(
                            Icons.Outlined.Memory, MJRAccent.Purple
                        )
                        Spacer(Modifier.width(8.dp))
                        Text(name, Modifier.weight(1f))
                        if (name == current) {
                            Icon(Icons.Outlined.Check,
                                contentDescription = "Model aktif",
                                tint = MaterialTheme.colorScheme.onSurface)
                        }
                    }
                }
                HorizontalDivider()
                Box {
                    var open by remember { mutableStateOf(false) }
                    TextButton(onClick = { open = true }) {
                        MJRPlainIcon(
                            when {
                                localTarget == "none" ->
                                    Icons.Outlined
                                        .ChatBubbleOutline
                                localTarget.isEmpty() ->
                                    Icons.Outlined.Dns
                                isAgentTarget(localTarget) ->
                                    Icons.Outlined.Computer
                                else -> Icons.Outlined.Terminal
                            },
                            MJRAccent.Teal)
                        Spacer(Modifier.width(6.dp))
                        Text("Target: $targetName")
                    }
                    DropdownMenu(expanded = open,
                        onDismissRequest = { open = false }) {
                        DropdownMenuItem(
                            leadingIcon = {
                                if (localTarget == "none") {
                                    Icon(Icons.Outlined.Check,
                                        contentDescription = null)
                                } else {
                                    MJRPlainIcon(
                                        Icons.Outlined
                                            .ChatBubbleOutline,
                                        MJRAccent.Gray)
                                }
                            },
                            text = {
                                Text("Tanpa Target " +
                                    "(Chat Saja)")
                            },
                            onClick = {
                                onLocalTarget("none")
                                open = false
                            })
                        HorizontalDivider()
                        for ((code, label) in listOf(
                            "normal" to "Local Normal",
                            "embedded" to "Termux Tertanam",
                            "fdroid" to "Termux F-Droid"
                        )) {
                            DropdownMenuItem(
                                leadingIcon = {
                                    if (localTarget == code) {
                                        Icon(Icons.Outlined.Check,
                                            contentDescription = null)
                                    } else {
                                        MJRPlainIcon(
                                            Icons.Outlined.Terminal,
                                            MJRAccent.Teal)
                                    }
                                },
                                text = { Text(label) },
                                onClick = {
                                    onLocalTarget(code)
                                    open = false
                                })
                        }
                        HorizontalDivider()
                        if (!AgentDesktopStore.configured &&
                            AgentDesktopStore.devices.isEmpty()) {
                            DropdownMenuItem(
                                leadingIcon = {
                                    MJRPlainIcon(
                                        Icons.Outlined.Computer,
                                        MJRAccent.Gray)
                                },
                                text = {
                                    Text("Agent Desktop belum " +
                                        "diatur — Settings > " +
                                        "MJR Agent Desktop")
                                },
                                onClick = { open = false })
                        } else if (
                            AgentDesktopStore.devices.isEmpty()
                        ) {
                            DropdownMenuItem(
                                leadingIcon = {
                                    MJRPlainIcon(
                                        Icons.Outlined.Computer,
                                        MJRAccent.Gray)
                                },
                                text = {
                                    Text("Belum ada device " +
                                        "agent (relay/langsung)")
                                },
                                onClick = { open = false })
                        }
                        for (device in
                            AgentDesktopStore.devices
                        ) {
                            DropdownMenuItem(
                                leadingIcon = {
                                    if (localTarget ==
                                        agentTargetCode(device.id)
                                    ) {
                                        Icon(Icons.Outlined.Check,
                                            contentDescription = null)
                                    } else {
                                        MJRPlainIcon(
                                            Icons.Outlined.Computer,
                                            if (device.online) {
                                                MJRAccent.Teal
                                            } else {
                                                MJRAccent.Gray
                                            })
                                    }
                                },
                                text = {
                                    Text(
                                        "${device.displayName} " +
                                            "· Agent" +
                                            if (!device.online) {
                                                " (offline)"
                                            } else if (
                                                device.path.isNotBlank()
                                            ) {
                                                " · " + agentPathLabel(
                                                    device.path)
                                            } else {
                                                ""
                                            })
                                },
                                onClick = {
                                    onAgentTarget(device)
                                    open = false
                                })
                        }
                        HorizontalDivider()
                        if (profiles.isEmpty()) {
                            DropdownMenuItem(
                                leadingIcon = {
                                    MJRPlainIcon(
                                        Icons.Outlined.Dns,
                                        MJRAccent.Teal)
                                },
                                text = {
                                    Text("Belum ada profil server")
                                },
                                onClick = { open = false })
                        }
                        for (profile in profiles) {
                            DropdownMenuItem(
                                leadingIcon = {
                                    if (localTarget.isEmpty() &&
                                        profile.id ==
                                            currentServerId) {
                                        Icon(Icons.Outlined.Check,
                                            contentDescription = null)
                                    } else {
                                        MJRPlainIcon(
                                            mjrProfileIconSpec(profile.type)
                                                .first,
                                            mjrProfileIconSpec(profile.type)
                                                .second
                                        )
                                    }
                                },
                                text = { Text(profile.name) },
                                onClick = { onServer(profile); open = false })
                        }
                    }
                }
                TextButton(onClick = onSettings) {
                    MJRPlainIcon(Icons.Outlined.Tune, MJRAccent.Gray)
                    Spacer(Modifier.width(6.dp))
                    Text("Model Settings")
                }
            }
        },
        confirmButton = {
            TextButton(onClick = onDismiss) { Text("Tutup") }
        }
    )
}

// Grup drawer riwayat dari updatedAt: 0 = sesi lama
// (waktu tidak tahu) masuk Lebih lama.
private fun aiHistoryGroup(updatedAt: Long, now: Long): String {
    if (updatedAt <= 0L) return "Lebih lama"
    val cal = java.util.Calendar.getInstance()
    cal.timeInMillis = now
    cal.set(java.util.Calendar.HOUR_OF_DAY, 0)
    cal.set(java.util.Calendar.MINUTE, 0)
    cal.set(java.util.Calendar.SECOND, 0)
    cal.set(java.util.Calendar.MILLISECOND, 0)
    val todayStart = cal.timeInMillis
    val yesterdayStart = todayStart - 24L * 60L * 60L * 1000L
    return when {
        updatedAt >= todayStart -> "Hari ini"
        updatedAt >= yesterdayStart -> "Kemarin"
        else -> "Lebih lama"
    }
}

private fun aiHistoryTimeText(updatedAt: Long, now: Long): String {
    if (updatedAt <= 0L) return "—"
    val locale = java.util.Locale("in", "ID")
    val time = java.text.SimpleDateFormat("HH:mm", locale)
        .format(java.util.Date(updatedAt))
    return when (aiHistoryGroup(updatedAt, now)) {
        "Hari ini" -> time
        "Kemarin" -> "Kemarin $time"
        else -> java.text.SimpleDateFormat("d MMM yyyy", locale)
            .format(java.util.Date(updatedAt)) + " $time"
    }
}

// Drawer riwayat kiri gaya macOS: permukaan translucent
// (di ModalDrawerSheet pemanggil), pencarian paling atas
// tanpa judul/X, grup Disematkan / Hari ini / Kemarin /
// Lebih lama, baris ikon chat + judul + model/waktu,
// chat aktif highlight biru muda + titik biru, rename/pin/
// hapus lewat menu baris subtil (atau tekan lama), tombol
// Chat Baru biru filled besar di bawah. Pilih = tutup
// drawer (pemanggil yang menutup).
@OptIn(ExperimentalFoundationApi::class)
@Composable
private fun AIHistoryDrawer(
    sessions: List<AISession>,
    currentId: String,
    onPick: (AISession) -> Unit,
    onNewChat: () -> Unit,
    onRename: (AISession, String) -> Unit,
    onTogglePin: (AISession) -> Unit,
    onDelete: (AISession) -> Unit
) {
    var query by remember { mutableStateOf("") }
    var refresh by remember { mutableStateOf(0) }
    var renameTarget by remember {
        mutableStateOf<AISession?>(null)
    }
    var renameText by remember { mutableStateOf("") }
    // refresh dibaca supaya rename/pin/hapus dari menu
    // baris memaksa hitung ulang di bawah.
    refresh
    val now = System.currentTimeMillis()
    // Urut aktivitas terbaru dulu; sesi lama (updatedAt 0)
    // mempertahankan urutan tersimpan di ekor grupnya.
    // Dihitung segar tiap recompose (bukan remember):
    // field sesi bukan snapshot state, judul/updatedAt
    // bisa berubah di luar drawer.
    val q = query.trim().lowercase()
    val visible = sessions.filter { session ->
        q.isEmpty() ||
            session.title.lowercase().contains(q) ||
            session.model.lowercase().contains(q) ||
            session.serverName.lowercase().contains(q)
    }.sortedByDescending { it.updatedAt }
    val groups = run {
        val pinned = visible.filter { it.pinned }
        val rest = visible.filter { !it.pinned }
        listOf(
            "Disematkan" to pinned,
            "Hari ini" to rest.filter {
                aiHistoryGroup(it.updatedAt, now) == "Hari ini"
            },
            "Kemarin" to rest.filter {
                aiHistoryGroup(it.updatedAt, now) == "Kemarin"
            },
            "Lebih lama" to rest.filter {
                aiHistoryGroup(it.updatedAt, now) == "Lebih lama"
            }
        ).filter { it.second.isNotEmpty() }
    }
    Column(Modifier.fillMaxHeight()) {
        OutlinedTextField(
            value = query, onValueChange = { query = it },
            placeholder = { Text("Cari chat") },
            leadingIcon = {
                Icon(Icons.Outlined.Search,
                    contentDescription = null,
                    modifier = Modifier.size(18.dp))
            },
            trailingIcon = {
                if (query.isNotEmpty()) {
                    IconButton(onClick = { query = "" }) {
                        Icon(Icons.Outlined.Close,
                            contentDescription = "Bersihkan cari",
                            modifier = Modifier.size(16.dp))
                    }
                }
            },
            singleLine = true,
            shape = RoundedCornerShape(12.dp),
            modifier = Modifier.fillMaxWidth()
                .padding(start = 12.dp, end = 12.dp,
                    top = 14.dp, bottom = 8.dp)
        )
        LazyColumn(
            Modifier.weight(1f).fillMaxWidth(),
            contentPadding = PaddingValues(
                horizontal = 8.dp, vertical = 4.dp),
            verticalArrangement = Arrangement.spacedBy(2.dp)
        ) {
            if (groups.isEmpty()) {
                item {
                    Text(
                        if (query.isBlank()) {
                            "Belum ada chat tersimpan. Chat " +
                                "yang kamu mulai akan muncul " +
                                "di sini."
                        } else {
                            "Tidak ada chat cocok dengan " +
                                "\"$query\"."
                        },
                        style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme
                            .onSurfaceVariant,
                        modifier = Modifier.padding(12.dp))
                }
            }
            for ((groupName, groupSessions) in groups) {
                item(key = "group-$groupName") {
                    Text(groupName,
                        style = MaterialTheme.typography.labelSmall,
                        fontWeight = FontWeight.Bold,
                        color = MaterialTheme.colorScheme
                            .onSurfaceVariant,
                        modifier = Modifier.padding(
                            start = 10.dp, top = 12.dp,
                            bottom = 4.dp))
                }
                items(groupSessions,
                    key = { it.id + "-" + refresh }) { session ->
                    val selected = session.id == currentId
                    var menuOpen by remember(session.id) {
                        mutableStateOf(false)
                    }
                    Row(
                        Modifier.fillMaxWidth()
                            .background(
                                if (selected) {
                                    MJRAccent.Blue.copy(
                                        alpha = 0.15f)
                                } else {
                                    Color.Transparent
                                },
                                RoundedCornerShape(14.dp))
                            .combinedClickable(
                                onClick = { onPick(session) },
                                onLongClick = {
                                    menuOpen = true
                                })
                            .padding(
                                start = 9.dp, end = 2.dp,
                                top = 8.dp, bottom = 8.dp),
                        verticalAlignment =
                            Alignment.CenterVertically
                    ) {
                        Box(
                            Modifier.size(34.dp)
                                .background(
                                    if (selected) {
                                        Color.White.copy(
                                            alpha = 0.72f)
                                    } else {
                                        MaterialTheme.colorScheme
                                            .onSurface.copy(
                                                alpha = 0.07f)
                                    },
                                    CircleShape),
                            contentAlignment =
                                Alignment.Center
                        ) {
                            Icon(
                                Icons.Outlined
                                    .ChatBubbleOutline,
                                contentDescription = null,
                                tint = if (selected) {
                                    MJRAccent.Blue
                                } else {
                                    MaterialTheme.colorScheme
                                        .onSurfaceVariant
                                },
                                modifier = Modifier.size(16.dp))
                        }
                        Spacer(Modifier.width(9.dp))
                        Column(Modifier.weight(1f)) {
                            Row(
                                verticalAlignment =
                                    Alignment.CenterVertically
                            ) {
                                Text(session.title,
                                    modifier = Modifier.weight(
                                        1f, fill = false),
                                    maxLines = 1,
                                    overflow =
                                        TextOverflow.Ellipsis,
                                    fontWeight = if (selected) {
                                        FontWeight.Bold
                                    } else {
                                        FontWeight.Normal
                                    },
                                    style = MaterialTheme
                                        .typography.bodyMedium)
                                if (session.pinned) {
                                    Spacer(Modifier.width(4.dp))
                                    Icon(Icons.Outlined.PushPin,
                                        contentDescription =
                                            "Disematkan",
                                        tint = MaterialTheme
                                            .colorScheme
                                            .onSurfaceVariant
                                            .copy(alpha = 0.72f),
                                        modifier =
                                            Modifier.size(10.dp))
                                }
                            }
                            val subtitle = session.model
                                .ifBlank {
                                    "Model belum dipilih"
                                }
                            Text(
                                "$subtitle · " +
                                    aiHistoryTimeText(
                                        session.updatedAt, now),
                                style = MaterialTheme
                                    .typography.bodySmall,
                                color = MaterialTheme
                                    .colorScheme
                                    .onSurfaceVariant,
                                maxLines = 1,
                                overflow =
                                    TextOverflow.Ellipsis)
                        }
                        if (selected) {
                            Box(
                                Modifier.size(8.dp)
                                    .background(
                                        MJRAccent.Blue,
                                        CircleShape))
                        }
                        Box {
                            IconButton(
                                onClick = { menuOpen = true },
                                modifier = Modifier.size(32.dp)
                            ) {
                                Icon(Icons.Outlined.MoreVert,
                                    contentDescription =
                                        "Opsi chat " +
                                            session.title,
                                    tint = MaterialTheme
                                        .colorScheme
                                        .onSurfaceVariant
                                        .copy(alpha = 0.62f),
                                    modifier =
                                        Modifier.size(16.dp))
                            }
                            DropdownMenu(
                                expanded = menuOpen,
                                onDismissRequest = {
                                    menuOpen = false
                                }) {
                                DropdownMenuItem(
                                    leadingIcon = {
                                        MJRPlainIcon(
                                            Icons.Outlined.Edit,
                                            MJRAccent.Blue)
                                    },
                                    text = {
                                        Text("Ganti nama")
                                    },
                                    onClick = {
                                        menuOpen = false
                                        renameText =
                                            session.title
                                        renameTarget = session
                                    })
                                DropdownMenuItem(
                                    leadingIcon = {
                                        MJRPlainIcon(
                                            Icons.Outlined
                                                .PushPin,
                                            MJRAccent.Purple)
                                    },
                                    text = {
                                        Text(
                                            if (session.pinned) {
                                                "Lepas sematan"
                                            } else {
                                                "Sematkan"
                                            })
                                    },
                                    onClick = {
                                        menuOpen = false
                                        onTogglePin(session)
                                        refresh++
                                    })
                                DropdownMenuItem(
                                    leadingIcon = {
                                        MJRPlainIcon(
                                            Icons.Outlined.Delete,
                                            MJRAccent.Red)
                                    },
                                    text = { Text("Hapus") },
                                    onClick = {
                                        menuOpen = false
                                        onDelete(session)
                                        refresh++
                                    })
                            }
                        }
                    }
                }
            }
        }
        Button(
            onClick = onNewChat,
            shape = RoundedCornerShape(14.dp),
            colors = androidx.compose.material3
                .ButtonDefaults.buttonColors(
                    containerColor = MJRAccent.Blue,
                    contentColor = Color.White),
            modifier = Modifier.fillMaxWidth()
                .padding(horizontal = 12.dp, vertical = 12.dp)
        ) {
            Icon(Icons.Outlined.Add,
                contentDescription = null,
                modifier = Modifier.size(18.dp))
            Spacer(Modifier.width(8.dp))
            Text("Chat Baru",
                fontWeight = FontWeight.SemiBold,
                modifier = Modifier.padding(vertical = 4.dp))
        }
    }
    renameTarget?.let { target ->
        AlertDialog(
            onDismissRequest = { renameTarget = null },
            title = { Text("Ganti nama chat") },
            text = {
                OutlinedTextField(
                    value = renameText,
                    onValueChange = { renameText = it },
                    label = { Text("Judul") },
                    singleLine = true,
                    modifier = Modifier.fillMaxWidth())
            },
            confirmButton = {
                TextButton(
                    enabled = renameText.isNotBlank(),
                    onClick = {
                        onRename(target, renameText.trim())
                        renameTarget = null
                        refresh++
                    }) { Text("Simpan") }
            },
            dismissButton = {
                TextButton(
                    onClick = { renameTarget = null }
                ) { Text("Batal") }
            }
        )
    }
}

@Composable
private fun AISentDialog(sessions: List<AISession>,
                         onPick: (String) -> Unit,
                         onDismiss: () -> Unit) {
    val sent = sessions.flatMap { s ->
        s.items.filter { it.kind == "user" }.map { s.title to it.text }
    }
    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text("Sent Messages") },
        text = {
            LazyColumn {
                if (sent.isEmpty()) {
                    item {
                        MJREmptyState(
                            title = "Belum ada pesan terkirim",
                            icon = Icons.AutoMirrored.Outlined.Send,
                            accent = MJRAccent.Teal,
                            message = "Pesan yang pernah kamu "
                                + "kirim bisa dipakai ulang "
                                + "dari sini."
                        )
                    }
                }
                items(sent) { pair ->
                    Row(
                        Modifier.fillMaxWidth()
                            .clickable { onPick(pair.second) }
                            .padding(vertical = 6.dp),
                        verticalAlignment = Alignment.CenterVertically
                    ) {
                        MJRIconTile(
                            Icons.AutoMirrored.Outlined.Send, MJRAccent.Teal,
                            size = 38
                        )
                        Spacer(Modifier.width(10.dp))
                        Column(Modifier.weight(1f)) {
                            Text(pair.second)
                            Text(pair.first,
                                style = MaterialTheme.typography
                                    .bodySmall,
                                color = MaterialTheme.colorScheme
                                    .onSurfaceVariant)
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
    var provider by remember { mutableStateOf(settings.provider) }

    fun switchProvider(id: String) {
        // Simpan isian provider lama, muat provider tujuan
        // (base/model/key terpisah, tidak saling menimpa).
        settings.baseUrl = baseUrl.trim()
        if (apiKey.isNotBlank()) settings.apiKey = apiKey.trim()
        settings.provider = id
        provider = id
        baseUrl = settings.baseUrl
        apiKey = ""
        hasKey = settings.apiKey.isNotBlank()
        models = settings.models
        current = settings.model
        onModel(current)
        status = aiPreset(settings).note
    }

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
                    MJRSectionHeader(
                        "Provider", Icons.Outlined.AutoAwesome,
                        MJRAccent.Purple
                    )
                }
                item {
                    Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                        for (preset in AI_PROVIDERS) {
                            Row(
                                Modifier.fillMaxWidth()
                                    .clickable { switchProvider(preset.id) }
                                    .padding(vertical = 6.dp),
                                verticalAlignment = Alignment.CenterVertically
                            ) {
                                MJRProviderTile(
                                    preset.id, preset.name, size = 36
                                )
                                Spacer(Modifier.width(10.dp))
                                Text(preset.name, Modifier.weight(1f))
                                if (preset.id == provider) {
                                    Icon(Icons.Outlined.Check,
                                        contentDescription =
                                            "Provider aktif",
                                        tint = MaterialTheme.colorScheme.onSurface)
                                }
                            }
                        }
                        Text(aiPreset(settings).note,
                            style = MaterialTheme.typography.bodySmall,
                            color = MaterialTheme.colorScheme
                                .onSurfaceVariant)
                    }
                }
                item {
                    OutlinedTextField(baseUrl, { baseUrl = it },
                        label = { Text("Base URL") }, leadingIcon = { MJRPlainIcon(Icons.Outlined.Link, MJRAccent.Blue) }, singleLine = true,
                        modifier = Modifier.fillMaxWidth())
                }
                item {
                    OutlinedTextField(apiKey, { apiKey = it },
                        label = {
                            Text(if (hasKey) "API Key (tersimpan, isi untuk ganti)"
                                else "API Key")
                        },
                        leadingIcon = {
                            MJRPlainIcon(
                                Icons.Outlined.VpnKey, MJRAccent.Teal
                            )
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
                        }) {
                            Icon(
                                Icons.Outlined.Check,
                                contentDescription = null,
                                modifier = Modifier.size(16.dp)
                            )
                            Spacer(Modifier.width(6.dp))
                            Text("Simpan")
                        }
                        Button(enabled = !loading, onClick = {
                            saveBasics()
                            loading = true
                            scope.launch {
                                try {
                                    val fetched =
                                        aiFetchProviderModels(settings)
                                    if (fetched.isEmpty()) {
                                        status = "Provider tidak " +
                                            "mengembalikan model. Tambah " +
                                            "manual di bawah."
                                    } else {
                                        models = fetched
                                        settings.models = models
                                        status = "${models.size} model dimuat."
                                    }
                                } catch (e: Exception) {
                                    status = "Gagal memuat model: ${e.message}"
                                } finally {
                                    loading = false
                                }
                            }
                        }) {
                            Icon(
                                Icons.Outlined.CloudDownload,
                                contentDescription = null,
                                modifier = Modifier.size(16.dp)
                            )
                            Spacer(Modifier.width(6.dp))
                            Text(if (loading) "Memuat..." else "Muat model")
                        }
                    }
                }
                if (status.isNotBlank()) {
                    item {
                        Text(status,
                            style = MaterialTheme.typography.bodySmall,
                            color = MaterialTheme.colorScheme.onSurfaceVariant)
                    }
                }
                item {
                    MJRSectionHeader(
                        "Model aktif", Icons.Outlined.Memory,
                        MJRAccent.Purple
                    )
                }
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
                        MJRPlainIcon(
                            Icons.Outlined.Memory, MJRAccent.Purple
                        )
                        Spacer(Modifier.width(8.dp))
                        Text(name, Modifier.weight(1f))
                        if (name == current) {
                            Icon(Icons.Outlined.Check, contentDescription = null,
                                tint = MaterialTheme.colorScheme.onSurface)
                        }
                        IconButton(onClick = {
                            models = models.filter { it != name }
                            settings.models = models
                        }) {
                            Icon(Icons.Outlined.Delete,
                                contentDescription = "Hapus model")
                        }
                    }
                }
                item {
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        OutlinedTextField(newModel, { newModel = it },
                            label = { Text("Tambah model manual") }, leadingIcon = { MJRPlainIcon(Icons.Outlined.AddCircle, MJRAccent.Green) },
                            singleLine = true, modifier = Modifier.weight(1f))
                        Spacer(Modifier.width(8.dp))
                        Button(onClick = {
                            val name = newModel.trim()
                            if (name.isNotEmpty() && name !in models) {
                                models = models + name
                                settings.models = models
                                newModel = ""
                            }
                        }) {
                            Icon(
                                Icons.Outlined.Add,
                                contentDescription = null,
                                modifier = Modifier.size(16.dp)
                            )
                            Spacer(Modifier.width(6.dp))
                            Text("Tambah")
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
private fun AIChatSettingsDialog(
    settings: AISettings,
    session: AISession,
    onToggleMulti: (Boolean) -> Unit,
    onMultiConfigChange: () -> Unit,
    history: List<String> = emptyList(),
    systemChars: Int = 0,
    onDismiss: () -> Unit
) {
    // --- Multi Agent per chat ini ---
    fun effectiveRolePair(roleId: String): Pair<String, String> {
        val stored = when (roleId) {
            "planner" -> session.maPlannerProvider to
                session.maPlannerModel
            "reviewer" -> session.maReviewerProvider to
                session.maReviewerModel
            else -> session.maExecutorProvider to
                session.maExecutorModel
        }
        val provider = stored.first.ifBlank { settings.provider }
        val model = stored.second.ifBlank {
            if (provider == settings.provider) settings.model
            else settings.forRole(provider, "").model
        }
        return provider to model
    }
    var multiOn by remember {
        mutableStateOf(session.multiAgent) }
    var plannerOn by remember {
        mutableStateOf(session.maPlannerOn) }
    var reviewerOn by remember {
        mutableStateOf(session.maReviewerOn) }
    var plannerProvider by remember {
        mutableStateOf(effectiveRolePair("planner").first) }
    var plannerModel by remember {
        mutableStateOf(effectiveRolePair("planner").second) }
    var plannerManual by remember {
        mutableStateOf(effectiveRolePair("planner").second) }
    var executorProvider by remember {
        mutableStateOf(effectiveRolePair("executor").first) }
    var executorModel by remember {
        mutableStateOf(effectiveRolePair("executor").second) }
    var executorManual by remember {
        mutableStateOf(effectiveRolePair("executor").second) }
    var reviewerProvider by remember {
        mutableStateOf(effectiveRolePair("reviewer").first) }
    var reviewerModel by remember {
        mutableStateOf(effectiveRolePair("reviewer").second) }
    var reviewerManual by remember {
        mutableStateOf(effectiveRolePair("reviewer").second) }
    // Ganti provider peran: model ikut model tersimpan
    // provider itu. Checkpoint tidak disentuh; berlaku
    // untuk request/resume peran itu berikutnya.
    fun setRoleProvider(roleId: String, providerId: String) {
        val model = settings.forRole(providerId, "").model
        when (roleId) {
            "planner" -> {
                session.maPlannerProvider = providerId
                session.maPlannerModel = model
                plannerProvider = providerId
                plannerModel = model
                plannerManual = model
            }
            "reviewer" -> {
                session.maReviewerProvider = providerId
                session.maReviewerModel = model
                reviewerProvider = providerId
                reviewerModel = model
                reviewerManual = model
            }
            else -> {
                session.maExecutorProvider = providerId
                session.maExecutorModel = model
                executorProvider = providerId
                executorModel = model
                executorManual = model
            }
        }
        onMultiConfigChange()
    }
    fun setRoleModel(roleId: String, rawModel: String) {
        val model = rawModel.trim()
        if (model.isEmpty()) return
        when (roleId) {
            "planner" -> {
                session.maPlannerProvider = plannerProvider
                session.maPlannerModel = model
                plannerModel = model
                plannerManual = model
            }
            "reviewer" -> {
                session.maReviewerProvider = reviewerProvider
                session.maReviewerModel = model
                reviewerModel = model
                reviewerManual = model
            }
            else -> {
                session.maExecutorProvider = executorProvider
                session.maExecutorModel = model
                executorModel = model
                executorManual = model
            }
        }
        onMultiConfigChange()
    }
    var mode by remember { mutableStateOf(settings.approvalMode) }
    var alwaysAllowed by remember {
        mutableStateOf(settings.alwaysAllowedTools) }
    var toolOutputLimit by remember {
        mutableStateOf(settings.toolOutputLimit) }
    var frugalCommands by remember {
        mutableStateOf(settings.frugalCommands) }
    var historyLimit by remember {
        mutableStateOf(settings.historyLimit) }
    var toolStepLimit by remember {
        mutableStateOf(settings.toolStepLimit) }
    // Hidup mengikuti pilihan di dialog ini, bukan nilai
    // statis saat dialog dibuka.
    val nextRequestChars = remember(
        toolOutputLimit, historyLimit, history.size
    ) {
        aiNextRequestChars(
            history, settings, systemChars,
            toolOutputLimit, historyLimit)
    }
    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text("Chat Settings") },
        text = {
            Column(
                Modifier.verticalScroll(rememberScrollState()),
                verticalArrangement = Arrangement.spacedBy(10.dp)
            ) {
                MJRSectionHeader(
                    "Multi Agent", Icons.Outlined.Groups,
                    MJRAccent.Purple
                )
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Text("Multi Agent chat ini",
                        Modifier.weight(1f),
                        style = MaterialTheme.typography.bodyMedium,
                        fontWeight = FontWeight.Bold)
                    Switch(checked = multiOn,
                        onCheckedChange = {
                            multiOn = it
                            onToggleMulti(it)
                        })
                }
                Text(
                    "OFF = satu model persis seperti biasa. " +
                        "ON = Perencana menyusun rencana " +
                        "bernomor (satu request tanpa tool), " +
                        "Eksekutor menjalankan dengan tool, " +
                        "Reviewer memberi vonis LOLOS / PERLU " +
                        "PERBAIKAN (satu request tanpa tool" +
                        (if (toolStepLimit == 0) {
                            ", tanpa batas putaran sampai " +
                                "LOLOS / final / Stop"
                        } else {
                            ", maks 2 putaran review"
                        }) + "). Tiap peran " +
                        "bisa provider/model beda dari provider " +
                        "tersimpan; API key per provider tidak " +
                        "ditampilkan. On/off di tengah chat " +
                        "berlaku loop berikutnya, checkpoint " +
                        "+ history utuh. Ganti model peran " +
                        "saat checkpoint terputus berlaku " +
                        "untuk Lanjutkan peran itu saja. " +
                        "Chat baru mengikuti toggle + " +
                        "konfigurasi terakhir ini.",
                    style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme
                        .onSurfaceVariant)
                AIRolePicker(
                    settings = settings,
                    title = "Perencana",
                    subtitle = "Rencana bernomor, tanpa tool. " +
                        "Boleh dimatikan.",
                    canToggle = true, on = plannerOn,
                    onToggle = {
                        plannerOn = it
                        session.maPlannerOn = it
                        onMultiConfigChange()
                    },
                    provider = plannerProvider,
                    model = plannerModel,
                    manual = plannerManual,
                    onManualChange = { plannerManual = it },
                    onProvider = {
                        setRoleProvider("planner", it) },
                    onModel = { setRoleModel("planner", it) },
                    warning = null
                )
                AIRolePicker(
                    settings = settings,
                    title = "Eksekutor",
                    subtitle = "Menjalankan tugas dengan tool " +
                        "(run_script/save_file/save_script/" +
                        "web/panel). Wajib, tidak bisa " +
                        "dimatikan, wajib mendukung tool " +
                        "calling.",
                    canToggle = false, on = true,
                    onToggle = {},
                    provider = executorProvider,
                    model = executorModel,
                    manual = executorManual,
                    onManualChange = { executorManual = it },
                    onProvider = {
                        setRoleProvider("executor", it) },
                    onModel = { setRoleModel("executor", it) },
                    warning = aiExecutorToolWarning(
                        executorProvider, executorModel)
                )
                AIRolePicker(
                    settings = settings,
                    title = "Reviewer",
                    subtitle = "Vonis LOLOS / PERLU " +
                        "PERBAIKAN, tanpa tool. Boleh " +
                        "dimatikan.",
                    canToggle = true, on = reviewerOn,
                    onToggle = {
                        reviewerOn = it
                        session.maReviewerOn = it
                        onMultiConfigChange()
                    },
                    provider = reviewerProvider,
                    model = reviewerModel,
                    manual = reviewerManual,
                    onManualChange = { reviewerManual = it },
                    onProvider = {
                        setRoleProvider("reviewer", it) },
                    onModel = { setRoleModel("reviewer", it) },
                    warning = null
                )
                Text("Usage per peran chat ini",
                    style = MaterialTheme.typography.bodyMedium,
                    fontWeight = FontWeight.Bold)
                if (session.maUsage.isEmpty()) {
                    Text(
                        "Belum ada usage per peran di chat " +
                            "ini. Angka hanya dari field " +
                            "usage resmi server; request " +
                            "gagal/tanpa usage ditandai tidak " +
                            "dilaporkan, tidak ditebak.",
                        style = MaterialTheme.typography
                            .bodySmall,
                        color = MaterialTheme.colorScheme
                            .onSurfaceVariant)
                } else {
                    for (entry in session.maUsage) {
                        val u = entry.usage
                        val providerName = AI_PROVIDERS
                            .firstOrNull {
                                it.id == entry.provider
                            }?.name ?: entry.provider
                        val unreported = if (u.size > 6 &&
                            u[6] > 0
                        ) {
                            ", ${u[6]} request tidak " +
                                "dilaporkan server"
                        } else ""
                        Text(
                            aiRoleName(entry.role) + " · " +
                                providerName + " · " +
                                entry.model + ": total " +
                                aiFullNumber(u[0]) +
                                " (input " +
                                aiFullNumber(u[1]) +
                                ", cached " +
                                aiFullNumber(u[2]) +
                                ", output " +
                                aiFullNumber(u[3]) + ", " +
                                u[4] + " request" +
                                unreported + ")",
                            style = MaterialTheme.typography
                                .bodySmall,
                            color = MaterialTheme.colorScheme
                                .onSurfaceVariant)
                    }
                }
                HorizontalDivider()
                MJRSectionHeader(
                    "Persetujuan perintah",
                    Icons.Outlined.VerifiedUser, MJRAccent.Green
                )
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    AIChip("Tanya dulu", active = mode == "ask",
                        icon = Icons.Outlined.VerifiedUser,
                        accent = MJRAccent.Green) {
                        mode = "ask"; settings.approvalMode = "ask"
                    }
                    AIChip("Gas sendiri", active = mode == "auto",
                        icon = Icons.Outlined.Bolt,
                        accent = MJRAccent.Amber) {
                        mode = "auto"; settings.approvalMode = "auto"
                    }
                }
                Text(
                    if (mode == "auto") "AI menjalankan perintah tanpa " +
                        "bertanya. Hati-hati: aksesnya root di server target."
                    else "Setiap alat (run_script, web_search, " +
                        "web_fetch, browser_action, browser_*, " +
                        "cpanel_action, " +
                        "directadmin_action, plesk_action, " +
                        "cloudflare_action) muncul kartu " +
                        "persetujuan. Pilih tanya setiap kali atau " +
                        "Selalu izinkan tool ini — berlaku per tool.",
                    style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant)
                MJRSectionHeader(
                    "Tool selalu diizinkan",
                    Icons.Outlined.Construction, MJRAccent.Gray
                )
                if (alwaysAllowed.isEmpty()) {
                    Text("Belum ada. Semua tool ditanya setiap kali.",
                        style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant)
                } else {
                    for (tool in alwaysAllowed) {
                        Row(verticalAlignment = Alignment.CenterVertically) {
                            MJRPlainIcon(
                                mjrToolIconSpec(tool).first,
                                mjrToolIconSpec(tool).second
                            )
                            Spacer(Modifier.width(8.dp))
                            Text(tool, Modifier.weight(1f),
                                fontFamily = FontFamily.Monospace)
                            TextButton(onClick = {
                                alwaysAllowed =
                                    alwaysAllowed.filter { it != tool }
                                settings.alwaysAllowedTools = alwaysAllowed
                            }) {
                                Icon(
                                    Icons.Outlined.Block,
                                    contentDescription = null,
                                    modifier = Modifier.size(16.dp)
                                )
                                Spacer(Modifier.width(6.dp))
                                Text("Cabut")
                            }
                        }
                    }
                    TextButton(onClick = {
                        alwaysAllowed = emptyList()
                        settings.alwaysAllowedTools = emptyList()
                    }) {
                        Icon(
                            Icons.Outlined.RestartAlt,
                            contentDescription = null,
                            modifier = Modifier.size(16.dp)
                        )
                        Spacer(Modifier.width(6.dp))
                        Text("Reset: tanya lagi semua tool")
                    }
                }
                MJRSectionHeader(
                    "Hemat Token",
                    Icons.Outlined.BarChart, MJRAccent.Purple
                )
                Text("Batas output tool ke model (karakter)",
                    style = MaterialTheme.typography.bodyMedium)
                Row(horizontalArrangement =
                    Arrangement.spacedBy(8.dp)) {
                    for (value in listOf(2000, 4000, 12000, 30000)) {
                        AIChip(aiGroupedNumber(value),
                            active = toolOutputLimit == value) {
                            toolOutputLimit = value
                            settings.toolOutputLimit = value
                        }
                    }
                }
                Text(
                    "Per hasil tool yang dikirim ke model " +
                        "(run_script, web_fetch, panel, browser). " +
                        "Kartu di layar tetap output utuh; yang " +
                        "dikirim dipotong awal+akhir dengan " +
                        "penanda, model bisa minta potongan " +
                        "spesifik. Default hemat 4.000 berlaku " +
                        "juga bila belum pernah diatur.",
                    style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant)
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Text("Perintah hemat output",
                        Modifier.weight(1f),
                        style = MaterialTheme.typography.bodyMedium)
                    Switch(checked = frugalCommands,
                        onCheckedChange = {
                            frugalCommands = it
                            settings.frugalCommands = it
                        })
                }
                Text(
                    "System prompt menyuruh model selalu " +
                        "membatasi output perintah: head/tail/" +
                        "grep -n/wc -l/sed rentang, cek ukuran " +
                        "dulu, hindari cat file besar dan " +
                        "journalctl tanpa -n.",
                    style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant)
                Text("History terkirim ke model",
                    style = MaterialTheme.typography.bodyMedium)
                Row(horizontalArrangement =
                    Arrangement.spacedBy(8.dp)) {
                    for ((value, label) in listOf(
                        10 to "10", 20 to "20", 40 to "40",
                        0 to "Semua")) {
                        AIChip(label,
                            active = historyLimit == value) {
                            historyLimit = value
                            settings.historyLimit = value
                        }
                    }
                }
                Text(
                    "Pesan lebih lama tidak dikirim; diganti " +
                        "ringkasan mekanis lokal (perkiraan, " +
                        "dibuat di HP tanpa memanggil model) " +
                        "berisi tool yang sudah dijalankan + " +
                        "hasil akhirnya pendek, supaya model " +
                        "tidak mengulang tool. Output tool lama " +
                        "yang masih terkirim dipotong maks 1.000 " +
                        "karakter kecuali tool terakhir. " +
                        "Default 20 pesan.",
                    style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant)
                if (nextRequestChars > 0) {
                    Text(
                        "Perkiraan request berikutnya: ±" +
                            aiGroupedNumber(nextRequestChars) +
                            " karakter · ±" +
                            aiGroupedNumber(
                                (nextRequestChars + 3) / 4) +
                            " token. Ini perkiraan lokal kasar " +
                            "(karakter/4); usage resmi tetap " +
                            "hanya angka dari server.",
                        style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme
                            .onSurfaceVariant)
                }
                Text(
                    "Semua berlaku request berikutnya tanpa " +
                        "restart. Chat baru untuk topik baru " +
                        "tetap cara paling hemat; tombol Chat " +
                        "Baru ada di header dan banner chat " +
                        "panjang.",
                    style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant)
                MJRSectionHeader(
                    "Batas Langkah Tool",
                    Icons.Outlined.Terminal, MJRAccent.Teal
                )
                Row(horizontalArrangement =
                    Arrangement.spacedBy(8.dp)) {
                    for ((value, label) in listOf(
                        0 to "Tanpa batas", 25 to "25",
                        50 to "50", 100 to "100")) {
                        AIChip(label,
                            active = toolStepLimit == value) {
                            toolStepLimit = value
                            settings.toolStepLimit = value
                        }
                    }
                }
                Text(
                    if (toolStepLimit == 0) {
                        "Default. Loop tool chat satu model " +
                            "dan Eksekutor Multi Agent jalan " +
                            "terus sampai model selesai atau " +
                            "kamu menekan Stop; tidak ada " +
                            "banner batas langkah. Reviewer " +
                            "juga tanpa batas putaran sampai " +
                            "LOLOS / vonis final / Stop — " +
                            "putaran identik tanpa perubahan " +
                            "diberi catatan sistem ke " +
                            "Eksekutor untuk mengubah " +
                            "pendekatan, bukan dihentikan. " +
                            "Checkpoint tetap tersimpan tiap " +
                            "langkah dan loop tetap jalan di " +
                            "background (foreground service). " +
                            "Perhatikan token: tugas yang " +
                            "berputar-putar tetap memakai " +
                            "token sampai kamu Stop."
                    } else {
                        "Loop tool berhenti sesudah " +
                            "$toolStepLimit langkah model " +
                            "dalam satu putaran (chat satu " +
                            "model / Eksekutor), lalu banner " +
                            "Lanjutkan untuk meneruskan dari " +
                            "checkpoint. Reviewer Multi Agent " +
                            "maks 2 putaran review. Berlaku " +
                            "langkah berikutnya, termasuk " +
                            "loop yang sedang jalan."
                    },
                    style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant)
                TextButton(onClick = {
                    settings.saveUsage(LongArray(7))
                }) {
                    Icon(
                        Icons.Outlined.BarChart,
                        contentDescription = null,
                        modifier = Modifier.size(16.dp)
                    )
                    Spacer(Modifier.width(6.dp))
                    Text("Reset Total Token Semua Chat")
                }
            }
        },
        confirmButton = {
            TextButton(onClick = onDismiss) { Text("Tutup") }
        }
    )
}

// Picker provider+model satu peran Multi Agent, dari
// provider tersimpan (Model Settings). Key provider hanya
// dicek ada/tidak, tidak pernah ditampilkan. Model dari
// daftar tersimpan provider itu, atau manual.
@Composable
private fun AIRolePicker(
    settings: AISettings,
    title: String, subtitle: String,
    canToggle: Boolean, on: Boolean,
    onToggle: (Boolean) -> Unit,
    provider: String, model: String,
    manual: String, onManualChange: (String) -> Unit,
    onProvider: (String) -> Unit,
    onModel: (String) -> Unit,
    warning: String?
) {
    val roleSettings = settings.forRole(provider, "")
    val models = if (model.isNotBlank() &&
        model !in roleSettings.models
    ) {
        listOf(model) + roleSettings.models
    } else {
        roleSettings.models
    }
    val hasKey = roleSettings.apiKey.isNotBlank()
    Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Column(Modifier.weight(1f)) {
                Text(title, fontWeight = FontWeight.Bold,
                    style = MaterialTheme.typography.bodyMedium)
                Text(subtitle,
                    style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme
                        .onSurfaceVariant)
            }
            if (canToggle) {
                Switch(checked = on, onCheckedChange = onToggle)
            } else {
                Text("Wajib",
                    style = MaterialTheme.typography.labelSmall,
                    fontWeight = FontWeight.Bold,
                    color = MJRAccent.Purple)
            }
        }
        if (canToggle && !on) {
            Text("Peran ini off: tidak dipanggil. " +
                "Konfigurasi di bawah tetap disimpan.",
                style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme
                    .onSurfaceVariant)
        }
        Row(
            Modifier.horizontalScroll(rememberScrollState()),
            horizontalArrangement = Arrangement.spacedBy(8.dp)
        ) {
            for (preset in AI_PROVIDERS) {
                AIChip(preset.name,
                    active = provider == preset.id) {
                    onProvider(preset.id)
                }
            }
        }
        if (models.isEmpty()) {
            Text("Belum ada model tersimpan untuk provider " +
                "ini. Isi manual di bawah atau tambah di " +
                "Model Settings.",
                style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme
                    .onSurfaceVariant)
        } else {
            Row(
                Modifier.horizontalScroll(rememberScrollState()),
                horizontalArrangement =
                    Arrangement.spacedBy(8.dp)
            ) {
                for (name in models) {
                    AIChip(name, active = name == model) {
                        onModel(name)
                    }
                }
            }
        }
        Row(verticalAlignment = Alignment.CenterVertically) {
            OutlinedTextField(
                value = manual, onValueChange = onManualChange,
                label = { Text("Model manual $title") },
                singleLine = true,
                modifier = Modifier.weight(1f))
            Spacer(Modifier.width(8.dp))
            Button(
                enabled = manual.isNotBlank() &&
                    manual.trim() != model,
                onClick = { onModel(manual) }
            ) { Text("Pakai") }
        }
        Text(
            if (hasKey) {
                "API key provider ini tersimpan " +
                    "(tidak ditampilkan)."
            } else {
                "API key provider ini belum diisi — isi " +
                    "di Model Settings dengan memilih " +
                    "provider ini, kalau tidak peran ini " +
                    "berhenti dengan banner error saat " +
                    "gilirannya."
            },
            style = MaterialTheme.typography.bodySmall,
            color = if (hasKey) {
                MaterialTheme.colorScheme.onSurfaceVariant
            } else {
                Color(0xFFFB8C00)
            })
        if (warning != null) {
            Row(
                horizontalArrangement =
                    Arrangement.spacedBy(6.dp),
                verticalAlignment = Alignment.CenterVertically
            ) {
                MJRPlainIcon(Icons.Outlined.Warning,
                    MJRAccent.Amber, size = 16)
                Text(warning,
                    style = MaterialTheme.typography.bodySmall,
                    color = Color(0xFFFB8C00),
                    modifier = Modifier.weight(1f))
            }
        }
    }
}

@Composable
private fun AISkillsDialog(
    settings: AISettings, initialActiveIds: List<String>,
    onActiveChange: (List<String>) -> Unit, onDismiss: () -> Unit
) {
    val skills = remember { mutableStateListOf<AISkill>() }
    val activeIds = remember {
        mutableStateListOf<String>().apply { addAll(initialActiveIds) }
    }
    var name by remember { mutableStateOf("") }
    var instruction by remember { mutableStateOf("") }
    var editing by remember { mutableStateOf<AISkill?>(null) }
    var editName by remember { mutableStateOf("") }
    var editInstruction by remember { mutableStateOf("") }
    var editEnabled by remember { mutableStateOf(true) }
    LaunchedEffect(Unit) { skills.addAll(settings.skills()) }
    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text("Skills") },
        text = {
            LazyColumn(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                item {
                    Text("Toggle = skill aktif di chat ini saja, " +
                        "kelihatan di chip Skills composer. Skill baru " +
                        "otomatis aktif di chat ini; chat baru mengikuti " +
                        "skill enabled global.",
                        style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant)
                }
                if (skills.isEmpty()) {
                    item {
                        MJREmptyState(
                            title = "Belum ada skill",
                            icon = Icons.Outlined.AutoAwesome,
                            accent = MJRAccent.Purple,
                            message = "Tambah di bawah, mis. "
                                + "\"Jawab singkat\"."
                        )
                    }
                }
                items(skills, key = { it.id }) { skill ->
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        MJRIconTile(
                            Icons.Outlined.AutoAwesome,
                            MJRAccent.Purple, size = 38
                        )
                        Spacer(Modifier.width(10.dp))
                        Column(Modifier.weight(1f)) {
                            Text(skill.name, fontWeight = FontWeight.Bold)
                            Text(skill.instruction,
                                style = MaterialTheme.typography.bodySmall,
                                color = MaterialTheme.colorScheme
                                    .onSurfaceVariant)
                            Row {
                                TextButton(onClick = {
                                    editing = skill
                                    editName = skill.name
                                    editInstruction = skill.instruction
                                    editEnabled = skill.enabled
                                }) {
                                    Icon(
                                        Icons.Outlined.Edit,
                                        contentDescription = null,
                                        modifier = Modifier.size(16.dp)
                                    )
                                    Spacer(Modifier.width(6.dp))
                                    Text("Edit")
                                }
                                TextButton(onClick = {
                                    skills.removeAll { it.id == skill.id }
                                    activeIds.remove(skill.id)
                                    settings.saveSkills(skills)
                                    onActiveChange(activeIds.toList())
                                }) {
                                    Icon(Icons.Outlined.Delete, contentDescription = null, modifier = Modifier.size(16.dp))
                                    Spacer(Modifier.width(6.dp))
                                    Text("Hapus")
                                }
                            }
                        }
                        Switch(
                            checked = skill.id in activeIds,
                            onCheckedChange = { v ->
                                if (v) {
                                    if (skill.id !in activeIds) {
                                        activeIds.add(skill.id)
                                    }
                                } else {
                                    activeIds.remove(skill.id)
                                }
                                onActiveChange(activeIds.toList())
                            })
                    }
                }
                item {
                    OutlinedTextField(name, { name = it },
                        label = { Text("Nama skill custom") }, leadingIcon = { MJRPlainIcon(Icons.Outlined.Label, MJRAccent.Purple) },
                        singleLine = true,
                        modifier = Modifier.fillMaxWidth())
                }
                item {
                    OutlinedTextField(instruction, { instruction = it },
                        label = { Text("Instruksi") }, leadingIcon = { MJRPlainIcon(Icons.Outlined.Article, MJRAccent.Indigo) },
                        modifier = Modifier.fillMaxWidth())
                }
                item {
                    Button(onClick = {
                        if (name.isNotBlank() &&
                            instruction.isNotBlank()) {
                            val skill = AISkill(name = name.trim(),
                                instruction = instruction.trim())
                            skills.add(skill)
                            activeIds.add(skill.id)
                            settings.saveSkills(skills)
                            onActiveChange(activeIds.toList())
                            name = ""; instruction = ""
                        }
                    }) {
                        Icon(Icons.Outlined.Add, contentDescription = null, modifier = Modifier.size(16.dp))
                        Spacer(Modifier.width(6.dp))
                        Text("Tambah")
                    }
                }
            }
        },
        confirmButton = {
            TextButton(onClick = onDismiss) { Text("Tutup") }
        }
    )
    editing?.let { skill ->
        AlertDialog(
            onDismissRequest = { editing = null },
            title = { Text("Edit Skill") },
            text = {
                Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    OutlinedTextField(editName, { editName = it },
                        label = { Text("Nama") }, leadingIcon = { MJRPlainIcon(Icons.Outlined.Label, MJRAccent.Blue) }, singleLine = true,
                        modifier = Modifier.fillMaxWidth())
                    OutlinedTextField(editInstruction,
                        { editInstruction = it },
                        label = { Text("Instruksi") }, leadingIcon = { MJRPlainIcon(Icons.Outlined.Article, MJRAccent.Indigo) },
                        modifier = Modifier.fillMaxWidth())
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Text("Enabled global (chat baru)",
                            Modifier.weight(1f))
                        Switch(checked = editEnabled,
                            onCheckedChange = { editEnabled = it })
                    }
                }
            },
            confirmButton = {
                Button(onClick = {
                    if (editName.isNotBlank() &&
                        editInstruction.isNotBlank()) {
                        val idx = skills.indexOfFirst { it.id == skill.id }
                        if (idx >= 0) {
                            skills[idx] = skill.copy(
                                name = editName.trim(),
                                instruction = editInstruction.trim(),
                                enabled = editEnabled)
                            settings.saveSkills(skills)
                        }
                    }
                    editing = null
                }) {
                    Icon(Icons.Outlined.Check, contentDescription = null, modifier = Modifier.size(16.dp))
                    Spacer(Modifier.width(6.dp))
                    Text("Simpan")
                }
            },
            dismissButton = {
                TextButton(onClick = { editing = null }) {
                    Text("Batal")
                }
            }
        )
    }
}

@Composable
private fun AIUsageDialog(
    usage: LongArray, all: LongArray,
    roleUsage: List<AIRoleUsage> = emptyList(),
    onDismiss: () -> Unit
) {
    fun rows(u: LongArray): List<Pair<String, String>> {
        val out = mutableListOf(
            "Total" to aiFullNumber(u[0]),
            "Input" to aiFullNumber(u[1]),
            "Cached Input" to aiFullNumber(u[2]),
            "Output" to aiFullNumber(u[3]),
            "Requests" to u[4].toString(),
            "Konteks terakhir" to aiFullNumber(u[5])
        )
        if (u.size > 6 && u[6] > 0) {
            out.add("Tidak dilaporkan server" to
                "${u[6]} request")
        }
        return out
    }
    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text("Token Usage") },
        text = {
            Column(
                Modifier.verticalScroll(rememberScrollState()),
                verticalArrangement = Arrangement.spacedBy(8.dp)
            ) {
                MJRSectionHeader(
                    "Chat ini", Icons.Outlined.ChatBubbleOutline,
                    MJRAccent.Purple
                )
                if (usage[4] == 0L &&
                    (usage.size <= 6 || usage[6] == 0L)) {
                    Text("Belum ada data usage dari server untuk " +
                        "chat ini (sesi lama atau belum ada request).",
                        style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme
                            .onSurfaceVariant)
                } else {
                    for ((label, value) in rows(usage)) {
                        Row(
                            Modifier.fillMaxWidth(),
                            verticalAlignment = Alignment.CenterVertically
                        ) {
                            MJRPlainIcon(
                                when (label) {
                                    "Total" -> Icons.Outlined.Functions
                                    "Input" ->
                                        Icons.Outlined.ArrowDownward
                                    "Cached Input" ->
                                        Icons.Outlined.Storage
                                    "Output" ->
                                        Icons.Outlined.ArrowUpward
                                    "Requests" ->
                                        Icons.Outlined.SwapHoriz
                                    "Konteks terakhir" ->
                                        Icons.Outlined.Article
                                    else -> Icons.Outlined.HelpOutline
                                },
                                MJRAccent.Purple, size = 18
                            )
                            Spacer(Modifier.width(8.dp))
                            Text(label, Modifier.weight(1f))
                            Text(value, color = MaterialTheme
                                .colorScheme.onSurfaceVariant)
                        }
                    }
                }
                if (roleUsage.isNotEmpty()) {
                    HorizontalDivider()
                    MJRSectionHeader(
                        "Per peran (Multi Agent)",
                        Icons.Outlined.Groups, MJRAccent.Purple
                    )
                    for (entry in roleUsage) {
                        val u = entry.usage
                        val providerName = AI_PROVIDERS
                            .firstOrNull {
                                it.id == entry.provider
                            }?.name ?: entry.provider
                        val unreported = if (u.size > 6 &&
                            u[6] > 0
                        ) {
                            " · ${u[6]} request tidak " +
                                "dilaporkan server"
                        } else ""
                        Row(
                            Modifier.fillMaxWidth(),
                            verticalAlignment =
                                Alignment.CenterVertically
                        ) {
                            MJRPlainIcon(
                                Icons.Outlined.Groups,
                                MJRAccent.Purple, size = 18
                            )
                            Spacer(Modifier.width(8.dp))
                            Column(Modifier.weight(1f)) {
                                Text(
                                    aiRoleName(entry.role) +
                                        " · " + providerName +
                                        " · " + entry.model,
                                    fontWeight =
                                        FontWeight.Bold,
                                    style = MaterialTheme
                                        .typography.bodySmall)
                                Text(
                                    "Input " +
                                        aiFullNumber(u[1]) +
                                        " · Cached " +
                                        aiFullNumber(u[2]) +
                                        " · Output " +
                                        aiFullNumber(u[3]) +
                                        " · " + u[4] +
                                        " request" + unreported,
                                    style = MaterialTheme
                                        .typography.bodySmall,
                                    color = MaterialTheme
                                        .colorScheme
                                        .onSurfaceVariant)
                            }
                            Text(aiFullNumber(u[0]),
                                fontWeight = FontWeight.Bold)
                        }
                    }
                    Text(
                        "Rincian per peran dari usage resmi " +
                            "server tiap request peran; total " +
                            "chat di atas adalah jumlahnya " +
                            "bersama request satu model. " +
                            "Request gagal/tanpa usage hanya " +
                            "ditandai tidak dilaporkan, token " +
                            "tidak ditebak dan tidak dobel.",
                        style = MaterialTheme.typography
                            .bodySmall,
                        color = MaterialTheme.colorScheme
                            .onSurfaceVariant)
                }
                HorizontalDivider()
                MJRSectionHeader(
                    "Semua chat", Icons.Outlined.Forum,
                    MJRAccent.Indigo
                )
                for ((label, value) in rows(all)) {
                    Row(
                        Modifier.fillMaxWidth(),
                        verticalAlignment = Alignment.CenterVertically
                    ) {
                        MJRPlainIcon(
                            when (label) {
                                "Total" -> Icons.Outlined.Functions
                                "Input" -> Icons.Outlined.ArrowDownward
                                "Cached Input" -> Icons.Outlined.Storage
                                "Output" -> Icons.Outlined.ArrowUpward
                                "Requests" -> Icons.Outlined.SwapHoriz
                                "Konteks terakhir" ->
                                    Icons.Outlined.Article
                                else -> Icons.Outlined.HelpOutline
                            },
                            MJRAccent.Purple, size = 18
                        )
                        Spacer(Modifier.width(8.dp))
                        Text(label, Modifier.weight(1f))
                        Text(value, color = MaterialTheme
                            .colorScheme.onSurfaceVariant)
                    }
                }
                Text("Angka hanya dari field usage resmi server per " +
                    "request, diakumulasi per chat. Request yang " +
                    "tidak dilaporkan server tokennya tidak " +
                    "dihitung dan tidak diestimasi lokal.",
                    style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant)
            }
        },
        confirmButton = {
            TextButton(onClick = onDismiss) { Text("Tutup") }
        }
    )
}
