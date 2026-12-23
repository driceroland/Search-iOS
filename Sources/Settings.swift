import SwiftUI
import WebKit

/// Settings: a short list, in the system's own form, the way the Mac's is a
/// short window. Reached from the gear at the foot of the sheet of tabs.
struct Settings: View {
    @ObservedObject var browser: Browser
    @ObservedObject var prefs = Prefs.shared
    @Environment(\.dismiss) private var done

    @State private var askingData = false
    @State private var askingHistory = false
    @State private var askingErase = false
    @State private var restoring: URL?
    @State private var restoreResult: String?
    @ObservedObject private var sync = Sync.shared

    var body: some View {
        NavigationStack {
            Form {
                DefaultBrowserSection()

                Section {
                    Picker("Search with", selection: $prefs.engine) {
                        ForEach(Engine.allCases) { engine in
                            Text(engine.title).tag(engine)
                        }
                    }
                    if prefs.engine == .custom {
                        TextField("https://example.com/search?q=%s", text: $prefs.customEngine)
                            .keyboardType(.URL)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .font(.scaled(15))
                            .foregroundStyle(Engine.accepts(prefs.customEngine) || prefs.customEngine.isEmpty ? Palette.ink : .red)
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Suggestions address (optional)")
                                .font(.scaled(12))
                                .foregroundStyle(Palette.muted)
                            TextField("https://example.com/suggest?q=%s", text: $prefs.customSuggest)
                                .keyboardType(.URL)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                                .font(.scaled(15))
                                .foregroundStyle(Engine.suggestionAccepts(prefs.customSuggest) || prefs.customSuggest.isEmpty ? Palette.ink : .red)
                        }
                    }
                    Toggle("Search suggestions", isOn: $prefs.engineSuggestions).tint(.green)
                } footer: {
                    if prefs.engineSuggestions {
                        if prefs.engine == .custom, !Engine.suggestionAccepts(prefs.customSuggest) {
                            Text("No suggestions until the custom engine has an https suggestions address.")
                        } else if prefs.engine == .custom {
                            Text("Suggestions come from your suggestions address as you type. Never in private tabs.")
                        } else {
                            Text("Suggestions come from \(prefs.engine.name(custom: prefs.customEngine)) as you type. Never in private tabs.")
                        }
                    } else {
                        Text("Nothing you type leaves your iPhone until you press Go.")
                    }
                }

                Section {
                    Toggle("Bookmarks", isOn: $prefs.startBookmarks).tint(.green)
                    Toggle("Often visited", isOn: $prefs.startOften).tint(.green)
                    Toggle("Swipe left for all bookmarks", isOn: $prefs.startPages).tint(.green)
                    WallpaperRow()
                } header: {
                    Text("On New tab")
                }

                Section {
                    Picker("Close tabs", selection: $prefs.autoClose) {
                        ForEach(AutoClose.allCases) { Text($0.title).tag($0) }
                    }
                    Toggle("Lock private tabs", isOn: $prefs.lockPrivate).tint(.green)
                } footer: {
                    Text("Pinned tabs never close by themselves.")
                }

                Section {
                    Toggle("Block ads and trackers", isOn: $prefs.shield).tint(.green)
                        .onChange(of: prefs.shield) { _, _ in
                            Shield.shared.apply(to: browser.tabs.map { $0.web.configuration.userContentController })
                        }
                } footer: {
                    Text("If a site breaks, hold the address to allow ads there.")
                }

                Section {
                    Toggle("Sync with iCloud", isOn: $prefs.sync).tint(.green)
                    if prefs.sync {
                        Toggle("Pins from the Mac", isOn: Binding(
                            get: { prefs.syncPins },
                            set: { sync.syncPins($0) }
                        )).tint(.green)
                    }
                    if prefs.sync, prefs.syncPins, sync.spaces.count > 1 {
                        Picker("Pins from", selection: Binding(
                            get: { sync.pinSpace },
                            set: { sync.choose(space: $0) }
                        )) {
                            ForEach(sync.spaces) { Text($0.name).tag($0.id) }
                        }
                    }
                    if prefs.sync, let problem = sync.problem {
                        Text(problem).foregroundStyle(Palette.muted)
                    }
                    if prefs.sync, let message = sync.bookmarkProblem {
                        Text(message).foregroundStyle(Palette.muted)
                    }
                    let copies = Bookmarks.copies
                    if !copies.isEmpty {
                        Menu("Restore Bookmarks…") {
                            ForEach(copies, id: \.self) { file in
                                let date = try? file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
                                Button(date?.formatted(date: .abbreviated, time: .standard) ?? file.lastPathComponent) {
                                    restoring = file
                                }
                            }
                        }
                    }
                    if let restoreResult { Text(restoreResult).foregroundStyle(Palette.muted) }
                    Button("Delete Search's Data from iCloud", role: .destructive) {
                        askingErase = true
                    }
                } footer: {
                    Text("Tabs, pins, bookmarks and settings, end-to-end encrypted in your own iCloud. Never private tabs.")
                }

                Section {
                    Toggle("Handoff", isOn: $prefs.handoff).tint(.green)
                } footer: {
                    Text("Pick up the page on your Mac, and the other way. Never private tabs.")
                }

                Section("Appearance") {
                    Picker("Appearance", selection: $prefs.look) {
                        ForEach(Look.allCases) { look in
                            Text(look.title).tag(look)
                        }
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                }

                Section {
                    Toggle("Reload button", isOn: $prefs.reloadButton).tint(.green)
                    Toggle("Hide the bar while scrolling", isOn: $prefs.hideBar).tint(.green)
                    Toggle("Swipe anywhere to go back", isOn: $prefs.swipeAnywhere).tint(.green)
                    Toggle("Dark pages", isOn: $prefs.darkPages).tint(.green)
                } footer: {
                    Text("Swipe anywhere: right for back, left for forward, from anywhere on the page. Dark pages: light sites go dark with Search.")
                }

                if browser.roomy {
                    Section {
                        Toggle("Sidebar", isOn: $prefs.sidebar)
                    }
                }

                Section {
                    Button("Clear History…") {
                        askingHistory = true
                    }
                    Button("Clear Cookies and Website Data", role: .destructive) {
                        askingData = true
                    }
                    Toggle("Fire button", isOn: $prefs.fireButton).tint(.green)
                } footer: {
                    Text("History and site data stay on this iPhone, even with sync on. Fire button: a flame in the bar closes every tab but your pins and clears history and website data, in one tap.")
                }

                Section {
                    Link("Search is open source", destination: URL(string: "https://github.com/driceroland/Search-iOS")!)
                    LabeledContent("Version", value: Self.version)
                } footer: {
                    Text("By Office Commun. No telemetry, no analytics.")
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { done() }
                }
            }
            .confirmationDialog("Restore missing bookmarks? Current bookmarks stay. With sync on, restored bookmarks go to your other devices too.",
                                isPresented: Binding(get: { restoring != nil }, set: { if !$0 { restoring = nil } }),
                                titleVisibility: .visible, presenting: restoring) { file in
                Button("Restore") {
                    do {
                        try Bookmarks.shared.restore(file)
                        restoreResult = String(localized: "Missing bookmarks restored.")
                    } catch { restoreResult = String(localized: "Couldn't read that bookmark backup.") }
                }
            }
            .confirmationDialog(
                "Your tabs, pins, bookmarks and settings leave iCloud, for every device. What is on each device stays.",
                isPresented: $askingErase, titleVisibility: .visible
            ) {
                Button("Delete from iCloud", role: .destructive) {
                    prefs.sync = false
                    sync.erase()
                    browser.say(String(localized: "Deleted from iCloud"))
                }
            }
            .confirmationDialog(
                "Clear the history of…", isPresented: $askingHistory, titleVisibility: .visible
            ) {
                Button("The last hour") { clear(since: Date().addingTimeInterval(-3600)) }
                Button("Today") { clear(since: Calendar.current.startOfDay(for: Date())) }
                Button("Today and yesterday") {
                    clear(since: Calendar.current.date(byAdding: .day, value: -1, to: Calendar.current.startOfDay(for: Date()))!)
                }
                Button("All time", role: .destructive) { clear(since: nil) }
            }
            .confirmationDialog(
                "Every site you're signed in to will sign you out.",
                isPresented: $askingData, titleVisibility: .visible
            ) {
                Button("Clear Cookies and Website Data", role: .destructive) {
                    WKWebsiteDataStore.default().removeData(
                        ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(), modifiedSince: .distantPast
                    ) {
                        browser.say(String(localized: "Website data cleared"))
                    }
                }
            }
        }
        .tint(Palette.ink)
    }

