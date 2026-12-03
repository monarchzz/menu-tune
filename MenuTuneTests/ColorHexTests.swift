//
//  ColorHexTests.swift
//  MenuTuneTests
//

import SwiftUI
import Testing

@testable import Menu_Tune

struct ColorHexTests {

    @Test(arguments: ["000000", "FFFFFF", "FF8000", "1E90FF", "12345678", "FF000080", "00000000"])
    func roundTrips(hex: String) throws {
        let color = try #require(Color(hex: hex))
        #expect(color.toHex() == hex)
    }

    @Test func opaqueAlphaIsDropped() throws {
        #expect(try #require(Color(hex: "FF8000FF")).toHex() == "FF8000")
    }

    @Test func acceptsHashLowercaseAndWhitespace() throws {
        #expect(try #require(Color(hex: "#abcdef")).toHex() == "ABCDEF")
        #expect(try #require(Color(hex: "  #1e90ff\n")).toHex() == "1E90FF")
    }

    @Test(arguments: [
        "", "#", "FFF", "12345", "1234567", "123456789",
        "GG0000", "0x1234", "+12345", "-12345", "12 345",
        "##123456", "ＡＢＣＤＥＦ",  // full-width letters are hex digits to Unicode, not to us
    ])
    func rejects(hex: String) {
        #expect(Color(hex: hex) == nil)
    }

    @Test func convertsOtherColorSpacesToSRGB() throws {
        #expect(Color(.sRGB, white: 1, opacity: 1).toHex() == "FFFFFF")
        let p3 = try #require(Color(.displayP3, red: 1, green: 0, blue: 0).toHex())
        // Display P3 red is outside sRGB; the components are clamped.
        #expect(p3 == "FF0000")
    }
}
