import BridgeCore
import Foundation
import XCTest

final class SeratoProfileTests: XCTestCase {
    func testPresetHasMatchingInputAndCueFeedbackForEveryDeckSlot() throws {
        let xml = try XMLDocument(xmlString: SeratoProfile.xml())
        let controls = try xml.nodes(forXPath: "/midi/control")
        XCTAssertEqual(controls.count, SeratoProfile.actions.count + 16)
        XCTAssertLessThanOrEqual(SeratoProfile.actions.count, 128)
        for deck in 0..<2 {
            for slot in 0..<8 {
                let note = deck * 8 + slot
                let cue = try xml.nodes(forXPath: "/midi/control[@channel='9'][@control='\(note)']")
                XCTAssertEqual(cue.count, 1)
                let attributes = "[@deck_id='\(deck)'][@slot_id='\(slot)']"
                XCTAssertEqual(try cue[0].nodes(forXPath: "userio[@event='click']/cue_point" + attributes).count, 1)
                XCTAssertEqual(try cue[0].nodes(forXPath: "userio[@event='output']/cue_point_set" + attributes).count, 1)
                XCTAssertEqual(try xml.nodes(forXPath: "/midi/control[@channel='10'][@control='\(note)']/userio/cue_point_delete" + attributes).count, 1)
            }
        }
    }

    func testSeratoCueRoutingAndDeleteAcrossBothDecks() {
        let layout = SeratoProfile.makeLayout()
        var router = PadRouter(layout: layout, software: .serato)
        XCTAssertEqual(router.route(.init(status: 0x90, number: 81, value: 127)), [[0x98, 0, 127]])
        XCTAssertEqual(router.route(.init(status: 0x80, number: 81, value: 0)), [[0x88, 0, 0]])
        XCTAssertEqual(router.route(.init(status: 0xB0, number: 19, value: 127)), [])
        XCTAssertEqual(router.route(.init(status: 0x90, number: 85, value: 127)), [[0x99, 8, 127]])
        XCTAssertEqual(router.route(.init(status: 0x80, number: 85, value: 0)), [[0x89, 8, 0]])
        var rekordbox = PadRouter(layout: layout)
        XCTAssertEqual(rekordbox.route(.init(status: 0x90, number: 81, value: 127)), [])
    }

    func testSeratoFeedbackUpdatesPadLightsAndCounts() {
        var engine = BridgeEngine(layout: SeratoProfile.makeLayout(), colorBoost: true, software: .serato)
        XCTAssertNil(engine.cueCounts)
        engine.receiveFeedback([
            .init(status: 0x98, number: 8, value: 127),
            .init(status: 0x98, number: 16, value: 127),
            .init(status: 0x98, number: 17, value: 0),
        ])
        XCTAssertEqual(engine.cueCounts, [0, 1])
        XCTAssertEqual(engine.lights()[85], .rgb([127, 127, 127]))
        XCTAssertEqual(engine.lights()[41], .rgb([0, 127, 0]))
        XCTAssertEqual(engine.lights()[42], .flashing(9))
        engine.receiveFeedback([.init(status: 0x88, number: 8, value: 0)])
        XCTAssertEqual(engine.cueCounts, [0, 0])
        XCTAssertEqual(engine.lights()[85], .rgb([4, 4, 4]))
    }
}
