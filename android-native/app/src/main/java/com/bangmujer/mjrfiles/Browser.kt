package com.bangmujer.mjrfiles

import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.content.Intent
import android.content.SharedPreferences
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.net.Uri
import android.util.Base64
import android.view.MotionEvent
import android.view.ViewGroup
import android.webkit.CookieManager
import android.webkit.JavascriptInterface
import android.webkit.WebChromeClient
import android.webkit.WebResourceError
import android.webkit.WebResourceRequest
import android.webkit.WebView
import android.webkit.WebViewClient
import android.widget.ImageView
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.outlined.ArrowBack
import androidx.compose.material.icons.automirrored.outlined.ArrowForward
import androidx.compose.material.icons.filled.Stop
import androidx.compose.material.icons.outlined.Add
import androidx.compose.material.icons.outlined.BookmarkBorder
import androidx.compose.material.icons.outlined.Close
import androidx.compose.material.icons.outlined.Code
import androidx.compose.material.icons.outlined.ContentCopy
import androidx.compose.material.icons.outlined.Delete
import androidx.compose.material.icons.outlined.Dns
import androidx.compose.material.icons.outlined.Download
import androidx.compose.material.icons.outlined.Explore
import androidx.compose.material.icons.outlined.History
import androidx.compose.material.icons.outlined.Language
import androidx.compose.material.icons.outlined.PhotoCamera
import androidx.compose.material.icons.outlined.Refresh
import androidx.compose.material.icons.outlined.Search
import androidx.compose.material.icons.outlined.Settings
import androidx.compose.material.icons.outlined.Share
import androidx.compose.material.icons.outlined.StopCircle
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.Card
import androidx.compose.material3.Checkbox
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.FilterChip
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.SegmentedButton
import androidx.compose.material3.SegmentedButtonDefaults
import androidx.compose.material3.SingleChoiceSegmentedButtonRow
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.viewinterop.AndroidView
import androidx.security.crypto.EncryptedSharedPreferences
import androidx.security.crypto.MasterKey
import kotlinx.coroutines.CancellableContinuation
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeoutOrNull
import org.json.JSONArray
import org.json.JSONObject
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.FileOutputStream
import java.net.HttpURLConnection
import java.net.URL
import java.net.URLEncoder
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import java.util.UUID
import kotlin.coroutines.resume
import kotlin.coroutines.resumeWithException

// MARK: - Browser gabungan MJR Files (v0.3.72)
//
// Dua mode, satu permukaan (BrowserSheet + tool AI browser_*):
// - Lokal: tab WebView di HP ini. Cookie persisten lewat
//   CookieManager bawaan WebView (login user sendiri tetap
//   tersimpan antar buka app). Tab/bookmark/history/mode
//   persisten di SharedPreferences biasa; endpoint+token
//   Remote VPS di EncryptedSharedPreferences (pola AppStore).
// - Remote VPS: klien HTTP ke backend/browser_server.py
//   (Chromium di VPS). Belum terkonfigurasi / tidak
//   terjangkau = layar setup jujur + perintah install yang
//   bisa disalin, tidak pernah pura-pura jalan.
//
// HAR lokal: hook JavaScript fetch + XMLHttpRequest yang
// disuntik ke halaman (evaluateJavascript) + bridge
// addJavascriptInterface, plus entri navigasi dokumen dari
// WebViewClient. Batas jujur: request yang terjadi sebelum
// hook terpasang (muatan awal halaman), request dari
// service worker / iframe beda origin / WebSocket, dan
// header yang tidak terekspos JS (mis. Cookie terlarang
// dibaca JS) TIDAK tertangkap. Body dibatasi 256 KB,
// konten binary dilewati (penanda di body).
//
// Keamanan tool: browser_type menolak field
// password/kartu/OTP; hasil tool menyensor nilai header
// Authorization/Cookie dan token Bearer. Script Python/PHP
// hasil generate BISA berisi header rahasia itu apa adanya
// supaya bisa jalan — dialog preview memperingatkan, dan
// hasil tool tidak pernah menggemakan isinya.

const val BROWSER_MODE_LOCAL = "lokal"
const val BROWSER_MODE_REMOTE = "remote"

private const val BROWSER_BODY_CAP = 256 * 1024
private const val BROWSER_UA =
    "Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 " +
        "(KHTML, like Gecko) Chrome/120.0 Mobile Safari/537.36"

data class BrowserTabInfo(
    val id: String,
    var url: String = "",
    var title: String = ""
)

data class BrowserBookmark(val url: String, val title: String)

data class BrowserHistoryEntry(
    val url: String, val title: String, val visitedAt: Long
)

data class BrowserHarEntry(
    val id: String = UUID.randomUUID().toString(),
    val startedAtMs: Long = System.currentTimeMillis(),
    val timeMs: Long = 0,
    val method: String = "GET",
    val url: String = "",
    val status: Int = 0,
    val statusText: String = "",
    val requestHeaders: List<Pair<String, String>> = emptyList(),
    val requestBody: String = "",
    val requestMime: String = "",
    val responseHeaders: List<Pair<String, String>> = emptyList(),
    val responseBody: String = "",
    val responseMime: String = "",
    // fetch | xhr | document | remote
    val resourceType: String = "xhr",
    val note: String = ""
)

data class BrowserRemoteTab(
    val id: String, val url: String, val title: String
)

/** Alamat ketikan user -> URL: URL http(s) apa adanya,
 *  domain polos jadi https (localhost/IP LAN jadi http),
 *  sisanya pencarian DuckDuckGo. */
fun browserNormalizeAddress(raw: String): String {
    val text = raw.trim()
    if (text.isEmpty()) return ""
    val lower = text.lowercase()
    if (lower.startsWith("http://") ||
        lower.startsWith("https://")
    ) {
        return text
    }
    val looksLikeHost = !text.contains(' ') &&
        (text.contains('.') || text.contains(':')) &&
        !text.contains('?')
    if (looksLikeHost) {
        val host = text.substringBefore('/')
            .substringBefore(':').lowercase()
        val isLocal = host == "localhost" ||
            host.startsWith("127.") || host.startsWith("192.168.") ||
            host.startsWith("10.") ||
            Regex("^172\\.(1[6-9]|2\\d|3[01])\\.")
                .containsMatchIn(host)
        return (if (isLocal) "http://" else "https://") + text
    }
    return "https://duckduckgo.com/?q=" +
        URLEncoder.encode(text, "UTF-8")
}

/** Sensor nilai rahasia di teks hasil tool (header
 *  Authorization/Cookie + token Bearer). Isi file HAR /
 *  script Python/PHP TIDAK disensor (peringatan di UI), hanya
 *  teks yang kembali ke model / tampil ringkas. */
fun browserRedactSecrets(text: String): String {
    var out = text
    out = Regex(
        "(?i)(authorization|cookie|set-cookie|x-api-key|" +
            "api-key)\\s*[:=]\\s*[^\\s,;\"']+"
    ).replace(out) { m -> m.groupValues[1] + ": •••" }
    out = Regex("(?i)Bearer\\s+[A-Za-z0-9._~+/=-]{8,}")
        .replace(out, "Bearer •••")
    return out
}

fun browserIsSensitiveFieldHint(text: String): Boolean {
    val t = text.lowercase()
    return listOf(
        "password", "passwd", "one-time-code", "otp",
        "cc-number", "cc-csc", "card-number", "cvv", "cvc"
    ).any { t.contains(it) }
}

object BrowserStore {
    private var appContext: Context? = null
    var store: AppStore? = null
        private set
    private var plain: SharedPreferences? = null
    private var secure: SharedPreferences? = null
    private var loaded = false

    var mode by mutableStateOf(BROWSER_MODE_LOCAL)
    val tabs = mutableStateListOf<BrowserTabInfo>()
    var activeTabId by mutableStateOf("")
    val bookmarks = mutableStateListOf<BrowserBookmark>()
    val history = mutableStateListOf<BrowserHistoryEntry>()
    var loading by mutableStateOf(false)
    var progress by mutableStateOf(0)
    var statusText by mutableStateOf("")
    // Naik tiap perubahan tab/url/judul supaya UI membaca
    // ulang field non-state BrowserTabInfo.
    var tick by mutableStateOf(0)

    // HAR
    var harRecording by mutableStateOf(false)
    val harEntries = mutableStateListOf<BrowserHarEntry>()
    var harStartedAtMs by mutableStateOf(0L)

    // Remote VPS
    var remoteEndpoint by mutableStateOf("")
    var remoteToken by mutableStateOf("")
    val remoteTabs = mutableStateListOf<BrowserRemoteTab>()
    var remoteActiveTabId by mutableStateOf("")
    var remoteStatus by mutableStateOf("")
    var remoteScreenshot by mutableStateOf<Bitmap?>(null)
    var remoteBusy by mutableStateOf(false)
    var remoteStepText by mutableStateOf("")

    // Aktivitas AI di browser (banner Hentikan/Ambil Alih).
    var aiActive by mutableStateOf(false)
    var aiStepText by mutableStateOf("")
    var aiStopRequested by mutableStateOf(false)

    private val webViews = mutableMapOf<String, WebView>()
    private val navWaiters =
        mutableMapOf<String, CancellableContinuation<Unit>>()
    private val navStartedAt = mutableMapOf<String, Long>()

    val context: Context
        get() = appContext ?: throw IllegalStateException(
            "Browser belum diinisialisasi. Buka menu Browser " +
                "atau AI Chat dulu.")

    val isRemote: Boolean get() = mode == BROWSER_MODE_REMOTE
    val remoteConfigured: Boolean
        get() = remoteEndpoint.isNotBlank() &&
            remoteToken.isNotBlank()

    fun activeTab(): BrowserTabInfo? =
        tabs.firstOrNull { it.id == activeTabId }

    /** Idempoten; aman dipanggil dari UI/tool tiap kali.
     *  store dipakai save_script hasil generate Python/PHP. */
    fun init(context: Context, appStore: AppStore? = null) {
        if (appStore != null) store = appStore
        if (loaded && appContext != null) return
        val ctx = context.applicationContext
        appContext = ctx
        plain = ctx.getSharedPreferences(
            "mjr_browser_plain_v1", Context.MODE_PRIVATE)
        secure = try {
            val masterKey = MasterKey.Builder(ctx)
                .setKeyScheme(MasterKey.KeyScheme.AES256_GCM)
                .build()
            EncryptedSharedPreferences.create(
                ctx, "mjr_browser_v1", masterKey,
                EncryptedSharedPreferences
                    .PrefKeyEncryptionScheme.AES256_SIV,
                EncryptedSharedPreferences
                    .PrefValueEncryptionScheme.AES256_GCM)
        } catch (e: Exception) {
            ctx.getSharedPreferences(
                "mjr_browser_v1_plain", Context.MODE_PRIVATE)
        }
        val p = plain!!
        mode = p.getString("mode", BROWSER_MODE_LOCAL)
            ?: BROWSER_MODE_LOCAL
        if (mode != BROWSER_MODE_REMOTE) {
            mode = BROWSER_MODE_LOCAL
        }
        tabs.clear()
        try {
            val arr = JSONArray(
                p.getString("tabs", "[]") ?: "[]")
            for (i in 0 until arr.length()) {
                val o = arr.getJSONObject(i)
                tabs.add(BrowserTabInfo(
                    o.optString("id",
                        UUID.randomUUID().toString()),
                    o.optString("url"), o.optString("title")))
            }
        } catch (e: Exception) { }
        activeTabId = p.getString("active_tab", "") ?: ""
        if (tabs.none { it.id == activeTabId }) {
            activeTabId = tabs.firstOrNull()?.id ?: ""
        }
        bookmarks.clear()
        try {
            val arr = JSONArray(
                p.getString("bookmarks", "[]") ?: "[]")
            for (i in 0 until arr.length()) {
                val o = arr.getJSONObject(i)
                bookmarks.add(BrowserBookmark(
                    o.optString("url"), o.optString("title")))
            }
        } catch (e: Exception) { }
        history.clear()
        try {
            val arr = JSONArray(
                p.getString("history", "[]") ?: "[]")
            for (i in 0 until arr.length()) {
                val o = arr.getJSONObject(i)
                history.add(BrowserHistoryEntry(
                    o.optString("url"), o.optString("title"),
                    o.optLong("at")))
            }
        } catch (e: Exception) { }
        remoteEndpoint =
            secure?.getString("remote_endpoint", "") ?: ""
        remoteToken =
            secure?.getString("remote_token", "") ?: ""
        loaded = true
        tick++
    }

    private fun persistTabs() {
        val arr = JSONArray()
        for (tab in tabs) {
            arr.put(JSONObject().put("id", tab.id)
                .put("url", tab.url).put("title", tab.title))
        }
        plain?.edit()
            ?.putString("tabs", arr.toString())
            ?.putString("active_tab", activeTabId)
            ?.apply()
    }

    private fun persistBookmarks() {
        val arr = JSONArray()
        for (b in bookmarks) {
            arr.put(JSONObject().put("url", b.url)
                .put("title", b.title))
        }
        plain?.edit()?.putString("bookmarks", arr.toString())
            ?.apply()
    }

    private fun persistHistory() {
        val arr = JSONArray()
        for (h in history.take(200)) {
            arr.put(JSONObject().put("url", h.url)
                .put("title", h.title).put("at", h.visitedAt))
        }
        plain?.edit()?.putString("history", arr.toString())
            ?.apply()
    }

    fun updateMode(newMode: String) {
        mode = if (newMode == BROWSER_MODE_REMOTE) {
            BROWSER_MODE_REMOTE
        } else {
            BROWSER_MODE_LOCAL
        }
        plain?.edit()?.putString("mode", mode)?.apply()
        tick++
    }

    fun saveRemoteSettings(endpoint: String, token: String) {
        remoteEndpoint = endpoint.trim().trimEnd('/')
        remoteToken = token.trim()
        secure?.edit()
            ?.putString("remote_endpoint", remoteEndpoint)
            ?.putString("remote_token", remoteToken)
            ?.apply()
        remoteStatus = if (remoteConfigured) {
            "Pengaturan Remote VPS tersimpan."
        } else {
            "Endpoint/token Remote VPS belum lengkap."
        }
        tick++
    }

    fun recordHistory(url: String, title: String) {
        if (!url.startsWith("http")) return
        if (history.firstOrNull()?.url == url) return
        history.add(0, BrowserHistoryEntry(
            url, title, System.currentTimeMillis()))
        while (history.size > 200) {
            history.removeAt(history.size - 1)
        }
        persistHistory()
    }

    fun toggleBookmark() {
        val tab = activeTab() ?: return
        if (tab.url.isBlank()) return
        val existing = bookmarks.firstOrNull {
            it.url == tab.url
        }
        if (existing != null) {
            bookmarks.remove(existing)
            statusText = "Bookmark dihapus."
        } else {
            bookmarks.add(0, BrowserBookmark(
                tab.url, tab.title.ifBlank { tab.url }))
            statusText = "Bookmark tersimpan."
        }
        persistBookmarks()
        tick++
    }

    fun isBookmarked(url: String): Boolean =
        bookmarks.any { it.url == url }

    fun clearHistory() {
        history.clear()
        persistHistory()
        tick++
    }

    // --- Tab lokal + WebView per tab (Main thread) ---

