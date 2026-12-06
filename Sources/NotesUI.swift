import SwiftUI

// Sticky notes, shown: a small yellow note in the pill when the page or its
// site has one, and the stickies themselves across the top of the page, the
// site's above the page's, as on the Mac. Notes.swift keeps them.

enum StickyColour {
    /// Light yellow by day; a dimmed warm yellow by night, the ink light on it.
    static let paper = dynamic(light: (1.0, 0.97, 0.75), dark: (0.27, 0.25, 0.15))
    static let strip = dynamic(light: (1.0, 0.93, 0.62), dark: (0.31, 0.29, 0.17))
    static let edge = dynamic(light: (0.88, 0.78, 0.38), dark: (0.45, 0.40, 0.20))
    static let ink = Color(uiColor: NoteRich.ink)
    static let muted = ink.opacity(0.6)

    private static func dynamic(light: (CGFloat, CGFloat, CGFloat), dark: (CGFloat, CGFloat, CGFloat)) -> Color {
        Color(uiColor: UIColor { traits in
            let c = traits.userInterfaceStyle == .dark ? dark : light
            return UIColor(red: c.0, green: c.1, blue: c.2, alpha: 1)
        })
    }
}

// MARK: - the browser's side

extension Browser {
    /// Whether notes show at all for this tab: the setting on, never in a
    /// private tab, and only on a web page. Every place notes appear asks.
    func notesShow(for tab: Tab?) -> Bool {
        guard Prefs.shared.stickyNotes, let tab, !tab.isPrivate, let url = tab.address else { return false }
        return StickyNotes.isWeb(url)
    }

    /// The mark tapped: the stickies open, or closed if they were. Opening
    /// shows each note the page has, or a new page note if it has none.
    func toggleNotes(_ tab: Tab) {
        Feel.tick()
        withAnimation(Motion.settle) {
            if notesOpen[tab.id]?.isEmpty == false {
                notesOpen[tab.id] = nil
            } else {
                notesOpen[tab.id] = existingScopes(tab).isEmpty ? [.page] : existingScopes(tab)
            }
        }
    }

    /// Add or open a note from a menu: the page's notes open, and a new
    /// sticky for this scope if it has none yet.
    func openNote(_ tab: Tab, scope: PageNote.Scope = .page) {
        withAnimation(Motion.settle) {
            notesOpen[tab.id] = (notesOpen[tab.id] ?? []).union(existingScopes(tab)).union([scope])
        }
    }

    func closeNote(_ tab: Tab, scope: PageNote.Scope) {
        withAnimation(Motion.settle) {
            var open = notesOpen[tab.id] ?? []
            open.remove(scope)
            notesOpen[tab.id] = open.isEmpty ? nil : open
        }
    }

    private func existingScopes(_ tab: Tab) -> Set<PageNote.Scope> {
        let notes = StickyNotes.shared
        var scopes: Set<PageNote.Scope> = []
        if notes.note(.page, for: tab.address) != nil { scopes.insert(.page) }
        if notes.note(.site, for: tab.address) != nil { scopes.insert(.site) }
        return scopes
    }
}

// MARK: - the mark

/// A tiny sticky note: a square with its bottom right corner turned up, two
/// lines of writing on it. The Mac's glyph.
struct StickyGlyph: View {
    var size: CGFloat = 13

    var body: some View {
        let fold = size * 0.34
        ZStack {
            Folded(fold: fold).fill(StickyColour.paper)
            Folded(fold: fold).stroke(StickyColour.edge, lineWidth: 1)
            Path { path in
                path.move(to: CGPoint(x: size - fold, y: size))
                path.addLine(to: CGPoint(x: size - fold, y: size - fold))
                path.addLine(to: CGPoint(x: size, y: size - fold))
                path.move(to: CGPoint(x: size * 0.22, y: size * 0.34))
                path.addLine(to: CGPoint(x: size * 0.78, y: size * 0.34))
                path.move(to: CGPoint(x: size * 0.22, y: size * 0.56))
                path.addLine(to: CGPoint(x: size * 0.55, y: size * 0.56))
            }
            .stroke(StickyColour.edge, lineWidth: 1)
        }
        .frame(width: size, height: size)
    }

    private struct Folded: Shape {
        let fold: CGFloat
        func path(in rect: CGRect) -> Path {
            var path = Path()
            path.move(to: CGPoint(x: rect.minX + 0.5, y: rect.minY + 0.5))
            path.addLine(to: CGPoint(x: rect.maxX - 0.5, y: rect.minY + 0.5))
            path.addLine(to: CGPoint(x: rect.maxX - 0.5, y: rect.maxY - fold))
            path.addLine(to: CGPoint(x: rect.maxX - fold, y: rect.maxY - 0.5))
            path.addLine(to: CGPoint(x: rect.minX + 0.5, y: rect.maxY - 0.5))
            path.closeSubpath()
            return path
        }
    }
}

