//
//  SeparatorOptionTests.swift
//  MenuTuneTests
//

import Foundation
import Testing

@testable import Menu_Tune

struct SeparatorOptionTests {

    /// The stored values are what existing users have in their defaults: they must not change.
    @Test func storedValuesAreUnchanged() {
        #expect(SeparatorOption.all.map(\.value) == [" - ", " · ", " | ", " / ", "  "])
        #expect(SeparatorOption.defaultValue == " - ")
        #expect(SeparatorOption.all.first?.value == SeparatorOption.defaultValue)
    }

    /// No option shows as a blank row.
    @Test func everyOptionHasAVisibleLabel() {
        for option in SeparatorOption.all {
            #expect(
                !option.label.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                "\"\(option.value)\"")
        }
        #expect(SeparatorOption.all.first { $0.value == "  " }?.label == "Two Spaces")
    }

    @Test func valuesAndLabelsAreUnique() {
        #expect(Set(SeparatorOption.all.map(\.value)).count == SeparatorOption.all.count)
        #expect(Set(SeparatorOption.all.map(\.label)).count == SeparatorOption.all.count)
    }

    @Test func optionsAreTheBuiltInOnesForABuiltInValue() {
        for option in SeparatorOption.all {
            #expect(SeparatorOption.options(including: option.value) == SeparatorOption.all)
        }
    }

    /// A value set outside the picker (e.g. with `defaults write`) still gets a row.
    @Test func optionsIncludeAnUnknownValue() {
        let options = SeparatorOption.options(including: " ~ ")
        #expect(options.count == SeparatorOption.all.count + 1)
        #expect(options.last?.value == " ~ ")
        #expect(options.last?.label == "Custom (“ ~ ”)")
    }
}
