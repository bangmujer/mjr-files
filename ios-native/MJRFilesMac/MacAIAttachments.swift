import SwiftUI
import AppKit
import Foundation
import ImageIO
import PDFKit
import UniformTypeIdentifiers

// MARK: - Lampiran AI Chat (Mac)
//
// Semantik iOS (AIChatViews.swift): foto dikompres JPEG
// maks sisi 1568, kualitas 0.82, lalu dikirim ke model
// sebagai part OpenAI {type: image_url, image_url: {url:
// "data:image/jpeg;base64,..."}}; file lain diupload ke
// AI workdir server target (atau Documents/MJR Files/AI/
// attachments untuk target lokal/Agent) dan path-nya
// disisipkan ke pesan. Batas iOS: maks 100 MB per file,
// tanpa batas jumlah.
//
// Di Mac lampiran TIDAK diupload ke server/agent target
// sama sekali: file tetap di Mac ini. Karena itu file
// non-gambar tidak bisa dirujuk lewat path workdir —
// isi teks/kode dan teks hasil ekstraksi PDF disisipkan
// inline ke pesan (dengan catatan pemotongan yang jujur),
// dan format biner/video/audio/arsip ditolak jujur,
// bukan diam-diam diabaikan. Gambar tetap part image_url
// persis iOS: provider OpenAI-compatible (ArxPays/OpenAI/
// Gemini/Custom) menerima apa adanya lewat
// aiCallOpenAICompatible, dan Claude diterjemahkan
// aiClaudeMessages (AIProviders.swift bersama) menjadi
// image block base64 Anthropic. Tidak ada format gambar
// khusus per provider yang perlu dibuat di sini.
//
// Batas Mac (deviasi sadar dari iOS, karena isi inline
// masuk payload model, bukan file di workdir): maks 10
// lampiran per pesan, maks 60.000 karakter inline per
// file dan 120.000 karakter inline total per pesan.
// Batas 100 MB per file sama persis iOS.

enum MacAIAttachmentKind: String, Codable, Sendable {
    case image
    case text
    case pdf

    var label: String {
        switch self {
        case .image: return "Gambar"
        case .text: return "Teks/kode"
        case .pdf: return "PDF"
        }
    }
    var systemImage: String {
        switch self {
        case .image: return "photo"
        case .text: return "doc.text"
        case .pdf: return "doc.richtext"
        }
    }
}

enum MacAIAttachmentLimits {
    // Sama persis iOS: addAttachment menolak > 100 MB.
    static let maxSourceBytes = 100 * 1024 * 1024
    // iOS tanpa batas jumlah (file di workdir); Mac inline
    // ke payload, jadi jumlah + total karakter dibatasi.
    static let maxCount = 10
    static let maxInlineCharsPerFile = 60_000
    static let maxInlineCharsTotal = 120_000
    // Sama persis iOS aiJPEGData: maks sisi 1568, 0.82.
    static let imageMaxSide = 1568
    static let imageJPEGQuality = 0.82
    // Anthropic menolak gambar > 5 MB; JPEG hasil kompres
    // di atas ini dikompres ulang lebih agresif.
    static let maxImageJPEGBytes = 5 * 1024 * 1024
}

// Lampiran yang masih di composer (belum terkirim).
struct MacAIAttachment: Identifiable, Equatable, Sendable {
    var id = UUID()
    var name: String
    var kind: MacAIAttachmentKind
    var mime: String
    // Ukuran file sumber di disk (sebelum kompres/potong).
    var byteCount: Int
    // Gambar: data URL JPEG hasil kompres (part image_url).
    var imageDataURL: String?
    // Teks/PDF: isi yang disisipkan inline ke pesan.
    var inlineText: String?
    // Isi inline dipotong dari aslinya (catatan ikut terkirim).
    var truncated: Bool = false
    // Keterangan jujur di chip, mis. "12 halaman",
    // "GIF animasi: frame pertama saja".
    var note: String?
    // Thumbnail chip/transkrip (JPEG maks sisi 560,
    // ditampilkan kecil di chip).
    var thumbnailData: Data?

    var sizeText: String {
        ByteCountFormatter.string(
            fromByteCount: Int64(byteCount), countStyle: .file)
    }
    var inlineCharCount: Int { inlineText?.count ?? 0 }
}

