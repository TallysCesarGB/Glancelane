import XCTest
@testable import GlancelaneCore

/// Percorre a consulta inteira com um GitLab simulado, sem rede.
final class ActivityClientTests: XCTestCase {
    private let account = Account(baseURL: URL(string: "https://gitlab.com")!, username: "ana")
    private let since = Activity.date("2026-01-10T12:00:00Z")!

    private func client(token: String = "ok") -> GitLabClient {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [FakeGitLab.self]
        return GitLabClient(baseURL: account.baseURL, token: token, session: URLSession(configuration: configuration))
    }

    func testCollectsEveryScopeWithoutRepeating() async throws {
        let result = try await client().activity(account: account, mine: ["ana"], since: since)
        let alerts = result.alerts
        // A issue 1 aparece como minha e como atribuída; o MR 6 responde 403 e não vale tentar de novo.
        XCTAssertTrue(result.isComplete)
        XCTAssertEqual(alerts.map(\.id).sorted(),
                       ["assigned-gitlab.com-ana-10", "note-gitlab.com-21", "note-gitlab.com-51"])
        XCTAssertEqual(alerts.first { $0.id.hasSuffix("51") }?.mrKey, "\(account.id.uuidString)/g/app!5")
        XCTAssertEqual(alerts.first { $0.id.hasSuffix("21") }?.body, "veja isto")
    }

    func testOneFailureKeepsTheOtherAlertsAndAsksForRetry() async throws {
        let result = try await client(token: "ok-with-500").activity(account: account, mine: ["ana"], since: since)
        XCTAssertFalse(result.isComplete)
        XCTAssertEqual(result.alerts.map(\.id).sorted(), ["assigned-gitlab.com-ana-10", "note-gitlab.com-21"])
    }

    func testReadsNotesUntilTheStartOfThePeriod() async throws {
        let result = try await client(token: "ok-many").activity(account: account, mine: ["ana"], since: since)
        XCTAssertTrue(result.alerts.contains { $0.id == "assigned-gitlab.com-ana-10" })
        XCTAssertEqual(result.alerts.filter { $0.title.contains("issue") && $0.id.hasPrefix("note") }.count, 101)
    }

    func testServerTimeComesFromTheResponse() async throws {
        let time = try await client().serverTime()
        XCTAssertEqual(time, Activity.date("2026-01-10T12:45:00Z"))
    }

    func testInvalidTokenFails() async {
        do {
            _ = try await client(token: "expired").activity(account: account, mine: ["ana"], since: since)
            XCTFail("deveria falhar")
        } catch GitLabError.unauthorized {
        } catch { XCTFail("\(error)") }
    }
}

private final class FakeGitLab: URLProtocol {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        let (status, body) = answer()
        let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil,
                                       headerFields: ["Date": "Sat, 10 Jan 2026 12:45:00 GMT"])!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }

    private func answer() -> (Int, String) {
        let token = request.value(forHTTPHeaderField: "Authorization") ?? ""
        guard token.hasPrefix("Bearer ok") else { return (401, "{}") }
        let parts = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)!
        let query = Dictionary(uniqueKeysWithValues: (parts.queryItems ?? []).map { ($0.name, $0.value ?? "") })
        let path = parts.path.replacingOccurrences(of: "/api/v4/", with: "")
        if ["issues", "merge_requests"].contains(path), query["updated_after"] != "2026-01-10T12:00:00Z" {
            return (400, "{}")
        }
        switch (path, query["scope"]) {
        case ("issues", "assigned_to_me"): return (200, "[\(item(1, "issues", "#", assignee: "ana"))]")
        case ("issues", "created_by_me"):
            return (200, "[\(item(1, "issues", "#", assignee: "ana")),\(item(2, "issues", "#"))]")
        case ("merge_requests", "all") where query["reviewer_username"] == "ana":
            return (200, "[\(item(5, "merge_requests", "!"))]")
        case ("merge_requests", "created_by_me"): return (200, "[\(item(6, "merge_requests", "!"))]")
        case ("merge_requests", "assigned_to_me"): return (200, "[]")
        case ("user", _): return (200, "{}")
        case ("projects/3/merge_requests/5/notes", _) where token.hasSuffix("500"): return (500, "{}")
        case ("projects/3/issues/1/notes", _) where token.hasSuffix("many"):
            // Cem comentários novos escondem a atribuição na segunda página.
            if query["page"] == "2" { return (200, "[\(note(10, "assigned to @ana", "bia", system: true))]") }
            return (200, "[\((100..<200).map { note($0, "Oi", "bia") }.joined(separator: ","))]")
        case ("projects/3/issues/1/notes", _): return (200, "[\(note(10, "assigned to @ana", "bia", system: true))]")
        case ("projects/3/issues/2/notes", _):
            return (200, "[\(note(21, #"veja\n\nisto"#, "bia")),\(note(22, "eu", "ana"))]")
        case ("projects/3/merge_requests/5/notes", _): return (200, "[\(note(51, "Ok", "bia"))]")
        case ("projects/3/merge_requests/6/notes", _): return (403, "{}")
        default: return (404, "{}")
        }
    }

    private func item(_ iid: Int, _ kind: String, _ mark: String, assignee: String? = nil) -> String {
        let assignees = assignee.map { #"[{"username":"\#($0)","name":"Ana"}]"# } ?? "[]"
        return """
        {"iid":\(iid),"project_id":3,"title":"T","web_url":"https://gitlab.com/g/app/-/\(kind)/\(iid)",
         "created_at":"2026-01-01T09:00:00.000Z","author":{"username":"bia","name":"Bia"},
         "assignees":\(assignees),"references":{"full":"g/app\(mark)\(iid)"}}
        """
    }

    private func note(_ id: Int, _ body: String, _ user: String, system: Bool = false) -> String {
        """
        {"id":\(id),"body":"\(body)","system":\(system),"created_at":"2026-01-10T12:30:00.000Z",
         "author":{"username":"\(user)","name":"\(user)"}}
        """
    }
}
