import XCTest
@testable import GitTreeCore

final class BookmarkGroupPersistenceTests: XCTestCase {
    func testBookmarkGroupRoundTripAndLegacyDecode() throws {
        var state = PersistedState()
        let group = BookmarkGroup(name: "工作项目")
        state.bookmarkGroups = [group]
        state.bookmarks = [Bookmark(path: "/tmp/repo", name: "repo", groupID: group.id)]

        let data = try JSONEncoder().encode(state)
        let decoded = try JSONDecoder().decode(PersistedState.self, from: data)
        XCTAssertEqual(decoded.bookmarkGroups, [group])
        XCTAssertEqual(decoded.bookmarks.first?.groupID, group.id)

        var legacy = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        legacy.removeValue(forKey: "bookmarkGroups")
        if var bookmarks = legacy["bookmarks"] as? [[String: Any]] {
            for index in bookmarks.indices { bookmarks[index].removeValue(forKey: "groupID") }
            legacy["bookmarks"] = bookmarks
        }
        let legacyData = try JSONSerialization.data(withJSONObject: legacy)
        let legacyDecoded = try JSONDecoder().decode(PersistedState.self, from: legacyData)
        XCTAssertTrue(legacyDecoded.bookmarkGroups.isEmpty)
        XCTAssertNil(legacyDecoded.bookmarks.first?.groupID)
    }
}