import BridgeCore
import Foundation
import XCTest

final class BridgeCoreTests: XCTestCase {
    func testLegacyLayoutAndSavedLayers() throws {
        var old = Array(repeating: 0, count: 64)
        for slot in 1...32 { old[slot] = slot }
        var layout = PadLayout.standard(legacy: old)
        XCTAssertEqual(layout.activeLayer.bindings[82], .standard(1))
        XCTAssertEqual(layout.activeLayer.bindings[19], .deleteCue)
        XCTAssertEqual(layout.activeLayer.bindings.count, 51)
        let second = PadLayout.emptyLayer(name: "Transport")
        layout.layers.append(second)
        layout.activeID = second.id
        XCTAssertEqual(try PadLayout.decodeSavedLayout(from: JSONEncoder().encode(layout)), layout)
    }

    func testHeldDeleteUsesShiftChannelUntilPadRelease() {
        var router = PadRouter(layout: .standard(legacy: nil))
        XCTAssertEqual(router.route(.init(status: 0xB0, number: 19, value: 127)), [])
        XCTAssertEqual(router.route(.init(status: 0x90, number: 81, value: 127)), [[0x91, 81, 127]])
        XCTAssertEqual(router.route(.init(status: 0xB0, number: 19, value: 0)), [])
        XCTAssertEqual(router.route(.init(status: 0x80, number: 81, value: 0)), [[0x81, 81, 0]])
    }

    func testSwitchingLayersReleasesHeldCuesAndIgnoresRepeatPress() {
        var layout = PadLayout.standard(legacy: nil)
        let next = PadLayout.emptyLayer(name: "Transport")
        layout.layers.append(next)
        var router = PadRouter(layout: layout)
        XCTAssertEqual(router.route(.init(status: 0x90, number: 81, value: 127)), [[0x90, 81, 127]])
        XCTAssertEqual(router.route(.init(status: 0xB0, number: 94, value: 127)), [[0x80, 81, 0]])
        XCTAssertEqual(router.layout.activeID, next.id)
        XCTAssertEqual(router.route(.init(status: 0x90, number: 81, value: 127)), [])
        XCTAssertEqual(router.route(.init(status: 0x80, number: 81, value: 0)), [])
    }

    func testDuplicateBindingsReleaseOnLastPadAndDisconnectResetsHeldState() throws {
        var layout = PadLayout.standard(legacy: nil)
        let command = try XCTUnwrap(PadMIDI(hex: "BF14"))
        for pad: UInt8 in [81, 82] { layout.layers[0].bindings[pad] = .custom(command, "Custom") }
        var router = PadRouter(layout: layout)
        XCTAssertEqual(router.route(.init(status: 0x90, number: 81, value: 127)), [[0xBF, 0x14, 127]])
        XCTAssertEqual(router.route(.init(status: 0x90, number: 82, value: 127)), [])
        XCTAssertEqual(router.route(.init(status: 0x80, number: 81, value: 0)), [])
        XCTAssertEqual(router.disconnect(), [[0xBF, 0x14, 0]])
        XCTAssertEqual(router.route(.init(status: 0x90, number: 82, value: 127)), [[0xBF, 0x14, 127]])
        XCTAssertEqual(router.route(.init(status: 0x80, number: 82, value: 0)), [[0xBF, 0x14, 0]])
    }

    func testCueColorAndStemFeedbackFollowRekordbox() {
        var engine = BridgeEngine(layout: .standard(legacy: nil), colorBoost: false)
        XCTAssertEqual(engine.lights()[81], .rgb([4, 4, 4]))
        XCTAssertEqual(engine.lights()[11], .off)
        engine.receiveFeedback([
            .init(status: 0x90, number: 81, value: 127),
            .init(status: 0x80, number: 0x60, value: 0),
        ])
        XCTAssertEqual(engine.cueCounts, [1, 0])
        XCTAssertEqual(engine.lights()[81], .rgb([127, 127, 127]))
        XCTAssertEqual(engine.lights()[41], .flashing(21))
        engine.applyCueFeedback([.init(colors: [0: 0xF04020], occupied: [0: true])])
        XCTAssertEqual(engine.lights()[81], .rgb([120, 32, 16]))
        engine.applyCueFeedback([.init(colors: [:], occupied: [0: false])])
        XCTAssertEqual(engine.lights()[81], .rgb([4, 4, 4]))
        engine.applyCueFeedback([])
        XCTAssertEqual(engine.lights()[81], .rgb([127, 127, 127]))
    }
}

extension BridgeCoreTests {
    func testDraftMovesAssignmentsAndRemovesLinksToDeletedLayer() {
        let original = PadLayout.standard(legacy: nil)
        var draft = LayoutDraft(layout: original)
        draft.selectPad(81)
        draft.toggleMove()
        draft.selectPad(82)
        XCTAssertEqual(draft.layer.bindings[81], .standard(2))
        XCTAssertEqual(draft.layer.bindings[82], .standard(1))
        XCTAssertEqual(original.activeLayer.bindings[81], .standard(1))

        draft.addLayer(named: "Transport")
        let added = draft.layer.id
        draft.activateLayer()
        draft.selectLayer(at: 0)
        draft.selectPad(11)
        draft.setAction(.layer(added))
        draft.selectLayer(at: 1)
        draft.removeLayer()
        XCTAssertTrue(draft.isActiveLayer)
        XCTAssertEqual(draft.layout.activeID, original.activeID)
        XCTAssertNil(draft.layer.bindings[11])
    }
}

extension BridgeCoreTests {
    func testDirectAssignmentReplacesTargetAndDirectMoveSwapsOccupiedPads() {
        let original = PadLayout.standard(legacy: nil)
        var draft = LayoutDraft(layout: original)
        draft.assignAction(.nextLayer, to: 81)
        XCTAssertEqual(draft.layer.bindings[81], .nextLayer)
        XCTAssertEqual(draft.layer.bindings[82], .standard(2))

        draft.moveAction(from: 81, to: 82)
        XCTAssertEqual(draft.layer.bindings[81], .standard(2))
        XCTAssertEqual(draft.layer.bindings[82], .nextLayer)

        draft.moveAction(from: 82, to: 11)
        XCTAssertNil(draft.layer.bindings[82])
        XCTAssertEqual(draft.layer.bindings[11], .nextLayer)

        draft.moveAction(from: 82, to: 81)
        draft.moveAction(from: 81, to: 99)
        XCTAssertEqual(draft.layer.bindings[81], .standard(2))
        XCTAssertNil(draft.layer.bindings[99])
        XCTAssertEqual(original.activeLayer.bindings[81], .standard(1))
    }
}
