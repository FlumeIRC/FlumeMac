import Foundation
import Testing
@testable import FlumeKit

private final class InMemoryIRCConnectionTransport: IRCConnectionTransport, @unchecked Sendable {
    var stateUpdateHandler: (@Sendable (IRCConnectionTransportState) -> Void)?

    private let lock = NSLock()
    private var receiveCompletion: (@Sendable (Data?, Bool, String?) -> Void)?
    private var _sentLines: [String] = []
    private(set) var startCount = 0
    private(set) var cancelCount = 0

    var sentLines: [String] {
        lock.withLock { _sentLines }
    }

    func start(queue: DispatchQueue) {
        lock.withLock {
            startCount += 1
        }
    }

    func send(content: Data, completion: @escaping @Sendable (String?) -> Void) {
        let line = String(data: content, encoding: .utf8)?
            .trimmingCharacters(in: CharacterSet(charactersIn: "\r\n")) ?? "<non-utf8>"
        lock.withLock {
            _sentLines.append(line)
        }
        completion(nil)
    }

    func receive(
        minimumIncompleteLength: Int,
        maximumLength: Int,
        completion: @escaping @Sendable (Data?, Bool, String?) -> Void
    ) {
        lock.withLock {
            receiveCompletion = completion
        }
    }

    func transition(to state: IRCConnectionTransportState) {
        stateUpdateHandler?(state)
    }

    func feed(_ lines: [String]) {
        let payload = lines.joined(separator: "\r\n") + "\r\n"
        guard let data = payload.data(using: .utf8) else {
            return
        }
        takeReceiveCompletion()?(data, false, nil)
    }

    func complete() {
        takeReceiveCompletion()?(nil, true, nil)
    }

    func fail(_ reason: String) {
        takeReceiveCompletion()?(nil, false, reason)
    }

    func cancel() {
        lock.withLock {
            cancelCount += 1
        }
    }

    private func takeReceiveCompletion() -> (@Sendable (Data?, Bool, String?) -> Void)? {
        lock.withLock {
            let completion = receiveCompletion
            receiveCompletion = nil
            return completion
        }
    }
}

private final class InMemoryIRCConnectionFactory: @unchecked Sendable {
    private let lock = NSLock()
    private var transports: [InMemoryIRCConnectionTransport] = []

    var latest: InMemoryIRCConnectionTransport? {
        lock.withLock { transports.last }
    }

    var count: Int {
        lock.withLock { transports.count }
    }

    func make(configuration: IRCServerConfiguration) -> any IRCConnectionTransport {
        let transport = InMemoryIRCConnectionTransport()
        lock.withLock {
            transports.append(transport)
        }
        return transport
    }
}

private func eventually(
    timeoutNanoseconds: UInt64 = 1_000_000_000,
    _ predicate: @escaping @Sendable () -> Bool
) async -> Bool {
    let deadline = Date().addingTimeInterval(Double(timeoutNanoseconds) / 1_000_000_000)
    while Date() < deadline {
        if predicate() {
            return true
        }
        try? await Task.sleep(for: .milliseconds(10))
    }
    return predicate()
}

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
func serverConfigurationPersistsIdentityProfilesAndCertificatePolicy() throws {
    let profileID = UUID(uuidString: "00000000-0000-0000-0000-00000000ABCD")!
    let configuration = IRCServerConfiguration(
        host: "irc.example.test",
        port: 6697,
        useTLS: true,
        certificatePolicy: .pinnedLeafSHA256("AA:BB:CC"),
        nickname: "nick",
        username: "user",
        realName: "Real Name",
        identityProfiles: [
            IRCIdentityProfile(
                id: profileID,
                name: "Work",
                nickname: "worknick",
                username: "workuser",
                realName: "Work User",
                saslUsername: "work-account"
            )
        ],
        selectedIdentityProfileID: profileID,
        saslUsername: "work-account"
    )

    let data = try JSONEncoder().encode(configuration)
    let decoded = try JSONDecoder().decode(IRCServerConfiguration.self, from: data)

    #expect(decoded.certificatePolicy == .pinnedLeafSHA256("AA:BB:CC"))
    #expect(decoded.selectedIdentityProfileID == profileID)
    #expect(decoded.identityProfiles == configuration.identityProfiles)
    #expect(decoded.selectedIdentityProfile?.nickname == "worknick")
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

@Test
func sessionRegistrationSendsCapPassNickAndUserInOrder() async throws {
    let factory = InMemoryIRCConnectionFactory()
    let configuration = IRCServerConfiguration(
        host: "irc.example.net",
        nickname: "tester",
        password: "server-password",
        requestedCapabilities: ["server-time"],
        autoJoinChannels: []
    )
    let session = IRCSession(configuration: configuration, transportFactory: factory.make)

    try await session.connect()
    let transport = try #require(factory.latest)
    transport.transition(to: .ready)

    #expect(await eventually { transport.sentLines.count >= 4 })
    #expect(Array(transport.sentLines.prefix(4)) == [
        "CAP LS 302",
        "PASS server-password",
        "NICK tester",
        "USER tester 0 * :tester"
    ])
}

