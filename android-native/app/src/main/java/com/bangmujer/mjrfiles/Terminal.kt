package com.bangmujer.mjrfiles

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.focusable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.*
import androidx.compose.material.icons.filled.CheckCircle
import androidx.compose.material.icons.outlined.Close
import androidx.compose.material.icons.outlined.KeyboardArrowDown
import androidx.compose.material.icons.outlined.KeyboardArrowUp
import androidx.compose.material.icons.outlined.Terminal
import androidx.compose.material.icons.outlined.Refresh
import androidx.compose.material.icons.automirrored.outlined.ArrowBack
import androidx.compose.material.icons.automirrored.outlined.KeyboardArrowLeft
import androidx.compose.material.icons.automirrored.outlined.KeyboardArrowRight
import androidx.compose.material.icons.automirrored.outlined.Send
import androidx.compose.material3.Button
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Text
import androidx.compose.material3.TopAppBar
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.input.key.Key
import androidx.compose.ui.input.key.KeyEventType
import androidx.compose.ui.input.key.isCtrlPressed
import androidx.compose.ui.input.key.key
import androidx.compose.ui.input.key.onPreviewKeyEvent
import androidx.compose.ui.input.key.type
import androidx.compose.ui.input.key.utf16CodePoint
import androidx.compose.ui.platform.LocalClipboardManager
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.text.withStyle
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import java.nio.ByteBuffer
import java.nio.CharBuffer
import java.nio.charset.CharsetDecoder
import java.nio.charset.CodingErrorAction
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

// Terminal PTY sederhana sendiri (tanpa library Termux):
// parser ANSI dasar (SGR warna/bold, cursor, erase) di atas SshShell.

private val TERM_BG = Color(0xFF080A0E)
private val TERM_FG = Color(0xFFD7DEE8)

private data class TermCell(
    val ch: Char,
    val fg: Color?,
    val bg: Color?,
    val bold: Boolean
)

private class AnsiTerminal(private val maxLines: Int = 600) {
    private val lines = mutableListOf<MutableList<TermCell>>(mutableListOf())
    private var row = 0
    private var col = 0
    private var savedRow = 0
    private var savedCol = 0
    private var fg: Color? = null
    private var bg: Color? = null
    private var bold = false

    // State parser escape yang bisa terpotong antar-chunk.
    private var escState = 0 // 0 normal, 1 ESC, 2 CSI, 3 OSC, 4 charset
    private val csiParams = StringBuilder()
    private var oscEsc = false

    @Synchronized
    fun feed(text: String) {
        for (ch in text) feedChar(ch)
        trim()
    }

    private fun trim() {
        while (lines.size > maxLines) {
            lines.removeAt(0)
            row = maxOf(0, row - 1)
            savedRow = maxOf(0, savedRow - 1)
        }
    }

    private fun ensureRow(r: Int) {
        while (lines.size <= r) lines.add(mutableListOf())
    }

    private fun putChar(ch: Char) {
        ensureRow(row)
        val line = lines[row]
        while (line.size <= col) line.add(TermCell(' ', null, null, false))
        line[col] = TermCell(ch, fg, bg, bold)
        col++
    }

    private fun feedChar(ch: Char) {
        when (escState) {
            1 -> { // sesudah ESC
                when (ch) {
                    '[' -> {
                        escState = 2
                        csiParams.clear()
                    }
                    ']' -> {
                        escState = 3
                        oscEsc = false
                    }
                    '(', ')', '*', '+' -> escState = 4
                    'M' -> { // reverse index
                        row = maxOf(0, row - 1)
                        escState = 0
                    }
                    'E' -> {
                        row++
                        col = 0
                        ensureRow(row)
                        escState = 0
                    }
                    'c' -> { // reset penuh
                        lines.clear()
                        lines.add(mutableListOf())
                        row = 0
                        col = 0
                        fg = null
                        bg = null
                        bold = false
                        escState = 0
                    }
                    else -> escState = 0 // sequence lain di-strip
                }
                return
            }
            2 -> { // CSI: kumpulkan sampai final byte @..~
                if (ch in '@'..'~') {
                    handleCsi(csiParams.toString(), ch)
                    escState = 0
                } else {
                    csiParams.append(ch)
                }
                return
            }
            3 -> { // OSC: sampai BEL atau ESC backslash
                if (oscEsc) {
                    escState = 0
                    oscEsc = false
                } else if (ch == '\u0007') {
                    escState = 0
                } else if (ch == '\u001B') {
                    oscEsc = true
                }
                return
            }
            4 -> { // charset designate: satu char lalu selesai
                escState = 0
                return
            }
        }
        when (ch) {
            '\u001B' -> escState = 1
            '\r' -> col = 0
            '\n' -> {
                row++
                ensureRow(row)
            }
            '\b' -> col = maxOf(0, col - 1)
            '\t' -> col = (col / 8 + 1) * 8
            '\u0007' -> Unit // bell
            else -> if (ch >= ' ') putChar(ch)
        }
    }

    private fun handleCsi(rawParams: String, final: Char) {
        val privateMode = rawParams.startsWith("?") ||
            rawParams.startsWith(">") || rawParams.startsWith("!")
        val params = rawParams.trimStart('?', '>', '!', ' ')
            .split(';')
            .map { it.toIntOrNull() }
        fun p(index: Int, default: Int): Int =
            params.getOrNull(index)?.takeIf { it > 0 } ?: default
        when (final) {
            'm' -> if (!privateMode) applySgr(params)
            'A' -> row = maxOf(0, row - p(0, 1))
            'B' -> {
                row += p(0, 1)
                ensureRow(row)
            }
            'C' -> col += p(0, 1)
            'D' -> col = maxOf(0, col - p(0, 1))
            'E' -> {
                row += p(0, 1)
                col = 0
                ensureRow(row)
            }
            'F' -> {
                row = maxOf(0, row - p(0, 1))
                col = 0
            }
            'G', '`' -> col = maxOf(0, p(0, 1) - 1)
            'H', 'f' -> {
                row = maxOf(0, p(0, 1) - 1)
                col = maxOf(0, p(1, 1) - 1)
                ensureRow(row)
            }
            'd' -> {
                row = maxOf(0, p(0, 1) - 1)
                ensureRow(row)
            }
            'J' -> eraseDisplay(params.getOrNull(0) ?: 0)
            'K' -> eraseLine(params.getOrNull(0) ?: 0)
            's' -> {
                savedRow = row
                savedCol = col
            }
            'u' -> {
                row = savedRow
                col = savedCol
                ensureRow(row)
            }
            'X' -> { // erase chars di posisi cursor
                ensureRow(row)
                val line = lines[row]
                val count = p(0, 1)
                for (i in col until minOf(line.size, col + count)) {
                    line[i] = TermCell(' ', null, null, false)
                }
            }
            else -> Unit // mode h/l, scroll region r, dll diabaikan
        }
    }

