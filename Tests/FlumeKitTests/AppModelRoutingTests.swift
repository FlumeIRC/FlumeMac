import Foundation
import Testing
import FlumeKit
@testable import FlumeMac

@MainActor
private func makeRoutingModel(
    platformNotifications: any PlatformNotificationDelivering = NoOpPlatformNotificationService()
) -> (model: AppModel, primaryID: IRCNetwork.ID, secondaryID: IRCNetwork.ID) {
    let primaryID = UUID(uuidString: "00000000-0000-0000-0000-000000000101")!
    let secondaryID = UUID(uuidString: "00000000-0000-0000-0000-000000000202")!

    let primary = IRCNetwork(
        id: primaryID,
        name: "Primary",
        serverAddress: "irc.primary.test",
        serverConfiguration: IRCServerConfiguration(host: "irc.primary.test", nickname: "me"),
        connectionState: .connected,
        buffers: [
            IRCBuffer(kind: .status, name: "Status", topic: "", messages: [], members: []),
            IRCBuffer(
                kind: .channel,
                name: "#swift",
                topic: "",
                messages: [],
                members: [
                    ChannelMember(nick: "me", mode: .operatorUser, user: "me", host: "client.test"),
                    ChannelMember(nick: "alice", mode: .normal, user: "alice", host: "host.test"),
                    ChannelMember(nick: "bob", mode: .voiced, user: "bob", host: "host.test")
                ],
                isJoined: true
            ),
            IRCBuffer(
                kind: .channel,
                name: "#other",
                topic: "",
                messages: [],
                members: [
                    ChannelMember(nick: "alice", mode: .normal)
                ],
                isJoined: true
            )
        ]
    )

    let secondary = IRCNetwork(
        id: secondaryID,
        name: "Secondary",
        serverAddress: "irc.secondary.test",
        serverConfiguration: IRCServerConfiguration(host: "irc.secondary.test", nickname: "me"),
        connectionState: .connected,
        buffers: [
            IRCBuffer(kind: .status, name: "Status", topic: "", messages: [], members: []),
            IRCBuffer(
                kind: .channel,
                name: "#swift",
                topic: "",
                messages: [],
                members: [
                    ChannelMember(nick: "alice", mode: .operatorUser)
                ],
                isJoined: true
            )
        ]
    )

    let model = AppModel(
        networks: [primary, secondary],
        scripts: [],
        hooks: [],
        platformNotifications: platformNotifications,
        enableWorkspacePersistence: false
    )
    return (model, primaryID, secondaryID)
}

private final class RecordingPlatformNotifications: PlatformNotificationDelivering, @unchecked Sendable {
    struct Delivery: Equatable {
        var title: String
        var subtitle: String?
        var body: String
        var threadIdentifier: String
    }

    private let lock = NSLock()
    private(set) var didRequestAuthorization = false
    private var deliveries: [Delivery] = []

    var recordedDeliveries: [Delivery] {
        lock.withLock { deliveries }
    }

    func requestAuthorization() {
        lock.withLock {
            didRequestAuthorization = true
        }
    }

    func deliver(title: String, subtitle: String?, body: String, threadIdentifier: String) {
        lock.withLock {
            deliveries.append(
                Delivery(title: title, subtitle: subtitle, body: body, threadIdentifier: threadIdentifier)
            )
        }
    }
}

private func parseIRC(_ line: String) throws -> RawIRCMessage {
    try IRCParser().parse(line)
}

@MainActor
private func network(_ id: IRCNetwork.ID, in model: AppModel) throws -> IRCNetwork {
    try #require(model.networks.first { $0.id == id })
}

private func buffer(_ name: String, in network: IRCNetwork) throws -> IRCBuffer {
    try #require(network.buffers.first { $0.name == name })
}

private func member(_ nick: String, in buffer: IRCBuffer) throws -> ChannelMember {
    try #require(buffer.members.first { $0.nick == nick })
}

@Test
@MainActor
func appModelRoutesNamesAndModeOnlyWithinTargetNetwork() throws {
    let fixture = makeRoutingModel()

    fixture.model.handleRawMessageForTesting(
        try parseIRC(":irc.primary.test 353 me = #swift :@me +alice bob carol"),
        networkID: fixture.primaryID
    )
    fixture.model.handleRawMessageForTesting(
        try parseIRC(":me!user@host MODE #swift +ov alice carol"),
        networkID: fixture.primaryID
    )

    let primaryChannel = try buffer("#swift", in: try network(fixture.primaryID, in: fixture.model))
    #expect(try member("me", in: primaryChannel).modes == [.operatorUser])
    #expect(try member("alice", in: primaryChannel).modes == [.operatorUser, .voiced])
    #expect(try member("bob", in: primaryChannel).modes == [])
    #expect(try member("carol", in: primaryChannel).modes == [.voiced])

    let secondaryChannel = try buffer("#swift", in: try network(fixture.secondaryID, in: fixture.model))
    #expect(secondaryChannel.members.map(\.nick) == ["alice"])
    #expect(try member("alice", in: secondaryChannel).modes == [.operatorUser])
}

