package com.bangmujer.mjrfiles

import android.content.ClipData
import android.content.ClipboardManager
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.net.Uri
import android.provider.MediaStore
import android.util.Base64
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.detectTransformGestures
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.ClickableText
import androidx.compose.foundation.text.selection.SelectionContainer
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.*
import androidx.compose.material.icons.outlined.ContentCopy
import androidx.compose.material.icons.outlined.Download
import androidx.compose.material.icons.outlined.Share
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalUriHandler
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextDecoration
import androidx.compose.ui.text.withStyle
import androidx.compose.ui.unit.dp
import androidx.compose.ui.window.Dialog
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.net.HttpURLConnection
import java.net.URL

// Rendering markdown jawaban AI Android: tabel beneran (header
// jelas, scroll horizontal), blok kode ``` kotak sendiri label
// bahasa + tombol Copy, inline bold/italic/code/link, heading,
// list, blockquote, hr, gambar ![alt](url) inline ketuk zoom +
// simpan/bagikan. Fence/tabel belum tertutup (streaming) tetap
// dirender apa adanya.

private sealed class AIMDBlock {
    data class Paragraph(val text: String) : AIMDBlock()
    data class Heading(val level: Int, val text: String) : AIMDBlock()
    data class Code(val lang: String, val body: String) : AIMDBlock()
    data class Table(val header: List<String>, val aligns: List<String>,
                     val rows: List<List<String>>) : AIMDBlock()
    data class ListEntry(val text: String, val ordered: Boolean) : AIMDBlock()
    data class Quote(val text: String) : AIMDBlock()
    object Rule : AIMDBlock()
    data class Img(val alt: String, val url: String) : AIMDBlock()
}

private fun aiMDCells(line: String): List<String> {
    var s = line.trim()
    if (s.startsWith("|")) s = s.drop(1)
    if (s.endsWith("|")) s = s.dropLast(1)
    return s.split("|").map { it.trim() }
}

private fun aiMDIsSeparator(line: String): Boolean {
    val s = line.trim()
    return s.contains("-") && (s.contains("|") || s.startsWith("-")) &&
        s.all { it in "|-: " }
}

private fun aiMDParse(text: String): List<AIMDBlock> {
    val lines = text.split("\n")
    val blocks = mutableListOf<AIMDBlock>()
    val paragraph = mutableListOf<String>()
    fun flush() {
        val joined = paragraph.joinToString("\n").trim()
        paragraph.clear()
        if (joined.isNotEmpty()) blocks.add(AIMDBlock.Paragraph(joined))
    }
    var i = 0
    while (i < lines.size) {
        val line = lines[i]
        val trimmed = line.trim()
        if (trimmed.startsWith("```")) {
            flush()
            val lang = trimmed.drop(3).trim()
            val body = mutableListOf<String>()
            i++
            while (i < lines.size && !lines[i].trim().startsWith("```")) {
                body.add(lines[i]); i++
            }
            i++
            blocks.add(AIMDBlock.Code(lang, body.joinToString("\n")))
            continue
        }
        if (trimmed.contains("|") && i + 1 < lines.size &&
            aiMDIsSeparator(lines[i + 1])) {
            flush()
            val header = aiMDCells(line)
            val aligns = aiMDCells(lines[i + 1]).map { c ->
                when {
                    c.startsWith(":") && c.endsWith(":") -> "c"
                    c.endsWith(":") -> "r"
                    else -> "l"
                }
            }
            val rows = mutableListOf<List<String>>()
            i += 2
            while (i < lines.size) {
                val row = lines[i].trim()
                if (row.isEmpty() || !row.contains("|")) break
                var cs = aiMDCells(lines[i])
                while (cs.size < header.size) cs = cs + ""
                rows.add(cs.take(header.size))
                i++
            }
            blocks.add(AIMDBlock.Table(header, aligns, rows))
            continue
        }
        if (trimmed.isEmpty()) { flush(); i++; continue }
        if (trimmed == "---" || trimmed == "***" || trimmed == "___") {
            flush(); blocks.add(AIMDBlock.Rule); i++; continue
        }
        val heading = Regex("^(#{1,6})\\s+(.*)$").find(trimmed)
        if (heading != null) {
            flush()
            blocks.add(AIMDBlock.Heading(
                heading.groupValues[1].length, heading.groupValues[2]))
            i++; continue
        }
        if (trimmed.startsWith(">")) {
            flush()
            val quote = mutableListOf<String>()
            while (i < lines.size && lines[i].trim().startsWith(">")) {
                quote.add(lines[i].trim().drop(1).trim()); i++
            }
            blocks.add(AIMDBlock.Quote(quote.joinToString("\n")))
            continue
        }
        val imgOnly = Regex("^!\\[([^]]*)]\\((\\S+)\\)$").find(trimmed)
        if (imgOnly != null) {
            flush()
            blocks.add(AIMDBlock.Img(imgOnly.groupValues[1],
                imgOnly.groupValues[2]))
            i++; continue
        }
        val bullet = listOf("- ", "* ", "+ ")
            .firstOrNull { trimmed.startsWith(it) }
        val numbered = Regex("^\\d{1,3}[.)]\\s+(.*)$").find(trimmed)
        if (bullet != null || numbered != null) {
            flush()
            var rest = if (bullet != null) trimmed.drop(2)
                else numbered!!.groupValues[1]
            if (rest.startsWith("[ ] ")) rest = "☐ " + rest.drop(4)
            else if (rest.lowercase().startsWith("[x] "))
                rest = "☑ " + rest.drop(4)
            blocks.add(AIMDBlock.ListEntry(rest, numbered != null))
            i++; continue
        }
        paragraph.add(line)
        i++
    }
    flush()
    return blocks
}