    private fun eraseDisplay(mode: Int) {
        when (mode) {
            0 -> {
                eraseLine(0)
                while (lines.size > row + 1) lines.removeAt(lines.size - 1)
            }
            1 -> {
                for (r in 0 until row) {
                    if (r < lines.size) lines[r] = mutableListOf()
                }
                eraseLine(1)
            }
            else -> { // 2 / 3: bersihkan semua
                lines.clear()
                lines.add(mutableListOf())
                row = 0
                col = 0
            }
        }
    }

    private fun eraseLine(mode: Int) {
        ensureRow(row)
        val line = lines[row]
        when (mode) {
            0 -> while (line.size > col) line.removeAt(line.size - 1)
            1 -> {
                for (i in 0..minOf(col, line.size - 1)) {
                    if (i < line.size) line[i] = TermCell(' ', null, null, false)
                }
            }
            else -> lines[row] = mutableListOf()
        }
    }

    private fun applySgr(params: List<Int?>) {
        val values = if (params.isEmpty() || params.all { it == null }) {
            listOf(0)
        } else {
            params.map { it ?: 0 }
        }
        var i = 0
        while (i < values.size) {
            when (val code = values[i]) {
                0 -> {
                    fg = null
                    bg = null
                    bold = false
                }
                1 -> bold = true
                22 -> bold = false
                in 30..37 -> fg = ansiColor(code - 30, bright = false)
                39 -> fg = null
                in 40..47 -> bg = ansiColor(code - 40, bright = false)
                49 -> bg = null
                in 90..97 -> fg = ansiColor(code - 90, bright = true)
                in 100..107 -> bg = ansiColor(code - 100, bright = true)
                38, 48 -> {
                    val isFg = code == 38
                    when (values.getOrNull(i + 1)) {
                        5 -> {
                            val color = color256(values.getOrNull(i + 2) ?: 0)
                            if (isFg) fg = color else bg = color
                            i += 2
                        }
                        2 -> {
                            val r = (values.getOrNull(i + 2) ?: 0).coerceIn(0, 255)
                            val g = (values.getOrNull(i + 3) ?: 0).coerceIn(0, 255)
                            val b = (values.getOrNull(i + 4) ?: 0).coerceIn(0, 255)
                            val color = Color(r, g, b)
                            if (isFg) fg = color else bg = color
                            i += 4
                        }
                    }
                }
                else -> Unit // italic/underline/dim dll diabaikan
            }
            i++
        }
    }

    private fun ansiColor(index: Int, bright: Boolean): Color {
        val normal = listOf(
            Color(0xFF3A3F4B), Color(0xFFE5484D), Color(0xFF46A758),
            Color(0xFFF5D90A), Color(0xFF3E8EE6), Color(0xFFC26DD6),
            Color(0xFF2FB8C6), Color(0xFFD7DEE8)
        )
        val brightColors = listOf(
            Color(0xFF6E7686), Color(0xFFFF6369), Color(0xFF5FD08A),
            Color(0xFFFFE95C), Color(0xFF6CB8FF), Color(0xFFE08EF0),
            Color(0xFF53D8E8), Color(0xFFFFFFFF)
        )
        return (if (bright) brightColors else normal)[index.coerceIn(0, 7)]
    }

    private fun color256(n: Int): Color = when {
        n < 8 -> ansiColor(n, bright = false)
        n < 16 -> ansiColor(n - 8, bright = true)
        n < 232 -> {
            val v = n - 16
            fun channel(c: Int): Int = if (c == 0) 0 else 55 + c * 40
            Color(channel(v / 36), channel(v / 6 % 6), channel(v % 6))
        }
        else -> {
            val gray = 8 + (n - 232) * 10
            Color(gray, gray, gray)
        }
    }

    @Synchronized
    fun snapshot(): AnnotatedString = buildAnnotatedString {
        for ((rowIndex, line) in lines.withIndex()) {
            if (rowIndex > 0) append('\n')
            var runStart = 0
            while (runStart < line.size) {
                val first = line[runStart]
                var runEnd = runStart + 1
                while (runEnd < line.size) {
                    val cell = line[runEnd]
                    if (cell.fg != first.fg || cell.bg != first.bg ||
                        cell.bold != first.bold
                    ) break
                    runEnd++
                }
                val isCursorRun = rowIndex == row && col in runStart until runEnd
                if (isCursorRun) {
                    // Gambar run dalam tiga potong supaya sel cursor terbalik.
                    appendRun(line, runStart, col)
                    val cell = line[col]
                    withStyle(
                        SpanStyle(
                            color = TERM_BG,
                            background = cell.fg ?: TERM_FG,
                            fontWeight = if (cell.bold) FontWeight.Bold else null
                        )
                    ) { append(cell.ch.toString()) }
                    appendRun(line, col + 1, runEnd)
                } else {
                    appendRun(line, runStart, runEnd)
                }
                runStart = runEnd
            }
            if (rowIndex == row && col >= line.size) {
                // Cursor sesudah akhir baris: blok spasi terbalik.
                if (col > line.size) append(" ".repeat(col - line.size))
                withStyle(SpanStyle(color = TERM_BG, background = TERM_FG)) {
                    append(" ")
                }
            }
        }
    }

    private fun AnnotatedString.Builder.appendRun(
        line: List<TermCell>,
        from: Int,
        until: Int
    ) {
        if (from >= until) return
        val first = line[from]
        val text = buildString {
            for (i in from until until) append(line[i].ch)
        }
        withStyle(
            SpanStyle(
                color = first.fg ?: TERM_FG,
                background = first.bg ?: Color.Transparent,
                fontWeight = if (first.bold) FontWeight.Bold else null
            )
        ) { append(text) }
    }
}

// Decode UTF-8 incremental: chunk PTY bisa memotong karakter multi-byte.
private class Utf8StreamDecoder {
    private val decoder: CharsetDecoder = Charsets.UTF_8.newDecoder()
        .onMalformedInput(CodingErrorAction.REPLACE)
        .onUnmappableCharacter(CodingErrorAction.REPLACE)
    private var pending = ByteArray(0)

    @Synchronized
    fun decode(bytes: ByteArray): String {
        val input = ByteBuffer.wrap(pending + bytes)
        val output = CharBuffer.allocate(input.remaining() + 16)
        decoder.decode(input, output, false)
        pending = ByteArray(input.remaining()).also { input.get(it) }
        output.flip()
        return output.toString()
    }
}

