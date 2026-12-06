import SwiftUI
import ImageIO

// Sticky notes: a short note or reminder left on a page, or on a whole site,
// the same ones the Mac keeps (SYNC.md, "Sticky notes"). Off until Settings ›
// Use Sticky Notes is turned on, as on the Mac.
//
// Two kinds. A page's note belongs to that page, matched the way the Mac's
// History matches a page: no #fragment, no name and password, a leading www.
// dropped. A site's note belongs to the whole registrable domain, so
// www.site.com, site.com and shop.site.com share one, and bbc.co.uk is a
// site where co.uk is not. A page can have both.
//
// Only web pages, never a private tab: nothing shows there and nothing can be
// made there, so no note records that you were somewhere.
//
// A deleted note stays a while as a delete mark, so the delete reaches every
// device; nothing here ever shows one.
//
// Not for usernames or passwords: Settings says so, and so does the sticky.

/// One note, on a page or on a site: the Mac's PageNote, field for field.
struct PageNote: Codable, Identifiable, Equatable {
    enum Scope: String, Codable { case page, site }

    var id = UUID()
    var scope: Scope
    /// Which page or site it is on: `StickyNotes.pageKey` or `siteKey`.
    var key: String
    /// The address it was left on, to open it again.
    var url: String?
    /// The page's title when it was written, or the site.
    var title: String
    /// The note as plain words.
    var text: String
    /// Its formatting, when it has any: RTF, bold, italic, links and lists,
    /// each picture a U+E000 standing in `images`' order. Nil: plain words.
    var rich: Data? = nil
    /// Its pictures, in order (NotePictures).
    var images: [UUID]? = nil
    var created: Date
    var edited: Date
    /// A delete mark: kept only so the delete syncs; never shown.
    var deleted: Bool? = nil

    var isDeleted: Bool { deleted == true }
    var pictures: [UUID] { images ?? [] }
}

@MainActor
final class StickyNotes: ObservableObject {
    static let shared = StickyNotes()

    /// Every note, delete marks included, newest edit first.
    @Published private(set) var all: [PageNote] = []

    /// The most a note holds, as on the Mac.
    nonisolated static let longest = 4_000
    /// A delete mark is kept this long, for sync to carry it.
    nonisolated static let tombstoneLasts: TimeInterval = 30 * 86_400

    let pictures = NotePictures()

    private static var file: URL { Store.file("notes.json") }

    private init() {
        let saved = (try? Data(contentsOf: StickyNotes.file)).flatMap { try? StickyNotes.decoder.decode([PageNote].self, from: $0) }
        all = StickyNotes.tidied(saved ?? [], now: Date())
        pictures.tidy(keeping: Set(all.flatMap(\.pictures)))
    }

    // MARK: which page, which site

