import Foundation

/// The records changed here that iCloud hasn't confirmed.
///
/// What a record holds is kept as soon as it is offered, so it alone can't
/// say whether it ever got there: one iCloud refused (a full iCloud) looked
/// sent, and never went again. CKSyncEngine keeps a save it can retry by
/// itself (offline, iCloud busy) and drops any other. These are offered
/// again, after a fetch, with the date they had, so another device's newer
/// version stays. The same rules as the Mac's ICloudSync.
struct Unsent: Codable, Equatable {
    private(set) var keys: Set<String> = []

    /// The ones refused since launch, for the line in Settings to stay
    /// until they are in.
    private(set) var refused: Set<String> = []
    /// How many times records were offered again without one refused
    /// getting in, and when last.
    private var resends = 0
    private var last = Date.distantPast

    /// Only which records: the rest starts over at each launch.
    private enum CodingKeys: String, CodingKey { case keys }

    init(_ keys: Set<String> = []) { self.keys = keys }

    /// Changed here, on its way.
    mutating func queued(_ key: String) { keys.insert(key) }

    /// iCloud and this iPhone hold the same for `key`, or it is gone.
    mutating func confirmed(_ key: String) {
        keys.remove(key)
        // iCloud takes again what it refused: the others needn't wait long.
        if refused.remove(key) != nil { resends = 0 }
    }

    /// iCloud said no, and the engine won't try again.
    mutating func refuse(_ key: String) {
        keys.insert(key)
        refused.insert(key)
    }

    /// What to offer again now: neither waiting in the engine nor offered
    /// again too short a time ago.
    mutating func due(now: Date, pending: Set<String>, held: Set<String>) -> [String] {
        guard now.timeIntervalSince(last) >= Unsent.wait(resends) else { return [] }
        let lost = keys.intersection(held).subtracting(pending)
        guard !lost.isEmpty else { return [] }
        last = now
        resends += 1
        return lost.sorted()
    }

    /// 15 minutes, then twice as long each time, at most four hours: a
    /// record too big for iCloud is refused every time.
    static func wait(_ resends: Int) -> TimeInterval {
        min(900 * pow(2, Double(min(max(resends - 1, 0), 10))), 4 * 3600)
    }

    /// For a sync file from before this was kept: the records this iPhone
    /// may have written that iCloud never had, by the server's own date
    /// (`saved`; nil, never saved). One too many costs a save that changes
    /// nothing. Never an empty list, which goes up only when emptied by
    /// hand, and that isn't known here.
    static func before(values: [String: Data], at: [String: Date], device: String,
                       saved: (String) -> Date?) -> Unsent {
        Unsent(Set(values.compactMap { key, data in
            guard key == "device.\(device)" || key == "settings" || key.hasPrefix("pins.")
                    || key == "bookmarks" || key.hasPrefix("bookmarks."),
                  data != Data("[]".utf8) else { return nil }
            guard let saved = saved(key) else { return key }
            return (at[key] ?? .distantPast) > saved ? key : nil
        }))
    }
}
