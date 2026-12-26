package com.bangmujer.mjrfiles

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.AltRoute
import androidx.compose.material.icons.outlined.Api
import androidx.compose.material.icons.outlined.Apps
import androidx.compose.material.icons.outlined.Archive
import androidx.compose.material.icons.outlined.Article
import androidx.compose.material.icons.outlined.Audiotrack
import androidx.compose.material.icons.outlined.Bolt
import androidx.compose.material.icons.outlined.Close
import androidx.compose.material.icons.outlined.Cloud
import androidx.compose.material.icons.outlined.CloudSync
import androidx.compose.material.icons.outlined.Code
import androidx.compose.material.icons.outlined.Dashboard
import androidx.compose.material.icons.outlined.Description
import androidx.compose.material.icons.outlined.Dns
import androidx.compose.material.icons.outlined.Explore
import androidx.compose.material.icons.outlined.Folder
import androidx.compose.material.icons.outlined.Group
import androidx.compose.material.icons.outlined.History
import androidx.compose.material.icons.outlined.Hub
import androidx.compose.material.icons.outlined.Info
import androidx.compose.material.icons.outlined.Key
import androidx.compose.material.icons.outlined.Image
import androidx.compose.material.icons.outlined.InsertDriveFile
import androidx.compose.material.icons.outlined.Language
import androidx.compose.material.icons.outlined.Link
import androidx.compose.material.icons.outlined.Memory
import androidx.compose.material.icons.outlined.Movie
import androidx.compose.material.icons.outlined.PictureAsPdf
import androidx.compose.material.icons.outlined.Schedule
import androidx.compose.material.icons.outlined.Search
import androidx.compose.material.icons.outlined.Settings
import androidx.compose.material.icons.outlined.Storage
import androidx.compose.material.icons.outlined.SwapHoriz
import androidx.compose.material.icons.outlined.SwapVert
import androidx.compose.material.icons.outlined.Terminal
import androidx.compose.material.icons.outlined.Tune
import androidx.compose.material.icons.outlined.VerifiedUser
import androidx.compose.material.icons.outlined.VisibilityOff
import androidx.compose.material.icons.outlined.VpnKey
import androidx.compose.material3.Button
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp

// MARK: - Sistem ikon MJR Files (gaya NeoServer, v0.3.58)
//
// Satu bahasa ikon untuk semua permukaan, padanan
// MJRIcons.swift, mencontoh screenshot NeoServer user:
// - Daftar menu/Settings/More/panel/script/profile/forward:
//   tile squircle gradien warna jenuh dua stop diagonal +
//   glyph putih. Script = lingkaran huruf S, Private Key =
//   kunci dengan bracket scan empat pojok, Forward = kotak
//   putih rounded berisi dua panah diagonal biru berlawanan
//   (MJRIconGlyph khusus, dipasang destinasi terkait).
// - Varian plain: glyph outline berwarna aksen, baris form
//   dan dropdown/context menu supaya tidak ramai.
// - Varian soft: tile tint lembut + glyph aksen (Local).
// - Tab bar tetap mono outline tanpa tile.
// - Hex aksen sama persis dengan token iOS.

object MJRAccent {
    val Blue = Color(0xFF0A84FF)
    val Teal = Color(0xFF00A99D)
    val Orange = Color(0xFFFF9500)
    val Indigo = Color(0xFF5856D6)
    val Pink = Color(0xFFFF2D78)
    val Green = Color(0xFF34C759)
    val DarkGreen = Color(0xFF123B2A)
    val Magenta = Color(0xFFD933E8)
    val Purple = Color(0xFFAF52DE)
    val Cyan = Color(0xFF32ADE6)
    val Amber = Color(0xFFFFB300)
    val Red = Color(0xFFFF3B30)
    val Gray = Color(0xFF8E8E93)
    val Brown = Color(0xFFA26B4A)
    val Yellow = Color(0xFFFFCC00)
}

