// Run with python3 -m unittest discover -s tools/tests
@MainActor func checkBookmarks() throws {
    let a = Bookmark(title: "A", url: "https://a.test")
    let b = Bookmark(title: "B", url: "https://b.test")
    let c = Bookmark(title: "C", url: "https://c.test")
    let folder = Bookmark(title: "Folder", children: [a, b])
    let key = "bookmarks"
    func data(_ nodes: [Bookmark]) throws -> Data { try JSONEncoder().encode(nodes) }
    func change(_ nodes: [Bookmark]) throws -> BookmarkSync.Change {
        try .init(key: key, data: data(nodes), at: .now)
    }

    // Deleting the only site or a small folder should stick. Losing a
    // whole collection still invokes the same protection as on the Mac.
    for tree in [[a], [folder], [a, b], [Bookmark(title: "Many", children: [a, b, c])]] {
        var sync = BookmarkSync(agreed: [key: try data(tree)])
        let result = try sync.receive([change([])], local: tree, localDate: .distantPast)
        precondition(result == (tree == [a] || tree == [folder] ? [] : tree))
    }

    var damaged = BookmarkSync(agreed: [key: Data(), "bookmarks.2": try data([b])])
    let recovered = try damaged.receive([change([c])], local: [a, b], localDate: .distantPast)
    precondition(Set(recovered) == [a, b, c])

    var gap = BookmarkSync(agreed: [key: try data([a])])
    let third = BookmarkSync.Change(key: "bookmarks.3", data: try data([c]), at: .now)
    do {
        _ = try gap.receive([third], local: [a, b], localDate: .distantPast)
        preconditionFailure("An incomplete batch must wait for the rest of the fetch")
    } catch BookmarkSync.Failure.incomplete {}
    let healed = try gap.receive([third], local: [a, b], localDate: .distantPast, settled: true)
    precondition(Set(healed) == [a, b, c] && !BookmarkSync.whole(gap.agreed))

    let overlap = [key: try data([a, b]), "bookmarks.2": try data([b, c])]
    precondition(BookmarkSync.says(overlap, [a, b, c]))
    var upload = BookmarkSync(agreed: [key: try data([a, b]), "bookmarks.2": try data([c])])
    upload.saved(key, try data([a]), sending: [key: try data([a]), "bookmarks.2": try data([b, c])])
    precondition(upload.half == true)
    let merged = try upload.receive([change([b])], local: [a, b, c], localDate: .distantPast)
    precondition(Set(merged) == [a, b, c])

    var upgraded = BookmarkSync(agreed: [key: try data([a, b])], unsure: true)
    let kept = try upgraded.receive([change([b])], local: [a, b], localDate: .distantPast)
    precondition(Set(kept) == [a, b] && upgraded.unsure == nil)

    var twin = b
    twin.id = a.id
    let pair = BookmarkSync.distinct([a, twin])
    precondition(pair[0] == a && pair[1].id != a.id && pair == BookmarkSync.distinct([a, twin]))
}
try await checkBookmarks()