// Jejak lampiran di transkrip persisten. Isi teks/PDF
// tidak diduplikasi di sini (sudah ada inline di history
// model); gambar disimpan sebagai data URL seperti
// AIItem.images di iOS supaya bubble tetap menampilkan
// gambarnya sesudah app dibuka lagi.
struct MacAIAttachmentMeta: Codable, Equatable, Sendable {
    var name: String
    var kind: MacAIAttachmentKind
    var mime: String
    var byteCount: Int
    var imageDataURL: String?
    var truncated: Bool
    var note: String?
    var thumbnailData: Data?

    var sizeText: String {
        ByteCountFormatter.string(
            fromByteCount: Int64(byteCount), countStyle: .file)
    }
}

struct MacAIAttachmentLoadResult: Sendable {
    var loaded: [MacAIAttachment] = []
    var errors: [String] = []
}

// MARK: - Memuat file menjadi lampiran

enum MacAIAttachmentLoader {
    // Baca/kompres/ekstrak di luar main actor: file bisa
    // 100 MB dan PDF bisa ratusan halaman.
    static func load(urls: [URL]) async
        -> MacAIAttachmentLoadResult {
        await Task.detached(priority: .userInitiated) {
            var result = MacAIAttachmentLoadResult()
            for url in urls {
                do {
                    result.loaded.append(try loadOne(url: url))
                } catch let error as MacAIAttachmentError {
                    result.errors.append(error.message)
                } catch {
                    result.errors.append(
                        "Gagal membaca \(url.lastPathComponent): "
                            + error.localizedDescription)
                }
            }
            return result
        }.value
    }

    // Gambar hasil drop tanpa file (mis. dari browser):
    // data mentah + nama sintetis, jalur gambar yang sama.
    static func loadImageData(_ data: Data, name: String) async
        -> MacAIAttachmentLoadResult {
        await Task.detached(priority: .userInitiated) {
            var result = MacAIAttachmentLoadResult()
            do {
                result.loaded.append(try makeImageAttachment(
                    data: data, name: name,
                    byteCount: data.count))
            } catch let error as MacAIAttachmentError {
                result.errors.append(error.message)
            } catch {
                result.errors.append(
                    "Gagal membaca \(name): "
                        + error.localizedDescription)
            }
            return result
        }.value
    }

    private static func loadOne(url: URL) throws
        -> MacAIAttachment {
        let scoped = url.startAccessingSecurityScopedResource()
        defer {
            if scoped { url.stopAccessingSecurityScopedResource() }
        }
        let values = try url.resourceValues(forKeys: [
            .isDirectoryKey, .fileSizeKey, .contentTypeKey,
        ])
        let name = url.lastPathComponent
        guard values.isDirectory != true else {
            throw MacAIAttachmentError(
                "\(name) adalah folder; lampirkan file di "
                    + "dalamnya satu per satu.")
        }
        let byteCount = values.fileSize ?? 0
        guard byteCount <= MacAIAttachmentLimits.maxSourceBytes
        else {
            throw MacAIAttachmentError(
                "\(name) terlalu besar "
                    + "(\(sizeText(byteCount)), maks 100 MB).")
        }
        let type = values.contentType
            ?? UTType(filenameExtension: url.pathExtension)

        if type?.conforms(to: .pdf) == true
            || url.pathExtension.lowercased() == "pdf" {
            return try makePDFAttachment(
                url: url, name: name, byteCount: byteCount)
        }
        if url.pathExtension.lowercased() == "svg" {
            // SVG adalah XML teks; ImageIO tidak men-decode-nya
            // sebagai raster, jadi isinya inline sebagai teks.
            return try makeTextAttachment(
                url: url, name: name, byteCount: byteCount,
                type: type)
        }
        if type?.conforms(to: .image) == true {
            let data = try Data(contentsOf: url)
            return try makeImageAttachment(
                data: data, name: name, byteCount: byteCount)
        }
        if let rejection = binaryRejection(type: type, name: name) {
            throw MacAIAttachmentError(rejection)
        }
        // Sisanya dicoba sebagai teks/kode; sniff isi yang
        // memutuskan, bukan ekstensi saja (Dockerfile,
        // Makefile, LICENSE tanpa ekstensi tetap bisa).
        return try makeTextAttachment(
            url: url, name: name, byteCount: byteCount,
            type: type)
    }

