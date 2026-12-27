import BridgeCore
import Foundation
import XCTest

final class SeratoMarkersTests: XCTestCase {
    func testReadsColorsFromVorbisAndID3() {
        let marker = Array("CUE".utf8) + [0, 0, 0, 0, 13, 0, 3, 0, 0, 0, 0, 0, 0xC3, 0xAF, 0x04, 0, 0, 0]
        let payload = Data([1, 1] + marker + [0]).base64EncodedData()
        let object = Array("application/octet-stream\0\0Serato Markers2\0".utf8) + [1, 1] + payload + [0]
        let comment = Array(("SERATO_MARKERS_V2=" + Data(object).base64EncodedString()).utf8)
        let length = [UInt8(comment.count & 255), UInt8(comment.count >> 8), 0, 0]
        let vorbis = [0, 0, 0, 0, 1, 0, 0, 0] + length + comment
        XCTAssertEqual(SeratoMarkers.vorbisComments(vorbis), [3: 0xC3AF04])
        XCTAssertNil(SeratoMarkers.vorbisComments(Array(vorbis.dropLast())))

        let geob = [UInt8(0)] + object
        let header = Array("GEOB".utf8) + [0, 0, UInt8(geob.count / 128), UInt8(geob.count % 128), 0, 0]
        XCTAssertEqual(SeratoMarkers.id3Frames(header + geob, version: 4), [3: 0xC3AF04])
    }

    func testTracksKeepIndependentColorsAndMIDIOverridesSlotStatus() {
        var engine = BridgeEngine(layout: SeratoProfile.makeLayout(), colorBoost: false, software: .serato)
        engine.applySeratoCueColors([0: [0: 0xE0641B], 1: [0: 0x00E0FF]], changedDecks: [0, 1])
        XCTAssertEqual(engine.cueCounts, [1, 1])
        XCTAssertEqual(engine.lights()[81], .rgb([112, 50, 13]))
        XCTAssertEqual(engine.lights()[85], .rgb([0, 112, 127]))

        engine.receiveFeedback([.init(status: 0x98, number: 0, value: 0)])
        XCTAssertEqual(engine.lights()[81], .rgb([4, 4, 4]))
        engine.applySeratoCueColors([0: [0: 0xAA72FF], 1: [0: 0x00E0FF]], changedDecks: [0])
        XCTAssertEqual(engine.lights()[81], .rgb([85, 57, 127]))
        XCTAssertEqual(engine.lights()[85], .rgb([0, 112, 127]))
    }
}