@Test
func sessionNegotiatesMultilineCapLsAndSaslBeforeCapEnd() async throws {
    let factory = InMemoryIRCConnectionFactory()
    let configuration = IRCServerConfiguration(
        host: "irc.example.net",
        nickname: "tester",
        saslUsername: "tester-account",
        saslPassword: "secret",
        requestedCapabilities: ["server-time", "sasl", "cap-notify"],
        autoJoinChannels: []
    )
    let session = IRCSession(configuration: configuration, transportFactory: factory.make)

    try await session.connect()
    let transport = try #require(factory.latest)
    transport.transition(to: .ready)
    #expect(await eventually { transport.sentLines.count >= 3 })

    transport.feed([
        ":irc.example.net CAP * LS * :server-time",
        ":irc.example.net CAP * LS :sasl=PLAIN cap-notify"
    ])
    #expect(await eventually { transport.sentLines.contains("CAP REQ :server-time sasl") })

    transport.feed([":irc.example.net CAP * ACK :server-time sasl"])
    #expect(await eventually { transport.sentLines.contains("AUTHENTICATE PLAIN") })

    transport.feed([":irc.example.net AUTHENTICATE +"])
    let expectedPayload = IRCSASL.plainPayload(username: "tester-account", password: "secret")
    #expect(await eventually { transport.sentLines.contains("AUTHENTICATE \(expectedPayload)") })

    transport.feed([":irc.example.net 903 tester :SASL authentication successful"])
    #expect(await eventually { transport.sentLines.contains("CAP END") })
    let capEndIndex = try #require(transport.sentLines.firstIndex(of: "CAP END"))
    let authIndex = try #require(transport.sentLines.firstIndex(of: "AUTHENTICATE \(expectedPayload)"))
    #expect(authIndex < capEndIndex)
}

@Test
func sessionStopsOnSaslCredentialFailure() async throws {
    let factory = InMemoryIRCConnectionFactory()
    let configuration = IRCServerConfiguration(
        host: "irc.example.net",
        nickname: "tester",
        saslUsername: "tester-account",
        saslPassword: "wrong-secret",
        requestedCapabilities: ["sasl"],
        autoJoinChannels: []
    )
    let session = IRCSession(
        configuration: configuration,
        transportFactory: factory.make,
        reconnectDelayProvider: { _ in 0.01 }
    )

    try await session.connect()
    let transport = try #require(factory.latest)
    transport.transition(to: .ready)
    #expect(await eventually { transport.sentLines.count >= 3 })

    transport.feed([
        ":irc.example.net CAP * LS :sasl",
        ":irc.example.net CAP * ACK :sasl",
        ":irc.example.net AUTHENTICATE +",
        ":irc.example.net 904 tester :SASL authentication failed"
    ])

    #expect(await eventually { transport.cancelCount == 1 })
    #expect(!transport.sentLines.contains("CAP END"))
    try? await Task.sleep(for: .milliseconds(50))
    #expect(factory.count == 1)
}

@Test
func sessionRespondsToPingWithoutWaitingForRegistration() async throws {
    let factory = InMemoryIRCConnectionFactory()
    let configuration = IRCServerConfiguration(
        host: "irc.example.net",
        nickname: "tester",
        requestedCapabilities: []
    )
    let session = IRCSession(configuration: configuration, transportFactory: factory.make)

    try await session.connect()
    let transport = try #require(factory.latest)
    transport.transition(to: .ready)
    #expect(await eventually { transport.sentLines.count >= 2 })

    transport.feed(["PING :12345"])

    #expect(await eventually { transport.sentLines.contains("PONG :12345") })
}

@Test
func sessionReconnectsWithFreshRegistrationStateAfterDisconnect() async throws {
    let factory = InMemoryIRCConnectionFactory()
    let configuration = IRCServerConfiguration(
        host: "irc.example.net",
        nickname: "tester",
        requestedCapabilities: ["server-time"]
    )
    let session = IRCSession(
        configuration: configuration,
        transportFactory: factory.make,
        reconnectDelayProvider: { _ in 0.01 }
    )

    try await session.connect()
    let firstTransport = try #require(factory.latest)
    firstTransport.transition(to: .ready)
    #expect(await eventually { firstTransport.sentLines.contains("CAP LS 302") })

    firstTransport.feed([
        ":irc.example.net CAP * LS :server-time",
        ":irc.example.net CAP * ACK :server-time",
        ":irc.example.net 001 tester :welcome"
    ])
    #expect(await eventually { firstTransport.sentLines.contains("CAP END") })

    firstTransport.complete()
    #expect(await eventually { factory.count >= 2 })

    let secondTransport = try #require(factory.latest)
    #expect(secondTransport !== firstTransport)
    secondTransport.transition(to: .ready)

    #expect(await eventually { secondTransport.sentLines.contains("CAP LS 302") })
    #expect(!secondTransport.sentLines.contains("CAP END"))
}
