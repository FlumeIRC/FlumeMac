import Foundation
import Testing
@testable import FlumeKit

@Test
func serverFeaturesParseISupportTokens() {
    var features = IRCServerFeatures()
    features.applyISupport(parameters: ArraySlice([
        "CASEMAPPING=ascii",
        "CHANTYPES=#&+",
        "PREFIX=(ov)@+",
        "CHANMODES=b,k,l,imnst"
    ]))

    #expect(features.caseMapping == .ascii)
    #expect(features.channelTypes == "#&+")
    #expect(features.memberMode(forMode: "o") == .operatorUser)
    #expect(features.memberMode(forMode: "v") == .voiced)
    #expect(features.channelModes.list == "b")
}

@Test
func rfc1459CaseMappingFoldsSpecialCharacters() {
    #expect(IRCCaseMapping.rfc1459.fold("[Nick]^") == "{nick}~")
    #expect(IRCCaseMapping.strictRFC1459.fold("[Nick]^") == "{nick}^")
    #expect(IRCCaseMapping.ascii.fold("[Nick]^") == "[nick]^")
}

@Test
func ctcpRoundTripsRequestsAndActions() {
    let ping = IRCCTCPMessage(command: "PING", parameters: "123")
    #expect(IRCCTCPMessage.parse(ping.encoded) == ping)
    #expect(IRCCTCPMessage.parse("ordinary message") == nil)
    #expect(IRCCTCPMessage.parse("\u{1}ACTION waves\u{1}")?.command == "ACTION")
}

@Test
func messageSplitterPreservesUnicodeAndWireLimit() {
    let source = String(repeating: "hello 🌊 ", count: 100)
    let chunks = IRCMessageSplitter.trailingChunks(
        command: "PRIVMSG",
        parameters: ["#swift"],
        text: source
    )

    #expect(chunks.joined() == source)
    for chunk in chunks {
        let line = IRCParser().serialize(
            RawIRCMessage(command: IRCCommand("PRIVMSG"), parameters: ["#swift"], trailing: chunk)
        )
        #expect(line.utf8.count <= 512)
    }
}

@Test
func taggedActionSplitterAccountsForTagsAndCTCPFraming() {
    let tags: [String: String?] = [
        "+draft/client-message-id": "flume-00000000-0000-0000-0000-000000000000"
    ]
    let source = String(repeating: "waves 🌊 ", count: 100)
    let chunks = IRCMessageSplitter.trailingChunks(
        command: "PRIVMSG",
        parameters: ["#swift"],
        tags: tags,
        text: source,
        wrappingPrefix: "\u{1}ACTION ",
        wrappingSuffix: "\u{1}"
    )

    #expect(chunks.joined() == source)
    for chunk in chunks {
        let line = IRCParser().serialize(
            RawIRCMessage(
                tags: tags,
                command: IRCCommand("PRIVMSG"),
                parameters: ["#swift"],
                trailing: IRCCTCPMessage(command: "ACTION", parameters: chunk).encoded
            )
        )
        #expect(line.utf8.count <= 512)
    }
}

@Test
func capabilityConfigurationDropsUnsupportedAndDraftCapabilities() {
    let configuration = IRCServerConfiguration(
        host: "irc.example.net",
        nickname: "tester",
        requestedCapabilities: [
            "server-time",
            "labeled-response",
            "draft/chathistory",
            "standard-replies"
        ]
    )

    #expect(configuration.requestedCapabilities == ["server-time", "standard-replies"])
}

@Test
func cap302ContinuationParsesBeforeFinalLine() throws {
    let parser = IRCParser()
    let continued = try parser.parse(":irc.example CAP * LS * :account-notify batch")
    let final = try parser.parse(":irc.example CAP * LS :server-time standard-replies")

    #expect(continued.parameters.dropFirst(2).contains("*"))
    #expect(!final.parameters.dropFirst(2).contains("*"))
}

@Test
func saslPayloadUsesFourHundredByteAuthenticateChunks() {
    #expect(IRCSASL.authenticateChunks(for: String(repeating: "a", count: 399)).map(\.count) == [399])
    #expect(IRCSASL.authenticateChunks(for: String(repeating: "a", count: 400)).map(\.count) == [400, 1])
    #expect(IRCSASL.authenticateChunks(for: String(repeating: "a", count: 801)).map(\.count) == [400, 400, 1])
    #expect(IRCSASL.authenticateChunks(for: String(repeating: "a", count: 400)).last == "+")
}