@Test
@MainActor
func appModelRoutesExtendedJoinPartQuitAndNickAcrossOneNetwork() throws {
    let fixture = makeRoutingModel()

    fixture.model.handleRawMessageForTesting(
        try parseIRC(":dana!user@new.host JOIN #swift dana-account :Dana Real Name"),
        networkID: fixture.primaryID
    )
    var primarySwift = try buffer("#swift", in: try network(fixture.primaryID, in: fixture.model))
    var dana = try member("dana", in: primarySwift)
    #expect(dana.user == "user")
    #expect(dana.host == "new.host")
    #expect(dana.account == "dana-account")
    #expect(dana.realName == "Dana Real Name")
    #expect(!fixture.model.networks.flatMap(\.buffers).contains { $0.name == "Dana Real Name" })

    fixture.model.handleRawMessageForTesting(
        try parseIRC(":alice!alice@host NICK :alice_"),
        networkID: fixture.primaryID
    )
    primarySwift = try buffer("#swift", in: try network(fixture.primaryID, in: fixture.model))
    let primaryOther = try buffer("#other", in: try network(fixture.primaryID, in: fixture.model))
    #expect(primarySwift.members.contains { $0.nick == "alice_" })
    #expect(primaryOther.members.contains { $0.nick == "alice_" })
    #expect(!primarySwift.members.contains { $0.nick == "alice" })

    let secondarySwift = try buffer("#swift", in: try network(fixture.secondaryID, in: fixture.model))
    #expect(secondarySwift.members.contains { $0.nick == "alice" })

    fixture.model.handleRawMessageForTesting(
        try parseIRC(":bob!bob@host PART #swift :bye"),
        networkID: fixture.primaryID
    )
    primarySwift = try buffer("#swift", in: try network(fixture.primaryID, in: fixture.model))
    #expect(!primarySwift.members.contains { $0.nick == "bob" })

    fixture.model.handleRawMessageForTesting(
        try parseIRC(":alice_!alice@host QUIT :gone"),
        networkID: fixture.primaryID
    )
    primarySwift = try buffer("#swift", in: try network(fixture.primaryID, in: fixture.model))
    #expect(!primarySwift.members.contains { $0.nick == "alice_" })
    let otherAfterQuit = try buffer("#other", in: try network(fixture.primaryID, in: fixture.model))
    #expect(!otherAfterQuit.members.contains { $0.nick == "alice_" })
    #expect(try buffer("#swift", in: try network(fixture.secondaryID, in: fixture.model)).members.contains { $0.nick == "alice" })

    dana = try member("dana", in: primarySwift)
    #expect(dana.account == "dana-account")
}

@Test
@MainActor
func appModelUpdatesOwnNickAndKickJoinState() throws {
    let fixture = makeRoutingModel()

    fixture.model.handleRawMessageForTesting(
        try parseIRC(":me!me@client.test NICK :myself"),
        networkID: fixture.primaryID
    )
    #expect(try network(fixture.primaryID, in: fixture.model).serverConfiguration?.nickname == "myself")
    #expect(try buffer("#swift", in: try network(fixture.primaryID, in: fixture.model)).members.contains { $0.nick == "myself" })

    fixture.model.handleRawMessageForTesting(
        try parseIRC(":chanop!op@host KICK #swift myself :rules"),
        networkID: fixture.primaryID
    )

    let kickedChannel = try buffer("#swift", in: try network(fixture.primaryID, in: fixture.model))
    #expect(kickedChannel.isJoined == false)
    #expect(kickedChannel.members.isEmpty)

    fixture.model.handleRawMessageForTesting(
        try parseIRC(":myself!me@client.test JOIN #swift * :My Self"),
        networkID: fixture.primaryID
    )

    let rejoinedChannel = try buffer("#swift", in: try network(fixture.primaryID, in: fixture.model))
    #expect(rejoinedChannel.isJoined == true)
    #expect(try member("myself", in: rejoinedChannel).realName == "My Self")
}