    /// History from a moment on, or all of it; all of it takes the icons too.
    private func clear(since moment: Date?) {
        if let moment {
            browser.history.forget(since: moment)
        } else {
            browser.history.forget()
            Favicons.shared.forgetAll()
        }
        browser.forgetClosed()
        Feel.tick()
        browser.say(String(localized: "History cleared"))
    }

    static var version: String {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "1.0"
        let build = info?["CFBundleVersion"] as? String ?? ""
        return build.isEmpty ? short : "\(short) (\(build))"
    }
}

/// Search as the iPhone's browser, once Apple lets it be one: whether it is,
/// and the way to the system's own switch (an app can't set itself).
/// Hidden until the build carries the default browser entitlement, which
/// is when iOS lists Search at all.
struct DefaultBrowserSection: View {
    @State private var status: Bool?
    @Environment(\.scenePhase) private var phase

    var body: some View {
        if DefaultBrowser.eligible {
            Section {
                Button {
                    DefaultBrowser.openSettings()
                } label: {
                    HStack {
                        Text("Default browser app")
                            .foregroundStyle(Palette.ink)
                        Spacer()
                        Text(status == true ? "Search" : status == false ? "Another app" : "")
                            .foregroundStyle(Palette.muted)
                        Image(systemName: "chevron.right")
                            .font(.scaled(12, weight: .semibold))
                            .foregroundStyle(Palette.faint)
                    }
                }
            } footer: {
                Text(status == true
                     ? "Links you tap in other apps open here."
                     : "Make Search the app links open in: choose it in the list Settings shows.")
            }
            .task(id: phase) { status = DefaultBrowser.isDefault() }
        }
    }
}

enum DefaultBrowser {
    /// This build may be the default browser: it carries the entitlement.
    /// Built with DEFAULT_BROWSER, which goes with Search.browser.entitlements
    /// (see CHECKLIST.md): the two are switched on together.
    static var eligible: Bool {
        #if DEFAULT_BROWSER
        return true
        #else
        return false
        #endif
    }

    /// Asked of the system, which allows only a few asks a day: nil when
    /// it won't say.
    static func isDefault() -> Bool? {
        if #available(iOS 18.2, *) {
            return try? UIApplication.shared.isDefault(.webBrowser)
        }
        return nil
    }

    /// Settings, at the list of default apps where it can.
    static func openSettings() {
        let address: String
        if #available(iOS 18.3, *) {
            address = UIApplication.openDefaultApplicationsSettingsURLString
        } else {
            address = UIApplication.openSettingsURLString
        }
        if let url = URL(string: address) { UIApplication.shared.open(url) }
    }
}