    fun webViewFor(tabId: String): WebView {
        webViews[tabId]?.let { return it }
        val view = WebView(context)
        view.layoutParams = ViewGroup.LayoutParams(
            ViewGroup.LayoutParams.MATCH_PARENT,
            ViewGroup.LayoutParams.MATCH_PARENT)
        view.settings.javaScriptEnabled = true
        view.settings.domStorageEnabled = true
        view.settings.userAgentString = BROWSER_UA
        view.settings.builtInZoomControls = true
        view.settings.displayZoomControls = false
        view.settings.useWideViewPort = true
        view.settings.loadWithOverviewMode = true
        view.settings.setSupportMultipleWindows(false)
        val cookies = CookieManager.getInstance()
        cookies.setAcceptCookie(true)
        cookies.setAcceptThirdPartyCookies(view, true)
        view.addJavascriptInterface(
            BrowserHarBridge(tabId), "MJRHar")
        view.webChromeClient = object : WebChromeClient() {
            override fun onReceivedTitle(
                v: WebView?, title: String?
            ) {
                val tab = tabs.firstOrNull { it.id == tabId }
                if (tab != null && !title.isNullOrBlank()) {
                    tab.title = title
                    persistTabs()
                    tick++
                }
            }

            override fun onProgressChanged(
                v: WebView?, newProgress: Int
            ) {
                if (tabId == activeTabId) {
                    progress = newProgress
                    loading = newProgress in 1..99
                }
            }
        }
        view.webViewClient = object : WebViewClient() {
            override fun shouldOverrideUrlLoading(
                v: WebView?, request: WebResourceRequest?
            ): Boolean {
                val url = request?.url?.toString() ?: return false
                if (url.startsWith("http://") ||
                    url.startsWith("https://")
                ) {
                    return false
                }
                // Skema lain (tel:, intent:, market:, dll):
                // serahkan ke app lain bila ada, jangan
                // diam-diam gagal di WebView.
                return try {
                    val intent = Intent(
                        Intent.ACTION_VIEW, Uri.parse(url))
                    intent.addFlags(
                        Intent.FLAG_ACTIVITY_NEW_TASK)
                    context.startActivity(intent)
                    true
                } catch (e: Exception) {
                    statusText =
                        "Link skema lain tidak bisa dibuka: $url"
                    true
                }
            }

            override fun onPageStarted(
                v: WebView?, url: String?,
                favicon: Bitmap?
            ) {
                navStartedAt[tabId] =
                    System.currentTimeMillis()
                val tab = tabs.firstOrNull { it.id == tabId }
                if (tab != null && !url.isNullOrBlank() &&
                    url != "about:blank"
                ) {
                    tab.url = url
                    persistTabs()
                }
                if (tabId == activeTabId) loading = true
                tick++
                // Suntik sedini mungkin; konteks dokumen
                // awal bisa berganti, jadi onPageFinished
                // menyuntik ulang (guard di JS).
                if (harRecording) injectHarHook(view)
            }

            override fun onPageFinished(
                v: WebView?, url: String?
            ) {
                val tab = tabs.firstOrNull { it.id == tabId }
                if (tab != null && !url.isNullOrBlank() &&
                    url != "about:blank"
                ) {
                    tab.url = url
                    val title = v?.title ?: ""
                    if (title.isNotBlank()) tab.title = title
                    persistTabs()
                    recordHistory(url, tab.title)
                    if (harRecording) {
                        val started = navStartedAt[tabId]
                            ?: System.currentTimeMillis()
                        harEntries.add(BrowserHarEntry(
                            startedAtMs = started,
                            timeMs = (System
                                .currentTimeMillis() - started)
                                .coerceAtLeast(0),
                            method = "GET", url = url,
                            status = 0,
                            resourceType = "document",
                            note = "Entri navigasi dari " +
                                "WebViewClient; status/header " +
                                "dokumen tidak terekspos WebView."))
                    }
                }
                if (tabId == activeTabId) {
                    loading = false
                    progress = 100
                }
                CookieManager.getInstance().flush()
                if (harRecording) injectHarHook(view)
                tick++
                val waiter = navWaiters.remove(tabId)
                waiter?.resume(Unit)
            }

            override fun onReceivedError(
                v: WebView?, request: WebResourceRequest?,
                error: WebResourceError?
            ) {
                if (request?.isForMainFrame == true) {
                    if (tabId == activeTabId) {
                        loading = false
                        statusText = "Gagal memuat halaman: " +
                            (error?.description?.toString()
                                ?: "error jaringan")
                    }
                    val waiter = navWaiters.remove(tabId)
                    waiter?.resumeWithException(
                        IllegalStateException(
                            "Browser gagal memuat halaman: " +
                                (error?.description
                                    ?.toString()
                                    ?: "error jaringan")))
                }
            }
        }
        view.setDownloadListener { url, _, _, _, _ ->
            try {
                val intent = Intent(
                    Intent.ACTION_VIEW, Uri.parse(url))
                intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                context.startActivity(intent)
            } catch (e: Exception) {
                statusText = "Unduhan tidak bisa dibuka: $url"
            }
        }
        webViews[tabId] = view
        val tab = tabs.firstOrNull { it.id == tabId }
        if (tab != null && tab.url.isNotBlank() &&
            view.url.isNullOrBlank()
        ) {
            view.loadUrl(tab.url)
        }
        return view
    }

    /** Buka URL/alamat/pencarian. newTab=false memakai tab
     *  aktif (atau membuat tab pertama). Mengembalikan id. */
    fun openLocal(rawAddress: String,
                  newTab: Boolean = false): String {
        val url = browserNormalizeAddress(rawAddress)
        require(url.isNotEmpty()) { "Alamat kosong." }
        val tab = if (newTab || activeTab() == null) {
            BrowserTabInfo(
                UUID.randomUUID().toString(), url, "")
                .also { tabs.add(it) }
        } else {
            activeTab()!!.also { it.url = url }
        }
        activeTabId = tab.id
        persistTabs()
        webViewFor(tab.id).loadUrl(url)
        tick++
        return tab.id
    }

    /** Buka + tunggu selesai muat (waiter terdaftar
     *  SEBELUM loadUrl, tidak balapan dengan
     *  onPageFinished). Main thread. */
    suspend fun openLocalAndWait(
        rawAddress: String, newTab: Boolean = false
    ): String {
        val url = browserNormalizeAddress(rawAddress)
        require(url.isNotEmpty()) { "Alamat kosong." }
        val tab = if (newTab || activeTab() == null) {
            BrowserTabInfo(
                UUID.randomUUID().toString(), url, "")
                .also { tabs.add(it) }
        } else {
            activeTab()!!.also { it.url = url }
        }
        activeTabId = tab.id
        persistTabs()
        tick++
        waitLocalNavigation(tab.id) {
            webViewFor(tab.id).loadUrl(url)
        }
        settleLocal()
        return tab.id
    }

    fun newLocalTab(): String {
        val tab = BrowserTabInfo(
            UUID.randomUUID().toString(), "", "")
        tabs.add(tab)
        activeTabId = tab.id
        persistTabs()
        tick++
        return tab.id
    }

    fun switchLocalTab(tabId: String) {
        if (tabs.any { it.id == tabId }) {
            activeTabId = tabId
            persistTabs()
            webViewFor(tabId)
            tick++
        }
    }

    fun closeLocalTab(tabId: String) {
        val index = tabs.indexOfFirst { it.id == tabId }
        if (index < 0) return
        webViews.remove(tabId)?.let { view ->
            view.stopLoading()
            (view.parent as? ViewGroup)?.removeView(view)
            view.destroy()
        }
        navWaiters.remove(tabId)
        tabs.removeAt(index)
        if (activeTabId == tabId) {
            activeTabId = tabs.getOrNull(
                minOf(index, tabs.size - 1))?.id ?: ""
        }
        persistTabs()
        tick++
    }

    fun closeAllLocalTabs() {
        for ((_, view) in webViews) {
            view.stopLoading()
            (view.parent as? ViewGroup)?.removeView(view)
            view.destroy()
        }
        webViews.clear()
        navWaiters.clear()
        tabs.clear()
        activeTabId = ""
        loading = false
        persistTabs()
        tick++
    }

    fun activeWebView(): WebView? {
        val tab = activeTab() ?: return null
        return webViewFor(tab.id)
    }

    fun goBack() {
        val view = activeWebView() ?: return
        if (view.canGoBack()) view.goBack()
        else statusText = "Tidak ada halaman sebelumnya."
    }

    fun goForward() {
        val view = activeWebView() ?: return
        if (view.canGoForward()) view.goForward()
        else statusText = "Tidak ada halaman berikutnya."
    }

    fun reload() {
        activeWebView()?.reload()
    }

    fun stopLoading() {
        activeWebView()?.stopLoading()
        loading = false
    }

    suspend fun waitLocalNavigation(
        tabId: String, start: () -> Unit
    ) {
        val done = withTimeoutOrNull(30_000) {
            suspendCancellableCoroutine<Unit> { cont ->
                navWaiters[tabId] = cont
                cont.invokeOnCancellation {
                    if (navWaiters[tabId] === cont) {
                        navWaiters.remove(tabId)
                    }
                }
                start()
            }
        }
        if (done == null) {
            navWaiters.remove(tabId)
            // Halaman SPA bisa tidak pernah "finished"
            // bersih; lanjut membaca isi yang sudah ada
            // daripada menggantung selamanya.
            statusText = "Timeout 30 detik menunggu " +
                "halaman; membaca isi yang sudah termuat."
        }
    }

    suspend fun evaluateLocal(js: String): String =
        withContext(Dispatchers.Main) {
            val view = activeWebView()
                ?: throw IllegalStateException(
                    "Belum ada tab browser lokal. Pakai " +
                        "browser_open dulu.")
            suspendCancellableCoroutine { cont ->
                view.evaluateJavascript(js) { value ->
                    if (!cont.isActive) return@evaluateJavascript
                    val text = when {
                        value == null || value == "null" -> ""
                        value.startsWith("\"") -> try {
                            JSONObject("{\"v\":$value}")
                                .optString("v")
                        } catch (e: Exception) { value }
                        else -> value
                    }
                    cont.resume(text)
                }
            }
        }

    suspend fun settleLocal() {
        for (i in 0 until 8) {
            delay(400)
            val ready = try {
                evaluateLocal("document.readyState")
            } catch (e: Exception) { "" }
            if (ready == "complete") break
        }
        delay(500)
    }

    suspend fun extractLocal(): String {
        val tab = activeTab()
        if (tab == null || tab.url.isBlank()) {
            throw IllegalStateException(
                "Browser lokal belum membuka halaman. " +
                    "Pakai browser_open dulu.")
        }
        val js = """
            (function(){
              const clean=s=>(s||'').replace(/[ \t]+/g,' ')
                .replace(/\n{3,}/g,'\n\n').trim();
              const text=clean(document.body
                ?document.body.innerText:'');
              const seen=new Set(),links=[];
              document.querySelectorAll('a[href]')
                .forEach(a=>{
                  const href=a.href;
                  const label=clean(a.innerText
                    ||a.getAttribute('aria-label')||'');
                  if(!href||!/^https?:/.test(href)
                    ||seen.has(href))return;
                  seen.add(href);
                  if(links.length<40)
                    links.push({text:label.slice(0,120),
                      href:href});
                });
              const controls=[];
              document.querySelectorAll(
                'button,input,textarea,select,[role=button]')
                .forEach(el=>{
                  if(controls.length>=30)return;
                  const label=clean(el.innerText||el.value
                    ||el.placeholder
                    ||el.getAttribute('aria-label')
                    ||el.name||el.type||el.tagName);
                  if(label)controls.push(
                    label.slice(0,100));
                });
              return JSON.stringify({
                title:document.title||'',
                url:location.href,
                text:text.slice(0,30000),
                total:text.length,links:links,
                controls:controls});
            })()
        """.trimIndent()
        val raw = evaluateLocal(js)
        val obj = try { JSONObject(raw) } catch (e: Exception) {
            throw IllegalStateException(
                "Gagal membaca isi halaman dari WebView.")
        }
        val title = obj.optString("title")
        val url = obj.optString("url")
        var text = obj.optString("text")
        val total = obj.optInt("total", text.length)
        if (text.isEmpty()) {
            text = "(halaman tidak menampilkan teks; " +
                "mungkin butuh login/captcha yang " +
                "diselesaikan user)"
        }
        val out = StringBuilder()
        out.append("Mode: Lokal (WebView HP)\n")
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
                out.append(
                    "\n- ${label.ifEmpty { href }} — $href")
            }
        }
        val controls = obj.optJSONArray("controls")
        if (controls != null && controls.length() > 0) {
            val labels = (0 until controls.length())
                .map { controls.optString(it) }
            out.append(
                "\n\nKontrol: " + labels.joinToString(" | "))
        }
        return browserRedactSecrets(out.toString())
    }

    fun screenshotLocalBitmap(): Bitmap {
        val view = activeWebView()
            ?: throw IllegalStateException(
                "Belum ada tab browser lokal untuk screenshot.")
        val width = maxOf(view.width, 720)
        val height = maxOf(view.height, 1280)
        if (view.width == 0 || view.height == 0) {
            // WebView belum ter-layout (sheet tertutup):
            // ukur manual supaya draw tidak kosong total.
            view.measure(
                android.view.View.MeasureSpec.makeMeasureSpec(
                    width, android.view.View.MeasureSpec.EXACTLY),
                android.view.View.MeasureSpec.makeMeasureSpec(
                    height, android.view.View.MeasureSpec.EXACTLY))
            view.layout(0, 0, width, height)
        }
        val bitmap = Bitmap.createBitmap(
            maxOf(view.width, 1), maxOf(view.height, 1),
            Bitmap.Config.ARGB_8888)
        view.draw(Canvas(bitmap))
        return bitmap
    }

    // --- HAR lokal: hook fetch + XMLHttpRequest ---

    fun startHar(clear: Boolean = true) {
        if (clear) harEntries.clear()
        harRecording = true
        harStartedAtMs = System.currentTimeMillis()
        statusText = "Perekaman HAR jalan (fetch/XHR + " +
            "navigasi). Request sebelum hook terpasang, " +
            "service worker, iframe beda origin, dan " +
            "WebSocket tidak tertangkap."
        // Pasang hook ke semua tab yang sudah ada.
        for ((_, view) in webViews) injectHarHook(view)
        tick++
    }

    fun stopHar(): Int {
        harRecording = false
        statusText = "Perekaman HAR berhenti: " +
            "${harEntries.size} entri."
        tick++
        return harEntries.size
    }

    fun clearHar() {
        harEntries.clear()
        tick++
    }

    fun injectHarHook(view: WebView) {
        view.evaluateJavascript(BROWSER_HAR_HOOK_JS, null)
    }

    fun onHarBridgeEntry(json: String) {
        if (!harRecording) return
        try {
            val o = JSONObject(json)
            fun headers(name: String):
                List<Pair<String, String>> {
                val arr = o.optJSONArray(name)
                    ?: return emptyList()
                val out = mutableListOf<Pair<String, String>>()
                for (i in 0 until arr.length()) {
                    val h = arr.optJSONArray(i) ?: continue
                    out.add(h.optString(0) to h.optString(1))
                }
                return out
            }
            harEntries.add(BrowserHarEntry(
                startedAtMs = o.optLong(
                    "startedAtMs", System.currentTimeMillis()),
                timeMs = o.optLong("timeMs"),
                method = o.optString("method", "GET")
                    .uppercase(),
                url = o.optString("url"),
                status = o.optInt("status"),
                statusText = o.optString("statusText"),
                requestHeaders = headers("requestHeaders"),
                requestBody = o.optString("requestBody")
                    .take(BROWSER_BODY_CAP),
                requestMime = o.optString("requestMime"),
                responseHeaders = headers("responseHeaders"),
                responseBody = o.optString("responseBody")
                    .take(BROWSER_BODY_CAP),
                responseMime = o.optString("responseMime"),
                resourceType = o.optString(
                    "resourceType", "xhr")))
            tick++
        } catch (e: Exception) {
            // Entri rusak dari halaman diabaikan, bukan crash.
        }
    }
}

// Bridge JS -> Kotlin untuk entri HAR. Hanya menerima
// JSON entri; halaman tidak bisa memanggil apa pun lain.
class BrowserHarBridge(private val tabId: String) {
    @JavascriptInterface
    fun onEntry(json: String) {
        // Dipanggil dari thread JavaBridge: state Compose
        // aman diubah, tapi urutan entri dijaga antrean
        // pemanggilan bridge itu sendiri.
        BrowserStore.onHarBridgeEntry(json)
    }
}