@Test
@MainActor
func appModelAppliesJavaScriptRuntimeDropHighlightAndConsoleOutput() throws {
    let fixture = makeRoutingModel()
    fixture.model.scripts = [
        ScriptDefinition(
            name: "JS Moderation",
            isEnabled: true,
            subscribedEvents: [.privmsg],
            rules: [],
            source: """
            on("privmsg", event => {
              console.log("saw " + event.sender)
              if (event.text.indexOf("drop") >= 0) event.drop()
              if (event.text.indexOf("highlight") >= 0) event.highlight()
            })
            """,
            scope: .channel(
                networkID: fixture.primaryID,
                bufferID: try buffer("#swift", in: try network(fixture.primaryID, in: fixture.model)).id
            )
        )
    ]

    fixture.model.handleRawMessageForTesting(
        try parseIRC(":alice!alice@host PRIVMSG #swift :please drop this"),
        networkID: fixture.primaryID
    )
    fixture.model.handleRawMessageForTesting(
        try parseIRC(":alice!alice@host PRIVMSG #swift :please highlight this"),
        networkID: fixture.primaryID
    )

    let primaryNetwork = try network(fixture.primaryID, in: fixture.model)
    let primaryChannel = try buffer("#swift", in: primaryNetwork)
    let status = try buffer("Status", in: primaryNetwork)

    #expect(!primaryChannel.messages.contains { $0.body == "please drop this" })
    let highlighted = try #require(primaryChannel.messages.first { $0.body == "please highlight this" })
    #expect(highlighted.isHighlighted)
    #expect(status.messages.contains { $0.sender == "scripts" && $0.body == "[JS Moderation] saw alice" })
}

@Test
@MainActor
func appModelAppliesChannelNotificationOverridesToUnreadAndHighlights() throws {
    let fixture = makeRoutingModel()
    let primaryNetwork = try network(fixture.primaryID, in: fixture.model)
    let swiftBuffer = try buffer("#swift", in: primaryNetwork)
    let otherBuffer = try buffer("#other", in: primaryNetwork)
    fixture.model.selection = BufferSelection(networkID: fixture.secondaryID, bufferID: nil)

    var settings = NotificationSettings()
    settings.setChannelMode(.muted, networkID: fixture.primaryID, bufferID: swiftBuffer.id)
    settings.setChannelMode(.allMessages, networkID: fixture.primaryID, bufferID: otherBuffer.id)
    fixture.model.notificationSettings = settings

    fixture.model.handleRawMessageForTesting(
        try parseIRC(":alice!alice@host PRIVMSG #swift :hello me"),
        networkID: fixture.primaryID
    )
    fixture.model.handleRawMessageForTesting(
        try parseIRC(":alice!alice@host PRIVMSG #other :ordinary update"),
        networkID: fixture.primaryID
    )

    let updatedNetwork = try network(fixture.primaryID, in: fixture.model)
    let updatedSwift = try buffer("#swift", in: updatedNetwork)
    let updatedOther = try buffer("#other", in: updatedNetwork)

    #expect(updatedSwift.messages.last?.body == "hello me")
    #expect(updatedSwift.messages.last?.isHighlighted == false)
    #expect(updatedSwift.unreadCount == 0)

    #expect(updatedOther.messages.last?.body == "ordinary update")
    #expect(updatedOther.messages.last?.isHighlighted == true)
    #expect(updatedOther.unreadCount == 1)
    #expect(updatedNetwork.unreadCount == 1)
}

@Test
@MainActor
func appModelDeliversPlatformNotificationsForEligibleHighlights() throws {
    let notifications = RecordingPlatformNotifications()
    let fixture = makeRoutingModel(platformNotifications: notifications)
    fixture.model.selection = BufferSelection(networkID: fixture.secondaryID, bufferID: nil)
    fixture.model.notificationSettings = NotificationSettings(keywords: ["alert"])

    fixture.model.handleRawMessageForTesting(
        try parseIRC(":alice!alice@host PRIVMSG #swift :alert from primary"),
        networkID: fixture.primaryID
    )

    let delivery = try #require(notifications.recordedDeliveries.first)
    #expect(notifications.didRequestAuthorization)
    #expect(delivery.title == "alice in #swift")
    #expect(delivery.subtitle == "Primary")
    #expect(delivery.body == "alert from primary")
    #expect(delivery.threadIdentifier.contains(fixture.primaryID.uuidString))
}

