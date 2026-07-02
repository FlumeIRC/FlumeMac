import Testing
@testable import FlumeKit

@Test
func nicknamePreparationMapsSpacesAndCompatibilityCharacters() throws {
    let prepared = try PRECIS.prepareNickname("  Foo\u{00A0}\u{2163}  ")
    #expect(prepared == "Foo IV")
    #expect(try PRECIS.nicknameComparisonKey(prepared) == "foo iv")
}

@Test
func usernameCaseMappedAppliesWidthCaseAndCanonicalMappings() throws {
    #expect(try PRECIS.prepareUsernameCaseMapped("Ｆｏｏ") == "foo")
}

@Test
func opaqueStringMapsNonASCIISpacesAndRejectsControls() throws {
    #expect(try PRECIS.prepareOpaqueString("open\u{00A0}sesame") == "open sesame")
    #expect(throws: PRECISError.self) {
        try PRECIS.prepareOpaqueString("bad\u{0007}value")
    }
}