private val BROWSER_HAR_HOOK_JS = """
(function(){
  if(window.__mjrHarInstalled)return 'already';
  window.__mjrHarInstalled=true;
  var CAP=262144;
  function capText(s){
    s=(s===null||s===undefined)?'':String(s);
    return s.length>CAP?s.slice(0,CAP):s;
  }
  function isBinary(mime){
    mime=(mime||'').toLowerCase();
    if(!mime)return false;
    return !(mime.indexOf('text/')===0
      ||mime.indexOf('json')>=0
      ||mime.indexOf('xml')>=0
      ||mime.indexOf('javascript')>=0
      ||mime.indexOf('x-www-form-urlencoded')>=0
      ||mime.indexOf('graphql')>=0);
  }
  function headerPairs(h){
    var out=[];
    try{
      if(!h)return out;
      if(typeof h.forEach==='function'
        &&typeof h.get==='function'){
        h.forEach(function(v,k){out.push([k,String(v)]);});
      }else if(Array.isArray(h)){
        h.forEach(function(p){
          if(p&&p.length>=2)out.push([String(p[0]),
            String(p[1])]);
        });
      }else if(typeof h==='object'){
        Object.keys(h).forEach(function(k){
          out.push([k,String(h[k])]);
        });
      }
    }catch(e){}
    return out;
  }
  function bodyText(body){
    try{
      if(body===null||body===undefined)return '';
      if(typeof body==='string')return capText(body);
      if(body instanceof URLSearchParams)
        return capText(body.toString());
      if(typeof FormData!=='undefined'
        &&body instanceof FormData){
        var parts=[];
        body.forEach(function(v,k){
          if(typeof v==='string'){
            parts.push(encodeURIComponent(k)+'='+
              encodeURIComponent(v));
          }else{
            parts.push(encodeURIComponent(k)+
              '=[file '+(v.name||'')+' '+
              (v.size||0)+' bytes]');
          }
        });
        return capText(parts.join('&'));
      }
      if(body instanceof ArrayBuffer)
        return '[binary body '+body.byteLength+' bytes]';
      return capText(String(body));
    }catch(e){return '';}
  }
  function send(entry){
    try{
      if(window.MJRHar&&window.MJRHar.onEntry)
        window.MJRHar.onEntry(JSON.stringify(entry));
    }catch(e){}
  }
  var origFetch=window.fetch;
  if(origFetch){
    window.fetch=function(input,init){
      var started=Date.now();
      var t0=(window.performance&&performance.now)
        ?performance.now():0;
      var url='',method='GET',reqHeaders=[],reqBody='';
      try{
        if(typeof input==='string'){url=input;}
        else if(input){
          url=input.url||String(input);
          method=input.method||'GET';
          reqHeaders=headerPairs(input.headers);
        }
        if(init){
          if(init.method)method=init.method;
          if(init.headers)
            reqHeaders=headerPairs(init.headers);
          if(init.body!==undefined&&init.body!==null)
            reqBody=bodyText(init.body);
        }
        url=new URL(url,location.href).href;
      }catch(e){}
      var reqMime='';
      reqHeaders.forEach(function(p){
        if(p[0].toLowerCase()==='content-type')
          reqMime=p[1];
      });
      return origFetch.apply(this,arguments).then(
        function(resp){
          var entry={
            startedAtMs:started,
            timeMs:Math.round(
              ((window.performance&&performance.now)
                ?performance.now():0)-t0),
            method:String(method).toUpperCase(),
            url:url,status:resp.status,
            statusText:resp.statusText||'',
            requestHeaders:reqHeaders,
            requestBody:reqBody,requestMime:reqMime,
            responseHeaders:headerPairs(resp.headers),
            responseBody:'',responseMime:'',
            resourceType:'fetch'};
          try{
            entry.responseMime=
              resp.headers.get('content-type')||'';
          }catch(e){}
          if(isBinary(entry.responseMime)){
            entry.responseBody='[binary dilewati: '+
              entry.responseMime+']';
            send(entry);
          }else{
            try{
              resp.clone().text().then(function(t){
                entry.responseBody=capText(t);
                send(entry);
              }).catch(function(){send(entry);});
            }catch(e){send(entry);}
          }
          return resp;
        },
        function(err){
          send({
            startedAtMs:started,
            timeMs:Math.round(
              ((window.performance&&performance.now)
                ?performance.now():0)-t0),
            method:String(method).toUpperCase(),
            url:url,status:0,
            statusText:String(err&&err.message||err),
            requestHeaders:reqHeaders,
            requestBody:reqBody,requestMime:reqMime,
            responseHeaders:[],responseBody:'',
            responseMime:'',resourceType:'fetch'});
          throw err;
        });
    };
  }
  var XHR=window.XMLHttpRequest;
  if(XHR&&XHR.prototype){
    var origOpen=XHR.prototype.open;
    var origSetHeader=XHR.prototype.setRequestHeader;
    var origSend=XHR.prototype.send;
    XHR.prototype.open=function(method,url){
      this.__mjrMethod=method;
      try{this.__mjrUrl=new URL(url,location.href).href;}
      catch(e){this.__mjrUrl=String(url);}
      this.__mjrHeaders=[];
      return origOpen.apply(this,arguments);
    };
    XHR.prototype.setRequestHeader=function(k,v){
      if(this.__mjrHeaders)
        this.__mjrHeaders.push([String(k),String(v)]);
      return origSetHeader.apply(this,arguments);
    };
    XHR.prototype.send=function(body){
      var self=this;
      var started=Date.now();
      var t0=(window.performance&&performance.now)
        ?performance.now():0;
      var reqBody=bodyText(body);
      var reqHeaders=self.__mjrHeaders||[];
      var reqMime='';
      reqHeaders.forEach(function(p){
        if(p[0].toLowerCase()==='content-type')
          reqMime=p[1];
      });
      self.addEventListener('loadend',function(){
        var respHeaders=[];
        try{
          var raw=self.getAllResponseHeaders()||'';
          raw.trim().split(/[\r\n]+/).forEach(function(line){
            var idx=line.indexOf(':');
            if(idx>0)respHeaders.push([
              line.slice(0,idx).trim(),
              line.slice(idx+1).trim()]);
          });
        }catch(e){}
        var respMime='';
        respHeaders.forEach(function(p){
          if(p[0].toLowerCase()==='content-type')
            respMime=p[1];
        });
        var respBody='';
        if(isBinary(respMime)){
          respBody='[binary dilewati: '+respMime+']';
        }else if(!self.responseType
          ||self.responseType==='text'){
          try{respBody=capText(self.responseText||'');}
          catch(e){}
        }else{
          respBody='[responseType '+self.responseType+
            ' tidak dibaca sebagai teks]';
        }
        send({
          startedAtMs:started,
          timeMs:Math.round(
            ((window.performance&&performance.now)
              ?performance.now():0)-t0),
          method:String(self.__mjrMethod||'GET')
            .toUpperCase(),
          url:self.__mjrUrl||location.href,
          status:self.status||0,
          statusText:self.statusText||'',
          requestHeaders:reqHeaders,
          requestBody:reqBody,requestMime:reqMime,
          responseHeaders:respHeaders,
          responseBody:respBody,responseMime:respMime,
          resourceType:'xhr'});
      });
      return origSend.apply(this,arguments);
    };
  }
  return 'installed';
})()
""".trimIndent()

// --- HAR 1.2 export ---

fun browserHarJson(
    entries: List<BrowserHarEntry>
): String {
    val fmt = SimpleDateFormat(
        "yyyy-MM-dd'T'HH:mm:ss.SSSXXX", Locale.US)
    fun headersJson(
        headers: List<Pair<String, String>>
    ): JSONArray {
        val arr = JSONArray()
        for ((name, value) in headers) {
            arr.put(JSONObject().put("name", name)
                .put("value", value))
        }
        return arr
    }
    fun queryJson(url: String): JSONArray {
        val arr = JSONArray()
        val query = url.substringAfter('?', "")
            .substringBefore('#')
        if (query.isNotEmpty()) {
            for (pair in query.split('&')) {
                if (pair.isEmpty()) continue
                arr.put(JSONObject()
                    .put("name",
                        pair.substringBefore('='))
                    .put("value",
                        pair.substringAfter('=', "")))
            }
        }
        return arr
    }
    val entriesJson = JSONArray()
    for (entry in entries) {
        val request = JSONObject()
            .put("method", entry.method)
            .put("url", entry.url)
            .put("httpVersion", "HTTP/1.1")
            .put("cookies", JSONArray())
            .put("headers",
                headersJson(entry.requestHeaders))
            .put("queryString", queryJson(entry.url))
            .put("headersSize", -1)
            .put("bodySize",
                entry.requestBody
                    .toByteArray(Charsets.UTF_8).size)
        if (entry.requestBody.isNotEmpty()) {
            request.put("postData", JSONObject()
                .put("mimeType",
                    entry.requestMime.ifEmpty {
                        "text/plain"
                    })
                .put("text", entry.requestBody))
        }
        val response = JSONObject()
            .put("status", entry.status)
            .put("statusText", entry.statusText)
            .put("httpVersion", "HTTP/1.1")
            .put("cookies", JSONArray())
            .put("headers",
                headersJson(entry.responseHeaders))
            .put("content", JSONObject()
                .put("size",
                    entry.responseBody
                        .toByteArray(Charsets.UTF_8).size)
                .put("mimeType",
                    entry.responseMime.ifEmpty {
                        "text/plain"
                    })
                .put("text", entry.responseBody))
            .put("redirectURL", "")
            .put("headersSize", -1)
            .put("bodySize",
                entry.responseBody
                    .toByteArray(Charsets.UTF_8).size)
        val entryJson = JSONObject()
            .put("startedDateTime",
                fmt.format(Date(entry.startedAtMs)))
            .put("time", entry.timeMs)
            .put("request", request)
            .put("response", response)
            .put("cache", JSONObject())
            .put("timings", JSONObject()
                .put("send", 0)
                .put("wait", entry.timeMs)
                .put("receive", 0))
            .put("_resourceType", entry.resourceType)
        if (entry.note.isNotEmpty()) {
            entryJson.put("_mjrNote", entry.note)
        }
        entriesJson.put(entryJson)
    }
    val log = JSONObject()
        .put("version", "1.2")
        .put("creator", JSONObject()
            .put("name", "MJR Files Browser")
            .put("version", "0.3.72"))
        .put("pages", JSONArray())
        .put("entries", entriesJson)
    return JSONObject().put("log", log).toString(2)
}

fun browserTimestampName(prefix: String, ext: String): String {
    val stamp = SimpleDateFormat(
        "yyyyMMdd-HHmmss", Locale.US).format(Date())
    return "$prefix-$stamp.$ext"
}

/** Simpan HAR lewat pola save_file yang ada
 *  (Documents/MJR Files/AI/Browser). Pair(uri, path). */
fun browserExportHarFile(
    entries: List<BrowserHarEntry>,
    name: String = ""
): Pair<String, String> {
    require(entries.isNotEmpty()) {
        "Belum ada entri HAR. Nyalakan perekaman HAR, " +
            "lakukan aksinya di halaman, lalu stop."
    }
    val fileName = name.trim().ifEmpty {
        browserTimestampName("browser", "har")
    }.let {
        if (it.lowercase().endsWith(".har")) it else "$it.har"
    }
    return aiSaveFileToDocuments(
        BrowserStore.context, fileName,
        browserHarJson(entries), "Browser")
}

fun browserShareUri(
    context: Context, uriString: String,
    mime: String, title: String
) {
    val intent = Intent(Intent.ACTION_SEND).apply {
        type = mime
        putExtra(Intent.EXTRA_STREAM, Uri.parse(uriString))
        addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
    }
    context.startActivity(
        Intent.createChooser(intent, title).apply {
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        })
}

fun browserCopyText(context: Context, label: String,
                    text: String) {
    val clipboard = context.getSystemService(
        Context.CLIPBOARD_SERVICE) as ClipboardManager
    clipboard.setPrimaryClip(
        ClipData.newPlainText(label, text))
}

// --- Generator script Python dari entri HAR ---
//
// Deterministik: urutan = urutan tangkapan, tanpa acak,
// tanpa timestamp di isi script. Header yang tidak boleh
// diset manual di requests (Host, Content-Length,
// Connection, Accept-Encoding) dibuang; Authorization /
// Cookie DIPERTAHANKAN supaya script bisa jalan, dengan
// peringatan rahasia di dialog preview + hasil tool.

fun browserFilterHarEntries(
    entries: List<BrowserHarEntry>,
    filter: String,
    selectedIds: Set<String> = emptySet()
): List<BrowserHarEntry> = when (filter.lowercase()) {
    "xhr" -> entries.filter {
        it.resourceType == "xhr" ||
            it.resourceType == "fetch"
    }
    "successful", "sukses" -> entries.filter {
        it.status in 200..399
    }
    "pick", "pilih" -> entries.filter {
        it.id in selectedIds
    }
    else -> entries
}

private fun browserPyQuote(value: String): String {
    val out = StringBuilder("\"")
    for (ch in value) {
        when (ch) {
            '\\' -> out.append("\\\\")
            '"' -> out.append("\\\"")
            '\n' -> out.append("\\n")
            '\r' -> out.append("\\r")
            '\t' -> out.append("\\t")
            else -> if (ch.code < 32) {
                out.append(
                    "\\u%04x".format(ch.code))
            } else {
                out.append(ch)
            }
        }
    }
    return out.append("\"").toString()
}

private fun browserPyLiteral(value: Any?): String =
    when (value) {
        null, JSONObject.NULL -> "None"
        is Boolean -> if (value) "True" else "False"
        is Number -> value.toString()
        is String -> browserPyQuote(value)
        is JSONObject -> {
            val parts = mutableListOf<String>()
            val keys = value.keys()
            while (keys.hasNext()) {
                val key = keys.next()
                parts.add(browserPyQuote(key) + ": " +
                    browserPyLiteral(value.opt(key)))
            }
            "{" + parts.joinToString(", ") + "}"
        }
        is JSONArray -> {
            val parts = (0 until value.length()).map {
                browserPyLiteral(value.opt(it))
            }
            "[" + parts.joinToString(", ") + "]"
        }
        else -> browserPyQuote(value.toString())
    }

fun browserGeneratePython(
    entries: List<BrowserHarEntry>
): String {
    require(entries.isNotEmpty()) {
        "Tidak ada entri HAR yang dipilih untuk " +
            "dijadikan script Python."
    }
    val skipHeaders = setOf(
        "host", "content-length", "connection",
        "accept-encoding")
    val out = StringBuilder()
    out.append("# Script hasil generate MJR Files Browser\n")
    out.append("# dari ${entries.size} request terekam " +
        "(HAR). Urutan sama dengan tangkapan.\n")
    out.append("# PERINGATAN: script ini bisa berisi " +
        "header Authorization/Cookie\n")
    out.append("# dari sesi loginmu. Jangan dibagikan " +
        "tanpa menyensornya dulu.\n")
    out.append("# Butuh: pip install requests\n\n")
    out.append("import requests\n\n\n")
    out.append("def main():\n")
    out.append("    s = requests.Session()\n")
    entries.forEachIndexed { index, entry ->
        val n = index + 1
        out.append("\n    # $n. ${entry.method} " +
            "${entry.url} -> ${entry.status}\n")
        val headers = entry.requestHeaders.filter {
            it.first.lowercase() !in skipHeaders
        }
        val args = mutableListOf<String>()
        args.add(browserPyQuote(entry.method))
        args.add(browserPyQuote(entry.url))
        if (headers.isNotEmpty()) {
            val pairs = headers.joinToString(", ") {
                browserPyQuote(it.first) + ": " +
                    browserPyQuote(it.second)
            }
            args.add("headers={$pairs}")
        }
        val body = entry.requestBody
        if (body.isNotEmpty() &&
            entry.method !in listOf("GET", "HEAD")
        ) {
            val mime = entry.requestMime.lowercase()
            val jsonBody = if (mime.contains("json")) {
                try {
                    JSONObject(body)
                } catch (e: Exception) {
                    try {
                        JSONArray(body)
                    } catch (e2: Exception) {
                        null
                    }
                }
            } else {
                null
            }
            when {
                jsonBody != null ->
                    args.add("json=" +
                        browserPyLiteral(jsonBody))
                mime.contains("x-www-form-urlencoded") -> {
                    val pairs = body.split('&')
                        .filter { it.isNotEmpty() }
                        .joinToString(", ") { pair ->
                            val k = pair.substringBefore('=')
                            val v = pair.substringAfter(
                                '=', "")
                            browserPyQuote(
                                java.net.URLDecoder.decode(
                                    k, "UTF-8")) + ": " +
                                browserPyQuote(
                                    java.net.URLDecoder
                                        .decode(v, "UTF-8"))
                        }
                    args.add("data={$pairs}")
                }
                else -> args.add(
                    "data=" + browserPyQuote(body))
            }
        }
        args.add("timeout=30")
        out.append("    r$n = s.request(" +
            args.joinToString(", ") + ")\n")
        out.append("    print($n, r$n.status_code, " +
            browserPyQuote(entry.url) + ")\n")
        out.append("    print(r$n.text[:500])\n")
    }
    out.append("\n\nif __name__ == \"__main__\":\n")
    out.append("    main()\n")
    return out.toString()
}

/** Simpan script Python hasil generate. Menu Script
 *  (save_script) bila store tersedia + file .py di
 *  Documents/MJR Files/AI/Browser untuk dibagikan.
 *  Mengembalikan teks ringkasan TANPA isi script. */
fun browserSavePythonScript(
    entries: List<BrowserHarEntry>,
    name: String
): Pair<String, String> {
    val code = browserGeneratePython(entries)
    val cleanName = name.trim().ifEmpty {
        browserTimestampName("browser-script", "py")
            .removeSuffix(".py")
    }
    val fileName = if (cleanName.lowercase()
            .endsWith(".py")
    ) {
        cleanName
    } else {
        "$cleanName.py"
    }
    val (uri, path) = aiSaveFileToDocuments(
        BrowserStore.context, fileName, code, "Browser")
    val store = BrowserStore.store
    val summary = if (store != null) {
        val saved = aiSaveScriptToLibrary(
            store, cleanName.removeSuffix(".py"),
            code, "Python", "python", false)
        "Tersimpan di menu Script: ${saved.name} · grup " +
            "${saved.group} · python · id ${saved.id} " +
            "(tidak dijalankan). File .py juga tersimpan: " +
            "$path · ${entries.size} request."
    } else {
        "Store menu Script tidak tersedia di konteks " +
            "ini, jadi script hanya ditulis sebagai file " +
            ".py: $path · ${entries.size} request. Buka " +
            "AI Chat/Browser sekali supaya save_script " +
            "bisa dipakai."
    }
    return uri to (summary +
        " PERINGATAN: script bisa berisi header " +
        "Authorization/Cookie sesi login; jangan " +
        "dibagikan tanpa menyensor.")
}


// --- Generator script PHP (cURL) dari entri HAR ---
// Deterministik sama seperti Python. Cookie rekaman
// dikirim lewat CURLOPT_COOKIE + jar cookies.txt supaya
// Set-Cookie antar-request ikut terbawa.

private fun browserPhpQuote(value: String): String =
    "'" + value.replace("\\", "\\\\")
        .replace("'", "\\'") + "'"

private fun browserPhpArray(
    pairs: List<Pair<String, String>>
): String {
    if (pairs.isEmpty()) return "[]"
    return "[\n" + pairs.joinToString(",\n") {
        "    " + browserPhpQuote(it.first) + " => " +
            browserPhpQuote(it.second)
    } + ",\n]"
}