@Test
@MainActor
func appModelDoesNotDeliverPlatformNotificationsForMutedChannelsOrSelectedBuffers() throws {
    let notifications = RecordingPlatformNotifications()
    let fixture = makeRoutingModel(platformNotifications: notifications)
    let primaryNetwork = try network(fixture.primaryID, in: fixture.model)
    let swiftBuffer = try buffer("#swift", in: primaryNetwork)

    fixture.model.selection = BufferSelection(networkID: fixture.secondaryID, bufferID: nil)
    var settings = NotificationSettings(keywords: ["alert"])
    settings.setChannelMode(.muted, networkID: fixture.primaryID, bufferID: swiftBuffer.id)
    fixture.model.notificationSettings = settings
    fixture.model.handleRawMessageForTesting(
        try parseIRC(":alice!alice@host PRIVMSG #swift :alert but muted"),
        networkID: fixture.primaryID
    )

    fixture.model.selection = BufferSelection(networkID: fixture.primaryID, bufferID: swiftBuffer.id)
    fixture.model.notificationSettings = NotificationSettings(keywords: ["alert"])
    fixture.model.handleRawMessageForTesting(
        try parseIRC(":alice!alice@host PRIVMSG #swift :alert but selected"),
        networkID: fixture.primaryID
    )

    #expect(notifications.recordedDeliveries.isEmpty)
}

@Test
@MainActor
func appModelRoutesInvitesAsActionableStatusMessages() throws {
    let fixture = makeRoutingModel()

    fixture.model.handleRawMessageForTesting(
        try parseIRC(":carol!carol@host INVITE me :#secret"),
        networkID: fixture.primaryID
    )

    let status = try buffer("Status", in: try network(fixture.primaryID, in: fixture.model))
    let invite = try #require(status.messages.last)

    #expect(invite.kind == .invite)
    #expect(invite.sender == "carol")
    #expect(invite.body == "carol invited you to #secret")
    #expect(invite.clientOnlyTags["flume/invite-channel"] == "#secret")
    #expect(invite.clientOnlyTags["flume/invite-sender"] == "carol")
}

@Test
@MainActor
func appModelRoutesWhoisOutputIntoQueryBuffer() throws {
    let fixture = makeRoutingModel()

    fixture.model.handleRawMessageForTesting(
        try parseIRC(":irc.primary.test 301 me alice :Working remotely"),
        networkID: fixture.primaryID
    )
    fixture.model.handleRawMessageForTesting(
        try parseIRC(":irc.primary.test 311 me alice alice-user alice.host * :Alice Person"),
        networkID: fixture.primaryID
    )
    fixture.model.handleRawMessageForTesting(
        try parseIRC(":irc.primary.test 312 me alice irc.primary.test :Primary IRCd"),
        networkID: fixture.primaryID
    )
    fixture.model.handleRawMessageForTesting(
        try parseIRC(":irc.primary.test 313 me alice :is an IRC operator"),
        networkID: fixture.primaryID
    )
    fixture.model.handleRawMessageForTesting(
        try parseIRC(":irc.primary.test 317 me alice 125 1700000000 :seconds idle, signon time"),
        networkID: fixture.primaryID
    )
    fixture.model.handleRawMessageForTesting(
        try parseIRC(":irc.primary.test 319 me alice :@#swift +#other"),
        networkID: fixture.primaryID
    )
    fixture.model.handleRawMessageForTesting(
        try parseIRC(":irc.primary.test 307 me alice :has identified for this nick"),
        networkID: fixture.primaryID
    )
    fixture.model.handleRawMessageForTesting(
        try parseIRC(":irc.primary.test 320 me alice :is identified to services"),
        networkID: fixture.primaryID
    )
    fixture.model.handleRawMessageForTesting(
        try parseIRC(":irc.primary.test 330 me alice alice-account :is logged in as"),
        networkID: fixture.primaryID
    )
    fixture.model.handleRawMessageForTesting(
        try parseIRC(":irc.primary.test 338 me alice alice.host :actually using host"),
        networkID: fixture.primaryID
    )
    fixture.model.handleRawMessageForTesting(
        try parseIRC(":irc.primary.test 671 me alice :is using a secure connection"),
        networkID: fixture.primaryID
    )
    fixture.model.handleRawMessageForTesting(
        try parseIRC(":irc.primary.test 318 me alice :End of WHOIS"),
        networkID: fixture.primaryID
    )

    let primary = try network(fixture.primaryID, in: fixture.model)
    let query = try buffer("alice", in: primary)
    let status = try buffer("Status", in: primary)

    #expect(query.kind == .query)
    #expect(query.messages.map(\.sender).allSatisfy { $0 == "whois" })
    #expect(query.messages.contains { $0.body == "away: Working remotely" })
    #expect(query.messages.contains { $0.body == "alice-user@alice.host - Alice Person" })
    #expect(query.messages.contains { $0.body == "server irc.primary.test - Primary IRCd" })
    #expect(query.messages.contains { $0.body == "is an IRC operator" })
    #expect(query.messages.contains { $0.body.hasPrefix("idle 2m 5s") })
    #expect(query.messages.contains { $0.body == "channels @#swift +#other" })
    #expect(query.messages.contains { $0.body == "has identified for this nick" })
    #expect(query.messages.contains { $0.body == "is identified to services" })
    #expect(query.messages.contains { $0.body == "logged in as alice-account" })
    #expect(query.messages.contains { $0.body == "actually using host" })
    #expect(query.messages.contains { $0.body == "is using a secure connection" })
    #expect(query.messages.contains { $0.body == "End of WHOIS" })
    #expect(status.messages.contains { $0.body.contains("[WHOIS alice]") })

    let swiftChannel = try buffer("#swift", in: primary)
    #expect(try member("alice", in: swiftChannel).isAway)
    #expect(try member("alice", in: swiftChannel).account == "alice-account")
}

