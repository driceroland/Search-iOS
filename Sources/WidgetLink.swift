import Foundation

// The widget's way into Search. Only the widget's own links use this scheme;
// it never carries a web address.
enum WidgetLink {
    static let scheme = "com.officecommun.search"

    /// A search bar tapped: a new tab with the field up.
    static let search = URL(string: "\(scheme)://search")!
    /// The medium widget's shortcuts.
    static let privateTab = URL(string: "\(scheme)://private")!
    static let bookmarks = URL(string: "\(scheme)://bookmarks")!
    static let tabs = URL(string: "\(scheme)://tabs")!

    enum Destination {
        case search, privateTab, bookmarks, tabs
    }

    static func destination(for url: URL) -> Destination? {
        guard url.scheme?.lowercased() == scheme else { return nil }
        switch url.host?.lowercased() {
        case "search": return .search
        case "private": return .privateTab
        case "bookmarks": return .bookmarks
        case "tabs": return .tabs
        default: return nil
        }
    }
}