// Inline: **bold**, *italic*/_italic_, `code`, ~~coret~~,
// [teks](url) bisa diketuk.
@Composable
private fun aiMDInline(text: String): AnnotatedString {
    val pattern = Regex(
        "(\\*\\*[^*]+\\*\\*|__[^_]+__|\\*[^*\\n]+\\*|_[^_\\n]+_|" +
            "`[^`\\n]+`|~~[^~]+~~|\\[[^]]+]\\([^)\\s]+\\))")
    return buildAnnotatedString {
        var last = 0
        for (m in pattern.findAll(text)) {
            if (m.range.first > last) append(text.substring(last, m.range.first))
            val token = m.value
            when {
                token.startsWith("**") || token.startsWith("__") ->
                    withStyle(SpanStyle(fontWeight = FontWeight.Bold)) {
                        append(token.drop(2).dropLast(2))
                    }
                token.startsWith("`") ->
                    withStyle(SpanStyle(fontFamily = FontFamily.Monospace,
                        background = MaterialTheme.colorScheme.surfaceVariant)) {
                        append(token.drop(1).dropLast(1))
                    }
                token.startsWith("~~") ->
                    withStyle(SpanStyle(
                        textDecoration = TextDecoration.LineThrough)) {
                        append(token.drop(2).dropLast(2))
                    }
                token.startsWith("[") -> {
                    val label = token.substringAfter("[").substringBefore("]")
                    val url = token.substringAfter("](").dropLast(1)
                    pushStringAnnotation("URL", url)
                    withStyle(SpanStyle(color = Color(0xFF2E7CD6),
                        textDecoration = TextDecoration.Underline)) {
                        append(label)
                    }
                    pop()
                }
                else ->
                    withStyle(SpanStyle(fontStyle = FontStyle.Italic)) {
                        append(token.drop(1).dropLast(1))
                    }
            }
            last = m.range.last + 1
        }
        if (last < text.length) append(text.substring(last))
    }
}

@Composable
private fun AIMDText(text: String, italic: Boolean = false) {
    val uriHandler = LocalUriHandler.current
    val annotated = aiMDInline(text)
    SelectionContainer {
        ClickableText(
            text = annotated,
            style = MaterialTheme.typography.bodyLarge.copy(
                color = MaterialTheme.colorScheme.onSurface,
                fontStyle = if (italic) FontStyle.Italic else FontStyle.Normal),
            onClick = { offset ->
                annotated.getStringAnnotations("URL", offset, offset)
                    .firstOrNull()?.let {
                        try { uriHandler.openUri(it.item) }
                        catch (e: Exception) { }
                    }
            })
    }
}

@Composable
fun AIMarkdownView(text: String) {
    AIMarkdownBlocksView(aiMDParse(text))
}

