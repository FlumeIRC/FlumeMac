import Foundation
import FlumeKit

let parser = IRCParser()

let privmsg = try parser.parse(":dan!~d@host.example PRIVMSG #swift :hello there")
precondition(privmsg.prefix?.nick == "dan")
precondition(privmsg.prefix?.user == "~d")
precondition(privmsg.prefix?.host == "host.example")
precondition(privmsg.command == .named("PRIVMSG"))
precondition(privmsg.parameters == ["#swift"])
precondition(privmsg.trailing == "hello there")

let numeric = try parser.parse(":irc.example.net 001 emilio :Welcome to IRC")
precondition(numeric.prefix?.host == "irc.example.net")
precondition(numeric.command == .numeric(1))
precondition(numeric.command.rawValue == "001")
precondition(numeric.parameters == ["emilio"])
precondition(numeric.trailing == "Welcome to IRC")

let tagged = try parser.parse("@time=2026-05-24T20:00:00.000Z;draft/test;account=emilio :nick!u@h NOTICE emilio :tagged")
precondition((tagged.tags["time"] ?? nil) == "2026-05-24T20:00:00.000Z")
precondition((tagged.tags["draft/test"] ?? "missing") == nil)
precondition((tagged.tags["account"] ?? nil) == "emilio")
precondition(tagged.command == .named("NOTICE"))
precondition(tagged.trailing == "tagged")

let labeled = try parser.parse("@label=abc123;batch=history42 :nick!u@h PRIVMSG #swift :batched")
precondition((labeled.tags["label"] ?? nil) == "abc123")
precondition((labeled.tags["batch"] ?? nil) == "history42")

let metadataMessage = IRCMessage(
    kind: .privmsg,
    sender: "nick",
    body: "batched",
    timestamp: .now,
    batch: IRCBatchReference(id: "history42", type: "chathistory"),
    label: "abc123"
)
let encodedMessage = try JSONEncoder().encode(metadataMessage)
let decodedMessage = try JSONDecoder().decode(IRCMessage.self, from: encodedMessage)
precondition(decodedMessage.batch?.id == "history42")
precondition(decodedMessage.label == "abc123")

let serialized = parser.serialize(
    RawIRCMessage(
        prefix: IRCPrefix(rawValue: "dan!u@h"),
        command: .named("PRIVMSG"),
        parameters: ["#swift"],
        trailing: "hello there"
    )
)
precondition(serialized == ":dan!u@h PRIVMSG #swift :hello there\r\n")

let taggedOutbound = parser.serialize(
    RawIRCMessage(
        tags: ["+draft/client-message-id": "flume-test"],
        command: .named("PRIVMSG"),
        parameters: ["#swift"],
        trailing: "hello"
    )
)
precondition(taggedOutbound == "@+draft/client-message-id=flume-test PRIVMSG #swift :hello\r\n")

let localEchoMessage = IRCMessage(
    kind: .privmsg,
    sender: "emilio",
    body: "hello",
    timestamp: .now,
    clientOnlyTags: ["draft/client-message-id": "flume-test"]
)
let encodedEchoMessage = try JSONEncoder().encode(localEchoMessage)
let decodedEchoMessage = try JSONDecoder().decode(IRCMessage.self, from: encodedEchoMessage)
precondition(decodedEchoMessage.clientOnlyTags["draft/client-message-id"] == "flume-test")

let pong = parser.serialize(
    RawIRCMessage(
        command: .named("PONG"),
        trailing: "irc.example.net"
    )
)
precondition(pong == "PONG :irc.example.net\r\n")

let topicUpdate = parser.serialize(
    RawIRCMessage(
        command: .named("TOPIC"),
        parameters: ["#swift"],
        trailing: "Swift packages and native app work"
    )
)
precondition(topicUpdate == "TOPIC #swift :Swift packages and native app work\r\n")

let whoisRequest = parser.serialize(
    RawIRCMessage(
        command: .named("WHOIS"),
        parameters: ["dan"]
    )
)
precondition(whoisRequest == "WHOIS dan\r\n")

let whoisUser = try parser.parse(":irc.example.net 311 emilio dan ~d host.example * :Dan Developer")
precondition(whoisUser.command == .numeric(311))
precondition(whoisUser.parameters == ["emilio", "dan", "~d", "host.example", "*"])
precondition(whoisUser.trailing == "Dan Developer")

let whoisAccount = try parser.parse(":irc.example.net 330 emilio dan dan-account :is logged in as")
precondition(whoisAccount.command == .numeric(330))
precondition(whoisAccount.parameters == ["emilio", "dan", "dan-account"])
precondition(whoisAccount.trailing == "is logged in as")

let modeOp = parser.serialize(
    RawIRCMessage(
        command: .named("MODE"),
        parameters: ["#swift", "+o", "dan"]
    )
)
precondition(modeOp == "MODE #swift +o dan\r\n")

let kick = parser.serialize(
    RawIRCMessage(
        command: .named("KICK"),
        parameters: ["#swift", "dan"],
        trailing: "Requested"
    )
)
precondition(kick == "KICK #swift dan :Requested\r\n")

let invite = parser.serialize(
    RawIRCMessage(
        command: .named("INVITE"),
        parameters: ["dan", "#swift"]
    )
)
precondition(invite == "INVITE dan #swift\r\n")

