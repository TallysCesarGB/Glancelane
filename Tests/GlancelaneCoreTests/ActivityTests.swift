import XCTest
@testable import GlancelaneCore

final class ActivityTests: XCTestCase {
    private let account = Account(baseURL: URL(string: "https://gitlab.com")!, username: "ana.dev")
    private let since = Activity.date("2026-01-10T12:00:00Z")!

    private func item(author: String = "ana.dev", assignee: String? = nil,
                      created: String = "2026-01-01T09:00:00.000Z") throws -> ActivityItem {
        let assignees = assignee.map { #"[{"username":"\#($0)","name":"X"}]"# } ?? "[]"
        return try decode("""
        {"iid":7,"project_id":3,"title":"Corrigir login","web_url":"https://gitlab.com/g/app/-/issues/7",
         "created_at":"\(created)","user_notes_count":1,"author":{"username":"\(author)","name":"Bia"},
         "assignees":\(assignees),"references":{"full":"g/app#7"}}
        """)
    }

    private func note(_ id: Int, _ body: String, by user: String = "bia", system: Bool = false,
                      at date: String = "2026-01-10T12:30:00.123Z") throws -> ActivityNote {
        try decode("""
        {"id":\(id),"body":"\(body)","system":\(system),"created_at":"\(date)",
         "author":{"username":"\(user)","name":"Bia"}}
        """)
    }

    private func decode<T: Decodable>(_ json: String) throws -> T {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return try decoder.decode(T.self, from: Data(json.utf8))
    }

    private func alerts(_ item: ActivityItem, _ notes: [ActivityNote] = [],
                        kind: Activity.Kind = .issue, mine: [String] = ["ana.dev", "ana-work"]) -> [ActivityAlert] {
        Activity.alerts(kind: kind, item: item, notes: notes, account: account, mine: mine, since: since)
    }

    // MARK: Comentários

    func testOnlyNewCommentsFromOthersAlert() throws {
        let result = alerts(try item(), [
            try note(1, "Pode revisar?"),
            try note(2, "Meu próprio comentário", by: "Ana.Dev"),
            try note(6, "Pela minha outra conta", by: "ana-work"),
            try note(3, "added ~123 label", system: true),
            try note(4, "Antigo", at: "2026-01-10T11:59:59Z")
        ])
        XCTAssertEqual(result.map(\.id), ["note-gitlab.com-1"])
        XCTAssertEqual(result[0].title, "Bia comentou em uma issue")
        XCTAssertEqual(result[0].subtitle, "g/app#7 · Corrigir login")
        XCTAssertEqual(result[0].body, "Pode revisar?")
        XCTAssertEqual(result[0].webURL.absoluteString, "https://gitlab.com/g/app/-/issues/7#note_1")
    }

    func testMergeRequestCommentCarriesItsKeyAndLinkSurvives() throws {
        let alert = try XCTUnwrap(alerts(try item(), [try note(9, "Ok")], kind: .mergeRequest).first)
        XCTAssertEqual(alert.mrKey, "\(account.id.uuidString)/g/app#7")
        let link = DeepLink(alert.webURL, mrKey: alert.mrKey)
        XCTAssertEqual(DeepLink(link.url, allowedHosts: ["gitlab.com"]), link)
        XCTAssertNil(DeepLink(link.url, allowedHosts: ["example.com"]))
    }

    func testLongCommentIsShortened() throws {
        let body = try XCTUnwrap(alerts(try item(), [try note(1, String(repeating: "a", count: 500))]).first).body
        XCTAssertEqual(body.count, 201)
    }

    // MARK: Atribuição

    func testAssignmentAlertsOnceWithWhoAssigned() throws {
        let result = alerts(try item(assignee: "ana.dev"), [try note(5, "assigned to @ana.dev", system: true)])
        XCTAssertEqual(result.map(\.id), ["assigned-gitlab.com-ana.dev-5"])
        XCTAssertEqual(result[0].title, "Bia atribuiu uma issue a @ana.dev")
        XCTAssertEqual(result[0].body, "Corrigir login")
    }

    func testIssueCreatedAlreadyAssigned() throws {
        let new = "2026-01-10T12:10:00Z"
        XCTAssertEqual(alerts(try item(author: "bia", assignee: "ana.dev", created: new)).count, 1)
        XCTAssertTrue(alerts(try item(author: "ana.dev", assignee: "ana.dev", created: new)).isEmpty)
        XCTAssertTrue(alerts(try item(author: "bia", assignee: "caio", created: new)).isEmpty)
        XCTAssertTrue(alerts(try item(author: "bia", assignee: "ana.dev")).isEmpty)
    }

    func testAssigningMyselfDoesNotAlert() throws {
        let notes = [try note(5, "assigned to @ana.dev", by: "ana.dev", system: true)]
        XCTAssertTrue(alerts(try item(author: "bia", assignee: "ana.dev", created: "2026-01-10T12:10:00Z"), notes).isEmpty)
    }

    func testAssignmentText() {
        XCTAssertTrue(Activity.assigns("assigned to @bia, @caio, and @ana.dev", to: "ana.dev"))
        XCTAssertTrue(Activity.assigns("assigned to @ana.dev and unassigned @bia", to: "Ana.Dev"))
        XCTAssertFalse(Activity.assigns("assigned to @bia and unassigned @ana.dev", to: "ana.dev"))
        XCTAssertFalse(Activity.assigns("unassigned @ana.dev", to: "ana.dev"))
        XCTAssertFalse(Activity.assigns("assigned to @ana.dev2", to: "ana.dev"))
    }

    // MARK: Estado

    func testWindowNeverGoesBeforeStartNorPastOneDay() {
        var state = ActivityState(start: since)
        XCTAssertEqual(state.since(now: since.addingTimeInterval(60)), since)
        state.checked = since.addingTimeInterval(3600)
        XCTAssertEqual(state.since(now: since.addingTimeInterval(3700)), since.addingTimeInterval(3300))
        let later = since.addingTimeInterval(10 * 86400)
        XCTAssertEqual(state.since(now: later), later.addingTimeInterval(-86400))
    }

    func testDeliveredAlertIsNotRepeated() throws {
        let alert = try XCTUnwrap(alerts(try item(), [try note(1, "Oi")]).first)
        var state = ActivityState(start: since)
        XCTAssertTrue(state.isNew(alert))
        state.record(alert)
        let restored = try JSONDecoder().decode(ActivityState.self, from: JSONEncoder().encode(state))
        XCTAssertFalse(restored.isNew(alert))
    }
}
