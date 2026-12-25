import SwiftUI
import UIKit

// MARK: - Rendering markdown jawaban AI
//
// Tabel markdown jadi tabel beneran (header jelas, scroll
// horizontal), blok kode ``` jadi kotak sendiri berlabel bahasa
// + tombol Copy, inline **bold** *italic* `code` link, heading,
// list, blockquote, hr, dan gambar ![alt](url) inline yang bisa
// diketuk untuk zoom lalu disimpan/dibagikan. Fence/tabel yang
// belum tertutup (streaming) tetap dirender apa adanya supaya
// tampilan tidak loncat parah.

enum AIMDBlock: Identifiable {
    case paragraph(String)
    case heading(Int, String)
    case code(String, String)          // bahasa, isi
    case table([String], [String], [[String]])  // header, align, rows
    case listItem(String, Bool, Bool)  // teks, ordered, checked(-1 tak ada)
    case quote(String)
    case rule
    case image(String, String)         // alt, url

    var id: String {
        switch self {
        case .paragraph(let t): return "p:" + t
        case .heading(let l, let t): return "h\(l):" + t
        case .code(let l, let t): return "c\(l):" + String(t.prefix(80))
        case .table(let h, _, let r):
            return "t:" + h.joined(separator: "|") + ":\(r.count)"
        case .listItem(let t, let o, _): return "l\(o):" + t
        case .quote(let t): return "q:" + t
        case .rule: return "rule"
        case .image(let a, let u): return "i:" + a + u
        }
    }
}