@Composable
private fun AIMarkdownBlocksView(blocks: List<AIMDBlock>) {
    Column(verticalArrangement = Arrangement.spacedBy(8.dp),
        modifier = Modifier.fillMaxWidth()) {
        for (block in blocks) {
            when (block) {
                is AIMDBlock.Paragraph -> AIParagraphView(block.text)
                is AIMDBlock.Heading -> Text(
                    aiMDInline(block.text),
                    style = when (block.level) {
                        1 -> MaterialTheme.typography.titleLarge
                        2 -> MaterialTheme.typography.titleMedium
                        else -> MaterialTheme.typography.titleSmall
                    },
                    fontWeight = FontWeight.Bold,
                    modifier = Modifier.padding(
                        top = if (block.level <= 2) 6.dp else 2.dp))
                is AIMDBlock.Code -> AICodeBlockView(block.lang, block.body)
                is AIMDBlock.Table -> AITableView(block)
                is AIMDBlock.ListEntry -> Row(
                    Modifier.padding(start = 6.dp)) {
                    Text(if (block.ordered) "•" else "–",
                        color = MaterialTheme.colorScheme.onSurfaceVariant)
                    Spacer(Modifier.width(7.dp))
                    AIParagraphView(block.text)
                }
                is AIMDBlock.Quote -> Row {
                    Box(Modifier.width(3.dp).heightIn(min = 24.dp)
                        .background(
                            MaterialTheme.colorScheme.onSurface
                                .copy(alpha = 0.35f),
                            RoundedCornerShape(2.dp)))
                    Spacer(Modifier.width(7.dp))
                    MJRPlainIcon(
                        Icons.Outlined.FormatQuote,
                        MJRAccent.Purple,
                        size = 15
                    )
                    Spacer(Modifier.width(5.dp))
                    AIParagraphView(block.text, italic = true)
                }
                is AIMDBlock.Rule -> HorizontalDivider(
                    Modifier.padding(vertical = 2.dp))
                is AIMDBlock.Img -> AIChatImageView(block.url, block.alt)
            }
        }
    }
}


// Pesan panjang (>12 baris atau >900 karakter) tampil terpotong
// per blok markdown utuh (kode/tabel tidak dibelah di tengah)
// dengan fade bawah + "Lihat selengkapnya"; tap expand penuh,
// "Sembunyikan" melipat lagi. Pesan yang baru selesai
// (initiallyExpanded) tampil penuh sekali, tetap bisa dilipat.
fun aiTruncateWords(t: String, limit: Int): String {
    if (t.length <= limit) return t
    val cut = t.substring(0, limit)
    val sp = cut.lastIndexOf(' ')
    return if (sp > limit / 2) cut.substring(0, sp) + "…" else cut + "…"
}

private fun aiBlockChars(b: AIMDBlock): Int = when (b) {
    is AIMDBlock.Paragraph -> b.text.length
    is AIMDBlock.Quote -> b.text.length
    is AIMDBlock.Heading -> b.text.length + 8
    is AIMDBlock.Code -> b.body.length + 40
    is AIMDBlock.Table -> b.header.joinToString("").length +
        b.rows.flatten().joinToString("").length + b.rows.size * 24
    is AIMDBlock.ListEntry -> b.text.length + 12
    is AIMDBlock.Rule -> 8
    is AIMDBlock.Img -> 240
}

