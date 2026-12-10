import XCTest
@testable import KaiClipCore

final class UpdateTests: XCTestCase {
    private func candidate(_ build: Int, _ tag: String) -> UpdateCandidate {
        UpdateCandidate(info: UpdateInfo(version: "1.0.\(build)", build: build), tag: tag)
    }

    func testNewerIsChosen() {
        let best = UpdateChooser.best(current: 10, candidates: [candidate(12, "latest")])
        XCTAssertEqual(best?.info.build, 12)
    }

    func testSameOrOlderIsIgnored() {
        XCTAssertNil(UpdateChooser.best(current: 12, candidates: [candidate(12, "latest")]))
        XCTAssertNil(UpdateChooser.best(current: 12, candidates: [candidate(9, "latest")]))
        XCTAssertNil(UpdateChooser.best(current: 12, candidates: []))
    }

    func testHighestOfStableAndBeta() {
        let best = UpdateChooser.best(current: 10, candidates: [candidate(13, "latest"), candidate(15, "beta")])
        XCTAssertEqual(best?.tag, "beta")
        XCTAssertEqual(best?.info.build, 15)

        let stableNewer = UpdateChooser.best(current: 10, candidates: [candidate(16, "latest"), candidate(15, "beta")])
        XCTAssertEqual(stableNewer?.tag, "latest")
    }

    func testDecodeVersionJSON() throws {
        let json = #"{"version":"1.0.21","build":21,"notes":"スクロールの修正"}"#
        let info = try JSONDecoder().decode(UpdateInfo.self, from: Data(json.utf8))
        XCTAssertEqual(info, UpdateInfo(version: "1.0.21", build: 21, notes: "スクロールの修正"))
    }

    func testDecodeWithoutNotes() throws {
        let json = #"{"version":"1.0.22","build":22}"#
        let info = try JSONDecoder().decode(UpdateInfo.self, from: Data(json.utf8))
        XCTAssertNil(info.notes)
    }
}