func aiMDParse(_ text: String) -> [AIMDBlock] {
    let lines = text.components(separatedBy: "\n")
    var blocks: [AIMDBlock] = []
    var paragraph: [String] = []
    func flush() {
        let joined = paragraph.joined(separator: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        paragraph = []
        if !joined.isEmpty { blocks.append(.paragraph(joined)) }
    }
    func cells(_ line: String) -> [String] {
        var s = line.trimmingCharacters(in: .whitespaces)
        if s.hasPrefix("|") { s.removeFirst() }
        if s.hasSuffix("|") { s.removeLast() }
        return s.components(separatedBy: "|")
            .map { $0.trimmingCharacters(in: .whitespaces) }
    }
    func isSeparator(_ line: String) -> Bool {
        let s = line.trimmingCharacters(in: .whitespaces)
        guard s.contains("-"), s.contains("|") || s.hasPrefix("-")
        else { return false }
        return s.allSatisfy { "|-: ".contains($0) }
    }
    var i = 0
    while i < lines.count {
        let line = lines[i]
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        // Blok kode ``` (belum tertutup saat streaming: ambil sisanya)
        if trimmed.hasPrefix("```") {
            flush()
            let lang = String(trimmed.dropFirst(3))
                .trimmingCharacters(in: .whitespaces)
            var body: [String] = []
            i += 1
            while i < lines.count
                    && !lines[i].trimmingCharacters(in: .whitespaces)
                        .hasPrefix("```") {
                body.append(lines[i])
                i += 1
            }
            i += 1  // lewati fence penutup bila ada
            blocks.append(.code(lang, body.joined(separator: "\n")))
            continue
        }
        // Tabel: baris header ber-| diikuti baris pemisah ---
        if trimmed.contains("|"), i + 1 < lines.count,
           isSeparator(lines[i + 1]) {
            flush()
            let header = cells(line)
            let aligns = cells(lines[i + 1]).map { c -> String in
                if c.hasPrefix(":") && c.hasSuffix(":") { return "c" }
                if c.hasSuffix(":") { return "r" }
                return "l"
            }
            var rows: [[String]] = []
            i += 2
            while i < lines.count {
                let row = lines[i].trimmingCharacters(in: .whitespaces)
                if row.isEmpty || !row.contains("|") { break }
                var cs = cells(lines[i])
                while cs.count < header.count { cs.append("") }
                rows.append(Array(cs.prefix(header.count)))
                i += 1
            }
            blocks.append(.table(header, aligns, rows))
            continue
        }
        if trimmed.isEmpty {
            flush()
            i += 1
            continue
        }
        if trimmed == "---" || trimmed == "***" || trimmed == "___" {
            flush()
            blocks.append(.rule)
            i += 1
            continue
        }
        if let m = trimmed.range(of: #"^#{1,6}\s+"#,
                                 options: .regularExpression) {
            flush()
            let level = trimmed[..<m.upperBound]
                .filter { $0 == "#" }.count
            blocks.append(.heading(level, String(trimmed[m.upperBound...])))
            i += 1
            continue
        }
        if trimmed.hasPrefix(">") {
            flush()
            var quote: [String] = []
            while i < lines.count {
                let t = lines[i].trimmingCharacters(in: .whitespaces)
                guard t.hasPrefix(">") else { break }
                quote.append(String(t.dropFirst())
                    .trimmingCharacters(in: .whitespaces))
                i += 1
            }
            blocks.append(.quote(quote.joined(separator: "\n")))
            continue
        }
        // Gambar berdiri sendiri satu baris
        if let img = aiMDImageOnly(trimmed) {
            flush()
            blocks.append(.image(img.0, img.1))
            i += 1
            continue
        }
        // List bullet / nomor / checkbox
        if let item = aiMDListItem(trimmed) {
            flush()
            blocks.append(item)
            i += 1
            continue
        }
        paragraph.append(line)
        i += 1
    }
    flush()
    return blocks
}

func aiMDImageOnly(_ line: String) -> (String, String)? {
    guard line.hasPrefix("!["), line.hasSuffix(")"),
          let mid = line.range(of: "](") else { return nil }
    let altStart = line.index(line.startIndex, offsetBy: 2)
    let alt = String(line[altStart..<mid.lowerBound])
    let url = String(line[mid.upperBound..<line.index(before: line.endIndex)])
        .trimmingCharacters(in: .whitespaces)
    guard !url.isEmpty, !url.contains(" ") else { return nil }
    return (alt, url)
}

func aiMDListItem(_ line: String) -> AIMDBlock? {
    for prefix in ["- ", "* ", "+ "] where line.hasPrefix(prefix) {
        var rest = String(line.dropFirst(2))
        var checked: Bool? = nil
        if rest.hasPrefix("[ ] ") {
            checked = false
            rest = String(rest.dropFirst(4))
        } else if rest.lowercased().hasPrefix("[x] ") {
            checked = true
            rest = String(rest.dropFirst(4))
        }
        return .listItem(rest, false, checked ?? false)
            .withCheckbox(checked != nil)
    }
    if let m = line.range(of: #"^\d{1,3}[.)]\s+"#,
                          options: .regularExpression) {
        return .listItem(String(line[m.upperBound...]), true, false)
    }
    return nil
}

extension AIMDBlock {
    // Checkbox ditandai lewat teks awalan khusus supaya enum tetap
    // sederhana; dirender sebagai kotak centang.
    func withCheckbox(_ has: Bool) -> AIMDBlock {
        guard has, case .listItem(let t, let o, let c) = self
        else { return self }
        return .listItem((c ? "\u{2611} " : "\u{2610} ") + t, o, c)
    }
}

// Inline markdown (bold/italic/code/link/strikethrough) lewat
// parser bawaan Foundation; gagal parse = teks polos.
func aiMDInline(_ text: String) -> AttributedString {
    let options = AttributedString.MarkdownParsingOptions(
        interpretedSyntax: .inlineOnlyPreservingWhitespace)
    if let parsed = try? AttributedString(markdown: text,
                                          options: options) {
        return parsed
    }
    return AttributedString(text)
}

struct AIMarkdownView: View {
    let blocks: [AIMDBlock]
    init(text: String) { blocks = aiMDParse(text) }
    init(blocks: [AIMDBlock]) { self.blocks = blocks }
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(blocks) { block in
                blockView(block)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private func blockView(_ block: AIMDBlock) -> some View {
        switch block {
        case .paragraph(let t):
            AIParagraphView(text: t)
        case .heading(let level, let t):
            Text(aiMDInline(t))
                .font(level <= 1 ? .title3.bold()
                      : level == 2 ? .headline : .subheadline.bold())
                .padding(.top, level <= 2 ? 6 : 2)
        case .code(let lang, let body):
            AICodeBlockView(language: lang, code: body)
        case .table(let header, let aligns, let rows):
            AITableView(header: header, aligns: aligns, rows: rows)
        case .listItem(let t, let ordered, _):
            HStack(alignment: .top, spacing: 7) {
                Text(ordered ? "•" : "–")
                    .foregroundStyle(.secondary)
                AIParagraphView(text: t)
            }
            .padding(.leading, 6)
        case .quote(let t):
            HStack(alignment: .top, spacing: 9) {
                RoundedRectangle(cornerRadius: 2)
                    .fill(Color.primary.opacity(0.35))
                    .frame(width: 3)
                MJRPlainIcon(systemName: "text.quote",
                             accent: MJRAccent.purple, size: 14)
                AIParagraphView(text: t)
                    .foregroundStyle(Color.primary.opacity(0.72))
                    .italic()
            }
        case .rule:
            Divider().padding(.vertical, 2)
        case .image(let alt, let url):
            AIChatImageView(urlString: url, alt: alt)
        }
    }
}


// Pesan panjang (>12 baris atau >900 karakter) tampil terpotong
// per blok markdown utuh (kode/tabel tidak dibelah di tengah)
// dengan fade bawah + "Lihat selengkapnya"; tap expand penuh,
// "Sembunyikan" melipat lagi. Pesan yang baru selesai
// (initiallyExpanded) tampil penuh sekali, tetap bisa dilipat.
struct AICollapsibleMarkdownView: View {
    @Environment(\.colorScheme) var colorScheme
    let text: String
    @State var expanded: Bool
    init(text: String, initiallyExpanded: Bool = false) {
        self.text = text
        _expanded = State(initialValue: initiallyExpanded)
    }
    private var isLong: Bool {
        text.count > 900
            || text.components(separatedBy: "\n").count > 12
    }
    private func blockChars(_ b: AIMDBlock) -> Int {
        switch b {
        case .paragraph(let t), .quote(let t): return t.count
        case .heading(_, let t): return t.count + 8
        case .code(_, let t): return t.count + 40
        case .table(let h, _, let r):
            return h.joined().count
                + r.flatMap { $0 }.joined().count + r.count * 24
        case .listItem(let t, _, _): return t.count + 12
        case .rule: return 8
        case .image: return 240
        }
    }
    // Blok awal utuh sampai anggaran ~650 karakter; paragraf/quote/
    // list tunggal yang sangat panjang dipotong di batas kata,
    // kode/tabel tunggal dibiarkan utuh tapi dibatasi tinggi tampil.
    private var preview: (blocks: [AIMDBlock], clipTall: Bool) {
        var out: [AIMDBlock] = []
        var used = 0
        for b in aiMDParse(text) {
            let c = blockChars(b)
            if !out.isEmpty && used + c > 650 { break }
            out.append(b)
            used += c
            if used >= 650 { break }
        }
        if out.count == 1 {
            switch out[0] {
            case .paragraph(let t) where t.count > 700:
                out[0] = .paragraph(aiTruncateWords(t, 700))
            case .quote(let t) where t.count > 700:
                out[0] = .quote(aiTruncateWords(t, 700))
            case .listItem(let t, let o, let c) where t.count > 700:
                out[0] = .listItem(aiTruncateWords(t, 700), o, c)
            case .code, .table:
                return (out, used > 900)
            default:
                break
            }
        }
        return (out, false)
    }
    var body: some View {
        if !isLong {
            AIMarkdownView(text: text)
        } else {
            VStack(alignment: .leading, spacing: 6) {
                if expanded {
                    AIMarkdownView(text: text)
                } else {
                    let pv = preview
                    AIMarkdownView(blocks: pv.blocks)
                        .frame(maxHeight: pv.clipTall ? 240 : nil,
                               alignment: .top)
                        .clipped()
                        .overlay(alignment: .bottom) {
                            LinearGradient(
                                colors: [.clear,
                                         colorScheme == .dark
                                            ? Color.black.opacity(0.55)
                                            : Color.white.opacity(0.85)],
                                startPoint: .top, endPoint: .bottom)
                            .frame(height: 44)
                            .allowsHitTesting(false)
                        }
                }
                Button {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        expanded.toggle()
                    }
                } label: {
                    HStack(spacing: 4) {
                        Text(expanded ? "Sembunyikan"
                             : "Lihat selengkapnya")
                        Image(systemName: expanded
                              ? "chevron.up" : "chevron.down")
                            .font(.caption2.bold())
                    }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Color.primary)
                }
                .buttonStyle(.plain)
            }
        }
    }
}