@Composable
fun AICollapsibleMarkdownView(text: String,
                              initiallyExpanded: Boolean = false) {
    val isLong = text.length > 900 || text.count { it == '\n' } >= 12
    if (!isLong) {
        AIMarkdownView(text)
        return
    }
    var expanded by remember(text) {
        mutableStateOf(initiallyExpanded)
    }
    Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
        if (expanded) {
            AIMarkdownView(text)
        } else {
            val out = mutableListOf<AIMDBlock>()
            var used = 0
            for (b in aiMDParse(text)) {
                val c = aiBlockChars(b)
                if (out.isNotEmpty() && used + c > 650) break
                out.add(b); used += c
                if (used >= 650) break
            }
            var clipTall = false
            if (out.size == 1) {
                when (val b = out[0]) {
                    is AIMDBlock.Paragraph -> if (b.text.length > 700)
                        out[0] = AIMDBlock.Paragraph(
                            aiTruncateWords(b.text, 700))
                    is AIMDBlock.Quote -> if (b.text.length > 700)
                        out[0] = AIMDBlock.Quote(
                            aiTruncateWords(b.text, 700))
                    is AIMDBlock.ListEntry -> if (b.text.length > 700)
                        out[0] = AIMDBlock.ListEntry(
                            aiTruncateWords(b.text, 700), b.ordered)
                    is AIMDBlock.Code, is AIMDBlock.Table ->
                        clipTall = used > 900
                    else -> {}
                }
            }
            Box {
                Box(if (clipTall) Modifier.heightIn(max = 240.dp)
                    else Modifier) {
                    AIMarkdownBlocksView(out)
                }
                Box(Modifier.matchParentSize()
                    .background(
                        androidx.compose.ui.graphics.Brush
                            .verticalGradient(
                                listOf(
                                    androidx.compose.ui.graphics.Color
                                        .Transparent,
                                    MaterialTheme.colorScheme.background
                                        .copy(alpha = 0.85f))),
                        ))
            }
        }
        TextButton(onClick = { expanded = !expanded },
            contentPadding = androidx.compose.foundation.layout
                .PaddingValues(0.dp)) {
            Text(if (expanded) "Sembunyikan"
                 else "Lihat selengkapnya",
                fontWeight = FontWeight.SemiBold)
            Icon(
                if (expanded) Icons.Outlined.KeyboardArrowUp
                else Icons.Outlined.KeyboardArrowDown,
                contentDescription = null,
                modifier = Modifier.size(16.dp)
            )
        }
    }
}

@Composable
private fun AIParagraphView(text: String, italic: Boolean = false) {
    val imgPattern = Regex("!\\[([^]]*)]\\((\\S+)\\)")
    val matches = imgPattern.findAll(text).toList()
    if (matches.isEmpty()) {
        AIMDText(text, italic)
        return
    }
    Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
        var last = 0
        for (m in matches) {
            val before = text.substring(last, m.range.first).trim()
            if (before.isNotEmpty()) AIMDText(before, italic)
            AIChatImageView(m.groupValues[2], m.groupValues[1])
            last = m.range.last + 1
        }
        val tail = text.substring(last).trim()
        if (tail.isNotEmpty()) AIMDText(tail, italic)
    }
}

@Composable
private fun AICodeBlockView(language: String, code: String) {
    val context = LocalContext.current
    var copied by remember { mutableStateOf(false) }
    val scope = rememberCoroutineScope()
    // Simpan ke Files lewat SAF CreateDocument: user memilih
    // folder tujuan sendiri, nama usulan dari bahasa kode.
    val saveLauncher = rememberLauncherForActivityResult(
        ActivityResultContracts.CreateDocument("*/*")
    ) { uri ->
        if (uri != null) {
            try {
                context.contentResolver.openOutputStream(uri)
                    ?.use {
                        it.write(code.toByteArray(Charsets.UTF_8))
                    }
            } catch (e: Exception) { }
        }
    }
    fun suggestedName(): String {
        val ext = mapOf(
            "python" to "py", "py" to "py", "bash" to "sh",
            "sh" to "sh", "shell" to "sh", "zsh" to "sh",
            "javascript" to "js", "js" to "js",
            "typescript" to "ts", "ts" to "ts",
            "json" to "json", "markdown" to "md", "md" to "md",
            "swift" to "swift", "kotlin" to "kt",
            "java" to "java", "html" to "html", "css" to "css",
            "yaml" to "yaml", "yml" to "yml", "toml" to "toml",
            "sql" to "sql", "php" to "php", "go" to "go",
            "rust" to "rs", "c" to "c", "cpp" to "cpp"
        )[language.lowercase().trim()] ?: "txt"
        return "kode.$ext"
    }
    Surface(shape = RoundedCornerShape(14.dp), color = Color(0xFF121A29),
        modifier = Modifier.fillMaxWidth()) {
        Column {
            Row(
                Modifier.fillMaxWidth()
                    .background(Color.Black.copy(alpha = 0.35f))
                    .padding(horizontal = 12.dp, vertical = 4.dp),
                verticalAlignment = Alignment.CenterVertically
            ) {
                Box(contentAlignment = Alignment.BottomEnd) {
                    Icon(
                        Icons.Outlined.Code,
                        contentDescription = null,
                        tint = Color.White,
                        modifier = Modifier.size(16.dp)
                    )
                    Box(
                        Modifier.size(5.dp)
                            .background(MJRAccent.Indigo, CircleShape)
                    )
                }
                Spacer(Modifier.width(6.dp))
                Text(language.ifEmpty { "kode" },
                    color = Color.White.copy(alpha = 0.75f),
                    fontFamily = FontFamily.Monospace,
                    fontWeight = FontWeight.Bold,
                    style = MaterialTheme.typography.labelMedium)
                Spacer(Modifier.weight(1f))
                TextButton(onClick = {
                    saveLauncher.launch(suggestedName())
                }) {
                    Icon(
                        Icons.Outlined.Download,
                        contentDescription = "Simpan kode ke Files",
                        tint = Color.White,
                        modifier = Modifier.size(15.dp))
                    Spacer(Modifier.width(4.dp))
                    Text("Simpan", color = Color.White,
                        style = MaterialTheme.typography.labelMedium)
                }
                TextButton(onClick = {
                    val cm = context.getSystemService(
                        Context.CLIPBOARD_SERVICE) as ClipboardManager
                    cm.setPrimaryClip(ClipData.newPlainText("kode", code))
                    copied = true
                    scope.launch { delay(1600); copied = false }
                }) {
                    Icon(
                        if (copied) Icons.Outlined.Check
                        else Icons.Outlined.ContentCopy,
                        contentDescription = null,
                        tint = Color.White, modifier = Modifier.size(15.dp))
                    Spacer(Modifier.width(4.dp))
                    Text(if (copied) "Disalin" else "Copy",
                        color = Color.White,
                        style = MaterialTheme.typography.labelMedium)
                }
            }
            SelectionContainer {
                Text(code,
                    fontFamily = FontFamily.Monospace,
                    style = MaterialTheme.typography.bodySmall,
                    color = Color(0xFFDBEDDB),
                    modifier = Modifier.horizontalScroll(rememberScrollState())
                        .padding(12.dp))
            }
        }
    }
}

