import Foundation

public struct IRCNamesParser: Sendable {
    private let prefixModes: [Character: MemberMode]

    public init(prefixModes: [Character: MemberMode] = [
        "~": .owner, "&": .admin, "@": .operatorUser, "%": .halfOperator, "+": .voiced
    ]) {
        self.prefixModes = prefixModes
    }

    public func parse(_ source: String) -> [ChannelMember] {
        source
            .split(separator: " ")
            .map { parseMember(String($0)) }
    }

    public func parseMember(_ source: String) -> ChannelMember {
        var nick = source
        var modes = Set<MemberMode>()

        while let first = nick.first, let mode = prefixModes[first] {
            modes.insert(mode)
            nick.removeFirst()
        }

        var user: String?
        var host: String?
        if let userHostStart = nick.firstIndex(of: "!") {
            let rawNick = String(nick[..<userHostStart])
            let rest = nick[nick.index(after: userHostStart)...]
            nick = rawNick

            if let hostStart = rest.firstIndex(of: "@") {
                user = String(rest[..<hostStart])
                host = String(rest[rest.index(after: hostStart)...])
            } else {
                user = String(rest)
            }
        }

        return ChannelMember(nick: nick, modes: modes, user: user, host: host)
    }
}

public extension MemberMode {
    init?(prefix: Character) {
        switch prefix {
        case "~":
            self = .owner
        case "&":
            self = .admin
        case "@":
            self = .operatorUser
        case "%":
            self = .halfOperator
        case "+":
            self = .voiced
        default:
            return nil
        }
    }

    init?(mode: Character) {
        switch mode {
        case "q":
            self = .owner
        case "a":
            self = .admin
        case "o":
            self = .operatorUser
        case "h":
            self = .halfOperator
        case "v":
            self = .voiced
        default:
            return nil
        }
    }

    var rank: Int {
        switch self {
        case .owner:
            4
        case .admin:
            3
        case .operatorUser:
            2
        case .halfOperator:
            1
        case .voiced:
            0
        case .normal:
            -1
        }
    }
}