/** Glyph khusus tile destinasi ala screenshot NeoServer. */
enum class MJRIconGlyph { Normal, ScriptS, PrivateKeyScan, ForwardBox }

/** Tile squircle gradien NeoServer: gradien dua stop diagonal
 *  warna aksen jenuh + glyph putih. Dekoratif,
 *  contentDescription null. */
@Composable
fun MJRIconTile(
    icon: ImageVector,
    accent: Color = MJRAccent.Blue,
    size: Int = 36,
    modifier: Modifier = Modifier,
    glyph: MJRIconGlyph = MJRIconGlyph.Normal,
    soft: Boolean = false
) {
    val shape = RoundedCornerShape((size * 0.28f).dp)
    Box(
        modifier
            .size(size.dp)
            .clip(shape)
            .background(
                if (soft) {
                    Brush.linearGradient(
                        listOf(
                            accent.copy(alpha = 0.14f),
                            accent.copy(alpha = 0.14f)
                        )
                    )
                } else {
                    Brush.linearGradient(
                        listOf(
                            Color.White.copy(alpha = 0.32f),
                            accent,
                            Color.Black.copy(alpha = 0.22f)
                        ),
                        start = Offset.Zero,
                        end = Offset.Infinite
                    )
                }
            ),
        contentAlignment = Alignment.Center
    ) {
        val glyphColor = if (soft) accent else Color.White
        when (glyph) {
            MJRIconGlyph.ScriptS -> Box(
                Modifier
                    .size((size * 0.60f).dp)
                    .border(
                        maxOf(1.5f, size * 0.045f).dp,
                        glyphColor, CircleShape
                    ),
                contentAlignment = Alignment.Center
            ) {
                Text(
                    "S",
                    color = glyphColor,
                    fontWeight = FontWeight.Bold,
                    fontSize = (size * 0.34f).sp
                )
            }
            MJRIconGlyph.PrivateKeyScan -> Box(
                Modifier.size((size * 0.70f).dp),
                contentAlignment = Alignment.Center
            ) {
                Canvas(Modifier.size((size * 0.68f).dp)) {
                    val len = this.size.width * 0.30f
                    val w = this.size.width
                    val h = this.size.height
                    val stroke = maxOf(1.5f, size * 0.05f)
                    val corners = listOf(
                        Offset(0f, len) to Offset(0f, 0f),
                        Offset(0f, 0f) to Offset(len, 0f),
                        Offset(w - len, 0f) to Offset(w, 0f),
                        Offset(w, 0f) to Offset(w, len),
                        Offset(w, h - len) to Offset(w, h),
                        Offset(w, h) to Offset(w - len, h),
                        Offset(len, h) to Offset(0f, h),
                        Offset(0f, h) to Offset(0f, h - len)
                    )
                    corners.forEach { (from, to) ->
                        drawLine(
                            glyphColor, from, to,
                            strokeWidth = stroke, cap = StrokeCap.Round
                        )
                    }
                }
                Icon(
                    Icons.Outlined.Key,
                    contentDescription = null,
                    tint = glyphColor,
                    modifier = Modifier.size((size * 0.44f).dp)
                )
            }
            MJRIconGlyph.ForwardBox -> Box(
                Modifier
                    .size((size * 0.64f).dp)
                    .clip(RoundedCornerShape((size * 0.16f).dp))
                    .background(
                        if (soft) accent.copy(alpha = 0.14f)
                        else Color.White
                    ),
                contentAlignment = Alignment.Center
            ) {
                Canvas(Modifier.size((size * 0.48f).dp)) {
                    val w = this.size.width
                    val h = this.size.height
                    val stroke = maxOf(2f, size * 0.07f)
                    val head = w * 0.30f
                    // Panah diagonal ke kanan atas.
                    drawLine(
                        accent, Offset(w * 0.42f, h * 0.58f),
                        Offset(w * 0.86f, h * 0.14f),
                        strokeWidth = stroke, cap = StrokeCap.Round
                    )
                    drawLine(
                        accent, Offset(w * 0.86f - head, h * 0.14f),
                        Offset(w * 0.86f, h * 0.14f),
                        strokeWidth = stroke, cap = StrokeCap.Round
                    )
                    drawLine(
                        accent, Offset(w * 0.86f, h * 0.14f),
                        Offset(w * 0.86f, h * 0.14f + head),
                        strokeWidth = stroke, cap = StrokeCap.Round
                    )
                    // Panah diagonal ke kiri bawah.
                    drawLine(
                        accent, Offset(w * 0.58f, h * 0.42f),
                        Offset(w * 0.14f, h * 0.86f),
                        strokeWidth = stroke, cap = StrokeCap.Round
                    )
                    drawLine(
                        accent, Offset(w * 0.14f + head, h * 0.86f),
                        Offset(w * 0.14f, h * 0.86f),
                        strokeWidth = stroke, cap = StrokeCap.Round
                    )
                    drawLine(
                        accent, Offset(w * 0.14f, h * 0.86f),
                        Offset(w * 0.14f, h * 0.86f - head),
                        strokeWidth = stroke, cap = StrokeCap.Round
                    )
                }
            }
            MJRIconGlyph.Normal -> Icon(
                icon,
                contentDescription = null,
                tint = glyphColor,
                modifier = Modifier.size((size * 0.56f).dp)
            )
        }
    }
}

