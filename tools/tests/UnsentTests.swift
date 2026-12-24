// Run with python3 -m unittest discover -s tools/tests
func checkUnsent() throws {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let held: Set = ["pins.a", "settings", "bookmarks"]

    // The bug: refused once, a record is offered again until it is in.
    var unsent = Unsent()
    unsent.queued("pins.a")
    precondition(unsent.due(now: now, pending: ["pins.a"], held: held) == [], "still waiting in the engine")
    unsent.refuse("pins.a")
    precondition(unsent.due(now: now, pending: [], held: held) == ["pins.a"])
    precondition(unsent.due(now: now + 899, pending: [], held: held) == [], "not at every return to the app")
    precondition(unsent.due(now: now + 900, pending: [], held: held) == ["pins.a"])
    precondition(unsent.due(now: now + 900 + 1799, pending: [], held: held) == [])
    precondition(unsent.due(now: now + 900 + 1800, pending: [], held: held) == ["pins.a"])

    // Another record going up doesn't settle the one refused.
    unsent.queued("settings")
    unsent.confirmed("settings")
    precondition(unsent.refused == ["pins.a"] && unsent.keys == ["pins.a"])

    // Once in, it is settled, and the next one doesn't wait hours.
    unsent.refuse("bookmarks")
    unsent.confirmed("pins.a")
    precondition(unsent.due(now: now + 900 + 1800 + 900, pending: [], held: held) == ["bookmarks"])

    // One no longer held here is never offered.
    var gone = Unsent(["pins.b"])
    precondition(gone.due(now: now, pending: [], held: held) == [])

    precondition(Unsent.wait(0) == 900 && Unsent.wait(1) == 900 && Unsent.wait(2) == 1800 && Unsent.wait(50) == 4 * 3600)

    // Kept across a quit, which starts the wait over.
    var kept = try JSONDecoder().decode(Unsent.self, from: JSONEncoder().encode(unsent))
    precondition(kept.keys == ["bookmarks"] && kept.refused.isEmpty)
    precondition(kept.due(now: now, pending: [], held: held) == ["bookmarks"])

    // A file from before: what is newer than the server's copy, or never got there.
    let some = Data("[1]".utf8), none = Data("[]".utf8)
    let old = Unsent.before(
        values: ["device.me": some, "device.mac": some, "spaces": some, "settings": some, "pins.a": some,
                 "pins.b": none, "bookmarks": some, "bookmarks.2": some],
        at: ["settings": now, "pins.a": now, "bookmarks": now], device: "me"
    ) { ["settings": now + 1, "pins.a": now - 1, "bookmarks": now + 1][$0] }
    precondition(old.keys == ["device.me", "pins.a", "bookmarks.2"], "\(old.keys)")
}
try checkUnsent()