    /// The page's key, as the Mac makes it: the address without a name and
    /// password, without its #fragment, scheme and host in lower case, an
    /// empty path a slash, and a leading www. dropped. Nil for anything not a
    /// web page.
    nonisolated static func pageKey(for url: URL) -> String? {
        guard isWeb(url), var parts = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return nil }
        parts.user = nil
        parts.password = nil
        if let host = parts.host?.lowercased(), host.hasPrefix("www."), host.split(separator: ".").count > 2 {
            parts.host = String(host.dropFirst(4))
        }
        parts.scheme = parts.scheme?.lowercased()
        parts.host = parts.host?.lowercased()
        parts.fragment = nil
        if parts.percentEncodedPath.isEmpty { parts.percentEncodedPath = "/" }
        return parts.string ?? url.absoluteString
    }

    /// The site's key: the registrable domain, so every subdomain shares it.
    /// An IP address is its own site.
    nonisolated static func siteKey(for url: URL) -> String? {
        guard isWeb(url), let raw = url.host(percentEncoded: false), !raw.isEmpty else { return nil }
        let host = raw.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "."))
        if isAddress(host) { return host }
        let domain = registrable(host)
        return domain.isEmpty ? nil : domain
    }

    nonisolated static func key(_ scope: PageNote.Scope, for url: URL) -> String? {
        scope == .page ? pageKey(for: url) : siteKey(for: url)
    }

    nonisolated static func isWeb(_ url: URL) -> Bool {
        ["http", "https"].contains(url.scheme?.lowercased() ?? "") && url.host() != nil
    }

    nonisolated static func isAddress(_ host: String) -> Bool {
        if host.contains(":") { return true }
        let parts = host.split(separator: ".", omittingEmptySubsequences: false)
        return parts.count == 4 && parts.allSatisfy { UInt8($0) != nil }
    }

    /// The registrable domain (eTLD+1) by the system's own list of public
    /// suffixes, the one the Mac asks too, so both make the same key.
    nonisolated static func registrable(_ host: String) -> String {
        let labels = host.split(separator: ".").map(String.init)
        guard let isSuffix = publicSuffix, labels.count > 1, !isSuffix(host as CFString) else { return host }
        for count in stride(from: labels.count - 1, through: 1, by: -1)
        where isSuffix(labels.suffix(count).joined(separator: ".") as CFString) {
            return labels.suffix(count + 1).joined(separator: ".")
        }
        return host
    }

    /// CFNetwork's public suffix test, as the Mac finds it (Passkeys.swift
    /// there). Nil if it can't be found: then a host is its own site.
    nonisolated static let publicSuffix: (@convention(c) (CFString) -> Bool)? = {
        let handle = UnsafeMutableRawPointer(bitPattern: -2) // RTLD_DEFAULT
        guard let symbol = dlsym(handle, "_CFHostIsDomainTopLevel") else { return nil }
        return unsafeBitCast(symbol, to: (@convention(c) (CFString) -> Bool).self)
    }()

    // MARK: reading

    func note(_ scope: PageNote.Scope, for url: URL?) -> PageNote? {
        guard let url, let key = StickyNotes.key(scope, for: url) else { return nil }
        return all.first { $0.scope == scope && $0.key == key && !$0.isDeleted }
    }

    func hasNote(for url: URL?) -> Bool {
        note(.page, for: url) != nil || note(.site, for: url) != nil
    }

    /// The Notes list: newest edit first, and with words typed, those that
    /// have all of them in their text, title or address.
    func listed(matching hunt: String = "") -> [PageNote] {
        let words = hunt.lowercased().split(whereSeparator: \.isWhitespace)
        return all.filter { note in
            guard !note.isDeleted else { return false }
            let text = [note.text, note.title, note.url ?? "", note.key].joined(separator: " ").lowercased()
            return words.allSatisfy { text.contains($0) }
        }
    }

    var count: Int { all.lazy.filter { !$0.isDeleted }.count }

    // MARK: changing it

    /// Writes the note on this page or site: made if there is none, changed
    /// if there is. Only spaces and no picture deletes it.
    @discardableResult
    func set(_ scope: PageNote.Scope, for url: URL, title: String, text: String,
             rich: Data? = nil, images: [UUID] = [], at now: Date = Date()) -> PageNote? {
        guard let key = StickyNotes.key(scope, for: url) else { return nil }
        let trimmed = String(text.prefix(StickyNotes.longest))
        let rich = trimmed.count < text.count ? nil : rich
        let index = all.firstIndex { $0.scope == scope && $0.key == key && !$0.isDeleted }
        if trimmed.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, images.isEmpty {
            if let index { delete(all[index].id, at: now) }
            return nil
        }
        var note: PageNote
        if let index {
            note = all[index]
            guard note.text != trimmed || note.rich != rich || note.pictures != images else { return note }
            note.text = trimmed
            note.rich = rich
            note.images = images.isEmpty ? nil : images
            note.edited = now
            all.remove(at: index)
        } else {
            var address = url
            if var parts = URLComponents(url: url, resolvingAgainstBaseURL: false), parts.user != nil || parts.password != nil {
                parts.user = nil
                parts.password = nil
                address = parts.url ?? url
            }
            let shown = scope == .site ? key : (title.isEmpty ? Address.pretty(url) : title)
            note = PageNote(scope: scope, key: key, url: address.absoluteString, title: shown, text: trimmed,
                            rich: rich, images: images.isEmpty ? nil : images, created: now, edited: now)
            // A delete mark for the same place is replaced, not kept beside it.
            all.removeAll { $0.scope == scope && $0.key == key }
        }
        all.insert(note, at: 0)
        save()
        return note
    }

    /// Deleted: gone from everywhere it shows, its mark kept for sync.
    func delete(_ id: PageNote.ID, at now: Date = Date()) {
        guard let index = all.firstIndex(where: { $0.id == id && !$0.isDeleted }) else { return }
        var note = all.remove(at: index)
        note.deleted = true
        note.text = ""
        note.rich = nil
        note.images = nil
        note.edited = now
        all.insert(note, at: 0)
        save()
    }

    /// Undo of a delete: the note as it was, edited now so it wins again.
    func restore(_ note: PageNote, at now: Date = Date()) {
        all.removeAll { $0.id == note.id || ($0.scope == note.scope && $0.key == note.key) }
        var back = note
        back.deleted = nil
        back.edited = now
        all.insert(back, at: 0)
        save()
    }

    /// Newest edit first, the same order as on every Mac (ties by id);
    /// delete marks past their month dropped.
    nonisolated static func tidied(_ list: [PageNote], now: Date) -> [PageNote] {
        let since = now.addingTimeInterval(-tombstoneLasts)
        return list.filter { !$0.isDeleted || $0.edited >= since }.sorted(by: newerFirst)
    }

    nonisolated static func newerFirst(_ a: PageNote, _ b: PageNote) -> Bool {
        a.edited != b.edited ? a.edited > b.edited : a.id.uuidString > b.id.uuidString
    }

    // MARK: sync

    /// Where a note is: one note per page and per site, whichever device
    /// wrote it.
    nonisolated static func place(_ note: PageNote) -> String { "\(note.scope.rawValue):\(note.key)" }

    /// Two devices' notes as one, as the Mac merges them: for each page and
    /// each site the newest edit, a delete mark included, ties by id. The
    /// same answer whatever the order.
    nonisolated static func merged(_ lists: [[PageNote]], now: Date = Date()) -> [PageNote] {
        var by: [String: PageNote] = [:]
        for note in lists.joined() {
            let at = place(note)
            if let held = by[at], !newerFirst(note, held) { continue }
            by[at] = note
        }
        return tidied(Array(by.values), now: now)
    }

    /// Notes from iCloud, merged in: what is newer there taken, what is
    /// newer here kept. True when anything here changed.
    @discardableResult
    func adopt(_ theirs: [PageNote], now: Date = Date()) -> Bool {
        let merged = StickyNotes.merged([all, theirs], now: now)
        guard merged != all else { return false }
        all = merged
        save(announce: false)
        return true
    }

    private func save(announce: Bool = true) {
        all = StickyNotes.tidied(all, now: Date())
        let snapshot = all
        let file = StickyNotes.file
        StickyNotes.writing.async {
            guard let data = try? StickyNotes.encoder.encode(snapshot) else { return }
            try? data.write(to: file, options: .atomic)
        }
        if announce { Sync.shared.offerNotes() }
    }

    private static let writing = DispatchQueue(label: "notes.write", qos: .utility)

    nonisolated private static let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]
        return encoder
    }()

    nonisolated private static let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }()
}