let capabilities = IRCCapabilityProfile.parseList("server-time message-tags sasl=PLAIN,EXTERNAL cap-notify")
precondition(capabilities.map(\.name) == ["server-time", "message-tags", "sasl", "cap-notify"])
precondition(capabilities.first { $0.name == "sasl" }?.value == "PLAIN,EXTERNAL")
precondition(IRCCapabilityProfile.modernDefaults.contains(IRCCapabilityName.accountNotify))
precondition(IRCCapabilityProfile.modernDefaults.contains(IRCCapabilityName.setname))
precondition(!IRCCapabilityProfile.modernDefaults.contains(where: { $0.hasPrefix("draft/") || $0 == "chathistory" }))

var profile = IRCCapabilityProfile(requested: ["server-time", "SERVER-TIME", " message-tags "])
precondition(profile.requested == ["server-time", "message-tags"])
profile.updateAvailable(capabilities)
profile.acknowledge(["SERVER-TIME"])
profile.reject(["message-tags"])
precondition(profile.acknowledged == ["server-time"])
precondition(profile.rejected == ["message-tags"])

let serverConfiguration = IRCServerConfiguration(
    host: "irc.example.net",
    nickname: "emilio",
    requestedCapabilities: ["server-time"],
    autoJoinChannels: ["swift", "#swift", "&ops"],
    autoConnect: true
)
precondition(serverConfiguration.autoJoinChannels == ["#swift", "&ops"])
precondition(serverConfiguration.autoConnect)

let encodedConfiguration = try JSONEncoder().encode(serverConfiguration)
let decodedConfiguration = try JSONDecoder().decode(IRCServerConfiguration.self, from: encodedConfiguration)
precondition(decodedConfiguration.autoJoinChannels == ["#swift", "&ops"])
precondition(decodedConfiguration.autoConnect)
precondition(decodedConfiguration.requestedCapabilities == ["server-time"])

let legacyConfiguration = try JSONDecoder().decode(
    IRCServerConfiguration.self,
    from: Data(#"{"host":"irc.example.net","nickname":"emilio"}"#.utf8)
)
precondition(legacyConfiguration.port == 6697)
precondition(legacyConfiguration.username == "emilio")
precondition(legacyConfiguration.autoJoinChannels.isEmpty)
precondition(!legacyConfiguration.autoConnect)

let notificationSettings = NotificationSettings(keywords: ["ship it"], mutedSenders: ["quiet"])
precondition(
    notificationSettings.shouldHighlight(
        message: IRCMessage(kind: .privmsg, sender: "dan", body: "emilio: review?", timestamp: .now),
        ownNickname: "emilio",
        bufferKind: .channel
    )
)
precondition(
    notificationSettings.shouldHighlight(
        message: IRCMessage(kind: .privmsg, sender: "dan", body: "please ship it", timestamp: .now),
        ownNickname: "emilio",
        bufferKind: .channel
    )
)
precondition(
    notificationSettings.shouldHighlight(
        message: IRCMessage(kind: .privmsg, sender: "dan", body: "hello", timestamp: .now),
        ownNickname: "emilio",
        bufferKind: .query
    )
)
precondition(
    !notificationSettings.shouldHighlight(
        message: IRCMessage(kind: .privmsg, sender: "quiet", body: "emilio ship it", timestamp: .now),
        ownNickname: "emilio",
        bufferKind: .channel
    )
)

let pipeline = ScriptEventPipeline()
let scriptedEvent = IRCEvent.message(
    IRCMessage(kind: .privmsg, sender: "dan", body: "ship the build", timestamp: .now)
)
let decision = pipeline.evaluate(
    scriptedEvent,
    scripts: [
        ScriptDefinition(
            name: "Build Watch",
            isEnabled: true,
            subscribedEvents: [.privmsg],
            rules: [
                ScriptRule(match: .contains("ship"), action: .highlight),
                ScriptRule(match: .prefix("ship"), action: .routeToConsole),
                ScriptRule(match: .eventKind(.privmsg), action: .runHook("notify-build"))
            ],
            source: ""
        )
    ]
)
precondition(decision.shouldDisplay)
precondition(decision.isHighlighted)
precondition(decision.consoleLines.count == 1)
precondition(decision.hooks == ["notify-build"])

let hook = HookDefinition(name: "notify-build", isEnabled: true, commandTemplate: "NOTICE {sender} :{text}")
let encodedHook = try JSONEncoder().encode(hook)
let decodedHook = try JSONDecoder().decode(HookDefinition.self, from: encodedHook)
precondition(decodedHook.name == "notify-build")
precondition(decodedHook.commandTemplate == "NOTICE {sender} :{text}")

precondition(IRCSASL.plainPayload(username: "emilio", password: "secret") == "AGVtaWxpbwBzZWNyZXQ=")

let names = IRCNamesParser().parse("~&@%+aji &@Attila @+alyx +KindOne Argure")
precondition(names.map(\.nick) == ["aji", "Attila", "alyx", "KindOne", "Argure"])
precondition(names[0].mode == .owner)
precondition(names[0].modes == [.owner, .admin, .operatorUser, .halfOperator, .voiced])
precondition(names[1].mode == .admin)
precondition(names[1].modes == [.admin, .operatorUser])
precondition(names[2].mode == .operatorUser)
precondition(names[2].modes == [.operatorUser, .voiced])
precondition(names[3].mode == .voiced)
precondition(names[4].mode == .normal)
precondition(names[4].modes.isEmpty)

let userhostMember = IRCNamesParser().parseMember("@dan!~d@host.example")
precondition(userhostMember.nick == "dan")
precondition(userhostMember.user == "~d")
precondition(userhostMember.host == "host.example")
precondition(userhostMember.mode == .operatorUser)
precondition(MemberMode(mode: "h") == .halfOperator)
precondition(MemberMode(mode: "v") == .voiced)

print("Parser checks passed")
