import XCTest
@testable import GlancelaneCore

final class CoreTests: XCTestCase {
    private let board = Demo.board(for: Demo.projects[0])
    private func bay(_ title: String) -> Bay { board.bays.first { $0.title == title }! }
    private func issue(_ iid: Int) -> Issue { board.issues.first { $0.iid == iid }! }

    // MARK: Board

    func testDefaultBaysAreOpenInProgressAndReview() {
        XCTAssertEqual(board.defaultBayIDs, ["open", "label:status::In progress", "label:status::Review"])
    }

    func testMoveSwapsOnlyTheBoardLabel() {
        let change = board.change(for: issue(28), to: bay("Review"))
        XCTAssertEqual(change, IssueChange(add: ["status::Review"], remove: ["status::In progress"]))
        var moved = board
        moved.apply(change, to: 28)
        XCTAssertTrue(moved.issues(in: bay("Review"), mineOnly: true).contains { $0.iid == 28 })
        XCTAssertFalse(moved.issues(in: bay("In progress"), mineOnly: true).contains { $0.iid == 28 })
        XCTAssertTrue(moved.issues.first { $0.iid == 28 }!.labels.contains { $0.name == "backend" })
    }

    func testClosedIssueReopensWhenMoved() {
        XCTAssertEqual(board.change(for: issue(17), to: bay("Open")).stateEvent, "reopen")
        XCTAssertEqual(board.change(for: issue(17), to: bay("Review")),
                       IssueChange(add: ["status::Review"], stateEvent: "reopen"))
        XCTAssertEqual(board.change(for: issue(28), to: bay("Closed")).stateEvent, "close")
    }

    func testMovingToSameBayChangesNothing() {
        XCTAssertTrue(board.change(for: issue(24), to: bay("Review")).isEmpty)
    }

    func testMineFilter() {
        XCTAssertTrue(board.issues(in: bay("Waiting"), mineOnly: true).isEmpty)
        XCTAssertEqual(board.issues(in: bay("Waiting"), mineOnly: false).map(\.iid), [20])
    }

    // MARK: Merge requests

    func testOwnerSections() {
        XCTAssertEqual(MRSection.forOwner(reviewers: []), .yours)
        XCTAssertEqual(MRSection.forOwner(reviewers: [.unreviewed, .approved]), .waitingApprovals)
        XCTAssertEqual(MRSection.forOwner(reviewers: [.approved, .reviewed]), .returned)
        XCTAssertEqual(MRSection.forOwner(reviewers: [.approved, .approved]), .approvedByOthers)
    }

    func testReviewerSections() {
        XCTAssertEqual(MRSection.forReviewer(myState: .unreviewed), .reviewRequested)
        XCTAssertEqual(MRSection.forReviewer(myState: .requestedChanges), .waitingAuthor)
        XCTAssertEqual(MRSection.forReviewer(myState: .approved), .approvedByYou)
    }

    func testBadgeCountsOnlyNewCommentsAfterOpening() {
        let mr = Demo.mergeRequests[0]
        XCTAssertEqual(mr.news(seenNotes: nil), 3)
        XCTAssertEqual(mr.news(seenNotes: 3), 0)
        XCTAssertEqual(mr.news(seenNotes: 1), 2)
    }

    func testDecodesGraphQLNode() throws {
        let json = """
        {"iid":"8","title":"Fix path","draft":false,"webUrl":"https://gitlab.com/a/b/-/merge_requests/8",
         "updatedAt":"2025-12-19T10:00:00Z","detailedMergeStatus":"MERGEABLE","userNotesCount":4,
         "resolvableDiscussionsCount":3,"resolvedDiscussionsCount":1,"project":{"fullPath":"a/b"},
         "diffStatsSummary":{"additions":16,"deletions":3},
         "reviewers":{"nodes":[{"username":"ana","mergeRequestInteraction":{"reviewState":"UNREVIEWED"}}]}}
        """
        let node = try JSONDecoder().decode(GitLabClient.MRNode.self, from: Data(json.utf8))
        let mr = node.model(accountID: UUID(), section: .forOwner(reviewers: node.reviewStates), myState: nil)
        XCTAssertEqual(mr.section, .waitingApprovals)
        XCTAssertEqual(mr.status, .readyToMerge)
        XCTAssertEqual(mr.unresolvedThreads, 2)
        XCTAssertEqual(mr.projectName, "b")
    }