// MARK: - the pictures

/// The pictures in the Mac's notes, as they come from iCloud: each its own
/// file in note-images, under its id. Shown, never made here (yet).
@MainActor
final class NotePictures: ObservableObject {
    let folder = Store.file("note-images")
    private var cache: [UUID: UIImage] = [:]
    /// Bumped when a picture arrives, so a sticky waiting for it redraws.
    @Published private(set) var arrived = 0

    func file(_ id: UUID) -> URL? {
        for kind in ["png", "jpg"] {
            let url = folder.appendingPathComponent("\(id.uuidString).\(kind)")
            if FileManager.default.fileExists(atPath: url.path) { return url }
        }
        return nil
    }

    func has(_ id: UUID) -> Bool { cache[id] != nil || file(id) != nil }

    func image(_ id: UUID) -> UIImage? {
        if let image = cache[id] { return image }
        guard let url = file(id), let data = try? Data(contentsOf: url),
              let image = UIImage(data: data, scale: 2) else { return nil }
        cache[id] = image
        return image
    }

    /// A picture come from another device, kept under its own id. Nothing
    /// done for bytes that aren't a picture, or one already here.
    func put(_ id: UUID, _ data: Data) {
        guard file(id) == nil, let kind = NotePictures.kind(of: data) else { return }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        if (try? data.write(to: folder.appendingPathComponent("\(id.uuidString).\(kind)"), options: .atomic)) != nil {
            arrived += 1
        }
    }