fun browserGeneratePhp(
    entries: List<BrowserHarEntry>
): String {
    require(entries.isNotEmpty()) {
        "Tidak ada entri HAR yang dipilih untuk " +
            "dijadikan script PHP."
    }
    val skipHeaders = setOf(
        "host", "content-length", "connection",
        "accept-encoding", "cookie")
    val cookies = linkedMapOf<String, String>()
    for (entry in entries) {
        val cookie = entry.requestHeaders.firstOrNull {
            it.first.equals("Cookie", true)
        }?.second ?: continue
        for (part in cookie.split(';')) {
            val pair = part.trim()
            val eq = pair.indexOf('=')
            if (eq > 0) {
                cookies[pair.substring(0, eq)] =
                    pair.substring(eq + 1)
            }
        }
    }
    val out = StringBuilder()
    out.append("<?php\n")
    out.append("// Script hasil generate MJR Files " +
        "Browser\n")
    out.append("// dari ${entries.size} request " +
        "terekam (HAR). Urutan sama dengan tangkapan.\n")
    out.append("// PERINGATAN: script ini bisa berisi " +
        "header Authorization/Cookie\n")
    out.append("// dari sesi loginmu. Jangan dibagikan " +
        "tanpa menyensornya dulu.\n")
    out.append("// Butuh PHP CLI + ekstensi cURL: " +
        "php script.php\n\n")
    out.append("\$cookieJar = __DIR__ . " +
        "'/cookies.txt';\n")
    out.append("\$cookieString = " + browserPhpQuote(
        cookies.entries.joinToString("; ") {
            it.key + "=" + it.value
        }) + ";\n")
    entries.forEachIndexed { index, entry ->
        val n = index + 1
        val qIndex = entry.url.indexOf('?')
        val baseUrl = if (qIndex >= 0) {
            entry.url.substring(0, qIndex)
        } else {
            entry.url
        }
        val params = if (qIndex >= 0) {
            entry.url.substring(qIndex + 1)
                .split('&').filter { it.isNotEmpty() }
                .map { pair ->
                    java.net.URLDecoder.decode(
                        pair.substringBefore('='),
                        "UTF-8") to
                        java.net.URLDecoder.decode(
                            pair.substringAfter('=', ""),
                            "UTF-8")
                }
        } else {
            emptyList()
        }
        out.append("\n// $n. ${entry.method} " +
            "${entry.url} -> ${entry.status}\n")
        if (params.isEmpty()) {
            out.append("\$url$n = " +
                browserPhpQuote(baseUrl) + ";\n")
        } else {
            out.append("\$url$n = " +
                browserPhpQuote(baseUrl) +
                " . '?' . http_build_query(" +
                browserPhpArray(params) + ");\n")
        }
        val headers = entry.requestHeaders.filter {
            it.first.lowercase() !in skipHeaders
        }
        out.append("\$headers$n = [\n")
        for (header in headers) {
            out.append("    " + browserPhpQuote(
                header.first + ": " + header.second) +
                ",\n")
        }
        out.append("];\n")
        val body = entry.requestBody
        val hasBody = body.isNotEmpty() &&
            entry.method !in listOf("GET", "HEAD")
        if (hasBody) {
            val mime = entry.requestMime.lowercase()
            val jsonOk = mime.contains("json") && try {
                JSONObject(body); true
            } catch (e: Exception) {
                try {
                    JSONArray(body); true
                } catch (e2: Exception) {
                    false
                }
            }
            when {
                jsonOk -> out.append("\$body$n = " +
                    "json_encode(json_decode(" +
                    browserPhpQuote(body) + ", true));\n")
                mime.contains(
                    "x-www-form-urlencoded") -> {
                    val pairs = body.split('&')
                        .filter { it.isNotEmpty() }
                        .map { pair ->
                            java.net.URLDecoder.decode(
                                pair.substringBefore('='),
                                "UTF-8") to
                                java.net.URLDecoder
                                    .decode(
                                        pair.substringAfter(
                                            '=', ""),
                                        "UTF-8")
                        }
                    if (pairs.isEmpty()) {
                        out.append("\$body$n = " +
                            browserPhpQuote(body) + ";\n")
                    } else {
                        out.append("\$body$n = " +
                            "http_build_query(" +
                            browserPhpArray(pairs) +
                            ");\n")
                    }
                }
                else -> out.append("\$body$n = " +
                    browserPhpQuote(body) + ";\n")
            }
        }
        out.append("\$ch = curl_init();\n")
        out.append("curl_setopt_array(\$ch, [\n")
        out.append("    CURLOPT_URL => \$url$n,\n")
        out.append("    CURLOPT_CUSTOMREQUEST => " +
            browserPhpQuote(entry.method) + ",\n")
        out.append("    CURLOPT_RETURNTRANSFER => true,\n")
        out.append("    CURLOPT_FOLLOWLOCATION => true,\n")
        out.append("    CURLOPT_MAXREDIRS => 5,\n")
        out.append("    CURLOPT_TIMEOUT => 30,\n")
        out.append("    CURLOPT_ENCODING => '',\n")
        out.append("    CURLOPT_HTTPHEADER => " +
            "\$headers$n,\n")
        out.append("    CURLOPT_COOKIE => " +
            "\$cookieString,\n")
        out.append("    CURLOPT_COOKIEJAR => " +
            "\$cookieJar,\n")
        out.append("    CURLOPT_COOKIEFILE => " +
            "\$cookieJar,\n")
        if (entry.method.equals("HEAD", true)) {
            out.append("    CURLOPT_NOBODY => true,\n")
        }
        if (hasBody) {
            out.append("    CURLOPT_POSTFIELDS => " +
                "\$body$n,\n")
        }
        out.append("]);\n")
        out.append("\$response$n = curl_exec(\$ch);\n")
        out.append("\$status$n = curl_getinfo(\$ch, " +
            "CURLINFO_RESPONSE_CODE);\n")
        out.append("if (\$response$n === false) {\n")
        out.append("    fwrite(STDERR, '[$n] curl " +
            "error: ' . curl_error(\$ch) . PHP_EOL);\n")
        out.append("    \$response$n = '';\n}\n")
        out.append("curl_close(\$ch);\n")
        out.append("echo '[$n] ' . \$status$n . ' ' . " +
            "\$url$n . PHP_EOL;\n")
        val ext = when {
            entry.responseMime.contains("json") -> "json"
            entry.responseMime.contains("html") -> "html"
            else -> "txt"
        }
        out.append("file_put_contents(__DIR__ . " +
            "'/response_$n.$ext', \$response$n);\n")
    }
    return out.toString()
}

/** Simpan script hasil generate (Python/PHP). Python:
 *  menu Script kind python grup Python + file .py. PHP:
 *  tidak ada kind php (hanya shell/python/timpa), jadi
 *  menu Script grup PHP berisi shell heredoc
 *  `php <<'PHPEOF'` supaya Run menjalankan PHP CLI,
 *  file .php mentah siap `php file.php`. Ringkasan
 *  TANPA isi script. */
fun browserSaveScript(
    entries: List<BrowserHarEntry>,
    name: String,
    language: String
): Pair<String, String> {
    val lang = language.lowercase()
    require(lang == "python" || lang == "php") {
        "Bahasa script tidak dikenal: $language. " +
            "Pakai python atau php."
    }
    val isPhp = lang == "php"
    val code = if (isPhp) {
        browserGeneratePhp(entries)
    } else {
        browserGeneratePython(entries)
    }
    val ext = if (isPhp) "php" else "py"
    val cleanName = name.trim()
        .removeSuffix(".py").removeSuffix(".php")
        .ifEmpty {
            browserTimestampName("browser-script", ext)
                .removeSuffix(".$ext")
        }
    val fileName = "$cleanName.$ext"
    val (uri, path) = aiSaveFileToDocuments(
        BrowserStore.context, fileName, code, "Browser")
    val scriptCode = if (isPhp) {
        var delimiter = "PHPEOF"
        while (code.lines().contains(delimiter)) {
            delimiter += "X"
        }
        "php <<'$delimiter'\n" + code +
            (if (code.endsWith("\n")) "" else "\n") +
            delimiter + "\n"
    } else {
        code
    }
    val group = if (isPhp) "PHP" else "Python"
    val store = BrowserStore.store
    val summary = if (store != null) {
        val saved = aiSaveScriptToLibrary(
            store, cleanName, scriptCode, group,
            if (isPhp) "shell" else "python", false)
        "Tersimpan di menu Script: ${saved.name} · grup " +
            "${saved.group} · " +
            (if (isPhp) "php (shell heredoc)" else
                "python") +
            " · id ${saved.id} (tidak dijalankan). " +
            "File .$ext juga tersimpan: $path · " +
            "${entries.size} request."
    } else {
        "Store menu Script tidak tersedia di konteks " +
            "ini, jadi script hanya ditulis sebagai file " +
            ".$ext: $path · ${entries.size} request. " +
            "Buka AI Chat/Browser sekali supaya " +
            "save_script bisa dipakai."
    }
    return uri to (summary +
        " PERINGATAN: script bisa berisi header " +
        "Authorization/Cookie sesi login; jangan " +
        "dibagikan tanpa menyensor.")
}

// --- Klien Remote VPS (backend/browser_server.py) ---
//
// Kontrak API: GET /health, GET /tabs,
// POST /open /close /click /type /scroll /extract
// /screenshot /har/start /har/stop, GET /har.
// Auth: header X-MJR-Token: <token> (server juga
// menerima Authorization: Bearer).
// Respons JSON; screenshot bisa JSON base64
// (image_base64/png_base64/base64/data) atau PNG mentah.

class BrowserRemoteException(message: String) :
    Exception(message)

private fun browserRemoteRequireConfigured() {
    if (!BrowserStore.remoteConfigured) {
        throw BrowserRemoteException(
            "Remote VPS belum terkonfigurasi (endpoint/" +
                "token kosong). Buka Browser > Remote VPS " +
                "untuk layar setup + perintah install " +
                "backend/browser_server.py di VPS, lalu " +
                "isi endpoint dan tokennya. Mode lokal " +
                "tetap bisa dipakai.")
    }
}

private data class BrowserRemoteResponse(
    val code: Int, val text: String,
    val bytes: ByteArray, val mime: String
)

private fun browserRemoteRequest(
    method: String, path: String,
    body: JSONObject? = null
): BrowserRemoteResponse {
    browserRemoteRequireConfigured()
    val base = BrowserStore.remoteEndpoint.trimEnd('/')
    val conn = URL(base + path)
        .openConnection() as HttpURLConnection
    conn.requestMethod = method
    conn.connectTimeout = 10_000
    conn.readTimeout = 45_000
    conn.setRequestProperty(
        "X-MJR-Token", BrowserStore.remoteToken)
    conn.setRequestProperty(
        "Authorization",
        "Bearer " + BrowserStore.remoteToken)
    conn.setRequestProperty("Accept", "application/json")
    if (body != null) {
        conn.doOutput = true
        conn.setRequestProperty(
            "Content-Type", "application/json")
        conn.outputStream.use {
            it.write(body.toString()
                .toByteArray(Charsets.UTF_8))
        }
    }
    val code = try {
        conn.responseCode
    } catch (e: Exception) {
        throw BrowserRemoteException(
            "Remote VPS tidak terjangkau di $base$path: " +
                "${e.javaClass.simpleName}: ${e.message}. " +
                "Cek backend/browser_server.py jalan di " +
                "VPS dan endpoint/port benar.")
    }
    val stream = if (code >= 400) {
        conn.errorStream
    } else {
        conn.inputStream
    }
    val bytes = ByteArrayOutputStream()
    stream?.use { input ->
        val buf = ByteArray(16384)
        while (bytes.size() < 16_000_000) {
            val n = input.read(buf)
            if (n < 0) break
            bytes.write(buf, 0,
                minOf(n, 16_000_000 - bytes.size()))
        }
    }
    val data = bytes.toByteArray()
    val mime = conn.contentType ?: ""
    val text = if (mime.contains("image")) {
        ""
    } else {
        String(data, Charsets.UTF_8)
    }
    if (code >= 400) {
        throw BrowserRemoteException(
            "Remote VPS HTTP $code di $path: " +
                browserRedactSecrets(text.take(500))
                    .ifBlank { "(tanpa body)" })
    }
    return BrowserRemoteResponse(code, text, data, mime)
}

private fun browserRemoteJson(
    method: String, path: String,
    body: JSONObject? = null
): JSONObject {
    val res = browserRemoteRequest(method, path, body)
    val text = res.text.trim()
    if (text.isEmpty()) return JSONObject()
    return try {
        if (text.startsWith("[")) {
            JSONObject().put("items", JSONArray(text))
        } else {
            JSONObject(text)
        }
    } catch (e: Exception) {
        JSONObject().put("text", text.take(10000))
    }
}

suspend fun browserRemoteHealth(): String =
    withContext(Dispatchers.IO) {
        val obj = browserRemoteJson("GET", "/health")
        "Remote VPS v" + obj.optString("version", "?") +
            " · Chromium " +
            (if (obj.optBoolean("chromium_running")) {
                "jalan"
            } else {
                "BELUM jalan"
            }) +
            " · ${obj.optInt("tabs")} tab · " +
            BrowserStore.remoteEndpoint
    }

suspend fun browserRemoteRefreshTabs():
    List<BrowserRemoteTab> = withContext(Dispatchers.IO) {
        val obj = browserRemoteJson("GET", "/tabs")
        val arr = obj.optJSONArray("tabs")
            ?: obj.optJSONArray("items") ?: JSONArray()
        val out = mutableListOf<BrowserRemoteTab>()
        for (i in 0 until arr.length()) {
            val o = arr.optJSONObject(i) ?: continue
            out.add(BrowserRemoteTab(
                o.optString("id")
                    .ifEmpty { o.optString("tab_id") },
                o.optString("url"),
                o.optString("title")))
        }
        withContext(Dispatchers.Main) {
            BrowserStore.remoteTabs.clear()
            BrowserStore.remoteTabs.addAll(out)
            var active = obj.optString("active_tab_id")
                .ifEmpty { obj.optString("active") }
                .ifEmpty { obj.optString("active_tab") }
            if (active.isEmpty()) {
                for (i in 0 until arr.length()) {
                    val o = arr.optJSONObject(i)
                    if (o != null && o.optBoolean("active")) {
                        active = o.optString("id")
                    }
                }
            }
            if (active.isNotEmpty()) {
                BrowserStore.remoteActiveTabId = active
            } else if (BrowserStore.remoteActiveTabId
                    .isEmpty()
            ) {
                BrowserStore.remoteActiveTabId =
                    out.firstOrNull()?.id ?: ""
            }
            BrowserStore.tick++
        }
        out
    }

suspend fun browserRemotePost(
    path: String, body: JSONObject = JSONObject()
): JSONObject = withContext(Dispatchers.IO) {
    // Aksi server menerima tab_id opsional; tab yang
    // dipilih di HP diteruskan supaya klik/ketik/
    // extract/screenshot mengenai tab itu.
    if (!body.has("tab_id") &&
        BrowserStore.remoteActiveTabId.isNotEmpty() &&
        path !in listOf("/open", "/close", "/stop",
            "/har/start", "/har/stop")
    ) {
        body.put("tab_id", BrowserStore.remoteActiveTabId)
    }
    browserRemoteJson("POST", path, body)
}

/** Langkah tugas AI terakhir dari GET /task server. */
suspend fun browserRemoteRefreshTask() {
    try {
        val obj = withContext(Dispatchers.IO) {
            browserRemoteJson("GET", "/task")
        }
        val steps = obj.optJSONArray("steps")
        val last = if (steps != null && steps.length() > 0) {
            steps.optJSONObject(steps.length() - 1)
        } else {
            null
        }
        BrowserStore.remoteStepText = when {
            obj.optBoolean("stopped") ->
                "Tugas AI di VPS dihentikan (POST /stop). " +
                    "browser_open memulai tugas baru."
            last != null ->
                "Langkah AI di VPS: " +
                    last.optString("action") + " — " +
                    last.optString("detail")
            else -> ""
        }
    } catch (e: CancellationException) {
        throw e
    } catch (e: Exception) {
        // /task gagal tidak menutupi status utama.
    }
}

suspend fun browserRemoteScreenshotBitmap(): Bitmap =
    withContext(Dispatchers.IO) {
        val shotBody = JSONObject()
        if (BrowserStore.remoteActiveTabId.isNotEmpty()) {
            shotBody.put(
                "tab_id", BrowserStore.remoteActiveTabId)
        }
        val res = browserRemoteRequest(
            "POST", "/screenshot", shotBody)
        val bytes = if (res.mime.contains("image")) {
            res.bytes
        } else {
            val obj = try {
                JSONObject(res.text)
            } catch (e: Exception) {
                throw BrowserRemoteException(
                    "Screenshot Remote VPS bukan JSON/PNG " +
                        "yang dikenal.")
            }
            val encoded = listOf(
                "image_base64", "png_base64",
                "base64", "data", "image"
            ).firstNotNullOfOrNull { key ->
                obj.optString(key).takeIf {
                    it.isNotBlank()
                }
            } ?: throw BrowserRemoteException(
                "Respons screenshot Remote VPS tidak " +
                    "berisi data gambar base64.")
            val clean = encoded.substringAfter(
                "base64,", encoded)
            try {
                Base64.decode(clean, Base64.DEFAULT)
            } catch (e: Exception) {
                throw BrowserRemoteException(
                    "Data screenshot Remote VPS bukan " +
                        "base64 valid.")
            }
        }
        BitmapFactory.decodeByteArray(bytes, 0, bytes.size)
            ?: throw BrowserRemoteException(
                "Screenshot Remote VPS gagal didekode " +
                    "sebagai gambar.")
    }

/** Ambil HAR remote (GET /har) dan gabung ke daftar
 *  entri yang sama dengan lokal supaya export/Python/PHP
 *  satu jalur. Mengembalikan jumlah entri terimpor. */