/// In the pill, after the site's name: there only when this page or its
/// site has a note. Tapped, the stickies open over the page, or close.
struct NoteMark: View {
    @ObservedObject var tab: Tab
    let browser: Browser
    @ObservedObject private var notes = StickyNotes.shared
    @ObservedObject private var prefs = Prefs.shared

    var body: some View {
        if browser.notesShow(for: tab), notes.hasNote(for: tab.address) {
            StickyGlyph(size: 13)
                .padding(.leading, 7)
                .padding(.trailing, 2)
                .frame(maxHeight: .infinity)
                .contentShape(Rectangle())
                .highPriorityGesture(TapGesture().onEnded { browser.toggleNotes(tab) })
                .accessibilityElement()
                .accessibilityLabel(Text(notes.note(.page, for: tab.address) != nil ? "Note on this page" : "Note on this site"))
                .accessibilityAddTraits(.isButton)
                .accessibilityAction { browser.toggleNotes(tab) }
                .transition(.scale.combined(with: .opacity))
        }
    }
}

// MARK: - the stickies over the page

/// Across the top of the page, under the clock: the site's sticky above the
/// page's, each with its own strip and ×. Together never more than about
/// 40 % of the screen; each scrolls inside itself past that.
struct Stickies: View {
    @ObservedObject var browser: Browser
    @ObservedObject var tab: Tab
    @ObservedObject private var notes = StickyNotes.shared
    @ObservedObject private var prefs = Prefs.shared
    /// The screen's height, for how tall the stickies may grow.
    var height: CGFloat

    private var open: Set<PageNote.Scope> {
        guard browser.notesShow(for: tab) else { return [] }
        return browser.notesOpen[tab.id] ?? []
    }

    var body: some View {
        let scopes = [PageNote.Scope.site, .page].filter { open.contains($0) }
        if let url = tab.address, !scopes.isEmpty {
            VStack(spacing: 0) {
                ForEach(scopes, id: \.self) { scope in
                    if scope != scopes.first { StickyColour.edge.frame(height: 1) }
                    StickyPane(browser: browser, tab: tab, url: url, scope: scope,
                               other: scopes.count == 1 ? (scope == .page ? .site : .page) : nil,
                               tallest: height * 0.4 / CGFloat(scopes.count))
                }
            }
            .background(StickyColour.paper)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(StickyColour.edge, lineWidth: 1))
            .shadow(color: .black.opacity(0.14), radius: 10, y: 3)
            .padding(.horizontal, 10)
            .transition(.move(edge: .top).combined(with: .opacity))
        }
    }
}

/// One sticky: its strip (what it's on, when it was edited, its menu, ×) and
/// the note, written into straight away.
private struct StickyPane: View {
    @ObservedObject var browser: Browser
    @ObservedObject var tab: Tab
    let url: URL
    let scope: PageNote.Scope
    /// The other kind, offered in the menu, when it isn't open too.
    let other: PageNote.Scope?
    let tallest: CGFloat
    @ObservedObject private var notes = StickyNotes.shared
    @ObservedObject private var pictures = StickyNotes.shared.pictures
    @State private var focused = false