@Test
@MainActor
func appModelRoutesChannelListNumerics() throws {
    let fixture = makeRoutingModel()

    fixture.model.handleRawMessageForTesting(
        try parseIRC(":irc.primary.test 321 me Channel :Users Name"),
        networkID: fixture.primaryID
    )
    fixture.model.handleRawMessageForTesting(
        try parseIRC(":irc.primary.test 322 me #small 3 :Small topic"),
        networkID: fixture.primaryID
    )
    fixture.model.handleRawMessageForTesting(
        try parseIRC(":irc.primary.test 322 me #large 42 :Large topic"),
        networkID: fixture.primaryID
    )
    fixture.model.handleRawMessageForTesting(
        try parseIRC(":irc.primary.test 322 me #small 5 :Updated topic"),
        networkID: fixture.primaryID
    )
    fixture.model.handleRawMessageForTesting(
        try parseIRC(":irc.primary.test 323 me :End of LIST"),
        networkID: fixture.primaryID
    )

    let state = try #require(fixture.model.channelLists[fixture.primaryID])
    #expect(state.isLoading == false)
    #expect(state.channels.map(\.name) == ["#large", "#small"])
    #expect(state.channels.map(\.visibleUsers) == [42, 5])
    #expect(state.channels.last?.topic == "Updated topic")

    let status = try buffer("Status", in: try network(fixture.primaryID, in: fixture.model))
    #expect(status.messages.contains { $0.body == "Channel list started." })
    #expect(status.messages.contains { $0.body == "Channel list complete." })
}

@Test
@MainActor
func appModelReportsDisconnectedChannelListRequests() throws {
    let fixture = makeRoutingModel()

    fixture.model.requestChannelList(networkID: fixture.primaryID)

    let status = try buffer("Status", in: try network(fixture.primaryID, in: fixture.model))
    #expect(status.messages.last?.body == "Connect before requesting the channel list.")
}

@Test
@MainActor
func appModelQueuesListedChannelJoinsWhenDisconnected() throws {
    let fixture = makeRoutingModel()

    fixture.model.joinListedChannel("new", networkID: fixture.primaryID)

    let primary = try network(fixture.primaryID, in: fixture.model)
    let channel = try buffer("#new", in: primary)
    let status = try buffer("Status", in: primary)

    #expect(channel.kind == .channel)
    #expect(fixture.model.selection == BufferSelection(networkID: fixture.primaryID, bufferID: channel.id))
    #expect(status.messages.last?.body == "Queued channel #new, but the network is disconnected.")
}