    // Format yang di iOS diupload ke workdir; di Mac tidak
    // ada upload, jadi ditolak jujur dengan alasannya.
    private static func binaryRejection(type: UTType?,
                                        name: String)
        -> String? {
        guard let type else { return nil }
        let kind: String?
        if type.conforms(to: .movie) || type.conforms(to: .video) {
            kind = "video"
        } else if type.conforms(to: .audio) {
            kind = "audio"
        } else if type.conforms(to: .archive) {
            kind = "arsip"
        } else if type.conforms(to: .executable)
                    || type.conforms(to: .application) {
            kind = "program/aplikasi"
        } else {
            kind = nil
        }
        guard let kind else { return nil }
        return "\(name) adalah \(kind); format ini tidak "
            + "didukung sebagai lampiran di Mac (di iOS file "
            + "seperti ini diupload ke AI workdir server, "
            + "sedangkan lampiran Mac tidak diupload ke "
            + "target). Lampirkan gambar, teks/kode, atau PDF."
    }

    private static func makeImageAttachment(
        data: Data, name: String, byteCount: Int) throws
        -> MacAIAttachment {
        guard let jpeg = jpegData(
            from: data,
            maxSide: MacAIAttachmentLimits.imageMaxSide,
            quality: MacAIAttachmentLimits.imageJPEGQuality)
        else {
            throw MacAIAttachmentError(
                "\(name) tidak bisa dibaca sebagai gambar.")
        }
        var finalJPEG = jpeg
        if finalJPEG.count
            > MacAIAttachmentLimits.maxImageJPEGBytes,
           let smaller = jpegData(
            from: data, maxSide: 1024, quality: 0.6) {
            finalJPEG = smaller
        }
        let ext = (name as NSString).pathExtension.lowercased()
        var note: String?
        if ext == "gif" {
            note = "GIF: frame pertama saja (JPEG)"
        } else if ext != "jpg" && ext != "jpeg" && !ext.isEmpty {
            note = "Dikonversi ke JPEG"
        }
        // Nama .jpg seperti iOS sesudah kompres.
        let base = (name as NSString).deletingPathExtension
        return MacAIAttachment(
            name: (base.isEmpty ? "gambar" : base) + ".jpg",
            kind: .image,
            mime: "image/jpeg",
            byteCount: byteCount,
            imageDataURL: "data:image/jpeg;base64,"
                + finalJPEG.base64EncodedString(),
            note: note,
            thumbnailData: jpegData(
                from: data, maxSide: 560, quality: 0.7))
    }