    func testPagerFitsHeightAndKeepsEveryItem() {
        let items = (0..<9).map { _ in Demo.mergeRequests[0] }
        let groups = [MRGroup(section: .returned, items: items), MRGroup(section: .yours, items: [])]
        let pages = MRPager.pages(groups, height: 200)
        for page in pages {
            let height = page.reduce(0) { $0 + MRPager.headerHeight + Double($1.items.count) * MRPager.rowHeight }
            XCTAssertLessThanOrEqual(height, 200)
        }
        XCTAssertEqual(pages.flatMap { $0 }.reduce(0) { $0 + $1.items.count }, 9)
    }

    // MARK: Filtros

    private func filtered(_ change: (inout IssueFilter) -> Void) -> [Int] {
        var filter = IssueFilter()
        change(&filter)
        return board.issues.filter(filter.matches).map(\.iid).sorted()
    }

    func testFilterCombinesFields() {
        XCTAssertEqual(filtered { _ in }.count, board.issues.count)
        XCTAssertEqual(filtered { $0.labels = ["backend", "status::Review"] }, [22])
        XCTAssertEqual(filtered { $0.assignee = "bia" }, [20])
        XCTAssertEqual(filtered { $0.author = "ana" }, [17, 31])
        XCTAssertEqual(filtered { $0.assignee = IssueFilter.none }, [])
        XCTAssertEqual(filtered { $0.author = "bia"; $0.milestone = "v1.0" }, [24, 28])
        XCTAssertEqual(filtered { $0.milestone = IssueFilter.none }, [17, 20, 22])
    }

    func testFilterOptionsAndToggle() {
        XCTAssertEqual(board.options(.author).map(\.title), ["Ana", "Bia"])
        XCTAssertEqual(board.options(.assignee).first?.value, IssueFilter.none)
        XCTAssertEqual(board.options(.label).first?.title, "backend")
        XCTAssertEqual(board.options(.milestone).map(\.title), ["Nenhum", "v1.0"])
        var filter = IssueFilter()
        for field in FilterField.allCases {
            filter.toggle(field, "x")
            XCTAssertTrue(filter.isOn(field, "x"))
        }
        XCTAssertEqual(filter.count, 4)
        FilterField.allCases.forEach { filter.toggle($0, "x") }
        XCTAssertTrue(filter.isEmpty)
    }

    func testFilterTextIgnoresAccentsAndFindsNumber() {
        XCTAssertEqual(filtered { $0.text = "regiao" }, [28])
        XCTAssertEqual(filtered { $0.text = "#24" }, [24])
    }

    // MARK: Navegação e contas

    func testSelectingProjectOpensBoard() {
        var state = DeckState()
        state.reduce(.select(projectID: "x"))
        XCTAssertEqual(state.screen, .board)
        XCTAssertEqual(state.projectID, "x")
        state.reduce(.show(.projects))
        XCTAssertFalse(state.movingDown)
    }

    func testFixedScreenTravelsInDeckName() {
        for screen in DeckScreen.allCases {
            XCTAssertEqual(DeckScreen(fixedIn: DeckScreen.deckName("widget-large", fixedOn: screen)), screen)
        }
        XCTAssertNil(DeckScreen(fixedIn: DeckScreen.deckName("widget-large", fixedOn: nil)))
    }

    func testActionsSurviveEncoding() throws {
        let actions: [DeckAction] = [.show(.mergeRequests), .move(issue: 3, bayID: "label:a::b"), .open(.move(issue: 3))]
        for action in actions {
            XCTAssertEqual(try JSONDecoder().decode(DeckAction.self, from: JSONEncoder().encode(action)), action)
        }
    }

    func testServerNormalization() {
        XCTAssertEqual(Account.normalizedURL(" GitLab.com/ ")?.absoluteString, "https://gitlab.com")
        XCTAssertEqual(Account.normalizedURL("https://exemplo.br/gitlab/")?.absoluteString, "https://exemplo.br/gitlab")
        XCTAssertNil(Account.normalizedURL("http://gitlab.com"))
        XCTAssertNil(Account.normalizedURL("https://user:pass@gitlab.com"))
        XCTAssertNil(Account.normalizedURL(""))
    }

    func testDeepLinkRejectsUnknownHosts() {
        let page = URL(string: "https://gitlab.com/a/b/-/issues/1?x=1&y=2")!
        let link = DeepLink(page, mrKey: "id/a/b!1")
        XCTAssertEqual(DeepLink(link.url, allowedHosts: ["gitlab.com"]), link)
        XCTAssertNil(DeepLink(link.url, allowedHosts: ["git.exemplo.br"]))
        XCTAssertNil(DeepLink(DeepLink(URL(string: "http://gitlab.com")!).url, allowedHosts: ["gitlab.com"]))
    }
}