// Holder per sesi supaya unregister di onDispose tidak tertukar
// dengan sesi reconnect berikutnya.
private class SessionRegistration {
    var registered = false
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun TerminalSessionScreen(
    store: AppStore,
    profile: HostProfile,
    onBack: () -> Unit
) {
    val scope = rememberCoroutineScope()
    var sessionTick by remember(profile.id) { mutableIntStateOf(0) }
    val terminal = remember(profile.id, sessionTick) { AnsiTerminal() }
    val decoder = remember(profile.id, sessionTick) { Utf8StreamDecoder() }
    val shell = remember(profile.id, sessionTick) { SshShell(profile, store) }
    var screenText by remember(profile.id, sessionTick) {
        mutableStateOf(AnnotatedString(""))
    }
    var status by remember(profile.id, sessionTick) { mutableStateOf("Menghubungkan…") }
    var connected by remember(profile.id, sessionTick) { mutableStateOf(false) }
    var error by remember(profile.id, sessionTick) { mutableStateOf<String?>(null) }
    var stage by remember(profile.id, sessionTick) { mutableIntStateOf(0) }
    var failedStage by remember(profile.id, sessionTick) { mutableIntStateOf(-1) }
    var elapsed by remember(profile.id, sessionTick) { mutableStateOf(0.0) }
    var closedExternally by remember(profile.id, sessionTick) {
        mutableStateOf(false)
    }
    val connLogs = remember(profile.id, sessionTick) {
        mutableStateListOf<String>()
    }
    val sessionToken = remember(profile.id, sessionTick) {
        java.util.UUID.randomUUID().toString()
    }
    val registration = remember(profile.id, sessionTick) { SessionRegistration() }
    var cols by remember(profile.id) { mutableIntStateOf(80) }
    var rows by remember(profile.id) { mutableIntStateOf(24) }
    var commandInput by remember(profile.id) { mutableStateOf("") }
    var directBuffer by remember(profile.id) { mutableStateOf("") }
    val focusRequester = remember { FocusRequester() }
    val verticalScroll = rememberScrollState()
    val horizontalScroll = rememberScrollState()

    fun markConnected() {
        if (!connected) {
            connected = true
            status = "Terhubung"
            synchronized(registration) {
                if (!registration.registered) {
                    TerminalRegistry.register(profile.id, sessionToken) {
                        closedExternally = true
                        connected = false
                        status = "Sesi ditutup"
                        CoroutineScope(Dispatchers.IO).launch {
                            try { shell.close() } catch (e: Exception) {}
                        }
                    }
                    registration.registered = true
                }
            }
        }
    }

    fun feedLocal(text: String) {
        terminal.feed(text)
        screenText = terminal.snapshot()
    }

    fun sendBytes(bytes: ByteArray) {
        if (!connected) return
        scope.launch {
            try {
                shell.send(bytes)
            } catch (e: Exception) {
                if (e is kotlinx.coroutines.CancellationException) throw e
                status = "Kirim gagal: ${e.message ?: "tidak diketahui"}"
            }
        }
    }

    fun sendText(text: String) {
        if (text.isNotEmpty()) sendBytes(text.toByteArray(Charsets.UTF_8))
    }

    LaunchedEffect(profile.id, sessionTick) {
        val startedAt = System.currentTimeMillis()
        while (!connected && error == null && !closedExternally) {
            elapsed = (System.currentTimeMillis() - startedAt) / 1000.0
            delay(100)
        }
    }

    LaunchedEffect(profile.id, sessionTick) {
        status = "Menghubungkan…"
        error = null
        connected = false
        stage = 0
        failedStage = -1
        connLogs.clear()
        // Tunggu ukuran grid sebenarnya terukur supaya PTY pas.
        delay(350)
        try {
            shell.connect(
                cols, rows,
                onStage = { nextStage, message ->
                    scope.launch {
                        stage = nextStage
                        connLogs.add(message)
                    }
                }
            ) { data ->
                val text = decoder.decode(data)
                if (text.isNotEmpty()) {
                    terminal.feed(text)
                    screenText = terminal.snapshot()
                }
                if (!connected) {
                    scope.launch {
                        stage = 4
                        connLogs.add("Shell ready")
                    }
                }
                markConnected()
            }
            // Channel terbuka; prompt pertama menandai siap. Bila server
            // diam, anggap siap setelah jeda singkat supaya tidak macet
            // di kartu Opening Shell.
            scope.launch {
                delay(1500)
                if (!connected && error == null && !closedExternally) {
                    stage = 4
                    connLogs.add("Shell ready")
                    markConnected()
                }
            }
        } catch (e: Exception) {
            if (e is kotlinx.coroutines.CancellationException) throw e
            connected = false
            if (!closedExternally) {
                failedStage = stage
                status = "Gagal terhubung"
                error = e.message ?: "Login gagal."
                connLogs.add("Failed: ${error}")
                feedLocal("\r\n[login gagal] ${error}\r\n")
            }
        }
    }

    LaunchedEffect(cols, rows, connected) {
        if (connected) {
            try {
                shell.resize(cols, rows)
            } catch (e: Exception) {
                if (e is kotlinx.coroutines.CancellationException) throw e
            }
        }
    }

    DisposableEffect(profile.id, sessionTick) {
        onDispose {
            if (registration.registered) {
                TerminalRegistry.unregister(profile.id, sessionToken)
                registration.registered = false
            }
            // Scope komposisi sudah dibatalkan saat dispose; pakai scope
            // lepas supaya close() tetap jalan.
            CoroutineScope(Dispatchers.IO).launch {
                try {
                    shell.close()
                } catch (e: Exception) {
                    // Sesi sudah mati, abaikan.
                }
            }
        }
    }

    // Scroll otomatis ke bawah tiap output baru.
    LaunchedEffect(screenText) {
        verticalScroll.scrollTo(verticalScroll.maxValue)
    }

    Scaffold(
        topBar = {
            TopAppBar(
                title = {
                    Row(
                        horizontalArrangement = Arrangement.spacedBy(8.dp),
                        verticalAlignment = Alignment.CenterVertically
                    ) {
                        MJRPlainIcon(Icons.Outlined.Terminal, MJRAccent.Green)
                        Text(
                            "Terminal · ${profile.name}",
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis
                        )
                    }
                },
                navigationIcon = {
                    IconButton(onClick = onBack) {
                        Icon(Icons.AutoMirrored.Outlined.ArrowBack, contentDescription = "Kembali")
                    }
                },
                actions = {
                    IconButton(onClick = { sessionTick++ }) {
                        Icon(Icons.Outlined.Refresh, contentDescription = "Reconnect")
                    }
                    IconButton(onClick = onBack) {
                        Icon(Icons.Outlined.Close, contentDescription = "Tutup sesi")
                    }
                }
            )
        }
    ) { padding ->
        Box(
            Modifier
                .fillMaxSize()
                .padding(padding)
        ) {
        Column(
            Modifier
                .fillMaxSize()
                .background(TERM_BG)
        ) {
            Row(
                Modifier
                    .fillMaxWidth()
                    .background(MaterialTheme.colorScheme.surface)
                    .padding(horizontal = 14.dp, vertical = 8.dp),
                horizontalArrangement = Arrangement.spacedBy(8.dp),
                verticalAlignment = Alignment.CenterVertically
            ) {
                Box(
                    Modifier
                        .size(9.dp)
                        .clip(CircleShape)
                        .background(
                            when {
                                connected -> Color(0xFF43A047)
                                error != null -> Color(0xFFE53935)
                                else -> Color(0xFFFB8C00)
                            }
                        )
                )
                MJRPlainIcon(Icons.Outlined.Dns, MJRAccent.Teal, size = 15)
                Text(
                    profile.detail,
                    fontFamily = FontFamily.Monospace,
                    style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                    modifier = Modifier.weight(1f)
                )
                if (!connected && error == null) {
                    CircularProgressIndicator(Modifier.size(16.dp), strokeWidth = 2.dp)
                }
                Text(
                    status,
                    style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant
                )
            }

            if (error != null) {
                Row(
                    Modifier
                        .fillMaxWidth()
                        .background(MaterialTheme.colorScheme.errorContainer)
                        .padding(horizontal = 14.dp, vertical = 8.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(10.dp)
                ) {
                    MJRPlainIcon(Icons.Outlined.Warning, MJRAccent.Red)
                    Text(
                        error ?: "",
                        style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme.onErrorContainer,
                        modifier = Modifier.weight(1f)
                    )
                    Button(onClick = { sessionTick++ }) {
                        Icon(
                            Icons.Outlined.Refresh,
                            contentDescription = null,
                            modifier = Modifier.size(16.dp)
                        )
                        Spacer(Modifier.width(6.dp))
                        Text("Coba lagi")
                    }
                }
            }

            BoxWithConstraints(
                Modifier
                    .fillMaxWidth()
                    .weight(1f)
                    .background(TERM_BG)
                    .clickableNoRipple { focusRequester.requestFocus() }
                    .onPreviewKeyEvent { event ->
                        if (event.type != KeyEventType.KeyDown) {
                            false
                        } else {
                            handleTerminalKey(
                                event = event,
                                send = { sendText(it) },
                                onBackspace = {
                                    if (directBuffer.isNotEmpty()) {
                                        directBuffer = directBuffer.dropLast(1)
                                    }
                                },
                                onEnter = { directBuffer = "" }
                            )
                        }
                    }
            ) {
                val density = LocalDensity.current
                val fontSize = 12.sp
                // Lebar karakter monospace kira-kira 0.6 x font size.
                val charWidthDp = with(density) { (fontSize * 0.6f).toDp() }
                val lineHeightDp = with(density) { 14.sp.toDp() }
                val measuredCols = (maxWidth / charWidthDp).toInt().coerceIn(20, 240)
                val measuredRows = (maxHeight / lineHeightDp).toInt().coerceIn(5, 100)
                LaunchedEffect(measuredCols, measuredRows) {
                    cols = measuredCols
                    rows = measuredRows
                }

                Box(
                    Modifier
                        .fillMaxSize()
                        .verticalScroll(verticalScroll)
                        .horizontalScroll(horizontalScroll)
                        .padding(8.dp)
                ) {
                    Text(
                        text = screenText,
                        fontFamily = FontFamily.Monospace,
                        fontSize = fontSize,
                        lineHeight = 14.sp,
                        color = TERM_FG,
                        softWrap = false
                    )
                }

                // Field tersembunyi penangkap ketikan langsung: tap area
                // terminal memfokuskan field ini dan membuka keyboard.
                BasicTextField(
                    value = directBuffer,
                    onValueChange = { newValue ->
                        val old = directBuffer
                        var prefix = 0
                        while (prefix < minOf(old.length, newValue.length) &&
                            old[prefix] == newValue[prefix]
                        ) prefix++
                        val removed = old.length - prefix
                        val added = newValue.substring(prefix)
                        if (removed > 0) sendText("\u007F".repeat(removed))
                        if (added.isNotEmpty()) sendText(added)
                        directBuffer = if (newValue.length > 400) "" else newValue
                    },
                    modifier = Modifier
                        .size(1.dp)
                        .alpha(0f)
                        .focusRequester(focusRequester)
                        .focusable(),
                    textStyle = MaterialTheme.typography.bodySmall
                        .copy(color = Color.Transparent),
                    cursorBrush = SolidColor(Color.Transparent),
                    singleLine = true,
                    keyboardOptions = KeyboardOptions(
                        capitalization = KeyboardCapitalization.None,
                        autoCorrectEnabled = false,
                        keyboardType = KeyboardType.Ascii,
                        imeAction = ImeAction.Send
                    ),
                    keyboardActions = KeyboardActions(
                        onSend = {
                            directBuffer = ""
                            sendText("\r")
                        }
                    )
                )

            }

            // Quick commands dari store.
            if (store.quickCommands.isNotEmpty()) {
                Row(
                    Modifier
                        .fillMaxWidth()
                        .background(MaterialTheme.colorScheme.surface)
                        .horizontalScroll(rememberScrollState())
                        .padding(horizontal = 12.dp, vertical = 8.dp),
                    horizontalArrangement = Arrangement.spacedBy(8.dp)
                ) {
                    for (item in store.quickCommands) {
                        AccessoryChip(
                            item.first,
                            mjrQuickCommandIconSpec(item.first).first,
                            mjrQuickCommandIconSpec(item.first).second
                        ) {
                            sendText(item.second + "\n")
                        }
                    }
                }
            }

            // Accessory bar: Ctrl, Tab, Esc, panah, simbol.
            Row(
                Modifier
                    .fillMaxWidth()
                    .background(MaterialTheme.colorScheme.surface)
                    .horizontalScroll(rememberScrollState())
                    .padding(horizontal = 12.dp, vertical = 6.dp),
                horizontalArrangement = Arrangement.spacedBy(8.dp)
            ) {
                val keys = listOf(
                    "Ctrl+C" to "\u0003",
                    "Ctrl+D" to "\u0004",
                    "Ctrl+Z" to "\u001A",
                    "Ctrl+L" to "\u000C",
                    "Tab" to "\t",
                    "Esc" to "\u001B",
                    "↑" to "\u001B[A",
                    "↓" to "\u001B[B",
                    "←" to "\u001B[D",
                    "→" to "\u001B[C",
                    "|" to "|",
                    "~" to "~",
                    "/" to "/",
                    "-" to "-"
                )
                for ((label, sequence) in keys) {
                    AccessoryChip(
                        label,
                        when (label) {
                            "↑" -> Icons.Outlined.KeyboardArrowUp
                            "↓" -> Icons.Outlined.KeyboardArrowDown
                            "←" -> Icons.AutoMirrored.Outlined.KeyboardArrowLeft
                            "→" -> Icons.AutoMirrored.Outlined.KeyboardArrowRight
                            "Tab" -> Icons.Outlined.KeyboardTab
                            "Esc" -> Icons.Outlined.Close
                            else -> Icons.Outlined.Keyboard
                        },
                        MJRAccent.Gray
                    ) { sendText(sequence) }
                }
            }

            // Bar input perintah: fallback andal selain ketik langsung.
            Row(
                Modifier
                    .fillMaxWidth()
                    .background(MaterialTheme.colorScheme.surface)
                    .padding(horizontal = 12.dp, vertical = 8.dp),
                horizontalArrangement = Arrangement.spacedBy(8.dp),
                verticalAlignment = Alignment.CenterVertically
            ) {
                OutlinedTextField(
                    value = commandInput,
                    onValueChange = { commandInput = it },
                    placeholder = { Text("Perintah…") },
                    leadingIcon = {
                        MJRPlainIcon(Icons.Outlined.Terminal, MJRAccent.Green)
                    },
                    singleLine = true,
                    keyboardOptions = KeyboardOptions(
                        capitalization = KeyboardCapitalization.None,
                        autoCorrectEnabled = false,
                        imeAction = ImeAction.Send
                    ),
                    keyboardActions = KeyboardActions(
                        onSend = {
                            if (commandInput.isNotEmpty()) {
                                sendText(commandInput + "\n")
                                commandInput = ""
                            }
                        }
                    ),
                    textStyle = MaterialTheme.typography.bodyMedium
                        .copy(fontFamily = FontFamily.Monospace),
                    modifier = Modifier.weight(1f)
                )
                Button(
                    enabled = connected,
                    onClick = {
                        sendText(commandInput + "\n")
                        commandInput = ""
                    }
                ) {
                    Icon(
                        Icons.AutoMirrored.Outlined.Send,
                        contentDescription = null,
                        modifier = Modifier.size(17.dp)
                    )
                    Spacer(Modifier.width(6.dp))
                    Text("Kirim")
                }
            }
            Spacer(Modifier.height(2.dp))
        }
        if (closedExternally) {
            OpeningShellCard(
                profile = profile,
                stage = stage,
                failedStage = -1,
                elapsed = elapsed,
                logs = connLogs,
                error = "Sesi ditutup dari daftar Terminal.",
                closed = true,
                onCancel = onBack,
                onRetry = { sessionTick++ }
            )
        } else if (!connected) {
            OpeningShellCard(
                profile = profile,
                stage = stage,
                failedStage = failedStage,
                elapsed = elapsed,
                logs = connLogs,
                error = error,
                closed = false,
                onCancel = {
                    closedExternally = true
                    CoroutineScope(Dispatchers.IO).launch {
                        try { shell.close() } catch (e: Exception) {}
                    }
                    onBack()
                },
                onRetry = { sessionTick++ }
            )
        }
        }
    }
}

@Composable
private fun OpeningShellCard(
    profile: HostProfile,
    stage: Int,
    failedStage: Int,
    elapsed: Double,
    logs: List<String>,
    error: String?,
    closed: Boolean,
    onCancel: () -> Unit,
    onRetry: () -> Unit
) {
    var logsExpanded by remember { mutableStateOf(true) }
    val authLabel = if (profile.privateKey.trim().isEmpty()) "Password" else "Key"
    val rows = listOf(
        "Network" to "${profile.host}:${profile.port}",
        "Auth" to authLabel,
        "Shell" to "PTY",
        "Initialize" to "Ready"
    )
    Box(
        Modifier
            .fillMaxSize()
            .background(Color.Black.copy(alpha = 0.55f))
            .padding(16.dp),
        contentAlignment = Alignment.Center
    ) {
        Column(
            Modifier
                .fillMaxWidth()
                .clip(RoundedCornerShape(24.dp))
                .background(MaterialTheme.colorScheme.surface)
                .border(
                    1.dp,
                    MaterialTheme.colorScheme.onSurface.copy(alpha = 0.25f),
                    RoundedCornerShape(24.dp)
                )
                .verticalScroll(rememberScrollState())
                .padding(20.dp),
            verticalArrangement = Arrangement.spacedBy(14.dp)
        ) {
            Row(
                horizontalArrangement = Arrangement.spacedBy(12.dp),
                verticalAlignment = Alignment.CenterVertically
            ) {
                MJRIconTile(
                    Icons.Outlined.Terminal,
                    MJRAccent.Green,
                    size = 52
                )
                Column(Modifier.weight(1f)) {
                    Text(
                        "${profile.name}:1",
                        style = MaterialTheme.typography.titleMedium,
                        fontWeight = FontWeight.Bold
                    )
                    Text(
                        profile.detail,
                        fontFamily = FontFamily.Monospace,
                        style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis
                    )
                }
                val badgeColor = if (error != null || closed) {
                    Color(0xFFE53935)
                } else {
                    Color(0xFFFB8C00)
                }
                Row(
                    Modifier
                        .clip(RoundedCornerShape(50))
                        .background(badgeColor.copy(alpha = 0.15f))
                        .padding(horizontal = 10.dp, vertical = 5.dp),
                    horizontalArrangement = Arrangement.spacedBy(6.dp),
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    Box(
                        Modifier
                            .size(8.dp)
                            .clip(CircleShape)
                            .background(badgeColor)
                    )
                    Text(
                        when {
                            closed -> "Closed"
                            error != null -> "Failed"
                            else -> "Connecting"
                        },
                        color = badgeColor,
                        style = MaterialTheme.typography.labelMedium,
                        fontWeight = FontWeight.Bold
                    )
                }
            }
            Row(verticalAlignment = Alignment.CenterVertically) {
                Text(
                    "Opening Shell",
                    style = MaterialTheme.typography.titleLarge,
                    fontWeight = FontWeight.Bold,
                    modifier = Modifier.weight(1f)
                )
                Text(
                    String.format("%.1fs", elapsed),
                    fontFamily = FontFamily.Monospace,
                    color = MaterialTheme.colorScheme.onSurfaceVariant
                )
            }
            Column {
                rows.forEachIndexed { index, row ->
                    Row(
                        horizontalArrangement = Arrangement.spacedBy(12.dp)
                    ) {
                        Column(horizontalAlignment = Alignment.CenterHorizontally) {
                            when {
                                failedStage == index -> Icon(
                                    Icons.Outlined.Close,
                                    contentDescription = "Gagal",
                                    tint = Color(0xFFE53935),
                                    modifier = Modifier.size(28.dp)
                                )
                                stage > index -> Icon(
                                    Icons.Filled.CheckCircle,
                                    contentDescription = "Selesai",
                                    tint = Color(0xFF43A047),
                                    modifier = Modifier.size(28.dp)
                                )
                                stage == index && error == null ->
                                    CircularProgressIndicator(
                                        Modifier.size(26.dp),
                                        strokeWidth = 3.dp
                                    )
                                else -> Box(
                                    Modifier
                                        .size(26.dp)
                                        .border(
                                            2.dp,
                                            MaterialTheme.colorScheme
                                                .onSurfaceVariant
                                                .copy(alpha = 0.4f),
                                            CircleShape
                                        )
                                )
                            }
                            if (index < rows.lastIndex) {
                                Box(
                                    Modifier
                                        .width(2.dp)
                                        .height(26.dp)
                                        .background(
                                            if (stage > index) {
                                                Color(0xFF43A047)
                                                    .copy(alpha = 0.6f)
                                            } else {
                                                MaterialTheme.colorScheme
                                                    .onSurfaceVariant
                                                    .copy(alpha = 0.3f)
                                            }
                                        )
                                )
                            }
                        }
                        Column(Modifier.padding(bottom = 14.dp)) {
                            Row(
                                horizontalArrangement =
                                    Arrangement.spacedBy(6.dp),
                                verticalAlignment = Alignment.CenterVertically
                            ) {
                                MJRPlainIcon(
                                    when (row.first) {
                                        "Network" -> Icons.Outlined.Hub
                                        "Auth" -> Icons.Outlined.VpnKey
                                        "Shell" -> Icons.Outlined.Terminal
                                        else -> Icons.Outlined.Bolt
                                    },
                                    when (row.first) {
                                        "Network" -> MJRAccent.Teal
                                        "Auth" -> MJRAccent.Indigo
                                        "Shell" -> MJRAccent.Green
                                        else -> MJRAccent.Amber
                                    },
                                    size = 15
                                )
                                Text(
                                    row.first,
                                    style = MaterialTheme.typography
                                        .titleSmall,
                                    fontWeight = FontWeight.Bold
                                )
                            }
                            Text(
                                row.second,
                                fontFamily = FontFamily.Monospace,
                                style = MaterialTheme.typography.bodySmall,
                                color = if (index == stage && error == null) {
                                    MaterialTheme.colorScheme.onSurface
                                } else {
                                    MaterialTheme.colorScheme.onSurfaceVariant
                                }
                            )
                        }
                    }
                }
            }
            if (error != null) {
                Row(
                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    MJRPlainIcon(Icons.Outlined.Warning, MJRAccent.Red)
                    Text(
                        error,
                        fontFamily = FontFamily.Monospace,
                        style = MaterialTheme.typography.bodySmall,
                        color = Color(0xFFE53935)
                    )
                }
            }
            Column(
                Modifier
                    .fillMaxWidth()
                    .clip(RoundedCornerShape(14.dp))
                    .background(
                        MaterialTheme.colorScheme.onSurface.copy(alpha = 0.08f)
                    )
                    .padding(12.dp),
                verticalArrangement = Arrangement.spacedBy(4.dp)
            ) {
                Row(
                    Modifier
                        .fillMaxWidth()
                        .clickableNoRipple { logsExpanded = !logsExpanded },
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(8.dp)
                ) {
                    MJRPlainIcon(Icons.Outlined.Article, MJRAccent.Gray)
                    Text(
                        "Connection Logs",
                        style = MaterialTheme.typography.titleSmall,
                        fontWeight = FontWeight.Bold
                    )
                    Text(
                        logs.size.toString(),
                        style = MaterialTheme.typography.labelSmall,
                        fontWeight = FontWeight.Bold,
                        modifier = Modifier
                            .clip(RoundedCornerShape(50))
                            .background(
                                MaterialTheme.colorScheme.onSurface
                                    .copy(alpha = 0.15f)
                            )
                            .padding(horizontal = 7.dp, vertical = 2.dp)
                    )
                    Spacer(Modifier.weight(1f))
                    Icon(
                        if (logsExpanded) {
                            Icons.Outlined.KeyboardArrowUp
                        } else {
                            Icons.Outlined.KeyboardArrowDown
                        },
                        contentDescription = "Lipat log"
                    )
                }
                if (logsExpanded) {
                    logs.forEach { line ->
                        Row(
                            horizontalArrangement = Arrangement.spacedBy(8.dp),
                            verticalAlignment = Alignment.CenterVertically
                        ) {
                            MJRPlainIcon(
                                Icons.Outlined.ChevronRight,
                                MJRAccent.Cyan,
                                size = 12
                            )
                            Text(
                                line,
                                fontFamily = FontFamily.Monospace,
                                style = MaterialTheme.typography.bodySmall,
                                color = MaterialTheme.colorScheme.onSurfaceVariant
                            )
                        }
                    }
                }
            }
            if (error != null) {
                Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                    OutlinedButton(
                        onClick = onCancel,
                        modifier = Modifier.weight(1f)
                    ) {
                        Icon(
                            Icons.Outlined.Close,
                            contentDescription = null,
                            modifier = Modifier.size(16.dp)
                        )
                        Spacer(Modifier.width(6.dp))
                        Text("Tutup")
                    }
                    Button(
                        onClick = onRetry,
                        modifier = Modifier.weight(1f)
                    ) {
                        Icon(
                            Icons.Outlined.Refresh,
                            contentDescription = null,
                            modifier = Modifier.size(16.dp)
                        )
                        Spacer(Modifier.width(6.dp))
                        Text("Coba lagi")
                    }
                }
            } else {
                OutlinedButton(
                    onClick = onCancel,
                    modifier = Modifier.fillMaxWidth()
                ) {
                    Icon(
                        Icons.Outlined.Close,
                        contentDescription = null,
                        modifier = Modifier.size(17.dp)
                    )
                    Spacer(Modifier.width(6.dp))
                    Text("Cancel")
                }
            }
        }
    }
}

@Composable
private fun AccessoryChip(
    label: String,
    icon: androidx.compose.ui.graphics.vector.ImageVector? = null,
    accent: Color = MJRAccent.Gray,
    onClick: () -> Unit
) {
    Row(
        Modifier
            .clip(RoundedCornerShape(50))
            .background(MaterialTheme.colorScheme.onSurface.copy(alpha = 0.08f))
            .border(
                1.dp,
                MaterialTheme.colorScheme.onSurface.copy(alpha = 0.18f),
                RoundedCornerShape(50)
            )
            .clickableNoRipple(onClick)
            .padding(horizontal = 10.dp, vertical = 7.dp),
        horizontalArrangement = Arrangement.spacedBy(5.dp),
        verticalAlignment = Alignment.CenterVertically
    ) {
        if (icon != null) {
            MJRPlainIcon(icon, accent, size = 14)
        }
        Text(
            label,
            fontFamily = FontFamily.Monospace,
            style = MaterialTheme.typography.labelMedium
        )
    }
}

// clickable tanpa ripple/indikasi supaya area terminal bersih.
private fun Modifier.clickableNoRipple(onClick: () -> Unit): Modifier =
    this.then(
        Modifier.clickable(
            interactionSource = androidx.compose.foundation.interaction
                .MutableInteractionSource(),
            indication = null,
            onClick = onClick
        )
    )

private fun handleTerminalKey(
    event: androidx.compose.ui.input.key.KeyEvent,
    send: (String) -> Unit,
    onBackspace: () -> Unit,
    onEnter: () -> Unit
): Boolean {
    if (event.isCtrlPressed) {
        val codePoint = event.utf16CodePoint
        val ch = if (codePoint in 1..0xFFFF) codePoint.toChar() else null
        if (ch != null && ch.isLetter()) {
            send((ch.uppercaseChar().code - 'A'.code + 1).toChar().toString())
            return true
        }
        return false
    }
    return when (event.key) {
        Key.Enter, Key.NumPadEnter -> {
            onEnter()
            send("\r")
            true
        }
        Key.Backspace -> {
            onBackspace()
            send("\u007F")
            true
        }
        Key.Tab -> {
            send("\t")
            true
        }
        Key.Escape -> {
            send("\u001B")
            true
        }
        Key.DirectionUp -> {
            send("\u001B[A")
            true
        }
        Key.DirectionDown -> {
            send("\u001B[B")
            true
        }
        Key.DirectionLeft -> {
            send("\u001B[D")
            true
        }
        Key.DirectionRight -> {
            send("\u001B[C")
            true
        }
        Key.Delete -> {
            send("\u001B[3~")
            true
        }
        Key.MoveHome -> {
            send("\u001B[H")
            true
        }
        Key.MoveEnd -> {
            send("\u001B[F")
            true
        }
        Key.PageUp -> {
            send("\u001B[5~")
            true
        }
        Key.PageDown -> {
            send("\u001B[6~")
            true
        }
        else -> false // karakter biasa ditangani field tersembunyi
    }
}

// MARK: - Android Local Shell (/system/bin/sh, bukan TrollStore)
//
// Android tidak punya konsep entitlement TrollStore: shell lokal
// beneran lewat ProcessBuilder /system/bin/sh di folder app.
// Tanpa PTY (pipe), jadi Ctrl-C = restart proses shell, disebut
// jujur di UI. Mode Normal tanpa apt/pkg; mode Termux di
// TermuxBridge.kt menjalankan perintah di app Termux resmi.

// Local Terminal Android tiga mode: Normal (/system/bin/sh),
// Termux Tertanam (bootstrap resmi + proot, EmbeddedTermux.kt),
// dan Termux F-Droid (integrasi app resmi lewat RUN_COMMAND,
// lihat TermuxBridge.kt).
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun LocalShellScreen(onBack: () -> Unit) {
    var localMode by remember { mutableStateOf(0) } // 0 Normal, 1 Tertanam, 2 F-Droid
    Scaffold(
        topBar = {
            TopAppBar(
                title = { Text("Local Terminal") },
                navigationIcon = {
                    IconButton(onClick = onBack) {
                        Icon(
                            Icons.AutoMirrored.Outlined.ArrowBack,
                            contentDescription = "Kembali"
                        )
                    }
                }
            )
        }
    ) { padding ->
        Column(
            Modifier
                .fillMaxSize()
                .padding(padding)
                .padding(horizontal = 12.dp, vertical = 8.dp),
            verticalArrangement = Arrangement.spacedBy(8.dp)
        ) {
            Row(
                Modifier
                    .fillMaxWidth()
                    .clip(RoundedCornerShape(50))
                    .background(
                        MaterialTheme.colorScheme.surfaceVariant
                    )
                    .padding(4.dp),
                horizontalArrangement = Arrangement.spacedBy(4.dp)
            ) {
                listOf(
                    0 to "Normal",
                    1 to "Tertanam",
                    2 to "F-Droid"
                ).forEach { (mode, label) ->
                        val selected = localMode == mode
                        Box(
                            Modifier
                                .weight(1f)
                                .clip(RoundedCornerShape(50))
                                .background(
                                    if (selected) {
                                        MaterialTheme.colorScheme
                                            .primary
                                    } else {
                                        Color.Transparent
                                    }
                                )
                                .clickable { localMode = mode }
                                .padding(vertical = 8.dp),
                            contentAlignment = Alignment.Center
                        ) {
                            Text(
                                label,
                                style = MaterialTheme.typography
                                    .labelLarge,
                                fontWeight = FontWeight.Bold,
                                color = if (selected) {
                                    MaterialTheme.colorScheme.onPrimary
                                } else {
                                    MaterialTheme.colorScheme
                                        .onSurfaceVariant
                                }
                            )
                        }
                    }
            }
            Box(Modifier.fillMaxSize()) {
                when (localMode) {
                    1 -> EmbeddedTermuxPanel()
                    2 -> TermuxPanel()
                    else -> NormalLocalShellPanel()
                }
            }
        }
    }
}

@Composable
private fun NormalLocalShellPanel() {
    val context = LocalContext.current
    val clipboard = LocalClipboardManager.current
    val scope = rememberCoroutineScope()
    var output by remember { mutableStateOf("") }
    var command by remember { mutableStateOf("") }
    var probeLog by remember { mutableStateOf("") }
    var alive by remember { mutableStateOf(false) }
    var showLog by remember { mutableStateOf(false) }
    val history = remember { mutableStateListOf<String>() }
    var historyIndex by remember { mutableStateOf<Int?>(null) }
    val scroll = rememberScrollState()
    val processRef = remember { arrayOfNulls<Process>(1) }

    fun append(text: String) {
        output = (output + text).takeLast(120_000)
    }

    fun startShell() {
        val home = java.io.File(context.filesDir, "MJR Files")
        home.mkdirs()
        try {
            val builder = ProcessBuilder("/system/bin/sh", "-i")
                .directory(home)
                .redirectErrorStream(true)
            builder.environment()["HOME"] = home.absolutePath
            builder.environment()["PWD"] = home.absolutePath
            builder.environment()["TERM"] = "xterm-256color"
            builder.environment()["PS1"] = "\\u@android:\\w\\$ "
            val process = builder.start()
            processRef[0] = process
            alive = true
            probeLog = "spawn /system/bin/sh: OK\ncwd=${home.absolutePath}\n" +
                "mode=Android Local Shell (pipe, bukan PTY, bukan Termux)\n"
            append("MJR Local Shell — Android Local Shell\n" +
                "shell /system/bin/sh, cwd folder app. Ketik id.\n")
            scope.launch(Dispatchers.IO) {
                try {
                    val reader = process.inputStream.bufferedReader()
                    val buffer = CharArray(4096)
                    while (true) {
                        val count = reader.read(buffer)
                        if (count < 0) break
                        val text = String(buffer, 0, count)
                        launch(Dispatchers.Main) { append(text) }
                    }
                } catch (e: Exception) {
                    // Proses ditutup saat keluar layar / Ctrl-C restart.
                }
                launch(Dispatchers.Main) {
                    if (processRef[0] === process) {
                        alive = false
                        append("\n[sesi shell berakhir — Cek Ulang untuk mulai lagi]\n")
                    }
                }
            }
        } catch (e: Exception) {
            alive = false
            probeLog = "spawn /system/bin/sh: gagal — ${e.message}\n"
            append("Gagal spawn /system/bin/sh: ${e.message}\n")
        }
    }

    fun stopShell() {
        processRef[0]?.destroy()
        processRef[0] = null
        alive = false
    }

    fun submit(raw: String) {
        val trimmed = raw.trim()
        if (trimmed.isEmpty()) return
        history.add(trimmed)
        historyIndex = null
        command = ""
        val process = processRef[0]
        if (process == null || !alive) {
            append("Sesi belum jalan. Tekan Cek Ulang.\n")
            return
        }
        append("$ $trimmed\n")
        scope.launch(Dispatchers.IO) {
            try {
                process.outputStream.write((trimmed + "\n").toByteArray())
                process.outputStream.flush()
            } catch (e: Exception) {
                launch(Dispatchers.Main) {
                    append("Gagal kirim perintah: ${e.message}\n")
                }
            }
        }
    }

    DisposableEffect(Unit) {
        startShell()
        onDispose { stopShell() }
    }
    LaunchedEffect(output) { scroll.scrollTo(scroll.maxValue) }

    Column(
        Modifier.fillMaxSize(),
        verticalArrangement = Arrangement.spacedBy(8.dp)
    ) {
        Row(
            horizontalArrangement = Arrangement.spacedBy(8.dp),
            verticalAlignment = Alignment.CenterVertically
        ) {
            Text(
                "Android Local Shell",
                style = MaterialTheme.typography.labelMedium,
                fontWeight = FontWeight.Bold,
                color = Color(0xFF2E7D32),
                modifier = Modifier
                    .clip(RoundedCornerShape(50))
                    .background(Color(0xFF2E7D32).copy(alpha = 0.15f))
                    .padding(horizontal = 10.dp, vertical = 4.dp)
            )
            Text(
                "/system/bin/sh",
                style = MaterialTheme.typography.bodySmall,
                fontFamily = FontFamily.Monospace,
                color = MaterialTheme.colorScheme.onSurfaceVariant
            )
            Spacer(Modifier.weight(1f))
            Text(
                "Cek Ulang",
                style = MaterialTheme.typography.labelMedium,
                fontWeight = FontWeight.Bold,
                color = MaterialTheme.colorScheme.primary,
                modifier = Modifier.clickable {
                    stopShell()
                    append("\n— Cek ulang —\n")
                    startShell()
                }
            )
        }
        Text(
            "Mode Normal: shell lokal Android sebagai user app, " +
                "tanpa apt/pkg. Untuk bash/pkg/python pakai mode " +
                "Termux di atas. Tanpa PTY: " +
                "Ctrl-C me-restart proses shell.",
            style = MaterialTheme.typography.bodySmall,
            color = MaterialTheme.colorScheme.onSurfaceVariant
        )
        Text(
            if (showLog) "Sembunyikan log probe" else "Log probe",
            style = MaterialTheme.typography.labelMedium,
            fontWeight = FontWeight.Bold,
            modifier = Modifier.clickable { showLog = !showLog }
        )
        if (showLog) {
            Text(
                probeLog.ifEmpty { "Probe belum jalan." },
                style = MaterialTheme.typography.bodySmall,
                fontFamily = FontFamily.Monospace
            )
            Text(
                "Salin Log Probe",
                style = MaterialTheme.typography.labelMedium,
                fontWeight = FontWeight.Bold,
                color = MaterialTheme.colorScheme.primary,
                modifier = Modifier.clickable {
                    clipboard.setText(AnnotatedString(probeLog))
                }
            )
        }
        Box(
            Modifier
                .fillMaxWidth()
                .weight(1f)
                .clip(RoundedCornerShape(10.dp))
                .background(TERM_BG)
                .padding(10.dp)
        ) {
            Text(
                output,
                color = TERM_FG,
                fontFamily = FontFamily.Monospace,
                fontSize = 13.sp,
                modifier = Modifier
                    .fillMaxSize()
                    .verticalScroll(scroll)
            )
        }
        Row(
            Modifier.horizontalScroll(rememberScrollState()),
            horizontalArrangement = Arrangement.spacedBy(8.dp)
        ) {
            listOf("id", "pwd", "ls /", "uname -a", "help").forEach { cmd ->
                Text(
                    cmd,
                    style = MaterialTheme.typography.labelMedium,
                    fontFamily = FontFamily.Monospace,
                    fontWeight = FontWeight.Bold,
                    modifier = Modifier
                        .clip(RoundedCornerShape(50))
                        .background(
                            MaterialTheme.colorScheme.surfaceVariant)
                        .clickable { submit(cmd) }
                        .padding(horizontal = 12.dp, vertical = 6.dp)
                )
            }
        }
        Row(
            horizontalArrangement = Arrangement.spacedBy(6.dp),
            verticalAlignment = Alignment.CenterVertically
        ) {
            IconButton(onClick = {
                if (history.isNotEmpty()) {
                    val next = ((historyIndex ?: history.size) - 1)
                        .coerceAtLeast(0)
                    historyIndex = next
                    command = history[next]
                }
            }) {
                Icon(
                    Icons.Outlined.KeyboardArrowUp,
                    contentDescription = "Riwayat sebelumnya"
                )
            }
            IconButton(onClick = {
                val index = historyIndex
                if (index != null && index + 1 < history.size) {
                    historyIndex = index + 1
                    command = history[index + 1]
                }
            }) {
                Icon(
                    Icons.Outlined.KeyboardArrowDown,
                    contentDescription = "Riwayat berikutnya"
                )
            }
            OutlinedTextField(
                value = command,
                onValueChange = { command = it },
                placeholder = { Text("Perintah…") },
                singleLine = true,
                keyboardOptions = KeyboardOptions(
                    capitalization = KeyboardCapitalization.None,
                    autoCorrectEnabled = false,
                    imeAction = ImeAction.Send
                ),
                keyboardActions = KeyboardActions(
                    onSend = { submit(command) }),
                modifier = Modifier.weight(1f)
            )
            Text(
                "Ctrl-C",
                style = MaterialTheme.typography.labelMedium,
                fontWeight = FontWeight.Bold,
                modifier = Modifier.clickable {
                    append("^C (restart shell, tanpa PTY)\n")
                    stopShell()
                    startShell()
                }
            )
            Text(
                "Clear",
                style = MaterialTheme.typography.labelMedium,
                fontWeight = FontWeight.Bold,
                modifier = Modifier.clickable { output = "" }
            )
            IconButton(onClick = { submit(command) }) {
                Icon(
                    Icons.AutoMirrored.Outlined.Send,
                    contentDescription = "Kirim perintah"
                )
            }
        }
    }
}