    /// "png" or "jpg" for bytes that are one, nil otherwise.
    nonisolated static func kind(of data: Data) -> String? {
        let head = [UInt8](data.prefix(4))
        if head.starts(with: [0x89, 0x50, 0x4E, 0x47]) { return "png" }
        if head.starts(with: [0xFF, 0xD8, 0xFF]) { return "jpg" }
        return nil
    }

    /// Every picture no note has any more, gone: once, as the notes are
    /// read at launch, never while running. Not one that came this past
    /// week: its note may simply not have arrived yet.
    func tidy(keeping ids: Set<UUID>) {
        let folder = folder
        DispatchQueue.global(qos: .utility).async {
            let manager = FileManager.default
            guard let names = try? manager.contentsOfDirectory(atPath: folder.path) else { return }
            let since = Date().addingTimeInterval(-7 * 86_400)
            for name in names {
                let stem = (name as NSString).deletingPathExtension
                if let id = UUID(uuidString: stem), ids.contains(id) { continue }
                let file = folder.appendingPathComponent(name)
                let made = (try? manager.attributesOfItem(atPath: file.path)[.modificationDate]) as? Date
                if let made, made > since { continue }
                try? manager.removeItem(at: file)
            }
        }
    }
}

// MARK: - kept and shown

/// A picture in a sticky's text, as wide as the sticky at most, and never
/// taller than `tallest`. A grey stand-in until the picture arrives.
final class NotePictureAttachment: NSTextAttachment {
    static let tallest: CGFloat = 200
    let id: UUID

    init(id: UUID, image: UIImage?) {
        self.id = id
        super.init(data: nil, ofType: nil)
        self.image = image ?? NotePictureAttachment.standIn
    }

    required init?(coder: NSCoder) { nil }

    static let standIn: UIImage = {
        let size = CGSize(width: 160, height: 100)
        return UIGraphicsImageRenderer(size: size).image { context in
            UIColor.systemGray5.setFill()
            UIBezierPath(roundedRect: CGRect(origin: .zero, size: size), cornerRadius: 8).fill()
            if let symbol = UIImage(systemName: "photo")?.withTintColor(.systemGray, renderingMode: .alwaysOriginal) {
                symbol.draw(in: CGRect(x: 66, y: 36, width: 28, height: 24))
            }
        }
    }()

    override func attachmentBounds(for textContainer: NSTextContainer?, proposedLineFragment lineFrag: CGRect,
                                   glyphPosition position: CGPoint, characterIndex charIndex: Int) -> CGRect {
        let width = textContainer.map { $0.size.width - $0.lineFragmentPadding * 2 } ?? lineFrag.width
        let size = image?.size ?? .zero
        guard size.width > 0, size.height > 0 else { return CGRect(x: 0, y: 0, width: 1, height: 1) }
        let scale = min(1, max(1, min(width, lineFrag.width)) / size.width, NotePictureAttachment.tallest / size.height)
        return CGRect(x: 0, y: 0, width: floor(size.width * scale), height: floor(size.height * scale))
    }
}

/// A note's words and formatting as the sticky shows them, and back as the
/// note keeps them: the Mac's NoteRich, for UIKit.
@MainActor
enum NoteRich {
    static let object = "\u{FFFC}"
    /// What stands for a picture in the kept RTF, which drops object
    /// characters: from Unicode's private use area, so never words.
    static let marker = "\u{E000}"

    static var font: UIFont { UIFont.preferredFont(forTextStyle: .body).withSize(16) }

