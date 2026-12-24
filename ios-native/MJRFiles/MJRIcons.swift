import SwiftUI

// MARK: - Sistem ikon MJR Files (Opsi F "Mono Ring", v0.3.57)
//
// Satu bahasa ikon untuk semua permukaan:
// - Glyph SELALU outline tipis monokrom (hitam di terang, putih di
//   gelap mengikuti Color.primary), tidak lagi tile gradien/solid
//   jenuh dengan glyph putih gaya Settings klasik.
// - Varian ring: glyph di dalam cincin tipis abu + satu titik
//   aksen warna kecil di kanan bawah. Dipakai daftar menu,
//   Settings, More, panel module, script, profile, forward rule.
// - Varian plain: glyph outline + titik aksen kecil, untuk baris
//   form dan context menu.
// - Tab bar tetap mono outline tanpa cincin (OutlineTabBar).
// - Warna aksen adalah token tetap per fitur, hex yang sama
//   dipakai Android (MJRIcons.kt) supaya identitasnya konsisten.

enum MJRAccent {
    static let blue = Color(red: 0.118, green: 0.533, blue: 0.898)
    static let teal = Color(red: 0.000, green: 0.537, blue: 0.482)
    static let orange = Color(red: 0.984, green: 0.549, blue: 0.000)
    static let indigo = Color(red: 0.224, green: 0.286, blue: 0.671)
    static let pink = Color(red: 0.847, green: 0.106, blue: 0.376)
    static let green = Color(red: 0.180, green: 0.620, blue: 0.310)
    static let purple = Color(red: 0.557, green: 0.141, blue: 0.667)
    static let cyan = Color(red: 0.000, green: 0.675, blue: 0.757)
    static let amber = Color(red: 1.000, green: 0.702, blue: 0.000)
    static let red = Color(red: 0.898, green: 0.224, blue: 0.208)
    static let gray = Color(red: 0.459, green: 0.459, blue: 0.459)
    static let brown = Color(red: 0.427, green: 0.298, blue: 0.255)
    static let yellow = Color(red: 0.976, green: 0.659, blue: 0.145)
}

/// Tile Mono Ring: cincin tipis + glyph outline monokrom + titik
/// aksen. Dekoratif (barisnya sendiri yang membawa label), jadi
/// disembunyikan dari VoiceOver.
struct MJRIconTile: View {
    let systemName: String
    var accent: Color = MJRAccent.blue
    var size: CGFloat = 40

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            ZStack {
                Circle()
                    .stroke(Color.primary.opacity(0.18), lineWidth: 1)
                Image(systemName: systemName)
                    .symbolVariant(.none)
                    .symbolRenderingMode(.monochrome)
                    .font(.system(size: size * 0.46, weight: .light))
                    .foregroundStyle(Color.primary)
            }
            .frame(width: size, height: size)
            Circle()
                .fill(accent)
                .frame(width: max(6, size * 0.16),
                       height: max(6, size * 0.16))
                .overlay(
                    Circle().stroke(Color(.systemBackground),
                                    lineWidth: 1.5))
                .offset(x: 1, y: 1)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// Varian plain untuk baris form/context menu: glyph outline
/// monokrom lebar tetap + titik aksen kecil bila accent diisi.
struct MJRPlainIcon: View {
    let systemName: String
    var accent: Color? = nil
    var size: CGFloat = 20

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            Image(systemName: systemName)
                .symbolVariant(.none)
                .symbolRenderingMode(.monochrome)
                .font(.system(size: size, weight: .light))
                .foregroundStyle(Color.primary)
                .frame(width: size + 6, height: size + 6)
            if let accent {
                Circle()
                    .fill(accent)
                    .frame(width: 6, height: 6)
                    .overlay(
                        Circle().stroke(Color(.systemBackground),
                                        lineWidth: 1))
            }
        }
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

/// Baris menu standar: tile Mono Ring + judul + subjudul opsional.
/// Dipakai More, Settings, dan daftar menu lain supaya satu gaya.
struct MJRMenuRow: View {
    let systemName: String
    var accent: Color = MJRAccent.blue
    let title: String
    var subtitle: String? = nil
    var tileSize: CGFloat = 40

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

/// Empty state bersama berikon ring besar + pesan + aksi opsional.
/// Mengganti teks "Kosong." polos di semua daftar.
struct MJREmptyState: View {
    let title: String
    let systemName: String
    var accent: Color = MJRAccent.blue
    var message: String? = nil
    var actionTitle: String? = nil
    var actionIcon: String = "plus.circle"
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

/// Ikon file Mono Ring + badge ekstensi ambigu di bawah tile.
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
                    .background(Color(.systemBackground).opacity(0.92),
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
    case .vps: return ("server.rack", MJRAccent.green)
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

/// Tile monogram provider: huruf pertama nama di dalam cincin
/// Mono Ring + titik aksen identitas provider. Custom memakai
/// glyph curlybraces, ArxPays bolt, sesuai audit.
struct MJRProviderTile: View {
    let providerId: String
    let providerName: String
    var size: CGFloat = 36

    var body: some View {
        let accent = mjrProviderAccent(id: providerId,
                                       name: providerName)
        let key = (providerId + " " + providerName).lowercased()
        ZStack(alignment: .bottomTrailing) {
            ZStack {
                Circle()
                    .stroke(Color.primary.opacity(0.18), lineWidth: 1)
                if key.contains("arx") {
                    Image(systemName: "bolt")
                        .symbolVariant(.none)
                        .font(.system(size: size * 0.46,
                                      weight: .light))
                        .foregroundStyle(Color.primary)
                } else if key.contains("custom") {
                    Image(systemName: "curlybraces")
                        .symbolVariant(.none)
                        .font(.system(size: size * 0.46,
                                      weight: .light))
                        .foregroundStyle(Color.primary)
                } else {
                    Text(String(providerName.prefix(1)).uppercased())
                        .font(.system(size: size * 0.44,
                                      weight: .semibold,
                                      design: .rounded))
                        .foregroundStyle(Color.primary)
                }
            }
            .frame(width: size, height: size)
            Circle()
                .fill(accent)
                .frame(width: max(6, size * 0.16),
                       height: max(6, size * 0.16))
                .overlay(
                    Circle().stroke(Color(.systemBackground),
                                    lineWidth: 1.5))
                .offset(x: 1, y: 1)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

// MARK: - Ikon tool AI

func mjrToolIconSpec(_ toolName: String)
    -> (symbol: String, accent: Color) {
    switch toolName {
    case "run_script": return ("terminal", MJRAccent.green)
    case "web_search": return ("magnifyingglass", MJRAccent.blue)
    case "web_fetch": return ("globe", MJRAccent.cyan)
    case "browser_action": return ("safari", MJRAccent.blue)
    case "cpanel_action":
        return ("rectangle.3.group", MJRAccent.teal)
    case "directadmin_action":
        return ("slider.horizontal.3", MJRAccent.blue)
    case "plesk_action":
        return ("square.grid.2x2", MJRAccent.purple)
    case "cloudflare_action": return ("cloud", MJRAccent.orange)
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
