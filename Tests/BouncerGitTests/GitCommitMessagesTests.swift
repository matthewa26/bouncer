import XCTest
import Foundation
@testable import BouncerGit

final class GitCommitMessagesTests: XCTestCase {
    func testReadsEveryMessageInARangeNewestFirst() throws {
        let root = try GitFixture.makeRepo()
        defer { try? FileManager.default.removeItem(at: root) }
        for message in ["first: start", "second: add a thing\n\nWith a body.\n\nCloses #1", "third: tidy"] {
            try GitFixture.run(["-c", "commit.gpgsign=false", "commit", "-q", "--allow-empty", "-m", message], in: root)
        }
        let messages = try XCTUnwrap(GitCommitMessages.messages(in: "HEAD~2..HEAD", repoRoot: root))
        XCTAssertEqual(messages.map(\.message), ["third: tidy\n", "second: add a thing\n\nWith a body.\n\nCloses #1\n"])
        XCTAssertEqual(messages.first?.hash, try GitFixture.run(["rev-parse", "HEAD"], in: root))
        XCTAssertNil(GitCommitMessages.messages(in: "no-such-ref..HEAD", repoRoot: root))
    }

    func testReadsTheCommentCharacterAndHooksDirectory() throws {
        let root = try GitFixture.makeRepo()
        defer { try? FileManager.default.removeItem(at: root) }
        XCTAssertNil(GitCommitMessages.commentCharacter(in: root))
        try GitFixture.run(["config", "core.commentChar", ";"], in: root)
        XCTAssertEqual(GitCommitMessages.commentCharacter(in: root), ";")
        try GitFixture.run(["config", "core.commentChar", "auto"], in: root)
        XCTAssertNil(GitCommitMessages.commentCharacter(in: root))
        let hooks = try XCTUnwrap(GitCommitMessages.hooksDirectory(in: root))
        XCTAssertEqual(hooks.resolvingSymlinksInPath().path,
                       root.appendingPathComponent(".git/hooks").resolvingSymlinksInPath().path)
        try GitFixture.run(["config", "core.hooksPath", "githooks"], in: root)
        XCTAssertEqual(GitCommitMessages.hooksDirectory(in: root)?.lastPathComponent, "githooks")
    }
}