    // Dekode + resize + JPEG lewat ImageIO (orientasi EXIF
    // diterapkan, alpha diratakan ke putih). Nil bila data
    // bukan gambar yang bisa dibaca.
    private static func jpegData(from data: Data, maxSide: Int,
                                 quality: Double) -> Data? {
        guard let source = CGImageSourceCreateWithData(
            data as CFData, nil),
            CGImageSourceGetCount(source) > 0
        else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxSide,
        ]
        guard let cgImage = CGImageSourceCreateThumbnailAtIndex(
            source, 0, options as CFDictionary)
        else { return nil }
        let width = cgImage.width
        let height = cgImage.height
        guard width > 0, height > 0,
              let context = CGContext(
                data: nil, width: width, height: height,
                bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.noneSkipLast
                    .rawValue)
        else { return nil }
        context.setFillColor(
            CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0,
                            width: width, height: height))
        context.draw(cgImage, in: CGRect(
            x: 0, y: 0, width: width, height: height))
        guard let flattened = context.makeImage() else {
            return nil
        }
        let rep = NSBitmapImageRep(cgImage: flattened)
        return rep.representation(
            using: .jpeg,
            properties: [.compressionFactor: quality])
    }

    private static func makePDFAttachment(
        url: URL, name: String, byteCount: Int) throws
        -> MacAIAttachment {
        guard let document = PDFDocument(url: url) else {
            throw MacAIAttachmentError(
                "\(name) tidak bisa dibuka sebagai PDF.")
        }
        guard !document.isLocked else {
            throw MacAIAttachmentError(
                "\(name) adalah PDF terkunci/terenkripsi; "
                    + "buka kuncinya dulu sebelum dilampirkan.")
        }
        let cap = MacAIAttachmentLimits.maxInlineCharsPerFile
        var text = ""
        var truncated = false
        for index in 0..<document.pageCount {
            guard let pageText = document.page(at: index)?.string
            else { continue }
            let remaining = cap - text.count
            if remaining <= 0 {
                truncated = true
                break
            }
            if pageText.count > remaining {
                text += String(pageText.prefix(remaining))
                truncated = true
                break
            }
            text += pageText
            if !pageText.hasSuffix("\n") { text += "\n" }
        }
        let trimmed = text.trimmingCharacters(
            in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw MacAIAttachmentError(
                "\(name) tidak punya teks yang bisa diekstrak "
                    + "(kemungkinan PDF hasil scan/gambar); "
                    + "OCR tidak tersedia, jadi PDF ini tidak "
                    + "dilampirkan.")
        }
        return MacAIAttachment(
            name: name, kind: .pdf, mime: "application/pdf",
            byteCount: byteCount,
            inlineText: trimmed,
            truncated: truncated,
            note: "\(document.pageCount) halaman, teks "
                + "diekstrak di Mac ini")
    }

    private static func makeTextAttachment(
        url: URL, name: String, byteCount: Int,
        type: UTType?) throws -> MacAIAttachment {
        // Hanya awalan file yang dibaca: isi inline memang
        // dibatasi karakter, file 100 MB tidak perlu dimuat
        // utuh ke memori.
        let readLimit = 1024 * 1024
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        let data = try handle.read(upToCount: readLimit)
            ?? Data()
        guard !data.isEmpty else {
            throw MacAIAttachmentError("\(name) kosong.")
        }
        guard let decoded = decodeText(data) else {
            throw MacAIAttachmentError(
                "\(name) bukan teks yang bisa dibaca "
                    + "(biner atau encoding tidak dikenal); "
                    + "format biner tidak didukung sebagai "
                    + "lampiran di Mac. Lampirkan gambar, "
                    + "teks/kode, atau PDF.")
        }
        let cap = MacAIAttachmentLimits.maxInlineCharsPerFile
        let truncated = byteCount > data.count
            || decoded.count > cap
        var note: String?
        let lower = name.lowercased()
        if lower == ".env" || lower.hasSuffix(".pem")
            || lower.hasSuffix(".key")
            || lower.hasPrefix("id_rsa")
            || lower.hasPrefix("id_ed25519") {
            note = "Kemungkinan berisi rahasia/kunci; isinya "
                + "akan terkirim ke provider model"
        }
        return MacAIAttachment(
            name: name, kind: .text,
            mime: type?.preferredMIMEType ?? "text/plain",
            byteCount: byteCount,
            inlineText: String(decoded.prefix(cap)),
            truncated: truncated,
            note: note)
    }

    // UTF-8 (BOM opsional) atau UTF-16 ber-BOM. Byte NUL
    // di awal tanpa BOM UTF-16 = biner, ditolak. Ekor
    // UTF-8 yang terpotong batas baca dibuang secukupnya.
    private static func decodeText(_ data: Data) -> String? {
        if data.starts(with: [0xFF, 0xFE])
            || data.starts(with: [0xFE, 0xFF]) {
            // Ekor terpotong batas baca bisa ganjil byte.
            let even = data.count % 2 == 0
                ? data : data.dropLast()
            return String(data: even, encoding: .utf16)
        }
        var bytes = data
        if bytes.starts(with: [0xEF, 0xBB, 0xBF]) {
            bytes = bytes.dropFirst(3)
        }
        if bytes.prefix(8192).contains(0) { return nil }
        var candidate = bytes
        for _ in 0...3 {
            if let text = String(data: candidate,
                                 encoding: .utf8) {
                return plausibleText(text) ? text : nil
            }
            guard !candidate.isEmpty else { return nil }
            candidate = candidate.dropLast()
        }
        return nil
    }

    private static func plausibleText(_ text: String) -> Bool {
        let sample = text.prefix(8192)
        guard !sample.isEmpty else { return false }
        let controls = sample.unicodeScalars.filter {
            $0.value < 0x20
                && $0 != "\n" && $0 != "\r" && $0 != "\t"
        }.count
        return Double(controls) / Double(sample.count) < 0.02
    }

    private static func sizeText(_ bytes: Int) -> String {
        ByteCountFormatter.string(
            fromByteCount: Int64(bytes), countStyle: .file)
    }
}