@Composable
private fun AITableView(table: AIMDBlock.Table) {
    val widths = table.header.indices.map { col ->
        val longest = (listOf(table.header[col]) +
            table.rows.map { it.getOrElse(col) { "" } })
            .maxOf { it.length }
        (longest * 7 + 24).coerceIn(84, 230).dp
    }
    Surface(shape = RoundedCornerShape(12.dp),
        color = MaterialTheme.colorScheme.surface,
        shadowElevation = 2.dp) {
        Column(Modifier.horizontalScroll(rememberScrollState())) {
            AITableRow(table.header, table.aligns, widths, true, false)
            table.rows.forEachIndexed { idx, row ->
                AITableRow(row, table.aligns, widths, false, idx % 2 == 1)
            }
        }
    }
}

@Composable
private fun AITableRow(cells: List<String>, aligns: List<String>,
                       widths: List<androidx.compose.ui.unit.Dp>,
                       header: Boolean, zebra: Boolean) {
    val dark = isSystemInDarkTheme()
    Row {
        widths.forEachIndexed { col, width ->
            val align = aligns.getOrElse(col) { "l" }
            Box(
                Modifier.width(width)
                    .background(when {
                        header -> if (dark) Color(0xFF1D3A5F)
                            else Color(0xFFDBE8FF)
                        zebra -> MaterialTheme.colorScheme.surfaceVariant
                        else -> MaterialTheme.colorScheme.surface
                    })
                    .padding(horizontal = 10.dp, vertical = 7.dp),
                contentAlignment = when (align) {
                    "c" -> Alignment.Center
                    "r" -> Alignment.CenterEnd
                    else -> Alignment.CenterStart
                }
            ) {
                Text(aiMDInline(cells.getOrElse(col) { "" }),
                    style = MaterialTheme.typography.bodySmall,
                    fontWeight = if (header) FontWeight.Bold
                        else FontWeight.Normal,
                    textAlign = when (align) {
                        "c" -> TextAlign.Center
                        "r" -> TextAlign.End
                        else -> TextAlign.Start
                    })
            }
        }
    }
}

// Gambar AI/lampiran: URL http(s) atau data URL. Ketuk = zoom
// (pinch) + Simpan ke Galeri / Bagikan. Gagal = placeholder
// alt + link.
private val aiImageCache = mutableMapOf<String, Bitmap>()