func aiTruncateWords(_ t: String, _ limit: Int) -> String {
    if t.count <= limit { return t }
    let cut = String(t.prefix(limit))
    if let sp = cut.lastIndex(of: " "),
       cut.distance(from: cut.startIndex, to: sp) > limit / 2 {
        return String(cut[..<sp]) + "…"
    }
    return cut + "…"
}

// Paragraf yang mungkin memuat gambar inline ![alt](url) di tengah
// teks: dipecah jadi segmen teks dan gambar.
struct AIParagraphView: View {
    let text: String
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(Array(segments.enumerated()), id: \.offset) { seg in
                switch seg.element {
                case .text(let t):
                    Text(aiMDInline(t))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                case .image(let alt, let url):
                    AIChatImageView(urlString: url, alt: alt)
                }
            }
        }
    }

    private enum Segment {
        case text(String)
        case image(String, String)
    }
    private var segments: [Segment] {
        var out: [Segment] = []
        var rest = Substring(text)
        while let start = rest.range(of: "!["),
              let mid = rest.range(
                of: "](", range: start.upperBound..<rest.endIndex),
              let end = rest.range(
                of: ")", range: mid.upperBound..<rest.endIndex) {
            let url = String(rest[mid.upperBound..<end.lowerBound])
                .trimmingCharacters(in: .whitespaces)
            if url.isEmpty || url.contains(" ") { break }
            let before = String(rest[..<start.lowerBound])
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if !before.isEmpty { out.append(.text(before)) }
            out.append(.image(String(rest[start.upperBound..<mid.lowerBound]),
                              url))
            rest = rest[end.upperBound...]
        }
        let tail = String(rest)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if !tail.isEmpty { out.append(.text(tail)) }
        return out.isEmpty ? [.text(text)] : out
    }
}