    private var note: PageNote? { notes.note(scope, for: url) }
    private var site: String { StickyNotes.siteKey(for: url) ?? Address.host(url) }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            strip
            NoteEditor(note: note, scope: scope, url: url, title: tab.title,
                       arrived: pictures.arrived, tallest: max(60, tallest - 40), focused: $focused,
                       startFocused: note == nil)
                .padding(.horizontal, 10)
                .padding(.bottom, focused ? 0 : 6)
            if focused {
                Text("Not for usernames or passwords: just notes and reminders.")
                    .font(.scaled(11))
                    .foregroundStyle(StickyColour.muted)
                    .padding(.horizontal, 14)
                    .padding(.bottom, 8)
            }
        }
        .onAppear { if let note, !note.pictures.isEmpty { Sync.shared.fetchPictures(note.pictures) } }
    }

    private var strip: some View {
        HStack(spacing: 6) {
            Text(scope == .site ? "This site · \(site)" : "This page")
                .font(.scaled(12, weight: .semibold))
                .foregroundStyle(StickyColour.ink)
                .lineLimit(1)
            if let note {
                Text("Edited \(note.edited.formatted(.dateTime.day().month()))")
                    .font(.scaled(12))
                    .foregroundStyle(StickyColour.muted)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
            Menu {
                if let note {
                    Button {
                        UIPasteboard.general.string = note.text
                        browser.say(String(localized: "Note copied"))
                    } label: { Label("Copy Note", systemImage: "doc.on.doc") }
                }
                if let other, notes.note(other, for: url) == nil {
                    Button {
                        browser.openNote(tab, scope: other)
                    } label: {
                        Label(other == .site ? "Add a Note for This Site" : "Add a Note for This Page", systemImage: "plus")
                    }
                }
                Button {
                    browser.showingNotes = true
                } label: { Label("All Notes", systemImage: "list.bullet") }
                if let note {
                    Divider()
                    Button(role: .destructive) {
                        Feel.nudge()
                        notes.delete(note.id)
                        browser.closeNote(tab, scope: scope)
                    } label: { Label("Delete Note", systemImage: "trash") }
                }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.scaled(14, weight: .semibold))
                    .foregroundStyle(StickyColour.ink)
                    .frame(width: 34, height: 34)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("Note options")
            Button {
                Feel.tick()
                UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
                browser.closeNote(tab, scope: scope)
            } label: {
                Image(systemName: "xmark")
                    .font(.scaled(13, weight: .semibold))
                    .foregroundStyle(StickyColour.ink)
                    .frame(width: 34, height: 34)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("Close note")
        }
        .padding(.leading, 14)
        .padding(.trailing, 4)
        .frame(height: 38)
        .background(StickyColour.strip)
    }
}

/// The note's words, written into: a text view that grows with them up to
/// `tallest`, then scrolls. Saved as it is typed, a moment after the last
/// key, and when it's left.
private struct NoteEditor: UIViewRepresentable {
    let note: PageNote?
    let scope: PageNote.Scope
    let url: URL
    let title: String
    /// Pictures arrived: shown in place of their stand-ins.
    let arrived: Int
    let tallest: CGFloat
    @Binding var focused: Bool
    let startFocused: Bool

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> UITextView {
        let view = UITextView()
        view.backgroundColor = .clear
        view.textContainerInset = UIEdgeInsets(top: 8, left: 0, bottom: 8, right: 0)
        view.font = NoteRich.font
        view.textColor = NoteRich.ink
        view.tintColor = NoteRich.ink
        view.typingAttributes = NoteRich.base
        view.allowsEditingTextAttributes = true
        view.adjustsFontForContentSizeCategory = false
        view.delegate = context.coordinator
        view.keyboardDismissMode = .interactive
        view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let placeholder = UILabel()
        placeholder.text = String(localized: "Write a note")
        placeholder.font = NoteRich.font
        placeholder.textColor = NoteRich.ink.withAlphaComponent(0.45)
        placeholder.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(placeholder)
        NSLayoutConstraint.activate([
            placeholder.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 5),
            placeholder.topAnchor.constraint(equalTo: view.topAnchor, constant: 8),
        ])
        context.coordinator.placeholder = placeholder
        context.coordinator.parent = self
        context.coordinator.show(note, in: view)
        if startFocused { DispatchQueue.main.async { view.becomeFirstResponder() } }
        return view
    }

    func updateUIView(_ view: UITextView, context: Context) {
        context.coordinator.parent = self
        // A change that came from elsewhere (sync, another sticky), or a
        // picture arrived: shown, unless it is being written in here.
        let token = "\(note?.id.uuidString ?? "")|\(note?.edited.timeIntervalSince1970 ?? 0)|\(arrived)"
        if token != context.coordinator.shownToken, !view.isFirstResponder {
            context.coordinator.show(note, in: view)
        }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: UITextView, context: Context) -> CGSize? {
        let width = proposal.width ?? 300
        let fits = uiView.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude)).height
        uiView.isScrollEnabled = fits > tallest
        return CGSize(width: width, height: min(max(fits, 40), tallest))
    }

    static func dismantleUIView(_ view: UITextView, coordinator: Coordinator) {
        coordinator.flush(view)
    }

    @MainActor
    final class Coordinator: NSObject, UITextViewDelegate {
        var parent: NoteEditor?
        var placeholder: UILabel?
        var shownToken = ""
        private var pending: DispatchWorkItem?
        private var dirty = false

        func show(_ note: PageNote?, in view: UITextView) {
            view.attributedText = NoteRich.shown(note, pictures: StickyNotes.shared.pictures)
            view.typingAttributes = NoteRich.base
            placeholder?.isHidden = view.attributedText.length > 0
            shownToken = "\(note?.id.uuidString ?? "")|\(note?.edited.timeIntervalSince1970 ?? 0)|\(parent?.arrived ?? 0)"
        }

        func textViewDidChange(_ view: UITextView) {
            placeholder?.isHidden = view.attributedText.length > 0
            dirty = true
            pending?.cancel()
            let work = DispatchWorkItem { [weak self, weak view] in
                guard let self, let view else { return }
                self.flush(view)
            }
            pending = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6, execute: work)
            view.invalidateIntrinsicContentSize()
            view.superview?.setNeedsLayout()
        }

        func textViewDidBeginEditing(_ view: UITextView) {
            view.typingAttributes = NoteRich.base
            parent?.focused = true
        }

        func textViewDidEndEditing(_ view: UITextView) {
            flush(view)
            parent?.focused = false
        }

        /// What is written, kept: as plain words when it has no formatting,
        /// its RTF when it does (the Mac's bold, italic, links and lists).
        func flush(_ view: UITextView) {
            pending?.cancel()
            pending = nil
            guard dirty, let parent else { return }
            dirty = false
            let kept = NoteRich.stored(view.attributedText)
            let saved = StickyNotes.shared.set(parent.scope, for: parent.url, title: parent.title,
                                               text: kept.text, rich: kept.rich, images: kept.images)
            shownToken = "\(saved?.id.uuidString ?? "")|\(saved?.edited.timeIntervalSince1970 ?? 0)|\(parent.arrived)"
        }
    }
}

