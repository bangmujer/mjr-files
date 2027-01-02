import SwiftUI

// Latar badge ekstensi: systemBackground (UIKit) di
// iOS/Catalyst, windowBackgroundColor (AppKit) di
// macOS native. Nilai iOS tidak berubah.
private var mjrBadgeBackground: Color {
    #if os(macOS)
    Color(nsColor: .windowBackgroundColor)
    #else
    Color(.systemBackground)
    #endif
}

// MARK: - Sistem ikon MJR Files (gaya NeoServer, v0.3.58)
//
// Satu bahasa ikon untuk semua permukaan, mencontoh screenshot
// NeoServer user:
// - Daftar menu/Settings/More/panel/script/profile/forward:
//   tile squircle gradien warna jenuh dua stop diagonal +
//   glyph putih. Script = lingkaran huruf S, Private Key =
//   kunci dengan bracket scan empat pojok, Forward = kotak
//   putih rounded berisi dua panah diagonal biru berlawanan.
// - Varian plain: glyph outline berwarna aksen, untuk baris
//   form dan context menu supaya tidak ramai.
// - Varian soft: tile tint lembut + glyph aksen (Local).
// - Tab bar native sistem (Liquid Glass iOS 26+), ikon thin
//   outline terpilih biru, label selalu tampil.
// - Warna aksen token tetap per fitur, hex yang sama dipakai
//   Android (MJRIcons.kt).

enum MJRAccent {
    static let blue = Color(red: 0.039, green: 0.518, blue: 1.000)
    static let teal = Color(red: 0.000, green: 0.663, blue: 0.616)
    static let orange = Color(red: 1.000, green: 0.584, blue: 0.000)
    static let indigo = Color(red: 0.345, green: 0.337, blue: 0.839)
    static let pink = Color(red: 1.000, green: 0.176, blue: 0.471)
    static let green = Color(red: 0.204, green: 0.780, blue: 0.349)
    static let darkGreen = Color(red: 0.071, green: 0.231, blue: 0.165)
    static let magenta = Color(red: 0.851, green: 0.200, blue: 0.910)
    static let purple = Color(red: 0.686, green: 0.322, blue: 0.871)
    static let cyan = Color(red: 0.196, green: 0.678, blue: 0.902)
    static let amber = Color(red: 1.000, green: 0.702, blue: 0.000)
    static let red = Color(red: 1.000, green: 0.231, blue: 0.188)
    static let gray = Color(red: 0.557, green: 0.557, blue: 0.576)
    static let brown = Color(red: 0.635, green: 0.420, blue: 0.290)
    static let yellow = Color(red: 1.000, green: 0.800, blue: 0.000)
}

/// Tile squircle gradien gaya NeoServer: gradien dua stop
/// diagonal warna aksen jenuh + glyph putih. Glyph khusus:
/// "scroll" = lingkaran huruf S (Script), "key" = kunci dengan
/// bracket scan (Private Key), "arrow.left.arrow.right" =
/// kotak putih dua panah diagonal (Forward). Varian soft =
/// tint lembut + glyph aksen (Local). Dekoratif, disembunyikan
/// dari VoiceOver.
struct MJRIconTile: View {
    let systemName: String
    var accent: Color = MJRAccent.blue
    var size: CGFloat = 36
    var soft: Bool = false

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.28,
                             style: .continuous)
                .fill(soft
                      ? AnyShapeStyle(accent.opacity(0.14))
                      : AnyShapeStyle(LinearGradient(
                            colors: [accent, accent],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing)))
            if !soft {
                RoundedRectangle(cornerRadius: size * 0.28,
                                 style: .continuous)
                    .fill(LinearGradient(
                        colors: [.white.opacity(0.32), .clear,
                                 .black.opacity(0.22)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing))
            }
            glyph
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private var glyph: some View {
        let glyphColor = soft ? accent : Color.white
        switch systemName {
        case "scroll":
            ZStack {
                Circle()
                    .stroke(glyphColor,
                            lineWidth: max(1.5, size * 0.045))
                    .frame(width: size * 0.60, height: size * 0.60)
                Text("S")
                    .font(.system(size: size * 0.34, weight: .bold,
                                  design: .rounded))
                    .foregroundStyle(glyphColor)
            }
        case "key":
            ZStack {
                MJRScanBrackets()
                    .stroke(glyphColor,
                            style: StrokeStyle(
                                lineWidth: max(1.5, size * 0.05),
                                lineCap: .round))
                    .frame(width: size * 0.68, height: size * 0.68)
                Image(systemName: "key")
                    .symbolVariant(.none)
                    .symbolRenderingMode(.monochrome)
                    .font(.system(size: size * 0.42, weight: .medium))
                    .foregroundStyle(glyphColor)
            }
        case "arrow.left.arrow.right":
            ZStack {
                RoundedRectangle(cornerRadius: size * 0.16,
                                 style: .continuous)
                    .fill(soft ? accent.opacity(0.14) : Color.white)
                    .frame(width: size * 0.64, height: size * 0.64)
                Image(systemName: "arrow.up.right")
                    .font(.system(size: size * 0.26, weight: .bold))
                    .foregroundStyle(accent)
                    .offset(x: size * 0.11, y: -size * 0.11)
                Image(systemName: "arrow.down.left")
                    .font(.system(size: size * 0.26, weight: .bold))
                    .foregroundStyle(accent)
                    .offset(x: -size * 0.11, y: size * 0.11)
            }
        default:
            Image(systemName: systemName)
                .symbolVariant(.none)
                .symbolRenderingMode(.monochrome)
                .font(.system(size: size * 0.54, weight: .medium))
                .foregroundStyle(glyphColor)
        }
    }
}