struct MacAIAttachmentError: Error {
    var message: String
    init(_ message: String) { self.message = message }
}

// MARK: - Payload pesan

enum MacAIAttachmentPayload {
    // Teks yang dilihat user di bubble (isi inline tidak
    // didump ke transkrip; chip lampiran yang menampilkannya).
    static func displayText(_ rawText: String,
                            attachments: [MacAIAttachment])
        -> String {
        let text = rawText.trimmingCharacters(
            in: .whitespacesAndNewlines)
        if !text.isEmpty { return text }
        // Sama seperti iOS saat kirim hanya lampiran.
        return attachments.isEmpty ? "" : "Lihat lampiran ini."
    }

    // Content history model: string polos bila tanpa
    // gambar, array part text + image_url bila ada gambar
    // (persis bentuk iOS; Claude diterjemahkan di
    // AIProviders, provider lain OpenAI-compatible).
    static func historyContent(
        _ rawText: String,
        attachments: [MacAIAttachment]) -> Any {
        let text = fullText(rawText, attachments: attachments)
        let images = attachments.compactMap { $0.imageDataURL }
        guard !images.isEmpty else { return text }
        var parts: [[String: Any]] = [
            ["type": "text", "text": text],
        ]
        for url in images {
            parts.append([
                "type": "image_url",
                "image_url": ["url": url],
            ])
        }
        return parts
    }

    static func metas(_ attachments: [MacAIAttachment])
        -> [MacAIAttachmentMeta] {
        attachments.map {
            MacAIAttachmentMeta(
                name: $0.name, kind: $0.kind, mime: $0.mime,
                byteCount: $0.byteCount,
                imageDataURL: $0.imageDataURL,
                truncated: $0.truncated, note: $0.note,
                thumbnailData: $0.thumbnailData)
        }
    }

    private static func fullText(
        _ rawText: String,
        attachments: [MacAIAttachment]) -> String {
        var text = displayText(rawText, attachments: attachments)
        for attachment in attachments {
            switch attachment.kind {
            case .image:
                text += "\n\n[Lampiran gambar: \(attachment.name)"
                    + " (\(attachment.sizeText)), dikirim "
                    + "sebagai gambar pada pesan ini.]"
            case .text, .pdf:
                text += "\n\n" + inlineBlock(attachment)
            }
        }
        return text
    }

    private static func inlineBlock(_ attachment: MacAIAttachment)
        -> String {
        let content = attachment.inlineText ?? ""
        let fence = fence(for: content)
        let safeName = attachment.name
            .replacingOccurrences(of: "\"", with: "'")
            .replacingOccurrences(of: "\n", with: " ")
        var block = "<lampiran nama=\"\(safeName)\" "
            + "jenis=\"\(attachment.kind.label)\" "
            + "ukuran=\"\(attachment.sizeText)\">\n"
            + fence + languageTag(attachment.name) + "\n"
            + content
            + (content.hasSuffix("\n") ? "" : "\n")
            + fence + "\n</lampiran>"
        if attachment.truncated {
            block += "\n[Catatan: isi \(attachment.name) "
                + "dipotong pada "
                + "\(MacAIAttachmentLimits.maxInlineCharsPerFile) "
                + "karakter pertama; sisanya TIDAK terkirim "
                + "dan tidak ada di server/agent target.]"
        }
        return block
    }

    // Pagar kode lebih panjang dari deretan backtick
    // terpanjang di isi, supaya isi tidak menutup pagarnya.
    private static func fence(for content: String) -> String {
        var longest = 0
        var run = 0
        for character in content {
            if character == "`" {
                run += 1
                longest = max(longest, run)
            } else {
                run = 0
            }
        }
        return String(repeating: "`", count: max(3, longest + 1))
    }