struct AICodeBlockView: View {
    let language: String
    let code: String
    @State var copied = false
    @State var saveExportURL: URL? = nil

    // Nama usulan dari bahasa blok kode.
    private var suggestedName: String {
        let ext: [String: String] = [
            "python": "py", "py": "py", "bash": "sh",
            "sh": "sh", "shell": "sh", "zsh": "sh",
            "javascript": "js", "js": "js",
            "typescript": "ts", "ts": "ts", "json": "json",
            "markdown": "md", "md": "md", "swift": "swift",
            "kotlin": "kt", "java": "java", "html": "html",
            "css": "css", "yaml": "yaml", "yml": "yml",
            "toml": "toml", "sql": "sql", "php": "php",
            "go": "go", "rust": "rs", "c": "c", "cpp": "cpp",
        ]
        let key = language.lowercased()
            .trimmingCharacters(in: .whitespaces)
        return "kode." + (ext[key] ?? "txt")
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                ZStack(alignment: .bottomTrailing) {
                    Image(systemName: "chevron.left.forwardslash.chevron.right")
                        .font(.system(size: 12, weight: .light))
                        .foregroundStyle(Color.white)
                    Circle().fill(MJRAccent.indigo)
                        .frame(width: 5, height: 5)
                        .offset(x: 2, y: 2)
                }
                .accessibilityHidden(true)
                Text(language.isEmpty ? "kode" : language)
                    .font(.caption.bold().monospaced())
                    .foregroundStyle(Color.white.opacity(0.75))
                Spacer()
                Button {
                    saveExportURL = aiTempExportURL(
                        name: suggestedName, content: code)
                } label: {
                    Label("Simpan", systemImage: "folder.badge.plus")
                        .font(.caption.bold())
                        .foregroundStyle(Color.white)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(Capsule()
                            .fill(Color.white.opacity(0.18)))
                }
                .accessibilityLabel("Simpan kode ke Files")
                Button {
                    UIPasteboard.general.string = code
                    copied = true
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) {
                        copied = false
                    }
                } label: {
                    Label(copied ? "Disalin" : "Copy",
                          systemImage: copied ? "checkmark" : "doc.on.doc")
                        .font(.caption.bold())
                        .foregroundStyle(Color.white)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(Capsule()
                            .fill(Color.white.opacity(0.18)))
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(Color.black.opacity(0.35))
            ScrollView(.horizontal, showsIndicators: false) {
                Text(code)
                    .font(.footnote.monospaced())
                    .foregroundStyle(Color(red: 0.86, green: 0.93,
                                           blue: 0.86))
                    .textSelection(.enabled)
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .background(RoundedRectangle(cornerRadius: 14)
            .fill(Color(red: 0.07, green: 0.10, blue: 0.16)))
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .frame(maxWidth: .infinity, alignment: .leading)
        .sheet(item: $saveExportURL) { url in
            AIExportPicker(url: url)
        }
    }
}

struct AITableView: View {
    @Environment(\.colorScheme) var colorScheme
    let header: [String]
    let aligns: [String]
    let rows: [[String]]