    static let ink = UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.96, green: 0.93, blue: 0.82, alpha: 1)
            : UIColor(red: 0.18, green: 0.16, blue: 0.08, alpha: 1)
    }

    static var base: [NSAttributedString.Key: Any] { [.font: font, .foregroundColor: ink] }

    /// The note as the sticky shows it: its formatting and pictures if it
    /// has them, its words if it doesn't.
    static func shown(_ note: PageNote?, pictures: NotePictures) -> NSAttributedString {
        guard let note else { return NSAttributedString(string: "", attributes: base) }
        guard let rich = note.rich,
              let read = try? NSAttributedString(data: rich, options: [.documentType: NSAttributedString.DocumentType.rtf],
                                                 documentAttributes: nil) else {
            return NSAttributedString(string: note.text, attributes: base)
        }
        let out = NSMutableAttributedString(attributedString: tamed(read))
        var ids = note.pictures.makeIterator()
        var at = (out.string as NSString).range(of: marker)
        while at.location != NSNotFound {
            if let id = ids.next() {
                let attachment = NotePictureAttachment(id: id, image: pictures.image(id))
                out.replaceCharacters(in: at, with: object)
                out.addAttribute(.attachment, value: attachment, range: NSRange(location: at.location, length: 1))
                let after = at.location + 1
                at = (out.string as NSString).range(of: marker, options: [], range: NSRange(location: after, length: out.length - after))
            } else {
                out.deleteCharacters(in: at)
                at = (out.string as NSString).range(of: marker, options: [], range: NSRange(location: at.location, length: out.length - at.location))
            }
        }
        return out
    }

    /// The sticky's text as it is kept: its words (no object characters), its
    /// formatting (nil when there is none) and its pictures.
    static func stored(_ shown: NSAttributedString) -> (text: String, rich: Data?, images: [UUID]) {
        let copy = NSMutableAttributedString(attributedString: shown)
        var images: [UUID] = []
        var drop: [NSRange] = []
        copy.enumerateAttribute(.attachment, in: NSRange(location: 0, length: copy.length)) { value, range, _ in
            guard let value else { return }
            if let picture = value as? NotePictureAttachment {
                for _ in 0..<range.length { images.append(picture.id) }
            } else {
                drop.append(range)
            }
        }
        for range in drop.reversed() { copy.deleteCharacters(in: range) }
        let text = copy.string.replacingOccurrences(of: object, with: "").replacingOccurrences(of: marker, with: "")
        copy.removeAttribute(.attachment, range: NSRange(location: 0, length: copy.length))
        var at = (copy.string as NSString).range(of: object)
        while at.location != NSNotFound {
            copy.replaceCharacters(in: at, with: marker)
            at = (copy.string as NSString).range(of: object)
        }
        let canon = NSMutableAttributedString(attributedString: tamed(copy))
        canon.removeAttribute(.foregroundColor, range: NSRange(location: 0, length: canon.length))
        var formatted = false
        canon.enumerateAttributes(in: NSRange(location: 0, length: canon.length)) { attributes, _, stop in
            if attributes[.link] != nil { formatted = true }
            if let font = attributes[.font] as? UIFont,
               !font.fontDescriptor.symbolicTraits.intersection([.traitBold, .traitItalic]).isEmpty { formatted = true }
            if let style = attributes[.paragraphStyle] as? NSParagraphStyle, !style.textLists.isEmpty { formatted = true }
            if formatted { stop.pointee = true }
        }
        guard formatted || !images.isEmpty else { return (text, nil, []) }
        let rich = try? canon.data(from: NSRange(location: 0, length: canon.length),
                                  documentAttributes: [.documentType: NSAttributedString.DocumentType.rtf])
        return (text, rich, images)
    }

    /// Text in the sticky's own font and colour, keeping bold, italic, links
    /// and lists, nothing else.
    static func tamed(_ text: NSAttributedString) -> NSAttributedString {
        let out = NSMutableAttributedString(string: text.string, attributes: base)
        let font = font
        text.enumerateAttributes(in: NSRange(location: 0, length: text.length)) { attributes, range, _ in
            if let given = attributes[.font] as? UIFont {
                let traits = given.fontDescriptor.symbolicTraits.intersection([.traitBold, .traitItalic])
                if !traits.isEmpty, let descriptor = font.fontDescriptor.withSymbolicTraits(traits) {
                    out.addAttribute(.font, value: UIFont(descriptor: descriptor, size: font.pointSize), range: range)
                }
            }
            if let link = attributes[.link] {
                let url = (link as? URL) ?? (link as? String).flatMap(URL.init(string:))
                if let url, ["http", "https", "mailto"].contains(url.scheme?.lowercased() ?? "") {
                    out.addAttribute(.link, value: url, range: range)
                }
            }
            if let style = attributes[.paragraphStyle] as? NSParagraphStyle, !style.textLists.isEmpty {
                let kept = NSMutableParagraphStyle()
                kept.textLists = style.textLists
                kept.headIndent = min(style.headIndent, 60)
                kept.firstLineHeadIndent = min(style.firstLineHeadIndent, 60)
                kept.tabStops = style.tabStops
                out.addAttribute(.paragraphStyle, value: kept, range: range)
            }
        }
        return out
    }
}