suspend fun browserRemoteImportHar(): Int =
    withContext(Dispatchers.IO) {
        val obj = browserRemoteJson("GET", "/har")
        val harDoc = obj.optJSONObject("har") ?: obj
        val log = harDoc.optJSONObject("log") ?: harDoc
        val arr = log.optJSONArray("entries")
            ?: obj.optJSONArray("items") ?: JSONArray()
        val imported = mutableListOf<BrowserHarEntry>()
        val fmt = SimpleDateFormat(
            "yyyy-MM-dd'T'HH:mm:ss.SSSXXX", Locale.US)
        for (i in 0 until arr.length()) {
            val e = arr.optJSONObject(i) ?: continue
            val req = e.optJSONObject("request")
                ?: JSONObject()
            val resp = e.optJSONObject("response")
                ?: JSONObject()
            fun headers(o: JSONObject):
                List<Pair<String, String>> {
                val ha = o.optJSONArray("headers")
                    ?: return emptyList()
                return (0 until ha.length()).mapNotNull {
                    val h = ha.optJSONObject(it)
                        ?: return@mapNotNull null
                    h.optString("name") to
                        h.optString("value")
                }
            }
            val started = try {
                fmt.parse(e.optString("startedDateTime"))
                    ?.time ?: System.currentTimeMillis()
            } catch (ex: Exception) {
                System.currentTimeMillis()
            }
            imported.add(BrowserHarEntry(
                startedAtMs = started,
                timeMs = e.optLong("time"),
                method = req.optString("method", "GET"),
                url = req.optString("url"),
                status = resp.optInt("status"),
                statusText = resp.optString("statusText"),
                requestHeaders = headers(req),
                requestBody = req.optJSONObject("postData")
                    ?.optString("text") ?: "",
                requestMime = req.optJSONObject("postData")
                    ?.optString("mimeType") ?: "",
                responseHeaders = headers(resp),
                responseBody = resp.optJSONObject("content")
                    ?.optString("text") ?: "",
                responseMime = resp.optJSONObject("content")
                    ?.optString("mimeType") ?: "",
                resourceType = e.optString(
                    "_resourceType", "remote")))
        }
        withContext(Dispatchers.Main) {
            BrowserStore.harEntries.clear()
            BrowserStore.harEntries.addAll(imported)
            BrowserStore.tick++
        }
        imported.size
    }

fun browserSaveScreenshotPng(bitmap: Bitmap): String {
    val dir = File(
        BrowserStore.context.getExternalFilesDir(
            android.os.Environment.DIRECTORY_DOCUMENTS)
            ?: BrowserStore.context.filesDir,
        "MJR Files/AI/Browser")
    dir.mkdirs()
    val file = File(dir,
        browserTimestampName("browser-screenshot", "png"))
    FileOutputStream(file).use { out ->
        bitmap.compress(Bitmap.CompressFormat.PNG, 100, out)
    }
    return file.absolutePath
}

// --- Tool AI browser_* ---
//
// Satu pintu untuk AIChat: mode aktif (lokal/remote)
// menentukan jalurnya, tidak pernah diam-diam pindah
// mode. Banner AI di BrowserSheet menampilkan langkah
// yang sedang jalan + Hentikan/Ambil Alih.

fun browserToolDetail(tool: String, args: JSONObject): String =
    when (tool) {
        "browser_open" -> args.optString("url")
            .ifEmpty { args.optString("address") }
        "browser_close_tab" ->
            "tab " + args.optString("id")
                .ifEmpty { args.optString("tab_id") }
                .ifEmpty { "(tab aktif)" }
        "browser_click" -> {
            val parts = mutableListOf<String>()
            if (args.optString("text").isNotEmpty()) {
                parts.add("text=" + args.optString("text"))
            }
            if (args.optString("selector").isNotEmpty()) {
                parts.add(
                    "selector=" + args.optString("selector"))
            }
            if (args.has("x") && args.has("y")) {
                parts.add("x=${args.optInt("x")} " +
                    "y=${args.optInt("y")}")
            }
            parts.joinToString(" ")
                .ifEmpty { "(tanpa target klik)" }
        }
        "browser_type" ->
            "selector=" + args.optString("selector") +
                " value=" + args.optString("value")
                    .ifEmpty { args.optString("text") }
                    .take(80)
        "browser_scroll" ->
            args.optString("direction", "down") + " " +
                args.optInt("amount", 800) + "px"
        "browser_har_export" ->
            args.optString("name")
                .ifEmpty { "(nama otomatis)" }
        "browser_make_python_script",
        "browser_make_php_script" ->
            "language=" + args.optString(
                "language",
                if (tool == "browser_make_php_script") {
                    "php"
                } else {
                    "python"
                }) +
                " filter=" +
                args.optString("filter", "all") +
                " nama=" + args.optString("name")
                    .ifEmpty { "(otomatis)" }
        "browser_action" -> aiBrowserActionDetail(args)
        else -> tool
    }

fun browserToolIsMutating(
    tool: String, args: JSONObject
): Boolean = when (tool) {
    "browser_list_tabs", "browser_extract",
    "browser_screenshot" -> false
    "browser_open", "browser_scroll" -> false
    "browser_action" -> args.optString("action") !in
        listOf("open", "scroll", "back", "extract")
    else -> true
}