/** Varian plain untuk baris form/dropdown: glyph outline
 *  berwarna aksen (monokrom bila accent kosong), tanpa tile. */
@Composable
fun MJRPlainIcon(
    icon: ImageVector,
    accent: Color? = null,
    size: Int = 20,
    modifier: Modifier = Modifier
) {
    Box(modifier.size((size + 6).dp)) {
        Icon(
            icon,
            contentDescription = null,
            tint = accent ?: MaterialTheme.colorScheme.onSurface,
            modifier = Modifier
                .align(Alignment.Center)
                .size(size.dp)
        )
    }
}

/** Header seksi form/detail: ikon plain outline + titik aksen
 *  + judul, padanan MJRSectionHeader iOS. */
@Composable
fun MJRSectionHeader(
    title: String,
    icon: ImageVector,
    accent: Color = MJRAccent.Blue,
    modifier: Modifier = Modifier
) {
    Row(
        modifier.padding(top = 14.dp, bottom = 6.dp),
        horizontalArrangement = Arrangement.spacedBy(8.dp),
        verticalAlignment = Alignment.CenterVertically
    ) {
        MJRPlainIcon(icon, accent, size = 18)
        Text(
            title,
            style = MaterialTheme.typography.titleSmall,
            color = MaterialTheme.colorScheme.onSurfaceVariant
        )
    }
}

/** Baris menu standar: tile gradien NeoServer + judul. */
@Composable
fun MJRMenuRow(
    icon: ImageVector,
    accent: Color = MJRAccent.Blue,
    title: String,
    subtitle: String? = null,
    tileSize: Int = 36,
    modifier: Modifier = Modifier,
    glyph: MJRIconGlyph = MJRIconGlyph.Normal,
    trailing: @Composable (() -> Unit)? = null,
    onClick: (() -> Unit)? = null
) {
    Row(
        modifier
            .fillMaxWidth()
            .then(if (onClick != null) Modifier.clickable { onClick() }
                  else Modifier)
            .padding(horizontal = 12.dp, vertical = 8.dp),
        horizontalArrangement = Arrangement.spacedBy(12.dp),
        verticalAlignment = Alignment.CenterVertically
    ) {
        MJRIconTile(icon, accent, tileSize, glyph = glyph)
        Column(Modifier.weight(1f),
               verticalArrangement = Arrangement.spacedBy(2.dp)) {
            Text(title, style = MaterialTheme.typography.titleSmall)
            if (subtitle != null) {
                Text(
                    subtitle,
                    style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant
                )
            }
        }
        trailing?.invoke()
    }
}

