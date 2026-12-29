// Copyright Ryan Francesconi. All Rights Reserved. Revision History at https://github.com/ryanfrancesconi/spfk-audio-base

import Foundation
import SPFKAudioBase
import Testing

struct TimeSignatureTests {
    @Test func testValidArguments() throws {
        // valid
        #expect((try? TimeSignature(numerator: 2, denominator: 2)) != nil)
        #expect((try? TimeSignature(numerator: 3, denominator: 4)) != nil)
        #expect((try? TimeSignature(numerator: 4, denominator: 16)) != nil)
        #expect((try? TimeSignature(numerator: 5, denominator: 32)) != nil)
        #expect((try? TimeSignature(numerator: 5, denominator: 64)) != nil)

        // invalid
        #expect((try? TimeSignature(numerator: 4, denominator: 1)) == nil)
        #expect((try? TimeSignature(numerator: 4, denominator: 3)) == nil)
        #expect((try? TimeSignature(numerator: 4, denominator: 15)) == nil)
    }

    @Test(arguments: [("4/4", "4/4"), ("4 / 4", "4/4"), (" 6/8\n", "6/8"), ("12/16", "12/16"), ("07/8", "7/8")])
    func textReadsAndWritesInOneSpelling(text: String, written: String) throws {
        let value = try #require(TimeSignature(parsing: text))
        #expect(value.stringValue == written)
        #expect(TimeSignature(parsing: value.stringValue) == value)
    }

    @Test(arguments: [
        "", "/", "4", "4/", "/4", "4/4/4", "4:4", "4/4 time", "C", "4.0/4",
        "0/4", "4/3", "4/1", "-4/4", "4/-9223372036854775808", "4/99999999999999999999",
    ])
    func textThatIsNotATimeSignatureIsRefused(text: String) {
        #expect(TimeSignature(parsing: text) == nil)
    }
}
