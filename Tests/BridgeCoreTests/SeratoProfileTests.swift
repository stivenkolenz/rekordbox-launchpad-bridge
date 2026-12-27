import BridgeCore
import Foundation
import XCTest

final class SeratoProfileTests: XCTestCase {
    func testPresetHasMatchingInputAndCueFeedbackForEveryDeckSlot() throws {
        let xml = try XMLDocument(xmlString: SeratoProfile.xml())
        let controls = try xml.nodes(forXPath: "/midi/control")
        XCTAssertEqual(controls.count, SeratoProfile.actions.count + 16)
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

extension SeratoProfileTests {
    func testNativeStemKeyEffectsAndSamplerMappingSchema() throws {
        let xml = try XMLDocument(xmlString: SeratoProfile.xml())
        XCTAssertEqual(
            SeratoProfile.actions.count,
            Set(SeratoProfile.actions.map(\.id)).count
        )
        let control = "/midi/control[@channel='9']"
        for path in [
            "[@control='16']/userio[@event='output']/codfather_st[@deck_set='Default'][@slot_id='0']",
            "[@control='20']/userio[@event='click']/codfather_fx[@deck_set='Default'][@slot_id='0']",
            "[@control='32']/userio[@event='click']/key_shift/translation[@static_value='Up']",
            "[@control='33']/userio[@event='click']/key_shift/translation[@static_value='Down']",
            "[@control='76']/userio[@event='click']/effect_level_1_slot_enable[@deck_set='DJ Effects'][@slot_id='1']",
            "[@control='83']/userio[@event='output']/sample_player_slot_play[@deck_set='Sample Player'][@deck_id='1'][@slot_id='1']",
        ] {
            XCTAssertEqual(try xml.nodes(forXPath: control + path).count, 1, path)
        }
    }
}

extension SeratoProfileTests {
    func testExpandedPresetKeepsOldCommandsAndUsesASeparateChannel() throws {
        let xml = try XMLDocument(xmlString: SeratoProfile.xml())
        let controls = try xml.nodes(forXPath: "/midi/control").compactMap { $0 as? XMLElement }
        let addresses = controls.map {
            [$0.attribute(forName: "channel")?.stringValue, $0.attribute(forName: "control")?.stringValue]
        }
        XCTAssertEqual(addresses.count, Set(addresses).count)
        XCTAssertEqual(try xml.nodes(forXPath: "/midi/control[@channel='9'][@control='0']/userio/cue_point").count, 1)
        XCTAssertEqual(try xml.nodes(forXPath: "/midi/control[@channel='9'][@control='118']/userio[@event='click']/loop_out").count, 1)
        XCTAssertEqual(try xml.nodes(forXPath: "/midi/control[@channel='11'][@control='24']/userio/sample_player_slot_stop/translation[@static_value='Stop']").count, 1)
        XCTAssertEqual(try xml.nodes(forXPath: "/midi/control[@channel='11'][@control='80']/userio/effect_bank_channel_assign/translation[@behaviour='multi_toggle']").count, 1)

        var layout = SeratoProfile.makeLayout()
        layout.layers[0].bindings[81] = .serato(152)
        var router = PadRouter(layout: layout, software: .serato)
        XCTAssertEqual(router.route(.init(status: 0x90, number: 81, value: 127)), [[0x9A, 24, 127]])
        XCTAssertEqual(router.route(.init(status: 0x80, number: 81, value: 0)), [[0x8A, 24, 0]])
    }
}