private suspend fun aiLoadBitmap(urlString: String): Bitmap? {
    aiImageCache[urlString]?.let { return it }
    val bmp = withContext(Dispatchers.IO) {
        try {
            val bytes = if (urlString.startsWith("data:")) {
                Base64.decode(urlString.substringAfter(","), Base64.DEFAULT)
            } else {
                val conn = URL(urlString).openConnection()
                    as HttpURLConnection
                conn.connectTimeout = 20000
                conn.readTimeout = 30000
                conn.setRequestProperty("User-Agent", "MJRFiles")
                if (conn.responseCode >= 400) null
                else conn.inputStream.use { it.readBytes() }
            } ?: return@withContext null
            BitmapFactory.decodeByteArray(bytes, 0, bytes.size)
        } catch (e: Exception) { null }
    }
    if (bmp != null && aiImageCache.size < 24) aiImageCache[urlString] = bmp
    return bmp
}

@Composable
fun AIChatImageView(urlString: String, alt: String) {
    var bitmap by remember(urlString) { mutableStateOf<Bitmap?>(null) }
    var failed by remember(urlString) { mutableStateOf(false) }
    var zoom by remember { mutableStateOf(false) }
    val uriHandler = LocalUriHandler.current
    LaunchedEffect(urlString) {
        bitmap = aiLoadBitmap(urlString)
        failed = bitmap == null
    }
    val bmp = bitmap
    when {
        bmp != null -> Image(
            bitmap = bmp.asImageBitmap(), contentDescription = alt,
            contentScale = ContentScale.Fit,
            modifier = Modifier.widthIn(max = 320.dp)
                .clip(RoundedCornerShape(14.dp))
                .clickable { zoom = true })
        failed -> Surface(shape = RoundedCornerShape(14.dp),
            color = MaterialTheme.colorScheme.onSurface.copy(alpha = 0.06f),
            modifier = Modifier.fillMaxWidth()) {
            Column(
                Modifier.padding(12.dp),
                verticalArrangement = Arrangement.spacedBy(6.dp)
            ) {
                Row(
                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    MJRIconTile(
                        Icons.Outlined.BrokenImage,
                        MJRAccent.Red,
                        size = 38
                    )
                    Text(
                        "Gambar gagal dimuat",
                        fontWeight = FontWeight.Bold,
                        color = MaterialTheme.colorScheme.onSurfaceVariant
                    )
                }
                if (alt.isNotBlank()) Text(alt,
                    style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant)
                if (urlString.startsWith("http")) {
                    Row(
                        horizontalArrangement = Arrangement.spacedBy(5.dp),
                        verticalAlignment = Alignment.CenterVertically,
                        modifier = Modifier.clickable {
                            try { uriHandler.openUri(urlString) }
                            catch (e: Exception) { }
                        }
                    ) {
                        MJRPlainIcon(
                            Icons.Outlined.OpenInNew,
                            MJRAccent.Blue,
                            size = 14
                        )
                        Text(
                            urlString,
                            color = MaterialTheme.colorScheme.onSurface,
                            style = MaterialTheme.typography.bodySmall
                        )
                    }
                }
            }
        }
        else -> Box(Modifier.fillMaxWidth().height(160.dp)
            .background(MaterialTheme.colorScheme.onSurface.copy(alpha = 0.07f),
                RoundedCornerShape(14.dp)),
            contentAlignment = Alignment.Center) {
            CircularProgressIndicator()
        }
    }
    if (zoom && bmp != null) {
        AIImageZoomDialog(bmp, urlString, alt) { zoom = false }
    }
}