/** Empty state bersama berikon tile gradien besar + aksi. */
@Composable
fun MJREmptyState(
    title: String,
    icon: ImageVector,
    accent: Color = MJRAccent.Blue,
    message: String? = null,
    actionTitle: String? = null,
    actionIcon: ImageVector? = null,
    secondaryActionTitle: String? = null,
    secondaryActionIcon: ImageVector? = null,
    onSecondaryAction: (() -> Unit)? = null,
    modifier: Modifier = Modifier,
    onAction: (() -> Unit)? = null
) {
    Column(
        modifier
            .fillMaxWidth()
            .padding(horizontal = 24.dp, vertical = 28.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(12.dp)
    ) {
        MJRIconTile(icon, accent, size = 72)
        Text(title, style = MaterialTheme.typography.titleMedium,
             textAlign = TextAlign.Center)
        if (message != null) {
            Text(
                message,
                style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
                textAlign = TextAlign.Center
            )
        }
        if (actionTitle != null && onAction != null) {
            Button(onClick = onAction) {
                if (actionIcon != null) {
                    Icon(
                        actionIcon, contentDescription = null,
                        modifier = Modifier.size(18.dp)
                    )
                    Spacer(Modifier.size(6.dp))
                }
                Text(actionTitle)
            }
        }
        if (secondaryActionTitle != null && onSecondaryAction != null) {
            OutlinedButton(onClick = onSecondaryAction) {
                if (secondaryActionIcon != null) {
                    Icon(
                        secondaryActionIcon, contentDescription = null,
                        modifier = Modifier.size(18.dp)
                    )
                    Spacer(Modifier.size(6.dp))
                }
                Text(secondaryActionTitle)
            }
        }
    }
}

// MARK: - Ikon tipe file (satu fungsi untuk SFTP/cPanel/Remote/
// Local/Bookmark)

data class MJRFileIconSpec(
    val icon: ImageVector,
    val accent: Color,
    val badge: String? = null
)

/** Spesifikasi ikon file + badge ekstensi ambigu (.py/.md/.json).
 *  Symlink dan hidden file dibedakan. */
fun mjrFileIconSpec(
    name: String,
    isDir: Boolean,
    isSymlink: Boolean = false
): MJRFileIconSpec {
    if (isSymlink) return MJRFileIconSpec(Icons.Outlined.Link, MJRAccent.Cyan)
    if (isDir) return MJRFileIconSpec(Icons.Outlined.Folder, MJRAccent.Blue)
    val lower = name.lowercase()
    val ext = lower.substringAfterLast('.', "")
    if (name.startsWith(".") && ext.isEmpty()) {
        return MJRFileIconSpec(Icons.Outlined.VisibilityOff, MJRAccent.Gray)
    }
    return when (ext) {
        "png", "jpg", "jpeg", "gif", "webp", "heic", "heif",
        "bmp", "svg", "ico", "tiff" ->
            MJRFileIconSpec(Icons.Outlined.Image, MJRAccent.Green)
        "mp4", "mov", "mkv", "avi", "webm", "m4v" ->
            MJRFileIconSpec(Icons.Outlined.Movie, MJRAccent.Purple)
        "mp3", "wav", "flac", "aac", "ogg", "m4a" ->
            MJRFileIconSpec(Icons.Outlined.Audiotrack, MJRAccent.Pink)
        "zip", "tar", "gz", "tgz", "bz2", "xz", "7z", "rar",
        "zst", "deb", "rpm", "apk", "ipa" ->
            MJRFileIconSpec(Icons.Outlined.Archive, MJRAccent.Brown)
        "pdf" ->
            MJRFileIconSpec(Icons.Outlined.PictureAsPdf, MJRAccent.Red)
        "md", "markdown" ->
            MJRFileIconSpec(Icons.Outlined.Article, MJRAccent.Purple, ".md")
        "py" ->
            MJRFileIconSpec(Icons.Outlined.Code, MJRAccent.Yellow, ".py")
        "sh", "bash", "zsh", "fish" ->
            MJRFileIconSpec(Icons.Outlined.Terminal, MJRAccent.Green)
        "json", "jsonc" ->
            MJRFileIconSpec(Icons.Outlined.Code, MJRAccent.Orange, ".json")
        "yml", "yaml", "toml", "ini", "conf", "cfg", "env",
        "properties", "plist", "xml" ->
            MJRFileIconSpec(Icons.Outlined.Settings, MJRAccent.Gray)
        "db", "sqlite", "sqlite3", "sql", "mdb" ->
            MJRFileIconSpec(Icons.Outlined.Storage, MJRAccent.Indigo)
        "key", "pem", "ppk" ->
            MJRFileIconSpec(Icons.Outlined.VpnKey, MJRAccent.Amber, ".key")
        "crt", "cer", "cert", "p12", "pfx" ->
            MJRFileIconSpec(Icons.Outlined.VerifiedUser, MJRAccent.Green)
        "swift", "kt", "kts", "java", "c", "h", "cpp", "hpp",
        "js", "ts", "tsx", "jsx", "php", "rb", "go", "rs",
        "html", "css", "scss" ->
            MJRFileIconSpec(Icons.Outlined.Code, MJRAccent.Blue)
        "txt", "log", "csv", "tsv", "text" ->
            MJRFileIconSpec(Icons.Outlined.Description, MJRAccent.Gray)
        "doc", "docx", "odt", "rtf", "xls", "xlsx", "ppt",
        "pptx", "pages", "numbers", "keynote" ->
            MJRFileIconSpec(Icons.Outlined.Description, MJRAccent.Blue)
        "bin", "run", "appimage", "exe", "com", "bat", "cmd",
        "ps1", "elf", "so", "dylib", "dll" ->
            MJRFileIconSpec(Icons.Outlined.Bolt, MJRAccent.Yellow)
        else -> when (lower) {
            "dockerfile", "makefile", "cmakelists.txt" ->
                MJRFileIconSpec(Icons.Outlined.Code, MJRAccent.Blue)
            ".gitignore", ".env", ".bashrc", ".zshrc", ".profile" ->
                MJRFileIconSpec(Icons.Outlined.Settings, MJRAccent.Gray)
            "id_rsa", "id_ed25519", "id_ecdsa", "authorized_keys",
            "known_hosts" ->
                MJRFileIconSpec(Icons.Outlined.VpnKey, MJRAccent.Amber)
            else ->
                MJRFileIconSpec(
                    Icons.Outlined.InsertDriveFile, MJRAccent.Gray)
        }
    }
}

/** Ikon file tile gradien + badge ekstensi ambigu. */
@Composable
fun MJRFileIcon(
    name: String,
    isDir: Boolean = false,
    isSymlink: Boolean = false,
    size: Int = 36,
    modifier: Modifier = Modifier
) {
    val spec = mjrFileIconSpec(name, isDir, isSymlink)
    Box(modifier) {
        MJRIconTile(spec.icon, spec.accent, size)
        if (spec.badge != null) {
            Text(
                spec.badge,
                fontSize = 8.sp,
                fontWeight = FontWeight.SemiBold,
                fontFamily = FontFamily.Monospace,
                modifier = Modifier
                    .align(Alignment.BottomEnd)
                    .offset(x = 4.dp, y = 4.dp)
                    .clip(RoundedCornerShape(50))
                    .background(
                        MaterialTheme.colorScheme.surface.copy(alpha = 0.92f))
                    .border(
                        0.5.dp,
                        MaterialTheme.colorScheme.onSurface.copy(alpha = 0.18f),
                        RoundedCornerShape(50)
                    )
                    .padding(horizontal = 3.dp, vertical = 1.dp)
            )
        }
    }
}

// MARK: - Ikon tipe profile/panel (glyph beda per panel)

fun mjrProfileIconSpec(type: String): Pair<ImageVector, Color> =
    when (type.lowercase()) {
        "api" -> Icons.Outlined.Api to MJRAccent.Blue
        "vps" -> Icons.Outlined.Storage to MJRAccent.Magenta
        "cpanel" -> Icons.Outlined.Dashboard to MJRAccent.Teal
        "directadmin" -> Icons.Outlined.Tune to MJRAccent.Blue
        "plesk" -> Icons.Outlined.Apps to MJRAccent.Purple
        "ftp" -> Icons.Outlined.SwapVert to MJRAccent.Indigo
        "webdav" -> Icons.Outlined.CloudSync to MJRAccent.Cyan
        "s3" -> Icons.Outlined.Storage to MJRAccent.Amber
        "cloudflare" -> Icons.Outlined.Cloud to MJRAccent.Orange
        else -> Icons.Outlined.Folder to MJRAccent.Orange
    }

// MARK: - Provider AI (tile monogram huruf, bukan logo brand palsu)

fun mjrProviderAccent(id: String, name: String): Color {
    val key = "$id $name".lowercase()
    return when {
        "arx" in key -> MJRAccent.Orange
        "claude" in key || "anthropic" in key -> Color(0xFFD97757)
        "gemini" in key || "google" in key -> MJRAccent.Indigo
        "openai" in key || "chatgpt" in key -> MJRAccent.Teal
        else -> MJRAccent.Gray
    }
}

/** Tile monogram provider: squircle gradien warna identitas
 *  provider + huruf/glyph putih. Custom Code, ArxPays Bolt. */
@Composable
fun MJRProviderTile(
    providerId: String,
    providerName: String,
    size: Int = 36,
    modifier: Modifier = Modifier
) {
    val accent = mjrProviderAccent(providerId, providerName)
    val key = "$providerId $providerName".lowercase()
    Box(
        modifier
            .size(size.dp)
            .clip(RoundedCornerShape((size * 0.28f).dp))
            .background(
                Brush.linearGradient(
                    listOf(
                        Color.White.copy(alpha = 0.32f),
                        accent,
                        Color.Black.copy(alpha = 0.22f)
                    ),
                    start = Offset.Zero,
                    end = Offset.Infinite
                )
            ),
        contentAlignment = Alignment.Center
    ) {
        when {
            "arx" in key -> Icon(
                Icons.Outlined.Bolt, contentDescription = null,
                tint = Color.White,
                modifier = Modifier.size((size * 0.54f).dp)
            )
            "custom" in key -> Icon(
                Icons.Outlined.Code, contentDescription = null,
                tint = Color.White,
                modifier = Modifier.size((size * 0.54f).dp)
            )
            else -> Text(
                providerName.take(1).uppercase(),
                fontSize = (size * 0.46f).sp,
                fontWeight = FontWeight.Bold,
                color = Color.White
            )
        }
    }
}

// MARK: - Ikon tool AI

fun mjrToolIconSpec(toolName: String): Pair<ImageVector, Color> =
    when (toolName) {
        "run_script" -> Icons.Outlined.Terminal to MJRAccent.DarkGreen
        "web_search" -> Icons.Outlined.Search to MJRAccent.Blue
        "web_fetch" -> Icons.Outlined.Language to MJRAccent.Cyan
        "browser_action" -> Icons.Outlined.Language to MJRAccent.Blue
        "browser_open", "browser_list_tabs",
        "browser_close_tab", "browser_click",
        "browser_type", "browser_scroll",
        "browser_extract" ->
            Icons.Outlined.Explore to MJRAccent.Teal
        "browser_screenshot" ->
            Icons.Outlined.Image to MJRAccent.Cyan
        "browser_har_start", "browser_har_stop",
        "browser_har_export" ->
            Icons.Outlined.Description to MJRAccent.Orange
        "browser_make_python_script",
        "browser_make_php_script" ->
            Icons.Outlined.Code to MJRAccent.Green
        "cpanel_action" -> Icons.Outlined.Dashboard to MJRAccent.Teal
        "directadmin_action" -> Icons.Outlined.Tune to MJRAccent.Blue
        "plesk_action" -> Icons.Outlined.Apps to MJRAccent.Purple
        "cloudflare_action" -> Icons.Outlined.Cloud to MJRAccent.Orange
        "save_file" -> Icons.Outlined.Folder to MJRAccent.Green
        "save_script" -> Icons.Outlined.Description to MJRAccent.Green
        else -> Icons.Outlined.Settings to MJRAccent.Gray
    }

// MARK: - Ikon script per tipe

/** Shell/Python/.md Timpa/folder/builtin dibedakan glyph-nya. */
fun mjrScriptIconSpec(
    name: String,
    code: String,
    group: String,
    isFolder: Boolean,
    isFileScript: Boolean,
    fileName: String
): Pair<ImageVector, Color> {
    val lowerName = name.lowercase()
    return when {
        isFolder -> Icons.Outlined.Folder to MJRAccent.Orange
        isFileScript || fileName.lowercase().endsWith(".md") ->
            Icons.Outlined.Article to MJRAccent.Purple
        group.lowercase() == "python" || code.contains("python3 - <<") ||
            lowerName.endsWith(".py") ->
            Icons.Outlined.Code to MJRAccent.Yellow
        "timpa" in lowerName && "restore" in lowerName ->
            Icons.Outlined.Archive to MJRAccent.Indigo
        "timpa" in lowerName ->
            Icons.Outlined.VerifiedUser to MJRAccent.Teal
        "restore" in lowerName ->
            Icons.Outlined.Archive to MJRAccent.Indigo
        "backup" in lowerName ->
            Icons.Outlined.Archive to MJRAccent.Brown
        "kesehatan" in lowerName || "health" in lowerName ||
            "cek" in lowerName ->
            Icons.Outlined.Memory to MJRAccent.Pink
        else -> Icons.Outlined.Terminal to MJRAccent.Green
    }
}

/** Spacer kecil untuk menyelaraskan empty state di LazyColumn. */
@Composable
fun MJREmptySpacer() {
    Spacer(Modifier.height(4.dp))
}

/** Ikon quick command terminal per label/perintah (sama iOS). */
fun mjrQuickCommandIconSpec(name: String): Pair<ImageVector, Color> {
    val n = name.lowercase()
    return when {
        "status" in n || "service" in n || "systemctl" in n ->
            Icons.Outlined.Settings to MJRAccent.Blue
        n == "w" || "who" in n -> Icons.Outlined.Group to MJRAccent.Teal
        "last" in n -> Icons.Outlined.History to MJRAccent.Gray
        "df" in n || "disk" in n -> Icons.Outlined.Storage to MJRAccent.Orange
        "free" in n || "memori" in n || "memory" in n ->
            Icons.Outlined.Memory to MJRAccent.Green
        "uptime" in n -> Icons.Outlined.Schedule to MJRAccent.Cyan
        "htop" in n || "cpu" in n || "proses" in n ->
            Icons.Outlined.Memory to MJRAccent.Indigo
        "ss " in n || "port" in n || "listen" in n ->
            Icons.Outlined.Hub to MJRAccent.Cyan
        "ip " in n || n == "ip" || "hostname" in n ->
            Icons.Outlined.Language to MJRAccent.Blue
        "log" in n || "journal" in n -> Icons.Outlined.Article to MJRAccent.Red
        "ls" in n || "home" in n -> Icons.Outlined.Folder to MJRAccent.Orange
        "cron" in n -> Icons.Outlined.Schedule to MJRAccent.Amber
        "versi" in n || "version" in n || "uname" in n ->
            Icons.Outlined.Info to MJRAccent.Gray
        "koneksi" in n -> Icons.Outlined.SwapHoriz to MJRAccent.Pink
        "route" in n -> Icons.Outlined.AltRoute to MJRAccent.Indigo
        "clear" in n -> Icons.Outlined.Close to MJRAccent.Gray
        else -> Icons.Outlined.Terminal to MJRAccent.Green
    }
}