    private static func languageTag(_ name: String) -> String {
        let ext = (name as NSString).pathExtension.lowercased()
        let known: Set<String> = [
            "swift", "kt", "kts", "java", "py", "js", "ts",
            "tsx", "jsx", "json", "yaml", "yml", "toml",
            "xml", "html", "css", "sh", "zsh", "bash", "c",
            "h", "cpp", "hpp", "rs", "go", "php", "rb",
            "sql", "csv", "md", "txt", "log", "ini", "cfg",
        ]
        return known.contains(ext) ? ext : ""
    }
}

// MARK: - UI composer + transkrip

// Chip lampiran di composer: thumbnail/ikon, nama,
// ukuran, keterangan jujur, tombol hapus.
struct MacAIAttachmentChipsView: View {
    var attachments: [MacAIAttachment]
    var onRemove: (MacAIAttachment) -> Void

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(attachments) { attachment in
                    chip(attachment)
                }
            }
            .padding(.vertical, 2)
        }
    }

    private func chip(_ attachment: MacAIAttachment)
        -> some View {
        HStack(spacing: 8) {
            thumbnail(attachment.thumbnailData,
                      kind: attachment.kind, side: 36)
            VStack(alignment: .leading, spacing: 1) {
                Text(attachment.name)
                    .font(.caption.weight(.semibold))
                    .lineLimit(1)
                    .truncationMode(.middle)
                Text(detailText(
                    size: attachment.sizeText,
                    truncated: attachment.truncated,
                    note: attachment.note))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
            Button {
                onRemove(attachment)
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .help("Hapus lampiran \(attachment.name)")
            .accessibilityLabel(
                "Hapus lampiran \(attachment.name)")
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .frame(maxWidth: 300, alignment: .leading)
        .background(
            Color.secondary.opacity(0.10),
            in: RoundedRectangle(cornerRadius: 10))
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .stroke(Color.secondary.opacity(0.25),
                        lineWidth: 1))
    }
}

// Lampiran pada bubble user di transkrip (persisten):
// gambar ditampilkan, teks/PDF jadi chip keterangan.
struct MacAIAttachmentTranscriptView: View {
    private struct Entry: Identifiable {
        var id: String
        var meta: MacAIAttachmentMeta
        var image: NSImage?
    }
    private var entries: [Entry]

    init(metas: [MacAIAttachmentMeta]) {
        entries = metas.enumerated().map { index, meta in
            Entry(
                id: "\(index)-\(meta.name)",
                meta: meta,
                image: meta.thumbnailData.flatMap {
                    NSImage(data: $0)
                } ?? meta.imageDataURL.flatMap {
                    Self.image(fromDataURL: $0)
                })
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(entries) { entry in
                if let image = entry.image {
                    VStack(alignment: .leading, spacing: 3) {
                        Image(nsImage: image)
                            .resizable()
                            .scaledToFit()
                            .frame(maxWidth: 280,
                                   maxHeight: 210)
                            .clipShape(RoundedRectangle(
                                cornerRadius: 8))
                        caption(entry.meta)
                    }
                } else {
                    HStack(spacing: 8) {
                        thumbnail(entry.meta.thumbnailData,
                                  kind: entry.meta.kind,
                                  side: 30)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(entry.meta.name)
                                .font(.caption
                                    .weight(.semibold))
                                .lineLimit(1)
                                .truncationMode(.middle)
                            caption(entry.meta)
                        }
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 6)
                    .background(
                        Color.secondary.opacity(0.10),
                        in: RoundedRectangle(cornerRadius: 8))
                }
            }
        }
    }

    private func caption(_ meta: MacAIAttachmentMeta)
        -> some View {
        Text(detailText(size: meta.sizeText,
                        truncated: meta.truncated,
                        note: meta.note))
            .font(.caption2)
            .foregroundStyle(.secondary)
            .lineLimit(2)
    }

    private static func image(fromDataURL url: String)
        -> NSImage? {
        guard let comma = url.firstIndex(of: ","),
              let data = Data(base64Encoded: String(
                url[url.index(after: comma)...]))
        else { return nil }
        return NSImage(data: data)
    }
}

