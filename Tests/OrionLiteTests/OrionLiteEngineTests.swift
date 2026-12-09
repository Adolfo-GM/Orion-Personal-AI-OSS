// SPDX-License-Identifier: GPL-3.0-or-later

import XCTest
@testable import OrionLite

final class OrionLiteEngineTests: XCTestCase {
    func testSampleStarterRulesWorkOutOfTheBox() {
        let engine = OrionLiteEngine()

        let hiResult = engine.scoredReply(to: "hi", userName: "Alex")
        XCTAssertEqual(hiResult.confidence, 1.0, accuracy: 0.001)
        XCTAssertTrue(hiResult.text.contains("Alex"))

        let helloResult = engine.scoredReply(to: "hello")
        XCTAssertEqual(helloResult.confidence, 1.0, accuracy: 0.001)

        let hruResult = engine.scoredReply(to: "hru")
        XCTAssertEqual(hruResult.confidence, 1.0, accuracy: 0.001)

        let howAreYouResult = engine.scoredReply(to: "how are you?")
        XCTAssertEqual(howAreYouResult.confidence, 1.0, accuracy: 0.001)

        let thanksResult = engine.scoredReply(to: "thank you")
        XCTAssertEqual(thanksResult.confidence, 1.0, accuracy: 0.001)

        let byeResult = engine.scoredReply(to: "bye")
        XCTAssertEqual(byeResult.confidence, 1.0, accuracy: 0.001)

        let goodbyeResult = engine.scoredReply(to: "goodbye")
        XCTAssertEqual(goodbyeResult.confidence, 1.0, accuracy: 0.001)
    }

    func testCombinesMultipleMatchedRules() {
        let engine = OrionLiteEngine()
        let reply = engine.reply(to: "hi, how are you?")
        XCTAssertFalse(reply.isEmpty)
        XCTAssertTrue(reply.contains("?"))
    }

    func testCustomRuleInjection() {
        let engine = OrionLiteEngine(rules: [
            OrionLiteRule(phrases: ["status report"], words: [], responses: ["All systems nominal."])
        ])
        XCTAssertEqual(engine.reply(to: "give me a status report"), "All systems nominal.")
    }
}