    private var widths: [CGFloat] {
        header.indices.map { col in
            let longest = ([header[col]]
                + rows.map { col < $0.count ? $0[col] : "" })
                .map { $0.count }.max() ?? 6
            return min(max(CGFloat(longest) * 7.2 + 20, 84), 230)
        }
    }
    private func alignment(_ col: Int) -> Alignment {
        guard col < aligns.count else { return .leading }
        switch aligns[col] {
        case "c": return .center
        case "r": return .trailing
        default: return .leading
        }
    }
    private func textAlignment(_ col: Int) -> TextAlignment {
        guard col < aligns.count else { return .leading }
        switch aligns[col] {
        case "c": return .center
        case "r": return .trailing
        default: return .leading
        }
    }

    var body: some View {
        ScrollView(.horizontal, showsIndicators: true) {
            VStack(spacing: 0) {
                rowView(header, isHeader: true, zebra: false)
                ForEach(Array(rows.enumerated()), id: \.offset) { entry in
                    rowView(entry.element, isHeader: false,
                            zebra: entry.offset % 2 == 1)
                }
            }
            .overlay(RoundedRectangle(cornerRadius: 12)
                .stroke(Color.primary.opacity(0.18), lineWidth: 1))
            .clipShape(RoundedRectangle(cornerRadius: 12))
        }
    }

    private func rowView(_ cells: [String], isHeader: Bool,
                         zebra: Bool) -> some View {
        HStack(spacing: 0) {
            ForEach(Array(header.indices), id: \.self) { col in
                Text(aiMDInline(col < cells.count ? cells[col] : ""))
                    .font(.footnote)
                    .fontWeight(isHeader ? .bold : .regular)
                    .multilineTextAlignment(textAlignment(col))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .frame(width: widths[col], alignment: alignment(col))
                    .background(isHeader
                        ? (colorScheme == .dark
                            ? Color(red: 0.13, green: 0.24, blue: 0.40)
                            : Color(red: 0.86, green: 0.91, blue: 1.0))
                        : zebra
                            ? Color(.secondarySystemBackground)
                            : Color(.systemBackground))
                    .overlay(Rectangle()
                        .stroke(Color.primary.opacity(0.10), lineWidth: 0.5))
            }
        }
    }
}

// Gambar dari AI / lampiran: URL http(s) atau data URL base64.
// Ketuk = zoom layar penuh + Simpan ke Foto / Bagikan. Gagal muat
// = placeholder berisi alt + link aslinya.
struct AIChatImageView: View {
    let urlString: String
    let alt: String
    @State var zoom = false

    private var dataImage: UIImage? {
        guard urlString.hasPrefix("data:"),
              let comma = urlString.firstIndex(of: ","),
              let data = Data(base64Encoded:
                String(urlString[urlString.index(after: comma)...]))
        else { return nil }
        return UIImage(data: data)
    }

