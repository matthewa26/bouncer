import XCTest
import Foundation
import BouncerCore
@testable import BouncerRules

/// ticket-reference: ticket IDs in the formats `patterns` lists, anywhere in any file, off until configured.
final class TicketReferenceRuleTests: XCTestCase {
    private let jira: [String: RuleParameterValue] = ["patterns": .stringList(["\\b(?:PAY|OPS)-[0-9]+\\b"])]

    private func findings(_ contents: String, _ language: Language = .typescript,
                          parameters: [String: RuleParameterValue]? = nil, enabling: Bool = true) -> [Finding] {
        RuleTestSupport.findings(contents, language, rule: "ticket-reference", path: "/repo/src/a",
                                 enabling: enabling, parameters: parameters ?? jira)
    }

    func testFlagsTicketIDsInCommentsStringsAndCode() {
        let code = """
        // PAY-412: round before converting
        const total = round(order.subtotal);
        throw new Error("blocked on OPS-7");
        const flag = flags.OPS_99 ?? flags["PAY-8"];
        """
        let found = findings(code)
        XCTAssertEqual(found.map(\.line), [1, 3, 4])
        XCTAssertEqual(found.first?.message,
                       "`PAY-412` references a ticket; say in the code what it needs, "
                       + "and keep the ticket in the commit message.")
    }

    func testMatchesOnlyTheConfiguredFormats() {
        let code = """
        // UTF-8 and SHA-256, PAYX-1, and XPAY-2 aren't tickets here
        // see ABC-12
        """
        XCTAssertEqual(findings(code).map(\.line), [])
    }

    func testListsEachTicketOnceAndInOrderAcrossPatterns() {
        let parameters: [String: RuleParameterValue] = ["patterns": .stringList(["\\bPAY-[0-9]+\\b", "#[0-9]+\\b"])]
        let found = findings("# PAY-3 and #12, then PAY-3 again and PAY-4", .python, parameters: parameters)
        XCTAssertEqual(found.map(\.message).map { $0.components(separatedBy: "`")[1] }, ["PAY-3", "#12", "PAY-4"])
    }

    func testReadsNonProgramFiles() {
        XCTAssertEqual(findings("Fixed in PAY-9.\n", .other("md")).map(\.line), [1])
    }

    func testDoesNothingUntilConfigured() {
        XCTAssertEqual(findings("// PAY-1", parameters: [:], enabling: false), [])
        XCTAssertEqual(findings("// PAY-1", parameters: [:]), [])
    }

    func testIgnoresAnInvalidPattern() {
        let parameters: [String: RuleParameterValue] = ["patterns": .stringList(["(unclosed", "\\bPAY-[0-9]+\\b"])]
        XCTAssertEqual(findings("// PAY-1", parameters: parameters).map(\.line), [1])
    }
}