// MARK: - every note

/// Every note, newest edit first: tap one to open its page with its sticky
/// open, swipe to delete.
struct NotesList: View {
    @ObservedObject var browser: Browser
    @ObservedObject private var notes = StickyNotes.shared
    @Environment(\.dismiss) private var done
    @State private var hunt = ""

    var body: some View {
        NavigationStack {
            List {
                let listed = notes.listed(matching: hunt)
                if listed.isEmpty {
                    Text(hunt.isEmpty
                         ? "No notes yet. Hold the address and choose Add Note to leave one on a page; the notes you keep in Search on your Mac show here too."
                         : "No notes match.")
                        .foregroundStyle(Palette.muted)
                }
                ForEach(listed) { note in
                    Button { open(note) } label: { row(note) }
                        .swipeActions {
                            Button(role: .destructive) {
                                notes.delete(note.id)
                            } label: { Label("Delete", systemImage: "trash") }
                        }
                }
            }
            .searchable(text: $hunt, placement: .navigationBarDrawer(displayMode: .always))
            .navigationTitle("Notes")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { done() } }
            }
            .refreshable { Sync.shared.refresh() }
        }
        .tint(Palette.ink)
    }

    private func row(_ note: PageNote) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 6) {
                Text(note.scope == .site ? "Site" : "Page")
                    .font(.scaled(10.5, weight: .semibold))
                    .foregroundStyle(StickyColour.ink)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 1.5)
                    .background(StickyColour.strip, in: Capsule())
                Text(note.title.isEmpty ? note.key : note.title)
                    .font(.scaled(15))
                    .foregroundStyle(Palette.ink)
                    .lineLimit(1)
                Spacer(minLength: 4)
                Text(note.edited.formatted(.relative(presentation: .named)))
                    .font(.scaled(11.5))
                    .foregroundStyle(Palette.muted)
                    .lineLimit(1)
            }
            Text(note.text.split(whereSeparator: \.isNewline).joined(separator: " ")
                    .trimmingCharacters(in: .whitespaces))
                .font(.scaled(13.5))
                .foregroundStyle(Palette.ink.opacity(0.85))
                .lineLimit(2)
            Text(note.scope == .site ? note.key : (note.url.flatMap(URL.init(string:)).map(Address.pretty) ?? note.key))
                .font(.scaled(12))
                .foregroundStyle(Palette.muted)
                .lineLimit(1)
        }
        .padding(.vertical, 2)
    }

    /// Its page, with its sticky open: a site's note opens the page it was
    /// written on, or the site's front page.
    private func open(_ note: PageNote) {
        Feel.tick()
        let address = note.url.flatMap(URL.init(string:)) ?? URL(string: "https://\(note.key)/")
        guard let address else { return }
        done()
        browser.open(address)
        if let tab = browser.active {
            browser.notesOpen[tab.id] = [note.scope]
        }
    }
}

// MARK: - Settings

struct StickyNotesSection: View {
    @ObservedObject var browser: Browser
    @ObservedObject private var prefs = Prefs.shared
    @ObservedObject private var notes = StickyNotes.shared

    var body: some View {
        Section {
            Toggle("Use Sticky Notes", isOn: $prefs.stickyNotes).tint(.green)
            if prefs.stickyNotes {
                Button {
                    browser.settings = false
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { browser.showingNotes = true }
                } label: {
                    HStack {
                        Text("All Notes").foregroundStyle(Palette.ink)
                        Spacer()
                        Text("\(notes.count)").foregroundStyle(Palette.muted)
                    }
                }
            }
        } footer: {
            Text("A note on a page or a whole site, the same as Search on your Mac keeps, through iCloud. Hold the address and choose Add Note. Do not use this for usernames or passwords: it's just for notes and reminders. Never in private tabs.")
        }
    }
}