/// Bracket scan empat pojok untuk glyph Private Key.
struct MJRScanBrackets: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        let len = rect.width * 0.30
        let minX = rect.minX, maxX = rect.maxX
        let minY = rect.minY, maxY = rect.maxY
        // Kiri atas
        path.move(to: CGPoint(x: minX, y: minY + len))
        path.addLine(to: CGPoint(x: minX, y: minY))
        path.addLine(to: CGPoint(x: minX + len, y: minY))
        // Kanan atas
        path.move(to: CGPoint(x: maxX - len, y: minY))
        path.addLine(to: CGPoint(x: maxX, y: minY))
        path.addLine(to: CGPoint(x: maxX, y: minY + len))
        // Kanan bawah
        path.move(to: CGPoint(x: maxX, y: maxY - len))
        path.addLine(to: CGPoint(x: maxX, y: maxY))
        path.addLine(to: CGPoint(x: maxX - len, y: maxY))
        // Kiri bawah
        path.move(to: CGPoint(x: minX + len, y: maxY))
        path.addLine(to: CGPoint(x: minX, y: maxY))
        path.addLine(to: CGPoint(x: minX, y: maxY - len))
        return path
    }
}

/// Varian plain untuk baris form/context menu: glyph outline
/// berwarna aksen (monokrom bila accent kosong), tanpa tile.
struct MJRPlainIcon: View {
    let systemName: String
    var accent: Color? = nil
    var size: CGFloat = 20

    var body: some View {
        Image(systemName: systemName)
            .symbolVariant(.none)
            .symbolRenderingMode(.monochrome)
            .font(.system(size: size, weight: .regular))
            .foregroundStyle(accent ?? Color.primary)
            .frame(width: size + 6, height: size + 6)
            .accessibilityHidden(true)
    }
}

/// Label menu/context menu berikon plain, pengganti Button("...")
/// teks saja supaya tidak ada lagi menu tanpa ikon.
struct MJRIconLabel: View {
    let title: String
    let systemName: String
    var accent: Color? = nil

    var body: some View {
        HStack(spacing: 10) {
            MJRPlainIcon(systemName: systemName, accent: accent,
                         size: 18)
            Text(title)
        }
    }
}

/// Header seksi form/detail berikon plain.
struct MJRSectionHeader: View {
    let title: String
    let systemName: String
    var accent: Color = MJRAccent.blue

    var body: some View {
        HStack(spacing: 8) {
            MJRPlainIcon(systemName: systemName, accent: accent,
                         size: 16)
            Text(title)
        }
    }
}

/// Baris menu standar: tile gradien NeoServer + judul + subjudul.
/// Dipakai More, Settings, dan daftar menu lain supaya satu gaya.
struct MJRMenuRow: View {
    let systemName: String
    var accent: Color = MJRAccent.blue
    let title: String
    var subtitle: String? = nil
    var tileSize: CGFloat = 36