private suspend fun browserLocalClick(
    args: JSONObject
): String {
    val selector = args.optString("selector")
    val text = args.optString("text")
    if (selector.isEmpty() && text.isEmpty()) {
        throw IllegalStateException(
            "browser_click butuh text (label tombol/link) " +
                "atau selector CSS (mode lokal).")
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
    val obj = try {
        JSONObject(BrowserStore.evaluateLocal(js))
    } catch (e: Exception) {
        JSONObject()
    }
    if (!obj.optBoolean("ok")) {
        throw IllegalStateException(
            obj.optString("msg")
                .ifEmpty { "Elemen klik tidak ditemukan." })
    }
    delay(1200)
    BrowserStore.settleLocal()
    return "Klik: ${obj.optString("msg")}\n\n" +
        BrowserStore.extractLocal()
}

private suspend fun browserLocalType(
    args: JSONObject
): String {
    val selector = args.optString("selector")
    val value = args.optString("value")
        .ifEmpty { args.optString("text") }
    if (selector.isEmpty()) {
        throw IllegalStateException(
            "browser_type butuh selector CSS field-nya.")
    }
    if (browserIsSensitiveFieldHint(selector)) {
        throw IllegalStateException(
            "Field password/kartu/OTP ditolak: " +
                "kredensial tidak dimasukkan AI. Minta " +
                "user mengisinya sendiri di Browser.")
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
          const hint=((el.name||'')+' '+(el.id||'')+' '
            +(el.placeholder||'')).toLowerCase();
          if(type==='password'
            ||auto.includes('password')
            ||auto.includes('cc-')
            ||auto.includes('one-time-code')
            ||hint.includes('otp')
            ||hint.includes('cvv'))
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
    val obj = try {
        JSONObject(BrowserStore.evaluateLocal(js))
    } catch (e: Exception) {
        JSONObject()
    }
    if (!obj.optBoolean("ok")) {
        throw IllegalStateException(
            obj.optString("msg")
                .ifEmpty { "Field tidak ditemukan." })
    }
    delay(700)
    return "${obj.optString("msg", "Terisi")}\n\n" +
        BrowserStore.extractLocal()
}

private fun browserRemoteExtractText(
    obj: JSONObject
): String {
    val title = obj.optString("title")
    val url = obj.optString("url")
    var text = obj.optString("text")
        .ifEmpty { obj.optString("content") }
        .ifEmpty { obj.optString("extract") }
    if (text.isEmpty() && obj.length() > 0) {
        text = obj.toString(2).take(10000)
    }
    val out = StringBuilder("Mode: Remote VPS\n")
    if (title.isNotEmpty()) out.append("Judul: $title\n")
    if (url.isNotEmpty()) out.append("URL: $url\n")
    out.append("\n").append(text.take(10000))
    val links = obj.optJSONArray("links")
    if (links != null && links.length() > 0) {
        out.append("\n\nLink penting:")
        for (i in 0 until minOf(links.length(), 40)) {
            val link = links.optJSONObject(i) ?: continue
            val label = link.optString("text")
            val href = link.optString("href")
            if (href.isNotEmpty()) {
                out.append(
                    "\n- ${label.ifEmpty { href }} — $href")
            }
        }
    }
    return browserRedactSecrets(out.toString())
}

suspend fun browserToolPerform(
    tool: String, args: JSONObject
): String {
    // Legacy browser_action dipetakan ke tool baru.
    if (tool == "browser_action") {
        val action = args.optString("action", "extract")
            .lowercase()
        return when (action) {
            "open" -> browserToolPerform(
                "browser_open", args)
            "click" -> browserToolPerform(
                "browser_click", args)
            "type" -> browserToolPerform(
                "browser_type", args)
            "scroll" -> browserToolPerform(
                "browser_scroll", args)
            "extract" -> browserToolPerform(
                "browser_extract", args)
            "back" -> {
                if (BrowserStore.isRemote) {
                    throw IllegalStateException(
                        "browser_action back tidak ada di " +
                            "API Remote VPS " +
                            "(backend/browser_server.py). " +
                            "Pakai browser_open ke URL " +
                            "sebelumnya atau mode lokal.")
                }
                BrowserStore.aiActive = true
                BrowserStore.aiStepText =
                    "AI: kembali ke halaman sebelumnya"
                try {
                    withContext(Dispatchers.Main) {
                        val view = BrowserStore
                            .activeWebView()
                            ?: throw IllegalStateException(
                                "Belum ada tab lokal.")
                        if (!view.canGoBack()) {
                            "Tidak ada halaman sebelumnya.\n\n" +
                                BrowserStore.extractLocal()
                        } else {
                            val tabId =
                                BrowserStore.activeTabId
                            BrowserStore
                                .waitLocalNavigation(tabId) {
                                    view.goBack()
                                }
                            BrowserStore.settleLocal()
                            BrowserStore.extractLocal()
                        }
                    }
                } finally {
                    BrowserStore.aiActive = false
                    BrowserStore.aiStepText = ""
                }
            }
            else -> throw IllegalStateException(
                "action browser tidak dikenal: $action. " +
                    "Pakai open/click/type/scroll/back/" +
                    "extract, atau tool browser_* baru.")
        }
    }

    BrowserStore.aiActive = true
    BrowserStore.aiStopRequested = false
    BrowserStore.aiStepText = "AI: $tool " +
        browserToolDetail(tool, args).take(100)
    try {
        if (BrowserStore.aiStopRequested) {
            throw CancellationException(
                "Dihentikan user dari Browser.")
        }
        val remote = BrowserStore.isRemote
        val result = when (tool) {
            "browser_open" -> {
                val address = args.optString("url")
                    .ifEmpty { args.optString("address") }
                    .ifEmpty { args.optString("text") }
                if (address.isBlank()) {
                    throw IllegalStateException(
                        "browser_open butuh url.")
                }
                val url = browserNormalizeAddress(address)
                if (remote) {
                    val obj = browserRemotePost(
                        "/open", JSONObject()
                            .put("url", url)
                            .put("new_tab",
                                args.optBoolean("new_tab")))
                    browserRemoteRefreshTabs()
                    val extracted = try {
                        browserRemotePost("/extract")
                    } catch (e: Exception) {
                        obj
                    }
                    "Terbuka di Remote VPS: $url\n\n" +
                        browserRemoteExtractText(extracted)
                } else {
                    withContext(Dispatchers.Main) {
                        BrowserStore.openLocalAndWait(
                            address,
                            args.optBoolean("new_tab"))
                        BrowserStore.extractLocal()
                    }
                }
            }
            "browser_list_tabs" -> {
                if (remote) {
                    val tabs = browserRemoteRefreshTabs()
                    if (tabs.isEmpty()) {
                        "Mode Remote VPS: tidak ada tab."
                    } else {
                        "Mode Remote VPS, ${tabs.size} tab:\n" +
                            tabs.joinToString("\n") {
                                "- [${it.id}] " +
                                    it.title.ifEmpty {
                                        "(tanpa judul)"
                                    } + " — " + it.url
                            }
                    }
                } else {
                    val tabs = BrowserStore.tabs
                    if (tabs.isEmpty()) {
                        "Mode lokal: tidak ada tab. " +
                            "Pakai browser_open."
                    } else {
                        "Mode lokal, ${tabs.size} tab " +
                            "(aktif: " +
                            BrowserStore.activeTabId +
                            "):\n" + tabs.joinToString("\n") {
                                "- [${it.id}] " +
                                    it.title.ifEmpty {
                                        "(tanpa judul)"
                                    } + " — " + it.url
                            }
                    }
                }
            }
            "browser_close_tab" -> {
                val id = args.optString("id")
                    .ifEmpty { args.optString("tab_id") }
                if (remote) {
                    val target = id.ifEmpty {
                        BrowserStore.remoteActiveTabId
                    }
                    browserRemotePost("/close", JSONObject()
                        .put("id", target)
                        .put("tab_id", target))
                    browserRemoteRefreshTabs()
                    "Tab Remote VPS ditutup: " +
                        target.ifEmpty { "(tab aktif)" }
                } else {
                    withContext(Dispatchers.Main) {
                        val target = id.ifEmpty {
                            BrowserStore.activeTabId
                        }
                        if (target.isEmpty()) {
                            "Tidak ada tab lokal untuk ditutup."
                        } else {
                            BrowserStore.closeLocalTab(target)
                            "Tab lokal ditutup: $target. " +
                                "Sisa ${BrowserStore.tabs.size} tab."
                        }
                    }
                }
            }
            "browser_click" -> {
                if (remote) {
                    val body = JSONObject()
                    if (args.optString("text")
                            .isNotEmpty()
                    ) {
                        body.put("text",
                            args.optString("text"))
                    }
                    if (args.optString("selector")
                            .isNotEmpty()
                    ) {
                        body.put("selector",
                            args.optString("selector"))
                    }
                    if (args.has("x")) {
                        body.put("x", args.optInt("x"))
                    }
                    if (args.has("y")) {
                        body.put("y", args.optInt("y"))
                    }
                    if (body.length() == 0) {
                        throw IllegalStateException(
                            "browser_click butuh text, " +
                                "selector, atau x/y.")
                    }
                    browserRemotePost("/click", body)
                    delay(800)
                    "Klik terkirim ke Remote VPS.\n\n" +
                        browserRemoteExtractText(
                            browserRemotePost("/extract"))
                } else {
                    browserLocalClick(args)
                }
            }
            "browser_type" -> {
                val selector = args.optString("selector")
                val value = args.optString("value")
                    .ifEmpty { args.optString("text") }
                if (selector.isEmpty()) {
                    throw IllegalStateException(
                        "browser_type butuh selector CSS.")
                }
                if (browserIsSensitiveFieldHint(selector)) {
                    throw IllegalStateException(
                        "Field password/kartu/OTP " +
                            "ditolak: kredensial tidak " +
                            "dimasukkan AI. Minta user " +
                            "mengisinya sendiri di Browser.")
                }
                if (remote) {
                    browserRemotePost("/type", JSONObject()
                        .put("selector", selector)
                        .put("value", value)
                        .put("text", value))
                    delay(600)
                    "Terisi di Remote VPS: $selector\n\n" +
                        browserRemoteExtractText(
                            browserRemotePost("/extract"))
                } else {
                    browserLocalType(args)
                }
            }
            "browser_scroll" -> {
                val direction = args.optString(
                    "direction", "down").lowercase()
                val amount = args.optInt("amount", 800)
                    .coerceIn(100, 5000)
                if (remote) {
                    browserRemotePost("/scroll", JSONObject()
                        .put("direction", direction)
                        .put("amount", amount))
                    delay(600)
                    "Scroll $direction ${amount}px di " +
                        "Remote VPS.\n\n" +
                        browserRemoteExtractText(
                            browserRemotePost("/extract"))
                } else {
                    val delta = if (direction == "up") {
                        -amount
                    } else {
                        amount
                    }
                    BrowserStore.evaluateLocal(
                        "window.scrollBy(0,$delta); 'ok'")
                    delay(600)
                    BrowserStore.extractLocal()
                }
            }
            "browser_extract" -> {
                if (remote) {
                    browserRemoteExtractText(
                        browserRemotePost("/extract"))
                } else {
                    BrowserStore.extractLocal()
                }
            }
            "browser_screenshot" -> {
                val bitmap = if (remote) {
                    browserRemoteScreenshotBitmap()
                } else {
                    withContext(Dispatchers.Main) {
                        BrowserStore
                            .screenshotLocalBitmap()
                    }
                }
                val path = withContext(Dispatchers.IO) {
                    browserSaveScreenshotPng(bitmap)
                }
                if (remote) {
                    BrowserStore.remoteScreenshot = bitmap
                }
                "Screenshot tersimpan: $path " +
                    "(${bitmap.width}x${bitmap.height} PNG, " +
                    "mode " +
                    (if (remote) "Remote VPS" else "lokal") +
                    ")."
            }
            "browser_har_start" -> {
                if (remote) {
                    browserRemotePost("/har/start")
                    BrowserStore.harRecording = true
                    BrowserStore.harStartedAtMs =
                        System.currentTimeMillis()
                    "Perekaman HAR Remote VPS dimulai."
                } else {
                    withContext(Dispatchers.Main) {
                        BrowserStore.startHar()
                    }
                    "Perekaman HAR lokal dimulai " +
                        "(fetch/XHR + navigasi; request " +
                        "sebelum hook, service worker, " +
                        "iframe beda origin, WebSocket " +
                        "tidak tertangkap)."
                }
            }
            "browser_har_stop" -> {
                if (remote) {
                    browserRemotePost("/har/stop")
                    BrowserStore.harRecording = false
                    val count = try {
                        browserRemoteImportHar()
                    } catch (e: Exception) {
                        -1
                    }
                    if (count >= 0) {
                        "Perekaman HAR Remote VPS " +
                            "berhenti: $count entri " +
                            "terimpor. Pakai " +
                            "browser_har_export atau " +
                            "browser_make_python_script/" +
                            "browser_make_php_script."
                    } else {
                        "Perekaman HAR Remote VPS " +
                            "berhenti, tapi GET /har " +
                            "gagal diimpor."
                    }
                } else {
                    val count = BrowserStore.stopHar()
                    "Perekaman HAR lokal berhenti: " +
                        "$count entri. Pakai " +
                        "browser_har_export atau " +
                        "browser_make_python_script/" +
                        "browser_make_php_script."
                }
            }
            "browser_har_export" -> {
                if (remote &&
                    BrowserStore.harEntries.isEmpty()
                ) {
                    browserRemoteImportHar()
                }
                val (uri, path) = browserExportHarFile(
                    BrowserStore.harEntries.toList(),
                    args.optString("name"))
                "HAR 1.2 tersimpan: $path · " +
                    "${BrowserStore.harEntries.size} " +
                    "entri · uri $uri. File bisa berisi " +
                    "header rahasia sesi login; jangan " +
                    "dibagikan tanpa menyensor."
            }
            "browser_make_python_script",
            "browser_make_php_script" -> {
                if (remote &&
                    BrowserStore.harEntries.isEmpty()
                ) {
                    browserRemoteImportHar()
                }
                val filter = args.optString(
                    "filter", "all")
                val selected = mutableSetOf<String>()
                val ids = args.optJSONArray("selected_ids")
                if (ids != null) {
                    for (i in 0 until ids.length()) {
                        selected.add(ids.optString(i))
                    }
                }
                val indices = args.optJSONArray("indices")
                if (indices != null) {
                    for (i in 0 until indices.length()) {
                        val idx = indices.optInt(i, -1)
                        BrowserStore.harEntries
                            .getOrNull(idx)?.let {
                                selected.add(it.id)
                            }
                    }
                }
                val picked = browserFilterHarEntries(
                    BrowserStore.harEntries.toList(),
                    filter, selected)
                if (picked.isEmpty()) {
                    throw IllegalStateException(
                        "Tidak ada entri HAR untuk filter " +
                            "\"$filter\". Rekam HAR dulu " +
                            "(browser_har_start), lakukan " +
                            "aksi, browser_har_stop, lalu " +
                            "coba lagi.")
                }
                val language = if (
                    tool == "browser_make_php_script"
                ) {
                    "php"
                } else {
                    args.optString("language", "python")
                }
                val (_, summary) = browserSaveScript(
                    picked, args.optString("name"),
                    language)
                summary
            }
            else -> throw IllegalStateException(
                "Tool browser tidak dikenal: $tool")
        }
        return browserRedactSecrets(result)
    } finally {
        BrowserStore.aiActive = false
        BrowserStore.aiStepText = ""
    }
}

/** Hentikan langkah AI / ambil alih browser: loop AI
 *  dibatalkan lewat stop hook AI Chat yang sama dengan
 *  tombol Stop composer. */
fun browserStopAi() {
    BrowserStore.aiStopRequested = true
    BrowserStore.aiActive = false
    BrowserStore.aiStepText = ""
    if (BrowserStore.isRemote &&
        BrowserStore.remoteConfigured
    ) {
        // Flag berhenti di server: aksi berikutnya
        // ditolak 403 sampai browser_open baru.
        Thread {
            try {
                browserRemoteJson(
                    "POST", "/stop", JSONObject())
                BrowserStore.remoteStepText =
                    "Tugas AI di VPS dihentikan " +
                        "(POST /stop)."
            } catch (e: Exception) {
                BrowserStore.statusText =
                    "POST /stop ke VPS gagal: ${e.message}"
            }
        }.start()
    }
    AIChatRuntime.requestStop()
}

// --- UI BrowserSheet ---

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun BrowserSheet(
    onDone: () -> Unit,
    pageMode: Boolean = false,
    store: AppStore? = null
) {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    // Sinkron + idempoten (pola AppStore): mode/tab/
    // konfigurasi remote harus benar sejak komposisi
    // pertama, bukan sesudah LaunchedEffect.
    BrowserStore.init(context, store)
    var showScript by remember { mutableStateOf(false) }
    var resultDialog by remember {
        mutableStateOf<Pair<String, String>?>(null)
    }
    Column(Modifier.fillMaxSize()) {
        // Header gaya NeoServer: Close All | Browser | Done.
        Row(
            Modifier.fillMaxWidth()
                .padding(horizontal = 8.dp, vertical = 4.dp),
            verticalAlignment = Alignment.CenterVertically
        ) {
            TextButton(onClick = {
                if (BrowserStore.isRemote) {
                    scope.launch {
                        try {
                            for (tab in
                                BrowserStore.remoteTabs
                                    .toList()
                            ) {
                                browserRemotePost(
                                    "/close", JSONObject()
                                        .put("id", tab.id)
                                        .put("tab_id", tab.id))
                            }
                            browserRemoteRefreshTabs()
                            BrowserStore.statusText =
                                "Semua tab Remote VPS ditutup."
                        } catch (e: Exception) {
                            BrowserStore.statusText =
                                "Close All remote gagal: " +
                                    e.message
                        }
                    }
                } else {
                    BrowserStore.closeAllLocalTabs()
                    BrowserStore.statusText =
                        "Semua tab lokal ditutup."
                }
            }) { Text("Close All") }
            Row(
                Modifier.weight(1f),
                horizontalArrangement = Arrangement.Center,
                verticalAlignment = Alignment.CenterVertically
            ) {
                MJRPlainIcon(
                    Icons.Outlined.Explore, MJRAccent.Blue,
                    size = 18)
                Spacer(Modifier.width(6.dp))
                Text("Browser",
                    style = MaterialTheme.typography
                        .titleMedium,
                    fontWeight = FontWeight.Bold)
            }
            TextButton(onClick = onDone) { Text("Done") }
        }
        SingleChoiceSegmentedButtonRow(
            Modifier.fillMaxWidth()
                .padding(horizontal = 14.dp)
        ) {
            SegmentedButton(
                selected = !BrowserStore.isRemote,
                onClick = {
                    BrowserStore.updateMode(BROWSER_MODE_LOCAL)
                },
                shape = SegmentedButtonDefaults
                    .itemShape(0, 2)
            ) {
                Icon(Icons.Outlined.Language,
                    contentDescription = null,
                    modifier = Modifier.size(16.dp))
                Spacer(Modifier.width(6.dp))
                Text("Lokal")
            }
            SegmentedButton(
                selected = BrowserStore.isRemote,
                onClick = {
                    BrowserStore.updateMode(BROWSER_MODE_REMOTE)
                },
                shape = SegmentedButtonDefaults
                    .itemShape(1, 2)
            ) {
                Icon(Icons.Outlined.Dns,
                    contentDescription = null,
                    modifier = Modifier.size(16.dp))
                Spacer(Modifier.width(6.dp))
                Text("Remote VPS")
            }
        }
        if (BrowserStore.aiActive) {
            Surface(
                color = MJRAccent.Purple.copy(alpha = 0.14f),
                modifier = Modifier.fillMaxWidth()
                    .padding(top = 8.dp)
            ) {
                Row(
                    Modifier.padding(
                        horizontal = 14.dp, vertical = 8.dp),
                    verticalAlignment =
                        Alignment.CenterVertically
                ) {
                    CircularProgressIndicator(
                        modifier = Modifier.size(16.dp),
                        strokeWidth = 2.dp)
                    Spacer(Modifier.width(8.dp))
                    Text(
                        BrowserStore.aiStepText.ifEmpty {
                            "AI sedang memakai browser…"
                        },
                        style = MaterialTheme.typography
                            .bodySmall,
                        modifier = Modifier.weight(1f),
                        maxLines = 2,
                        overflow = TextOverflow.Ellipsis)
                    TextButton(onClick = { browserStopAi() }) {
                        Icon(Icons.Filled.Stop,
                            contentDescription = null,
                            modifier = Modifier.size(16.dp))
                        Spacer(Modifier.width(4.dp))
                        Text("Hentikan")
                    }
                    Button(onClick = {
                        browserStopAi()
                        BrowserStore.statusText =
                            "Kamu ambil alih browser. AI " +
                                "dihentikan."
                    }) { Text("Ambil Alih") }
                }
            }
        }
        Box(Modifier.weight(1f).fillMaxWidth()) {
            if (BrowserStore.isRemote) {
                BrowserRemoteContent(
                    onShowScript = { showScript = true },
                    onResult = { title, body ->
                        resultDialog = title to body
                    })
            } else {
                BrowserLocalContent(
                    onShowScript = { showScript = true },
                    onResult = { title, body ->
                        resultDialog = title to body
                    })
            }
        }
        if (BrowserStore.statusText.isNotEmpty()) {
            Row(
                Modifier.fillMaxWidth()
                    .padding(horizontal = 14.dp, vertical = 4.dp),
                verticalAlignment = Alignment.CenterVertically
            ) {
                Text(BrowserStore.statusText,
                    style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme
                        .onSurfaceVariant,
                    modifier = Modifier.weight(1f))
                TextButton(onClick = {
                    BrowserStore.statusText = ""
                }) { Text("Tutup") }
            }
        }
        if (pageMode) {
            // Mode halaman (menu tab): Done = kembali,
            // header tetap sama dengan sheet AI Chat.
            Spacer(Modifier.height(2.dp))
        }
    }
    if (showScript) {
        BrowserScriptDialog(
            onDismiss = { showScript = false },
            onResult = { title, body ->
                showScript = false
                resultDialog = title to body
            })
    }
    resultDialog?.let { (title, body) ->
        AlertDialog(
            onDismissRequest = { resultDialog = null },
            title = { Text(title) },
            text = {
                Text(body,
                    style = MaterialTheme.typography.bodySmall)
            },
            confirmButton = {
                TextButton(onClick = {
                    resultDialog = null
                }) { Text("Tutup") }
            })
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun BrowserLocalContent(
    onShowScript: () -> Unit,
    onResult: (String, String) -> Unit
) {
    // Baca tick supaya url/judul tab ter-refresh.
    BrowserStore.tick
    val active = BrowserStore.activeTab()
    var showTabs by remember { mutableStateOf(false) }
    var showBookmarks by remember { mutableStateOf(false) }
    var showHistory by remember { mutableStateOf(false) }
    var newTabAddress by remember { mutableStateOf("") }
    Column(Modifier.fillMaxSize()) {
        if (active != null) {
            key(active.id) {
                var address by remember {
                    mutableStateOf(active.url)
                }
                LaunchedEffect(active.url) {
                    if (address.isBlank() ||
                        !address.contains(active.url
                            .substringBefore('/'))
                    ) {
                        address = active.url
                    }
                }
                Row(
                    Modifier.fillMaxWidth().padding(
                        horizontal = 8.dp, vertical = 6.dp),
                    verticalAlignment =
                        Alignment.CenterVertically
                ) {
                    IconButton(onClick = {
                        BrowserStore.goBack()
                    }) {
                        Icon(
                            Icons.AutoMirrored.Outlined
                                .ArrowBack,
                            contentDescription = "Kembali")
                    }
                    IconButton(onClick = {
                        BrowserStore.goForward()
                    }) {
                        Icon(
                            Icons.AutoMirrored.Outlined
                                .ArrowForward,
                            contentDescription = "Maju")
                    }
                    IconButton(onClick = {
                        if (BrowserStore.loading) {
                            BrowserStore.stopLoading()
                        } else {
                            BrowserStore.reload()
                        }
                    }) {
                        Icon(
                            if (BrowserStore.loading) {
                                Icons.Outlined.Close
                            } else {
                                Icons.Outlined.Refresh
                            },
                            contentDescription =
                                if (BrowserStore.loading) {
                                    "Berhenti memuat"
                                } else {
                                    "Muat ulang"
                                })
                    }
                    OutlinedTextField(
                        value = address,
                        onValueChange = { address = it },
                        placeholder = {
                            Text("URL atau pencarian")
                        },
                        singleLine = true,
                        keyboardOptions = KeyboardOptions(
                            capitalization =
                                KeyboardCapitalization.None,
                            keyboardType = KeyboardType.Uri,
                            imeAction = ImeAction.Go),
                        keyboardActions = KeyboardActions(
                            onGo = {
                                if (address.isNotBlank()) {
                                    BrowserStore.openLocal(
                                        address)
                                }
                            }),
                        modifier = Modifier.weight(1f))
                    IconButton(onClick = {
                        BrowserStore.toggleBookmark()
                    }) {
                        Icon(
                            Icons.Outlined.BookmarkBorder,
                            contentDescription = "Bookmark",
                            tint = if (BrowserStore
                                    .isBookmarked(active.url)
                            ) {
                                MJRAccent.Blue
                            } else {
                                MaterialTheme.colorScheme
                                    .onSurface
                            })
                    }
                }
            }
            if (BrowserStore.loading) {
                Row(
                    Modifier.fillMaxWidth().padding(
                        horizontal = 14.dp),
                    verticalAlignment =
                        Alignment.CenterVertically
                ) {
                    CircularProgressIndicator(
                        modifier = Modifier.size(14.dp),
                        strokeWidth = 2.dp)
                    Spacer(Modifier.width(8.dp))
                    Text("Memuat ${BrowserStore.progress}%…",
                        style = MaterialTheme.typography
                            .bodySmall,
                        color = MaterialTheme.colorScheme
                            .onSurfaceVariant)
                }
            }
        }
        // Toolbar: tab, tab baru, bookmark, history, HAR.
        Row(
            Modifier.fillMaxWidth()
                .horizontalScroll(rememberScrollState())
                .padding(horizontal = 10.dp, vertical = 2.dp),
            horizontalArrangement = Arrangement.spacedBy(8.dp),
            verticalAlignment = Alignment.CenterVertically
        ) {
            FilterChip(
                selected = showTabs,
                onClick = { showTabs = !showTabs },
                label = {
                    Text("Tab (${BrowserStore.tabs.size})")
                })
            FilterChip(
                selected = false,
                onClick = {
                    BrowserStore.newLocalTab()
                    showTabs = true
                },
                leadingIcon = {
                    Icon(Icons.Outlined.Add,
                        contentDescription = null,
                        modifier = Modifier.size(16.dp))
                },
                label = { Text("Tab Baru") })
            FilterChip(
                selected = false,
                onClick = { showBookmarks = true },
                leadingIcon = {
                    Icon(Icons.Outlined.BookmarkBorder,
                        contentDescription = null,
                        modifier = Modifier.size(16.dp))
                },
                label = { Text("Bookmark") })
            FilterChip(
                selected = false,
                onClick = { showHistory = true },
                leadingIcon = {
                    Icon(Icons.Outlined.History,
                        contentDescription = null,
                        modifier = Modifier.size(16.dp))
                },
                label = { Text("History") })
            BrowserHarMenu(
                onShowScript = onShowScript,
                onResult = onResult)
        }
        if (showTabs || BrowserStore.tabs.isEmpty()) {
            Row(
                Modifier.fillMaxWidth().padding(
                    horizontal = 14.dp, vertical = 6.dp),
                verticalAlignment = Alignment.CenterVertically
            ) {
                OutlinedTextField(
                    value = newTabAddress,
                    onValueChange = { newTabAddress = it },
                    placeholder = { Text("Open in new tab") },
                    leadingIcon = {
                        Icon(Icons.Outlined.Search,
                            contentDescription = null)
                    },
                    singleLine = true,
                    keyboardOptions = KeyboardOptions(
                        capitalization =
                            KeyboardCapitalization.None,
                        keyboardType = KeyboardType.Uri,
                        imeAction = ImeAction.Go),
                    keyboardActions = KeyboardActions(
                        onGo = {
                            if (newTabAddress.isNotBlank()) {
                                BrowserStore.openLocal(
                                    newTabAddress,
                                    newTab = true)
                                newTabAddress = ""
                                showTabs = false
                            }
                        }),
                    modifier = Modifier.weight(1f))
                Spacer(Modifier.width(8.dp))
                Button(onClick = {
                    if (newTabAddress.isNotBlank()) {
                        BrowserStore.openLocal(
                            newTabAddress, newTab = true)
                        newTabAddress = ""
                        showTabs = false
                    }
                }) { Text("Buka") }
            }
        }
        if (showTabs && BrowserStore.tabs.isNotEmpty()) {
            LazyColumn(
                Modifier.fillMaxWidth()
                    .heightIn(max = 220.dp)
                    .padding(horizontal = 10.dp),
                contentPadding = PaddingValues(4.dp),
                verticalArrangement =
                    Arrangement.spacedBy(6.dp)
            ) {
                items(BrowserStore.tabs,
                    key = { it.id }) { tab ->
                    Card(
                        onClick = {
                            BrowserStore.switchLocalTab(tab.id)
                            showTabs = false
                        },
                        shape = RoundedCornerShape(12.dp)
                    ) {
                        Row(
                            Modifier.padding(
                                horizontal = 12.dp,
                                vertical = 8.dp),
                            verticalAlignment =
                                Alignment.CenterVertically
                        ) {
                            MJRPlainIcon(
                                Icons.Outlined.Language,
                                if (tab.id ==
                                    BrowserStore.activeTabId
                                ) {
                                    MJRAccent.Blue
                                } else {
                                    MJRAccent.Gray
                                },
                                size = 18)
                            Spacer(Modifier.width(8.dp))
                            Column(Modifier.weight(1f)) {
                                Text(
                                    tab.title.ifEmpty {
                                        "(tanpa judul)"
                                    },
                                    maxLines = 1,
                                    overflow =
                                        TextOverflow.Ellipsis,
                                    fontWeight =
                                        if (tab.id ==
                                            BrowserStore
                                                .activeTabId
                                        ) {
                                            FontWeight.Bold
                                        } else {
                                            FontWeight.Normal
                                        })
                                Text(tab.url,
                                    style = MaterialTheme
                                        .typography.bodySmall,
                                    color = MaterialTheme
                                        .colorScheme
                                        .onSurfaceVariant,
                                    maxLines = 1,
                                    overflow =
                                        TextOverflow.Ellipsis)
                            }
                            IconButton(onClick = {
                                BrowserStore
                                    .closeLocalTab(tab.id)
                            }) {
                                Icon(Icons.Outlined.Close,
                                    contentDescription =
                                        "Tutup tab")
                            }
                        }
                    }
                }
            }
        }
        Box(Modifier.weight(1f).fillMaxWidth()) {
            if (active == null) {
                Column(
                    Modifier.fillMaxSize()
                        .verticalScroll(
                            rememberScrollState())
                ) {
                    MJREmptyState(
                        title = "No Browser Tabs",
                        icon = Icons.Outlined.Explore,
                        accent = MJRAccent.Blue,
                        message = "Open a URL here or ask " +
                            "AI to use browser_open.")
                }
            } else {
                key(active.id) {
                    AndroidView(
                        factory = { ctx ->
                            val view = BrowserStore
                                .webViewFor(active.id)
                            (view.parent as? ViewGroup)
                                ?.removeView(view)
                            view
                        },
                        modifier = Modifier.fillMaxSize())
                }
            }
        }
    }
    if (showBookmarks) {
        BrowserUrlListDialog(
            title = "Bookmark",
            rows = BrowserStore.bookmarks.map {
                it.title to it.url
            },
            emptyText = "Belum ada bookmark. Buka halaman " +
                "lalu ketuk ikon bookmark di address bar.",
            onPick = { url ->
                showBookmarks = false
                BrowserStore.openLocal(url)
            },
            onDismiss = { showBookmarks = false })
    }
    if (showHistory) {
        BrowserUrlListDialog(
            title = "History",
            rows = BrowserStore.history.map {
                it.title.ifEmpty { it.url } to it.url
            },
            emptyText = "Belum ada history.",
            onPick = { url ->
                showHistory = false
                BrowserStore.openLocal(url)
            },
            onDismiss = { showHistory = false },
            onClear = {
                BrowserStore.clearHistory()
                showHistory = false
                BrowserStore.statusText =
                    "History dibersihkan."
            })
    }
}

@Composable
private fun BrowserUrlListDialog(
    title: String,
    rows: List<Pair<String, String>>,
    emptyText: String,
    onPick: (String) -> Unit,
    onDismiss: () -> Unit,
    onClear: (() -> Unit)? = null
) {
    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text(title) },
        text = {
            if (rows.isEmpty()) {
                Text(emptyText)
            } else {
                LazyColumn(
                    Modifier.heightIn(max = 420.dp),
                    verticalArrangement =
                        Arrangement.spacedBy(4.dp)
                ) {
                    items(rows) { (label, url) ->
                        Column(
                            Modifier.fillMaxWidth()
                                .clickable { onPick(url) }
                                .padding(vertical = 8.dp)
                        ) {
                            Text(label, maxLines = 1,
                                overflow =
                                    TextOverflow.Ellipsis,
                                fontWeight =
                                    FontWeight.SemiBold)
                            Text(url,
                                style = MaterialTheme
                                    .typography.bodySmall,
                                color = MaterialTheme
                                    .colorScheme
                                    .onSurfaceVariant,
                                maxLines = 1,
                                overflow =
                                    TextOverflow.Ellipsis)
                        }
                    }
                }
            }
        },
        confirmButton = {
            Row {
                if (onClear != null && rows.isNotEmpty()) {
                    TextButton(onClick = onClear) {
                        Text("Bersihkan")
                    }
                }
                TextButton(onClick = onDismiss) {
                    Text("Tutup")
                }
            }
        })
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun BrowserHarMenu(
    onShowScript: () -> Unit,
    onResult: (String, String) -> Unit
) {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    var open by remember { mutableStateOf(false) }
    Box {
        FilterChip(
            selected = BrowserStore.harRecording,
            onClick = { open = true },
            leadingIcon = {
                Icon(
                    if (BrowserStore.harRecording) {
                        Icons.Outlined.StopCircle
                    } else {
                        Icons.Outlined.Download
                    },
                    contentDescription = null,
                    modifier = Modifier.size(16.dp))
            },
            label = {
                Text(
                    if (BrowserStore.harRecording) {
                        "HAR ● ${BrowserStore.harEntries.size}"
                    } else {
                        "HAR (${BrowserStore.harEntries.size})"
                    })
            })
        DropdownMenu(expanded = open,
            onDismissRequest = { open = false }) {
            DropdownMenuItem(
                leadingIcon = {
                    MJRPlainIcon(
                        if (BrowserStore.harRecording) {
                            Icons.Outlined.StopCircle
                        } else {
                            Icons.Outlined.Download
                        },
                        MJRAccent.Red)
                },
                text = {
                    Text(
                        if (BrowserStore.harRecording) {
                            "Stop Rekam HAR"
                        } else {
                            "Mulai Rekam HAR"
                        })
                },
                onClick = {
                    open = false
                    scope.launch {
                        try {
                            if (BrowserStore.harRecording) {
                                browserToolPerform(
                                    "browser_har_stop",
                                    JSONObject())
                            } else {
                                browserToolPerform(
                                    "browser_har_start",
                                    JSONObject())
                            }
                        } catch (e: Exception) {
                            BrowserStore.statusText =
                                "HAR gagal: ${e.message}"
                        }
                    }
                })
            DropdownMenuItem(
                leadingIcon = {
                    MJRPlainIcon(Icons.Outlined.Share,
                        MJRAccent.Blue)
                },
                text = { Text("Export HAR 1.2 (.har)") },
                onClick = {
                    open = false
                    scope.launch {
                        try {
                            val (uri, path) =
                                withContext(Dispatchers.IO) {
                                    if (BrowserStore
                                            .isRemote &&
                                        BrowserStore
                                            .harEntries
                                            .isEmpty()
                                    ) {
                                        browserRemoteImportHar()
                                    }
                                    browserExportHarFile(
                                        BrowserStore
                                            .harEntries
                                            .toList())
                                }
                            onResult(
                                "HAR tersimpan",
                                "$path · " +
                                    "${BrowserStore.harEntries.size} entri.\n\n" +
                                    "File bisa berisi header " +
                                    "rahasia sesi login; " +
                                    "jangan dibagikan tanpa " +
                                    "menyensor. URI: $uri")
                        } catch (e: Exception) {
                            BrowserStore.statusText =
                                "Export HAR gagal: " +
                                    e.message
                        }
                    }
                })
            DropdownMenuItem(
                leadingIcon = {
                    MJRPlainIcon(Icons.Outlined.Share,
                        MJRAccent.Teal)
                },
                text = { Text("Export + Bagikan HAR") },
                onClick = {
                    open = false
                    scope.launch {
                        try {
                            val (uri, path) =
                                withContext(Dispatchers.IO) {
                                    if (BrowserStore
                                            .isRemote &&
                                        BrowserStore
                                            .harEntries
                                            .isEmpty()
                                    ) {
                                        browserRemoteImportHar()
                                    }
                                    browserExportHarFile(
                                        BrowserStore
                                            .harEntries
                                            .toList())
                                }
                            browserShareUri(
                                context, uri,
                                "application/json",
                                "Bagikan file HAR")
                            BrowserStore.statusText =
                                "HAR tersimpan: $path"
                        } catch (e: Exception) {
                            BrowserStore.statusText =
                                "Export HAR gagal: " +
                                    e.message
                        }
                    }
                })
            DropdownMenuItem(
                leadingIcon = {
                    MJRPlainIcon(Icons.Outlined.Code,
                        MJRAccent.Green)
                },
                text = {
                    Text("Buat Script Python/PHP dari HAR")
                },
                onClick = {
                    open = false
                    onShowScript()
                })
            DropdownMenuItem(
                leadingIcon = {
                    MJRPlainIcon(Icons.Outlined.Delete,
                        MJRAccent.Red)
                },
                text = { Text("Hapus Entri HAR") },
                onClick = {
                    open = false
                    BrowserStore.clearHar()
                    BrowserStore.statusText =
                        "Entri HAR dihapus."
                })
            HorizontalDivider()
            DropdownMenuItem(
                leadingIcon = {
                    MJRPlainIcon(
                        Icons.Outlined.Language,
                        MJRAccent.Gray)
                },
                text = {
                    Text(
                        "Hook JS fetch/XHR: request awal " +
                            "halaman, service worker, " +
                            "iframe beda origin, dan " +
                            "WebSocket tidak tertangkap. " +
                            "Body maks 256 KB, binary " +
                            "dilewati.",
                        style = MaterialTheme.typography
                            .bodySmall)
                },
                onClick = { open = false })
        }
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun BrowserRemoteContent(
    onShowScript: () -> Unit,
    onResult: (String, String) -> Unit
) {
    val scope = rememberCoroutineScope()
    BrowserStore.tick
    var showSetup by remember {
        mutableStateOf(!BrowserStore.remoteConfigured)
    }
    var address by remember { mutableStateOf("") }
    var typeSelector by remember { mutableStateOf("") }
    var typeValue by remember { mutableStateOf("") }
    var extractText by remember { mutableStateOf("") }

    // Polling screenshot selama mode remote tampil.
    LaunchedEffect(
        BrowserStore.remoteConfigured, showSetup
    ) {
        if (!BrowserStore.remoteConfigured || showSetup) {
            return@LaunchedEffect
        }
        try {
            BrowserStore.remoteStatus =
                browserRemoteHealth()
            browserRemoteRefreshTabs()
        } catch (e: Exception) {
            BrowserStore.remoteStatus =
                "Remote VPS tidak terjangkau: ${e.message}"
        }
        while (true) {
            try {
                browserRemoteRefreshTask()
                BrowserStore.remoteScreenshot =
                    browserRemoteScreenshotBitmap()
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                BrowserStore.remoteStatus =
                    "Screenshot remote gagal: ${e.message}"
                delay(4000)
            }
            delay(2000)
        }
    }

    if (showSetup || !BrowserStore.remoteConfigured) {
        BrowserRemoteSetup(
            onSaved = { showSetup = false })
        return
    }

    Column(Modifier.fillMaxSize()) {
        Row(
            Modifier.fillMaxWidth().padding(
                horizontal = 14.dp, vertical = 6.dp),
            verticalAlignment = Alignment.CenterVertically
        ) {
            OutlinedTextField(
                value = address,
                onValueChange = { address = it },
                placeholder = {
                    Text("Open in new tab (Remote VPS)")
                },
                leadingIcon = {
                    Icon(Icons.Outlined.Search,
                        contentDescription = null)
                },
                singleLine = true,
                keyboardOptions = KeyboardOptions(
                    capitalization =
                        KeyboardCapitalization.None,
                    keyboardType = KeyboardType.Uri,
                    imeAction = ImeAction.Go),
                keyboardActions = KeyboardActions(
                    onGo = {
                        if (address.isNotBlank()) {
                            scope.launch {
                                try {
                                    browserToolPerform(
                                        "browser_open",
                                        JSONObject()
                                            .put("url", address)
                                            .put("new_tab",
                                                true))
                                    address = ""
                                } catch (e: Exception) {
                                    BrowserStore.statusText =
                                        "Buka remote gagal: " +
                                            e.message
                                }
                            }
                        }
                    }),
                modifier = Modifier.weight(1f))
            Spacer(Modifier.width(8.dp))
            Button(onClick = {
                if (address.isNotBlank()) {
                    scope.launch {
                        try {
                            browserToolPerform(
                                "browser_open",
                                JSONObject()
                                    .put("url", address)
                                    .put("new_tab", true))
                            address = ""
                        } catch (e: Exception) {
                            BrowserStore.statusText =
                                "Buka remote gagal: " +
                                    e.message
                        }
                    }
                }
            }) { Text("Buka") }
            IconButton(onClick = { showSetup = true }) {
                Icon(Icons.Outlined.Settings,
                    contentDescription =
                        "Pengaturan Remote VPS")
            }
        }
        if (BrowserStore.remoteStatus.isNotEmpty()) {
            Text(BrowserStore.remoteStatus,
                style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme
                    .onSurfaceVariant,
                modifier = Modifier.padding(
                    horizontal = 14.dp))
        }
        if (BrowserStore.remoteStepText.isNotEmpty()) {
            Text(BrowserStore.remoteStepText,
                style = MaterialTheme.typography.bodySmall,
                color = MJRAccent.Purple,
                modifier = Modifier.padding(
                    horizontal = 14.dp))
        }
        if (BrowserStore.remoteTabs.isEmpty()) {
            MJREmptyState(
                title = "No Browser Tabs",
                icon = Icons.Outlined.Dns,
                accent = MJRAccent.Teal,
                message = "Open a URL here or ask AI to " +
                    "use browser_open. (Remote VPS: " +
                    BrowserStore.remoteEndpoint + ")")
        } else {
            Row(
                Modifier.fillMaxWidth()
                    .horizontalScroll(rememberScrollState())
                    .padding(horizontal = 10.dp, vertical = 4.dp),
                horizontalArrangement =
                    Arrangement.spacedBy(8.dp)
            ) {
                for (tab in BrowserStore.remoteTabs) {
                    FilterChip(
                        selected = tab.id ==
                            BrowserStore.remoteActiveTabId,
                        onClick = {
                            BrowserStore.remoteActiveTabId =
                                tab.id
                            BrowserStore.statusText =
                                "Tab Remote VPS aktif: " +
                                    tab.title.ifEmpty {
                                        tab.url
                                    }
                            BrowserStore.tick++
                        },
                        label = {
                            Text(
                                tab.title.ifEmpty { tab.url }
                                    .take(28),
                                maxLines = 1)
                        })
                }
            }
        }
        // Screenshot Chromium VPS; ketuk = klik di titik
        // itu (koordinat diskalakan ke ukuran gambar).
        Box(
            Modifier.weight(1f).fillMaxWidth()
                .padding(horizontal = 10.dp)
                .background(
                    MaterialTheme.colorScheme.surfaceVariant,
                    RoundedCornerShape(12.dp)),
            contentAlignment = Alignment.Center
        ) {
            val bitmap = BrowserStore.remoteScreenshot
            if (bitmap == null) {
                Column(
                    horizontalAlignment =
                        Alignment.CenterHorizontally
                ) {
                    CircularProgressIndicator()
                    Spacer(Modifier.height(8.dp))
                    Text("Menunggu screenshot Remote VPS…",
                        style = MaterialTheme.typography
                            .bodySmall)
                }
            } else {
                AndroidView(
                    factory = { ctx ->
                        ImageView(ctx).apply {
                            scaleType =
                                ImageView.ScaleType.FIT_CENTER
                            setOnTouchListener { view, event ->
                                if (event.action ==
                                    MotionEvent.ACTION_UP
                                ) {
                                    val bmp =
                                        BrowserStore
                                            .remoteScreenshot
                                    if (bmp != null &&
                                        view.width > 0 &&
                                        view.height > 0
                                    ) {
                                        val scale = minOf(
                                            view.width.toFloat() /
                                                bmp.width,
                                            view.height.toFloat() /
                                                bmp.height)
                                        val shownW =
                                            bmp.width * scale
                                        val shownH =
                                            bmp.height * scale
                                        val offsetX =
                                            (view.width -
                                                shownW) / 2f
                                        val offsetY =
                                            (view.height -
                                                shownH) / 2f
                                        val x = ((event.x -
                                            offsetX) / scale)
                                            .toInt().coerceIn(
                                                0, bmp.width - 1)
                                        val y = ((event.y -
                                            offsetY) / scale)
                                            .toInt().coerceIn(
                                                0, bmp.height - 1)
                                        scope.launch {
                                            try {
                                                browserRemotePost(
                                                    "/tap",
                                                    JSONObject()
                                                        .put("x", x)
                                                        .put("y", y))
                                                BrowserStore
                                                    .remoteScreenshot =
                                                    browserRemoteScreenshotBitmap()
                                            } catch (e: Exception) {
                                                BrowserStore
                                                    .statusText =
                                                    "Klik remote gagal: " +
                                                        e.message
                                            }
                                        }
                                    }
                                }
                                true
                            }
                        }
                    },
                    update = { view ->
                        view.setImageBitmap(bitmap)
                    },
                    modifier = Modifier.fillMaxSize())
            }
        }
        Row(
            Modifier.fillMaxWidth()
                .horizontalScroll(rememberScrollState())
                .padding(horizontal = 10.dp, vertical = 4.dp),
            horizontalArrangement = Arrangement.spacedBy(8.dp),
            verticalAlignment = Alignment.CenterVertically
        ) {
            FilterChip(
                selected = false,
                onClick = {
                    scope.launch {
                        try {
                            browserToolPerform(
                                "browser_scroll",
                                JSONObject()
                                    .put("direction", "up")
                                    .put("amount", 800))
                        } catch (e: Exception) {
                            BrowserStore.statusText =
                                "Scroll gagal: ${e.message}"
                        }
                    }
                },
                label = { Text("Scroll ↑") })
            FilterChip(
                selected = false,
                onClick = {
                    scope.launch {
                        try {
                            browserToolPerform(
                                "browser_scroll",
                                JSONObject()
                                    .put("direction", "down")
                                    .put("amount", 800))
                        } catch (e: Exception) {
                            BrowserStore.statusText =
                                "Scroll gagal: ${e.message}"
                        }
                    }
                },
                label = { Text("Scroll ↓") })
            FilterChip(
                selected = false,
                onClick = {
                    scope.launch {
                        try {
                            extractText =
                                browserToolPerform(
                                    "browser_extract",
                                    JSONObject())
                        } catch (e: Exception) {
                            BrowserStore.statusText =
                                "Extract gagal: ${e.message}"
                        }
                    }
                },
                label = { Text("Extract Teks") })
            FilterChip(
                selected = false,
                onClick = {
                    scope.launch {
                        try {
                            val path = browserToolPerform(
                                "browser_screenshot",
                                JSONObject())
                            onResult("Screenshot", path)
                        } catch (e: Exception) {
                            BrowserStore.statusText =
                                "Screenshot gagal: " +
                                    e.message
                        }
                    }
                },
                leadingIcon = {
                    Icon(Icons.Outlined.PhotoCamera,
                        contentDescription = null,
                        modifier = Modifier.size(16.dp))
                },
                label = { Text("Screenshot") })
            BrowserHarMenu(
                onShowScript = onShowScript,
                onResult = onResult)
        }
        Row(
            Modifier.fillMaxWidth().padding(
                horizontal = 14.dp, vertical = 4.dp),
            verticalAlignment = Alignment.CenterVertically
        ) {
            OutlinedTextField(
                value = typeSelector,
                onValueChange = { typeSelector = it },
                placeholder = { Text("Selector CSS") },
                singleLine = true,
                modifier = Modifier.weight(1f))
            Spacer(Modifier.width(8.dp))
            OutlinedTextField(
                value = typeValue,
                onValueChange = { typeValue = it },
                placeholder = { Text("Teks yang diketik") },
                singleLine = true,
                modifier = Modifier.weight(1f))
            Spacer(Modifier.width(8.dp))
            Button(onClick = {
                scope.launch {
                    try {
                        browserToolPerform(
                            "browser_type", JSONObject()
                                .put("selector", typeSelector)
                                .put("value", typeValue))
                        typeValue = ""
                    } catch (e: Exception) {
                        BrowserStore.statusText =
                            "Ketik remote gagal: ${e.message}"
                    }
                }
            }) { Text("Ketik") }
        }
        Text(
            "Field password/kartu/OTP ditolak untuk AI " +
                "dan ketik dari sini. Login/captcha " +
                "selesaikan sendiri lewat ketukan " +
                "screenshot bila aman.",
            style = MaterialTheme.typography.bodySmall,
            color = MaterialTheme.colorScheme
                .onSurfaceVariant,
            modifier = Modifier.padding(
                horizontal = 14.dp, vertical = 2.dp))
    }
    if (extractText.isNotEmpty()) {
        AlertDialog(
            onDismissRequest = { extractText = "" },
            title = { Text("Isi Halaman (Remote VPS)") },
            text = {
                Text(extractText,
                    style = MaterialTheme.typography
                        .bodySmall,
                    modifier = Modifier
                        .heightIn(max = 480.dp)
                        .verticalScroll(
                            rememberScrollState()))
            },
            confirmButton = {
                TextButton(onClick = { extractText = "" }) {
                    Text("Tutup")
                }
            })
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun BrowserRemoteSetup(onSaved: () -> Unit) {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    var endpoint by remember {
        mutableStateOf(BrowserStore.remoteEndpoint)
    }
    var token by remember {
        mutableStateOf(BrowserStore.remoteToken)
    }
    var testing by remember { mutableStateOf(false) }
    val installCommands =
        "# Di VPS: Python 3.9+ + Chromium, server " +
            "stdlib-only (tanpa pip)\n" +
            "sudo apt update && sudo apt install -y " +
            "python3 chromium\n" +
            "# Token acak panjang (min 16 karakter):\n" +
            "python3 -c 'import secrets; " +
            "print(secrets.token_urlsafe(32))'\n" +
            "# Jalankan (bind 127.0.0.1; akses lewat SSH " +
            "tunnel/Tailscale/TLS):\n" +
            "BROWSER_TOKEN=<token-dari-langkah-di-atas> \\\n" +
            "  python3 backend/browser_server.py " +
            "--port 8792 --chromium chromium"
    Column(
        Modifier.fillMaxSize()
            .verticalScroll(rememberScrollState())
            .padding(16.dp),
        verticalArrangement = Arrangement.spacedBy(10.dp)
    ) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            MJRPlainIcon(Icons.Outlined.Dns,
                MJRAccent.Teal, size = 22)
            Spacer(Modifier.width(8.dp))
            Text("Remote VPS belum siap",
                style = MaterialTheme.typography.titleMedium,
                fontWeight = FontWeight.Bold)
        }
        Text(
            "Mode Remote VPS menjalankan Chromium asli " +
                "di VPS lewat backend/browser_server.py. " +
                "Selama endpoint/token kosong atau server " +
                "tidak terjangkau, mode ini tidak bisa " +
                "dipakai — tidak ada hasil pura-pura. " +
                "Mode Lokal tetap jalan penuh.",
            style = MaterialTheme.typography.bodySmall)
        OutlinedTextField(
            value = endpoint,
            onValueChange = { endpoint = it },
            label = { Text("Endpoint") },
            placeholder = {
                Text("https://browser.example.com " +
                    "atau http://IP-tailnet:8792")
            },
            leadingIcon = {
                Icon(Icons.Outlined.Language,
                    contentDescription = null)
            },
            singleLine = true,
            keyboardOptions = KeyboardOptions(
                capitalization =
                    KeyboardCapitalization.None,
                keyboardType = KeyboardType.Uri),
            modifier = Modifier.fillMaxWidth())
        OutlinedTextField(
            value = token,
            onValueChange = { token = it },
            label = { Text("Token") },
            placeholder = {
                Text("Token yang sama dengan di VPS")
            },
            leadingIcon = {
                Icon(Icons.Outlined.Settings,
                    contentDescription = null)
            },
            singleLine = true,
            visualTransformation =
                PasswordVisualTransformation(),
            keyboardOptions = KeyboardOptions(
                capitalization =
                    KeyboardCapitalization.None,
                keyboardType = KeyboardType.Password),
            modifier = Modifier.fillMaxWidth())
        Text(
            "Token tersimpan di EncryptedSharedPreferences " +
                "dan dikirim sebagai header X-MJR-Token. " +
                "Jangan ekspos HTTP polos + token ke " +
                "internet: pakai HTTPS reverse proxy, " +
                "Tailscale/WireGuard, atau SSH tunnel. " +
                "Detail: docs/browser-remote.md di repo.",
            style = MaterialTheme.typography.bodySmall,
            color = MaterialTheme.colorScheme
                .onSurfaceVariant)
        Row(
            horizontalArrangement =
                Arrangement.spacedBy(8.dp)
        ) {
            Button(onClick = {
                BrowserStore.saveRemoteSettings(
                    endpoint, token)
                if (BrowserStore.remoteConfigured) {
                    onSaved()
                }
            }) { Text("Simpan") }
            OutlinedButton(
                onClick = {
                    BrowserStore.saveRemoteSettings(
                        endpoint, token)
                    testing = true
                    scope.launch {
                        try {
                            BrowserStore.remoteStatus =
                                browserRemoteHealth()
                            browserRemoteRefreshTabs()
                            BrowserStore.statusText =
                                BrowserStore.remoteStatus
                            onSaved()
                        } catch (e: Exception) {
                            BrowserStore.remoteStatus =
                                "Tes koneksi gagal: " +
                                    e.message
                            BrowserStore.statusText =
                                BrowserStore.remoteStatus
                        } finally {
                            testing = false
                        }
                    }
                },
                enabled = !testing
            ) {
                Text(
                    if (testing) {
                        "Mengetes…"
                    } else {
                        "Simpan + Tes Koneksi"
                    })
            }
        }
        if (BrowserStore.remoteStatus.isNotEmpty()) {
            Text(BrowserStore.remoteStatus,
                style = MaterialTheme.typography.bodySmall)
        }
        HorizontalDivider()
        Text("Install backend di VPS",
            style = MaterialTheme.typography.titleSmall,
            fontWeight = FontWeight.Bold)
        Surface(
            color = MaterialTheme.colorScheme
                .surfaceVariant,
            shape = RoundedCornerShape(12.dp),
            modifier = Modifier.fillMaxWidth()
        ) {
            Text(installCommands,
                fontFamily = FontFamily.Monospace,
                style = MaterialTheme.typography.bodySmall,
                modifier = Modifier.padding(12.dp))
        }
        OutlinedButton(onClick = {
            browserCopyText(
                context, "Perintah install browser VPS",
                installCommands)
            BrowserStore.statusText =
                "Perintah install disalin."
        }) {
            Icon(Icons.Outlined.ContentCopy,
                contentDescription = null,
                modifier = Modifier.size(16.dp))
            Spacer(Modifier.width(6.dp))
            Text("Salin Perintah Install")
        }
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun BrowserScriptDialog(
    onDismiss: () -> Unit,
    onResult: (String, String) -> Unit
) {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    var language by remember {
        mutableStateOf("python")
    }
    var filter by remember { mutableStateOf("all") }
    var name by remember { mutableStateOf("") }
    var selectedIds by remember {
        mutableStateOf<Set<String>>(emptySet())
    }
    val entries = BrowserStore.harEntries.toList()
    val picked = browserFilterHarEntries(
        entries, filter, selectedIds)
    val isPhp = language == "php"
    val ext = if (isPhp) "php" else "py"
    val preview = remember(
        language, filter, selectedIds, entries.size
    ) {
        try {
            if (isPhp) {
                browserGeneratePhp(picked)
            } else {
                browserGeneratePython(picked)
            }
        } catch (e: Exception) {
            (if (isPhp) "// " else "# ") + e.message
        }
    }
    AlertDialog(
        onDismissRequest = onDismiss,
        title = {
            Text(if (isPhp) {
                "Script PHP dari HAR"
            } else {
                "Script Python dari HAR"
            })
        },
        text = {
            Column(
                Modifier.heightIn(max = 560.dp)
                    .verticalScroll(rememberScrollState()),
                verticalArrangement =
                    Arrangement.spacedBy(10.dp)
            ) {
                Text(
                    "PERINGATAN RAHASIA: script hasil " +
                        "generate bisa berisi header " +
                        "Authorization/Cookie dari sesi " +
                        "loginmu supaya bisa jalan. " +
                        "Jangan dibagikan tanpa " +
                        "menyensornya dulu.",
                    style = MaterialTheme.typography
                        .bodySmall,
                    color = MJRAccent.Red,
                    fontWeight = FontWeight.Bold)
                Row(
                    horizontalArrangement =
                        Arrangement.spacedBy(8.dp)
                ) {
                    for ((value, label) in listOf(
                        "python" to "Python",
                        "php" to "PHP"
                    )) {
                        FilterChip(
                            selected = language == value,
                            onClick = { language = value },
                            label = { Text(label) })
                    }
                }
                Text(
                    if (isPhp) {
                        "Script PHP cURL; menu Script " +
                            "grup PHP (shell heredoc php), " +
                            "file .php mentah siap " +
                            "php file.php."
                    } else {
                        "Script Python requests; menu " +
                            "Script grup Python, file .py."
                    },
                    style = MaterialTheme.typography
                        .bodySmall)
                Row(
                    Modifier.horizontalScroll(
                        rememberScrollState()),
                    horizontalArrangement =
                        Arrangement.spacedBy(8.dp)
                ) {
                    for ((value, label) in listOf(
                        "all" to "Semua",
                        "xhr" to "XHR/Fetch",
                        "successful" to "Sukses 2xx-3xx",
                        "pick" to "Pilih Sendiri"
                    )) {
                        FilterChip(
                            selected = filter == value,
                            onClick = { filter = value },
                            label = { Text(label) })
                    }
                }
                Text(
                    "${picked.size} dari ${entries.size} " +
                        "entri HAR akan jadi script.",
                    style = MaterialTheme.typography
                        .bodySmall)
                if (filter == "pick") {
                    if (entries.isEmpty()) {
                        Text("Belum ada entri HAR. Rekam " +
                            "dulu lewat menu HAR.")
                    }
                    for (entry in entries) {
                        Row(
                            Modifier.fillMaxWidth()
                                .clickable {
                                    selectedIds =
                                        if (entry.id in
                                            selectedIds
                                        ) {
                                            selectedIds -
                                                entry.id
                                        } else {
                                            selectedIds +
                                                entry.id
                                        }
                                }
                                .padding(vertical = 4.dp),
                            verticalAlignment =
                                Alignment.CenterVertically
                        ) {
                            Checkbox(
                                checked = entry.id in
                                    selectedIds,
                                onCheckedChange = { value ->
                                    selectedIds =
                                        if (value) {
                                            selectedIds +
                                                entry.id
                                        } else {
                                            selectedIds -
                                                entry.id
                                        }
                                })
                            Column(Modifier.weight(1f)) {
                                Text(
                                    "${entry.method} " +
                                        "${entry.status} " +
                                        entry.resourceType,
                                    style = MaterialTheme
                                        .typography
                                        .bodySmall,
                                    fontWeight =
                                        FontWeight.Bold)
                                Text(entry.url,
                                    style = MaterialTheme
                                        .typography
                                        .bodySmall,
                                    maxLines = 1,
                                    overflow =
                                        TextOverflow
                                            .Ellipsis)
                            }
                        }
                    }
                }
                OutlinedTextField(
                    value = name,
                    onValueChange = { name = it },
                    label = {
                        Text("Nama script (opsional)")
                    },
                    singleLine = true,
                    modifier = Modifier.fillMaxWidth())
                Text("Preview",
                    style = MaterialTheme.typography
                        .titleSmall,
                    fontWeight = FontWeight.Bold)
                Surface(
                    color = MaterialTheme.colorScheme
                        .surfaceVariant,
                    shape = RoundedCornerShape(12.dp),
                    modifier = Modifier.fillMaxWidth()
                ) {
                    Text(preview.take(8000),
                        fontFamily = FontFamily.Monospace,
                        style = MaterialTheme.typography
                            .bodySmall,
                        modifier = Modifier.padding(12.dp))
                }
                if (preview.length > 8000) {
                    Text("Preview dipotong 8.000 " +
                        "karakter; file tersimpan utuh.",
                        style = MaterialTheme.typography
                            .bodySmall)
                }
            }
        },
        confirmButton = {
            Column(horizontalAlignment = Alignment.End) {
                Button(
                    onClick = {
                        scope.launch {
                            try {
                                val (_, summary) =
                                    withContext(
                                        Dispatchers.IO
                                    ) {
                                        browserSaveScript(
                                            picked, name,
                                            language)
                                    }
                                onResult(
                                    if (isPhp) {
                                        "Script PHP tersimpan"
                                    } else {
                                        "Script Python " +
                                            "tersimpan"
                                    },
                                    summary)
                            } catch (e: Exception) {
                                BrowserStore.statusText =
                                    "Simpan script gagal: " +
                                        e.message
                                onDismiss()
                            }
                        }
                    },
                    enabled = picked.isNotEmpty()
                ) {
                    Text("Simpan ke Menu Script + " +
                        ".$ext")
                }
                Row {
                    TextButton(
                        onClick = {
                            scope.launch {
                                try {
                                    val (uri, summary) =
                                        withContext(
                                            Dispatchers.IO
                                        ) {
                                            browserSaveScript(
                                                picked, name,
                                                language)
                                        }
                                    browserShareUri(
                                        context, uri,
                                        if (isPhp) {
                                            "text/x-php"
                                        } else {
                                            "text/x-python"
                                        },
                                        if (isPhp) {
                                            "Bagikan script PHP"
                                        } else {
                                            "Bagikan script " +
                                                "Python"
                                        })
                                    onResult(
                                        if (isPhp) {
                                            "Script PHP"
                                        } else {
                                            "Script Python"
                                        },
                                        summary)
                                } catch (e: Exception) {
                                    BrowserStore.statusText =
                                        "Bagikan script " +
                                            "gagal: " +
                                            e.message
                                    onDismiss()
                                }
                            }
                        },
                        enabled = picked.isNotEmpty()
                    ) { Text("Simpan + Bagikan .$ext") }
                    TextButton(onClick = onDismiss) {
                        Text("Batal")
                    }
                }
            }
        })
}