@Composable
private fun AIImageZoomDialog(bitmap: Bitmap, urlString: String,
                              alt: String, onDismiss: () -> Unit) {
    val context = LocalContext.current
    var scale by remember { mutableStateOf(1f) }
    var status by remember { mutableStateOf("") }
    Dialog(onDismissRequest = onDismiss) {
        Surface(shape = RoundedCornerShape(18.dp),
            color = MaterialTheme.colorScheme.surface) {
            Column(Modifier.padding(14.dp)) {
                Row(
                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    MJRPlainIcon(Icons.Outlined.Image, MJRAccent.Green)
                    Text(
                        alt.ifBlank { "Gambar" },
                        fontWeight = FontWeight.Bold,
                        maxLines = 1
                    )
                }
                Spacer(Modifier.height(10.dp))
                Image(
                    bitmap = bitmap.asImageBitmap(),
                    contentDescription = alt,
                    contentScale = ContentScale.Fit,
                    modifier = Modifier.fillMaxWidth()
                        .heightIn(max = 520.dp)
                        .graphicsLayer(scaleX = scale, scaleY = scale)
                        .pointerInput(Unit) {
                            detectTransformGestures { _, _, zoomChange, _ ->
                                scale = (scale * zoomChange)
                                    .coerceIn(1f, 5f)
                            }
                        })
                if (status.isNotEmpty()) {
                    Spacer(Modifier.height(8.dp))
                    Row(
                        horizontalArrangement = Arrangement.spacedBy(6.dp),
                        verticalAlignment = Alignment.CenterVertically
                    ) {
                        MJRPlainIcon(
                            if (status.startsWith("Gagal")) {
                                Icons.Outlined.Warning
                            } else {
                                Icons.Outlined.CheckCircle
                            },
                            if (status.startsWith("Gagal")) {
                                MJRAccent.Red
                            } else {
                                MJRAccent.Green
                            },
                            size = 15
                        )
                        Text(
                            status,
                            style = MaterialTheme.typography.bodySmall,
                            color = MaterialTheme.colorScheme
                                .onSurfaceVariant
                        )
                    }
                }
                Spacer(Modifier.height(10.dp))
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    TextButton(onClick = {
                        status = try {
                            val values = ContentValues().apply {
                                put(MediaStore.Images.Media.DISPLAY_NAME,
                                    "mjr-ai-${System.currentTimeMillis()}.jpg")
                                put(MediaStore.Images.Media.MIME_TYPE,
                                    "image/jpeg")
                            }
                            val uri = context.contentResolver.insert(
                                MediaStore.Images.Media.EXTERNAL_CONTENT_URI,
                                values) ?: throw Exception("MediaStore gagal")
                            context.contentResolver.openOutputStream(uri)
                                ?.use { out ->
                                    bitmap.compress(
                                        Bitmap.CompressFormat.JPEG, 92, out)
                                } ?: throw Exception("MediaStore gagal")
                            "Disimpan ke Galeri."
                        } catch (e: Exception) {
                            "Gagal menyimpan: ${e.message}"
                        }
                    }) {
                        Icon(Icons.Outlined.Download, contentDescription = null,
                            modifier = Modifier.size(16.dp))
                        Spacer(Modifier.width(4.dp))
                        Text("Simpan")
                    }
                    TextButton(onClick = {
                        val send = Intent(Intent.ACTION_SEND).apply {
                            if (urlString.startsWith("http")) {
                                type = "text/plain"
                                putExtra(Intent.EXTRA_TEXT, urlString)
                            } else {
                                type = "image/jpeg"
                                val values = ContentValues().apply {
                                    put(MediaStore.Images.Media.DISPLAY_NAME,
                                        "mjr-ai-share.jpg")
                                    put(MediaStore.Images.Media.MIME_TYPE,
                                        "image/jpeg")
                                }
                                // API 26-28 insert bisa melempar
                                // SecurityException; null = bagikan
                                // teks saja (jalur yang sudah ada).
                                val uri: Uri? = runCatching {
                                    context.contentResolver.insert(
                                        MediaStore.Images.Media
                                            .EXTERNAL_CONTENT_URI, values)
                                }.getOrNull()
                                if (uri != null) {
                                    context.contentResolver
                                        .openOutputStream(uri)?.use { out ->
                                            bitmap.compress(
                                                Bitmap.CompressFormat.JPEG,
                                                92, out)
                                        }
                                    putExtra(Intent.EXTRA_STREAM, uri)
                                    addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                                }
                            }
                        }
                        context.startActivity(
                            Intent.createChooser(send, "Bagikan gambar"))
                    }) {
                        Icon(Icons.Outlined.Share, contentDescription = null,
                            modifier = Modifier.size(16.dp))
                        Spacer(Modifier.width(4.dp))
                        Text("Bagikan")
                    }
                    Spacer(Modifier.weight(1f))
                    TextButton(onClick = onDismiss) {
                        Icon(
                            Icons.Outlined.Close,
                            contentDescription = null,
                            modifier = Modifier.size(16.dp)
                        )
                        Spacer(Modifier.width(4.dp))
                        Text("Tutup")
                    }
                }
            }
        }
    }
}