    var body: some View {
        HStack(spacing: 12) {
            MJRIconTile(systemName: systemName, accent: accent,
                        size: tileSize)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                if let subtitle {
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(.vertical, 2)
    }
}

/// Empty state bersama berikon tile gradien besar + pesan + aksi.
/// Mengganti teks "Kosong." polos di semua daftar.
struct MJREmptyState: View {
    let title: String
    let systemName: String
    var accent: Color = MJRAccent.blue
    var message: String? = nil
    var actionTitle: String? = nil
    var actionIcon: String = "plus.circle"
    var secondaryActionTitle: String? = nil
    var secondaryActionIcon: String = "doc.badge.plus"
    var secondaryAction: (() -> Void)? = nil
    // action tetap parameter terakhir: caller lama memakai
    // trailing closure untuk aksi utama.
    var action: (() -> Void)? = nil

    var body: some View {
        VStack(spacing: 12) {
            MJRIconTile(systemName: systemName, accent: accent,
                        size: 72)
            Text(title).font(.headline)
            if let message {
                Text(message)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            if let actionTitle, let action {
                Button {
                    action()
                } label: {
                    Label(actionTitle, systemImage: actionIcon)
                }
                .buttonStyle(.borderedProminent)
            }
            if let secondaryActionTitle, let secondaryAction {
                Button {
                    secondaryAction()
                } label: {
                    Label(secondaryActionTitle,
                          systemImage: secondaryActionIcon)
                }
                .buttonStyle(.bordered)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 28)
        .padding(.horizontal, 24)
    }
}

// MARK: - Ikon tipe file (satu fungsi untuk SFTP/cPanel/Remote/
// Local/Bookmark)

/// Spesifikasi ikon file: glyph outline, warna titik aksen, dan
/// badge ekstensi kecil untuk tipe yang glyph-nya ambigu
/// (mis. .py/.md/.json). Symlink dan hidden file dibedakan;
/// executable dikenali dari ekstensi/no-extension yang lazim.
func mjrFileIconSpec(name: String, isDir: Bool,
                     isSymlink: Bool = false)
    -> (symbol: String, accent: Color, badge: String?) {
    if isSymlink {
        return ("link", MJRAccent.cyan, nil)
    }
    if isDir {
        return ("folder", MJRAccent.blue, nil)
    }
    let lower = name.lowercased()
    let ext = (lower as NSString).pathExtension
    if name.hasPrefix(".") && ext.isEmpty {
        return ("eye.slash", MJRAccent.gray, nil)
    }
    switch ext {
    case "png", "jpg", "jpeg", "gif", "webp", "heic", "heif",
         "bmp", "svg", "ico", "tiff":
        return ("photo", MJRAccent.green, nil)
    case "mp4", "mov", "mkv", "avi", "webm", "m4v":
        return ("film", MJRAccent.purple, nil)
    case "mp3", "wav", "flac", "aac", "ogg", "m4a":
        return ("waveform", MJRAccent.pink, nil)
    case "zip", "tar", "gz", "tgz", "bz2", "xz", "7z", "rar",
         "zst", "deb", "rpm", "apk", "ipa":
        return ("archivebox", MJRAccent.brown, nil)
    case "pdf":
        return ("doc.richtext", MJRAccent.red, nil)
    case "md", "markdown":
        return ("doc.text", MJRAccent.purple, ".md")
    case "py":
        return ("chevron.left.forwardslash.chevron.right",
                MJRAccent.yellow, ".py")
    case "sh", "bash", "zsh", "fish":
        return ("terminal", MJRAccent.green, nil)
    case "json", "jsonc":
        return ("curlybraces", MJRAccent.orange, ".json")
    case "yml", "yaml", "toml", "ini", "conf", "cfg", "env",
         "properties", "plist", "xml":
        return ("gearshape", MJRAccent.gray, nil)
    case "db", "sqlite", "sqlite3", "sql", "mdb":
        return ("cylinder", MJRAccent.indigo, nil)
    case "key", "pem", "ppk":
        return ("key", MJRAccent.amber, ".key")
    case "crt", "cer", "cert", "p12", "pfx":
        return ("lock.shield", MJRAccent.green, nil)
    case "swift", "kt", "kts", "java", "c", "h", "cpp", "hpp",
         "js", "ts", "tsx", "jsx", "php", "rb", "go", "rs",
         "html", "css", "scss":
        return ("chevron.left.forwardslash.chevron.right",
                MJRAccent.blue, nil)
    case "txt", "log", "csv", "tsv", "text":
        return ("doc.text", MJRAccent.gray, nil)
    case "doc", "docx", "odt", "rtf", "xls", "xlsx", "ppt",
         "pptx", "pages", "numbers", "keynote":
        return ("doc.text", MJRAccent.blue, nil)
    case "bin", "run", "appimage", "exe", "com", "bat", "cmd",
         "ps1", "elf", "so", "dylib", "dll":
        return ("bolt", MJRAccent.yellow, nil)
    default:
        break
    }
    // Nama khas tanpa ekstensi.
    switch lower {
    case "dockerfile", "makefile", "cmakelists.txt":
        return ("chevron.left.forwardslash.chevron.right",
                MJRAccent.blue, nil)
    case ".gitignore", ".env", ".bashrc", ".zshrc", ".profile":
        return ("gearshape", MJRAccent.gray, nil)
    case "id_rsa", "id_ed25519", "id_ecdsa", "authorized_keys",
         "known_hosts":
        return ("key", MJRAccent.amber, nil)
    default:
        return ("doc", MJRAccent.gray, nil)
    }
}

/// Ikon file tile gradien + badge ekstensi ambigu di bawah tile.
struct MJRFileIconView: View {
    let name: String
    var isDir: Bool = false
    var isSymlink: Bool = false
    var size: CGFloat = 36

    var body: some View {
        let spec = mjrFileIconSpec(name: name, isDir: isDir,
                                   isSymlink: isSymlink)
        ZStack(alignment: .bottomTrailing) {
            MJRIconTile(systemName: spec.symbol, accent: spec.accent,
                        size: size)
            if let badge = spec.badge {
                Text(badge)
                    .font(.system(size: 8, weight: .semibold,
                                  design: .monospaced))
                    .padding(.horizontal, 3)
                    .padding(.vertical, 1)
                    .background(mjrBadgeBackground.opacity(0.92),
                                in: Capsule())
                    .overlay(Capsule().stroke(
                        Color.primary.opacity(0.18), lineWidth: 0.5))
                    .offset(x: 4, y: 4)
            }
        }
        .accessibilityHidden(true)
    }
}

// MARK: - Ikon tipe profile/panel (glyph beda per panel, bukan
// server.rack untuk semua)

func mjrProfileIconSpec(_ type: ProfileType)
    -> (symbol: String, accent: Color) {
    switch type {
    case .api: return ("curlybraces", MJRAccent.blue)
    case .vps: return ("internaldrive", MJRAccent.magenta)
    case .sftp: return ("folder", MJRAccent.orange)
    case .cpanel: return ("rectangle.3.group", MJRAccent.teal)
    case .directadmin: return ("slider.horizontal.3", MJRAccent.blue)
    case .plesk: return ("square.grid.2x2", MJRAccent.purple)
    case .ftp: return ("arrow.up.arrow.down", MJRAccent.indigo)
    case .webdav:
        return ("externaldrive.connected.to.line.below",
                MJRAccent.cyan)
    case .s3: return ("cylinder", MJRAccent.amber)
    case .cloudflare: return ("cloud", MJRAccent.orange)
    }
}

// MARK: - Provider AI (tile monogram huruf, bukan logo brand palsu)

func mjrProviderAccent(id: String, name: String) -> Color {
    let key = (id + " " + name).lowercased()
    if key.contains("arx") { return MJRAccent.orange }
    if key.contains("claude") || key.contains("anthropic") {
        return Color(red: 0.851, green: 0.467, blue: 0.341)
    }
    if key.contains("gemini") || key.contains("google") {
        return MJRAccent.indigo
    }
    if key.contains("openai") || key.contains("chatgpt") {
        return MJRAccent.teal
    }
    return MJRAccent.gray
}

/// Tile monogram provider: squircle gradien warna identitas
/// provider + huruf/glyph putih. Custom curlybraces, ArxPays
/// bolt, sesuai audit.
struct MJRProviderTile: View {
    let providerId: String
    let providerName: String
    var size: CGFloat = 36

    var body: some View {
        let accent = mjrProviderAccent(id: providerId,
                                       name: providerName)
        let key = (providerId + " " + providerName).lowercased()
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.28,
                             style: .continuous)
                .fill(LinearGradient(colors: [accent, accent],
                                     startPoint: .topLeading,
                                     endPoint: .bottomTrailing))
            RoundedRectangle(cornerRadius: size * 0.28,
                             style: .continuous)
                .fill(LinearGradient(
                    colors: [.white.opacity(0.32), .clear,
                             .black.opacity(0.22)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing))
            if key.contains("arx") {
                Image(systemName: "bolt")
                    .symbolVariant(.none)
                    .font(.system(size: size * 0.50, weight: .medium))
                    .foregroundStyle(Color.white)
            } else if key.contains("custom") {
                Image(systemName: "curlybraces")
                    .symbolVariant(.none)
                    .font(.system(size: size * 0.50, weight: .medium))
                    .foregroundStyle(Color.white)
            } else {
                Text(String(providerName.prefix(1)).uppercased())
                    .font(.system(size: size * 0.46, weight: .bold,
                                  design: .rounded))
                    .foregroundStyle(Color.white)
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

// MARK: - Ikon tool AI

func mjrToolIconSpec(_ toolName: String)
    -> (symbol: String, accent: Color) {
    switch toolName {
    case "run_script": return ("terminal", MJRAccent.darkGreen)
    case "web_search": return ("magnifyingglass", MJRAccent.blue)
    case "web_fetch": return ("globe", MJRAccent.cyan)
    case "browser_action", "browser_open", "browser_list_tabs",
         "browser_close_tab", "browser_click", "browser_type",
         "browser_scroll", "browser_extract":
        return ("safari", MJRAccent.blue)
    case "browser_screenshot":
        return ("camera.viewfinder", MJRAccent.cyan)
    case "browser_har_start", "browser_har_stop",
         "browser_har_export":
        return ("record.circle", MJRAccent.red)
    case "browser_make_python_script",
         "browser_make_php_script":
        return ("chevron.left.forwardslash.chevron.right",
                MJRAccent.yellow)
    case "cpanel_action":
        return ("rectangle.3.group", MJRAccent.teal)
    case "directadmin_action":
        return ("slider.horizontal.3", MJRAccent.blue)
    case "plesk_action":
        return ("square.grid.2x2", MJRAccent.purple)
    case "cloudflare_action": return ("cloud", MJRAccent.orange)
    case "save_file": return ("folder.badge.plus", MJRAccent.green)
    case "save_script": return ("scroll", MJRAccent.green)
    default: return ("wrench.and.screwdriver", MJRAccent.gray)
    }
}

// MARK: - Ikon script per tipe

/// Shell/Python/.md Timpa/folder/builtin dibedakan glyph-nya,
/// tidak lagi terminal.fill hijau untuk semua script.
func mjrScriptIconSpec(name: String, code: String, group: String,
                       isFolder: Bool, isFileScript: Bool,
                       fileName: String)
    -> (symbol: String, accent: Color) {
    let lowerName = name.lowercased()
    if isFolder {
        return ("folder", MJRAccent.orange)
    }
    if isFileScript || fileName.lowercased().hasSuffix(".md") {
        return ("doc.text", MJRAccent.purple)
    }
    if group.lowercased() == "python"
        || code.contains("python3 - <<")
        || name.lowercased().hasSuffix(".py") {
        return ("chevron.left.forwardslash.chevron.right",
                MJRAccent.yellow)
    }
    if lowerName.contains("timpa") && lowerName.contains("restore") {
        return ("clock.arrow.circlepath", MJRAccent.indigo)
    }
    if lowerName.contains("timpa") {
        return ("shield", MJRAccent.teal)
    }
    if lowerName.contains("restore") {
        return ("clock.arrow.circlepath", MJRAccent.indigo)
    }
    if lowerName.contains("backup") {
        return ("archivebox", MJRAccent.brown)
    }
    if lowerName.contains("kesehatan") || lowerName.contains("health")
        || lowerName.contains("cek") {
        return ("heart.text.square", MJRAccent.pink)
    }
    return ("terminal", MJRAccent.green)
}