    var body: some View {
        Group {
            if let image = dataImage {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
            } else if let url = URL(string: urlString),
                      url.scheme == "http" || url.scheme == "https" {
                AsyncImage(url: url) { phase in
                    switch phase {
                    case .success(let image):
                        image.resizable().scaledToFit()
                    case .failure:
                        placeholder
                    default:
                        ZStack {
                            RoundedRectangle(cornerRadius: 14)
                                .fill(Color.primary.opacity(0.07))
                            ProgressView()
                        }
                        .frame(height: 160)
                    }
                }
            } else {
                placeholder
            }
        }
        .frame(maxWidth: 320, alignment: .leading)
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .onTapGesture { zoom = true }
        .sheet(isPresented: $zoom) {
            AIImageZoomView(urlString: urlString, alt: alt)
        }
    }

    private var placeholder: some View {
        VStack(alignment: .leading, spacing: 5) {
            Label("Gambar gagal dimuat", systemImage: "exclamationmark.triangle")
                .font(.subheadline.bold())
                .foregroundStyle(.secondary)
            if !alt.isEmpty {
                Text(alt).font(.footnote).foregroundStyle(.secondary)
            }
            if let url = URL(string: urlString),
               url.scheme == "http" || url.scheme == "https" {
                Link(urlString, destination: url)
                    .font(.footnote)
                    .lineLimit(2)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 14)
            .fill(Color.primary.opacity(0.06)))
    }
}

struct AIImageZoomView: View {
    let urlString: String
    let alt: String
    @Environment(\.dismiss) var dismiss
    @State var scale: CGFloat = 1
    @State var status: String = ""
    @State var loaded: UIImage?

    var body: some View {
        NavigationStack {
            ScrollView([.horizontal, .vertical], showsIndicators: false) {
                Group {
                    if let image = loaded {
                        Image(uiImage: image)
                            .resizable()
                            .scaledToFit()
                    } else if urlString.hasPrefix("data:"),
                              let comma = urlString.firstIndex(of: ","),
                              let data = Data(base64Encoded: String(
                                urlString[urlString.index(after: comma)...])),
                              let image = UIImage(data: data) {
                        Image(uiImage: image)
                            .resizable()
                            .scaledToFit()
                    } else if let url = URL(string: urlString) {
                        AsyncImage(url: url) { phase in
                            if let image = phase.image {
                                image.resizable().scaledToFit()
                            } else if phase.error != nil {
                                Text("Gambar gagal dimuat.\n\(alt)")
                                    .multilineTextAlignment(.center)
                                    .foregroundStyle(.secondary)
                                    .padding()
                            } else {
                                ProgressView().padding(40)
                            }
                        }
                    }
                }
                .scaleEffect(scale)
                .gesture(MagnificationGesture()
                    .onChanged { scale = min(max($0, 1), 5) })
                .padding()
            }
            .navigationTitle(alt.isEmpty ? "Gambar" : alt)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Tutup") { dismiss() }
                }
                ToolbarItemGroup(placement: .primaryAction) {
                    if let url = URL(string: urlString),
                       url.scheme == "http" || url.scheme == "https" {
                        ShareLink(item: url) {
                            Image(systemName: "square.and.arrow.up")
                        }
                    }
                    Button {
                        Task { await save() }
                    } label: {
                        Image(systemName: "square.and.arrow.down")
                    }
                }
            }
            .safeAreaInset(edge: .bottom) {
                if !status.isEmpty {
                    Text(status)
                        .font(.footnote)
                        .padding(10)
                        .background(Capsule().fill(.ultraThinMaterial))
                        .padding(.bottom, 8)
                }
            }
        }
    }

    private func save() async {
        let image: UIImage?
        if urlString.hasPrefix("data:"),
           let comma = urlString.firstIndex(of: ","),
           let data = Data(base64Encoded:
               String(urlString[urlString.index(after: comma)...])) {
            image = UIImage(data: data)
        } else if let url = URL(string: urlString),
                  let (data, _) = try? await URLSession.shared.data(from: url) {
            image = UIImage(data: data)
        } else {
            image = nil
        }
        guard let image else {
            status = "Gagal mengunduh gambar untuk disimpan."
            return
        }
        loaded = image
        UIImageWriteToSavedPhotosAlbum(image, nil, nil, nil)
        status = "Disimpan ke Foto."
    }
}