@Test
@MainActor
func appModelRoutesIRCv3IdentityNotificationsAcrossSharedChannels() throws {
    let fixture = makeRoutingModel()

    fixture.model.handleRawMessageForTesting(
        try parseIRC(":alice!alice@old.host ACCOUNT alice-account"),
        networkID: fixture.primaryID
    )
    fixture.model.handleRawMessageForTesting(
        try parseIRC(":alice!alice@old.host AWAY :at lunch"),
        networkID: fixture.primaryID
    )
    fixture.model.handleRawMessageForTesting(
        try parseIRC(":alice!alice@old.host CHGHOST alice-user new.host"),
        networkID: fixture.primaryID
    )
    fixture.model.handleRawMessageForTesting(
        try parseIRC(":alice!alice-user@new.host SETNAME :Alice Cooper"),
        networkID: fixture.primaryID
    )

    let primary = try network(fixture.primaryID, in: fixture.model)
    let swiftChannel = try buffer("#swift", in: primary)
    let otherChannel = try buffer("#other", in: primary)
    let secondarySwift = try buffer("#swift", in: try network(fixture.secondaryID, in: fixture.model))

    for channel in [swiftChannel, otherChannel] {
        let alice = try member("alice", in: channel)
        #expect(alice.account == "alice-account")
        #expect(alice.isAway)
        #expect(alice.user == "alice-user")
        #expect(alice.host == "new.host")
        #expect(alice.realName == "Alice Cooper")
        #expect(channel.messages.contains { $0.sender == "identity" && $0.body == "alice is logged in as alice-account." })
        #expect(channel.messages.contains { $0.sender == "identity" && $0.body == "alice is now alice-user@new.host." })
        #expect(channel.messages.contains { $0.sender == "identity" && $0.body == "alice is now Alice Cooper." })
    }

    #expect(try member("alice", in: secondarySwift).account == nil)
    #expect(try member("alice", in: secondarySwift).host == nil)
}

@Test
@MainActor
func appModelAttachesActiveBatchReferencesToMessages() throws {
    let fixture = makeRoutingModel()

    fixture.model.handleRawMessageForTesting(
        try parseIRC(":irc.primary.test BATCH +history chathistory #swift"),
        networkID: fixture.primaryID
    )
    fixture.model.handleRawMessageForTesting(
        try parseIRC("@batch=history :alice!alice@host PRIVMSG #swift :batched hello"),
        networkID: fixture.primaryID
    )
    fixture.model.handleRawMessageForTesting(
        try parseIRC(":irc.primary.test BATCH -history"),
        networkID: fixture.primaryID
    )
    fixture.model.handleRawMessageForTesting(
        try parseIRC("@batch=history :alice!alice@host PRIVMSG #swift :after batch"),
        networkID: fixture.primaryID
    )

    let primary = try network(fixture.primaryID, in: fixture.model)
    let swiftChannel = try buffer("#swift", in: primary)
    let batched = try #require(swiftChannel.messages.first { $0.body == "batched hello" })
    let afterBatch = try #require(swiftChannel.messages.first { $0.body == "after batch" })
    let status = try buffer("Status", in: primary)

    #expect(batched.batch == IRCBatchReference(id: "history", type: "chathistory", parameters: ["#swift"]))
    #expect(afterBatch.batch == IRCBatchReference(id: "history"))
    #expect(status.messages.contains { $0.body == "Batch history started (chathistory)." })
    #expect(status.messages.contains { $0.body == "Batch history ended." })
}

@Test
@MainActor
func appModelDisplaysCTCPRequestsAndReplies() throws {
    let fixture = makeRoutingModel()

    fixture.model.handleRawMessageForTesting(
        try parseIRC(":alice!alice@host PRIVMSG #swift :\u{1}VERSION\u{1}"),
        networkID: fixture.primaryID
    )
    fixture.model.handleRawMessageForTesting(
        try parseIRC(":alice!alice@host NOTICE me :\u{1}PING 12345\u{1}"),
        networkID: fixture.primaryID
    )

    let primary = try network(fixture.primaryID, in: fixture.model)
    let swiftChannel = try buffer("#swift", in: primary)
    let query = try buffer("alice", in: primary)

    #expect(swiftChannel.messages.contains { $0.sender == "CTCP" && $0.body == "Request from alice: VERSION" })
    #expect(query.messages.contains { $0.sender == "CTCP" && $0.body == "Reply from alice: PING 12345" })
}

@Test
@MainActor
func appModelReportsDisconnectedChannelModeChanges() throws {
    let fixture = makeRoutingModel()
    let primary = try network(fixture.primaryID, in: fixture.model)
    let swiftBuffer = try buffer("#swift", in: primary)

    fixture.model.applyChannelModeChanges(
        [
            ChannelModeChange(mode: "i", isEnabled: true),
            ChannelModeChange(mode: "k", isEnabled: true, argument: "secret")
        ],
        networkID: fixture.primaryID,
        bufferID: swiftBuffer.id
    )

    let status = try buffer("Status", in: try network(fixture.primaryID, in: fixture.model))
    #expect(status.messages.last?.body == "Not connected.")
}
