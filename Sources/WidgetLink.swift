import Foundation

// The widget's way into Search. Only the widget's own links use this scheme;
// it never carries a web address.
enum WidgetLink {
    static let scheme = "com.officecommun.search"

    enum Destination: String {
        case search, privateTab = "private", bookmarks, tabs

        var url: URL { URL(string: "\(WidgetLink.scheme)://\(rawValue)")! }
    }

    static func destination(for url: URL) -> Destination? {
        guard url.scheme?.lowercased() == scheme, let host = url.host?.lowercased() else { return nil }
        return Destination(rawValue: host)
    }
}
