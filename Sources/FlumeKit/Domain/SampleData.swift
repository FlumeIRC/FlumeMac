import Foundation

public extension IRCNetwork {
    static let sampleData: [IRCNetwork] = [
        IRCNetwork(
            name: "Libera.Chat",
            serverAddress: "irc.libera.chat:6697",
            serverConfiguration: IRCServerConfiguration(
                host: "irc.libera.chat",
                port: 6697,
                useTLS: true,
                nickname: "emilio"
            ),
            connectionState: .disconnected,
            buffers: [
                IRCBuffer(
                    kind: .channel,
                    name: "#swift",
                    topic: "Swift language, packages, tooling, and native app work.",
                    messages: [
                        IRCMessage(kind: .serverNotice, sender: "libera", body: "You are now connected using TLS.", timestamp: .now.addingTimeInterval(-900)),
                        IRCMessage(kind: .privmsg, sender: "maria", body: "The new sidebar treatment feels much closer to macOS.", timestamp: .now.addingTimeInterval(-520)),
                        IRCMessage(kind: .notice, sender: "NickServ", body: "This nickname is registered.", timestamp: .now.addingTimeInterval(-480)),
                        IRCMessage(kind: .action, sender: "sam", body: "pushes a tiny SwiftPM repro", timestamp: .now.addingTimeInterval(-180))
                    ],
                    members: [
                        ChannelMember(nick: "emilio", mode: .operatorUser),
                        ChannelMember(nick: "maria", mode: .voiced),
                        ChannelMember(nick: "sam", mode: .normal),
                        ChannelMember(nick: "jules", mode: .normal)
                    ]
                ),
                IRCBuffer(
                    kind: .channel,
                    name: "#macdev",
                    topic: "AppKit, SwiftUI, design systems, and distribution.",
                    messages: [
                        IRCMessage(kind: .privmsg, sender: "kei", body: "Command palette plus scripts would be a serious power-user angle.", timestamp: .now.addingTimeInterval(-340))
                    ],
                    members: [
                        ChannelMember(nick: "kei", mode: .operatorUser),
                        ChannelMember(nick: "nora", mode: .normal)
                    ],
                    unreadCount: 2
                )
            ],
            unreadCount: 2
        ),
        IRCNetwork(
            name: "OFTC",
            serverAddress: "irc.oftc.net:6697",
            serverConfiguration: IRCServerConfiguration(
                host: "irc.oftc.net",
                port: 6697,
                useTLS: true,
                nickname: "emilio"
            ),
            connectionState: .disconnected,
            buffers: [
                IRCBuffer(
                    kind: .channel,
                    name: "#debian",
                    topic: "Debian development and support.",
                    messages: [
                        IRCMessage(kind: .serverNotice, sender: "oftc", body: "Reconnecting after sleep.", timestamp: .now.addingTimeInterval(-120))
                    ],
                    members: [
                        ChannelMember(nick: "alex", mode: .normal)
                    ]
                )
            ]
        )
    ]
}