private func detailText(size: String, truncated: Bool,
                        note: String?) -> String {
    var parts = [size]
    if truncated { parts.append("isi dipotong") }
    if let note, !note.isEmpty { parts.append(note) }
    return parts.joined(separator: " · ")
}

@ViewBuilder
private func thumbnail(_ data: Data?,
                       kind: MacAIAttachmentKind,
                       side: CGFloat) -> some View {
    if let data, let image = NSImage(data: data) {
        Image(nsImage: image)
            .resizable()
            .scaledToFill()
            .frame(width: side, height: side)
            .clipShape(RoundedRectangle(cornerRadius: 6))
    } else {
        Image(systemName: kind.systemImage)
            .font(.system(size: side * 0.55))
            .foregroundStyle(.secondary)
            .frame(width: side, height: side)
    }
}

// MARK: - Picker + drag-drop

enum MacAIAttachmentPicker {
    // NSOpenPanel multi-select; semua file boleh dipilih,
    // validasi jenis di loader yang menolak jujur (file
    // kode berekstensi asing tidak ikut tersaring panel).
    @MainActor
    static func pick() -> [URL] {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = true
        panel.message = "Pilih gambar, file teks/kode, "
            + "atau PDF untuk dilampirkan (maks 100 MB "
            + "per file). Lampiran tetap di Mac ini."
        panel.prompt = "Lampirkan"
        guard panel.runModal() == .OK else { return [] }
        return panel.urls
    }
}

struct MacAIAttachmentDropModifier: ViewModifier {
    @Binding var isTargeted: Bool
    // File dari Finder (URL) dan gambar tanpa file
    // (data + nama sintetis) diteruskan terpisah.
    var onDrop: ([URL], [(Data, String)]) -> Void

    func body(content: Content) -> some View {
        content.onDrop(
            of: [.fileURL, .image],
            isTargeted: $isTargeted
        ) { providers in
            Task {
                let dropped = await Self.collect(providers)
                await MainActor.run {
                    onDrop(dropped.urls, dropped.images)
                }
            }
            return true
        }
    }

    private static func collect(_ providers: [NSItemProvider])
        async -> (urls: [URL], images: [(Data, String)]) {
        var urls: [URL] = []
        var images: [(Data, String)] = []
        for provider in providers {
            if provider.hasItemConformingToTypeIdentifier(
                UTType.fileURL.identifier),
               let url = await fileURL(from: provider) {
                urls.append(url)
                continue
            }
            if let image = await imageData(from: provider) {
                images.append(image)
            }
        }
        return (urls, images)
    }

    private static func fileURL(from provider: NSItemProvider)
        async -> URL? {
        await withCheckedContinuation { continuation in
            provider.loadItem(
                forTypeIdentifier: UTType.fileURL.identifier,
                options: nil
            ) { item, _ in
                switch item {
                case let url as URL:
                    continuation.resume(returning: url)
                case let data as Data:
                    continuation.resume(returning: URL(
                        dataRepresentation: data,
                        relativeTo: nil))
                case let string as String:
                    continuation.resume(
                        returning: URL(string: string))
                default:
                    continuation.resume(returning: nil)
                }
            }
        }
    }

    private static func imageData(from provider: NSItemProvider)
        async -> (Data, String)? {
        let candidates: [(UTType, String)] = [
            (.png, "png"), (.jpeg, "jpg"), (.tiff, "tiff"),
            (.gif, "gif"), (.heic, "heic"),
        ]
        for (type, ext) in candidates
        where provider.hasItemConformingToTypeIdentifier(
            type.identifier) {
            let data: Data? = await withCheckedContinuation {
                continuation in
                provider.loadDataRepresentation(
                    forTypeIdentifier: type.identifier
                ) { data, _ in
                    continuation.resume(returning: data)
                }
            }
            if let data, !data.isEmpty {
                let stamp = Int(Date().timeIntervalSince1970)
                return (data, "gambar-drop-\(stamp).\(ext)")
            }
        }
        return nil
    }
}

extension View {
    func macAIAttachmentDrop(
        isTargeted: Binding<Bool>,
        onDrop: @escaping ([URL], [(Data, String)]) -> Void)
        -> some View {
        modifier(MacAIAttachmentDropModifier(
            isTargeted: isTargeted, onDrop: onDrop))
    }
}
