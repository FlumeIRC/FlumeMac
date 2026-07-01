import Foundation

public struct RawIRCMessage: Equatable, Hashable, Sendable {
    public var tags: [String: String?]
    public var prefix: IRCPrefix?
    public var command: IRCCommand
    public var parameters: [String]
    public var trailing: String?

    public init(
        tags: [String: String?] = [:],
        prefix: IRCPrefix? = nil,
        command: IRCCommand,
        parameters: [String] = [],
        trailing: String? = nil
    ) {
        self.tags = tags
        self.prefix = prefix
        self.command = command
        self.parameters = parameters
        self.trailing = trailing
    }
}

public struct IRCPrefix: Equatable, Hashable, Sendable {
    public var rawValue: String
    public var nick: String?
    public var user: String?
    public var host: String?

    public init(rawValue: String) {
        self.rawValue = rawValue

        let nickAndRest = rawValue.split(separator: "!", maxSplits: 1, omittingEmptySubsequences: false)
        guard nickAndRest.count == 2 else {
            nick = nil
            user = nil
            host = rawValue
            return
        }

        nick = String(nickAndRest[0])
        let userAndHost = nickAndRest[1].split(separator: "@", maxSplits: 1, omittingEmptySubsequences: false)
        user = userAndHost.first.map(String.init)
        host = userAndHost.count == 2 ? String(userAndHost[1]) : nil
    }
}

public enum IRCCommand: Equatable, Hashable, Sendable {
    case named(String)
    case numeric(Int)

    public init(_ rawValue: String) {
        if rawValue.count == 3, let numeric = Int(rawValue) {
            self = .numeric(numeric)
        } else {
            self = .named(rawValue.uppercased())
        }
    }

    public var rawValue: String {
        switch self {
        case .named(let value):
            value
        case .numeric(let value):
            String(format: "%03d", value)
        }
    }
}

public enum IRCParseError: Error, Equatable {
    case emptyLine
    case missingCommand
}

public struct IRCParser: Sendable {
    public init() {}

    public func parse(_ line: String) throws -> RawIRCMessage {
        var cursor = line.trimmingCharacters(in: CharacterSet(charactersIn: "\r\n"))
        guard !cursor.isEmpty else {
            throw IRCParseError.emptyLine
        }

        let tags = parseTags(from: &cursor)
        let prefix = parsePrefix(from: &cursor)
        guard let commandToken = consumeToken(from: &cursor) else {
            throw IRCParseError.missingCommand
        }

        var parameters: [String] = []
        var trailing: String?

        while !cursor.isEmpty {
            trimLeadingSpaces(&cursor)

            if cursor.hasPrefix(":") {
                cursor.removeFirst()
                trailing = cursor
                break
            }

            if let parameter = consumeToken(from: &cursor) {
                parameters.append(parameter)
            }
        }

        return RawIRCMessage(
            tags: tags,
            prefix: prefix,
            command: IRCCommand(commandToken),
            parameters: parameters,
            trailing: trailing
        )
    }

    public func serialize(_ message: RawIRCMessage) -> String {
        var parts: [String] = []

        if !message.tags.isEmpty {
            let tagSource = message.tags
                .sorted { $0.key < $1.key }
                .map { key, value in
                    if let value {
                        "\(key)=\(escapeTagValue(value))"
                    } else {
                        key
                    }
                }
                .joined(separator: ";")
            parts.append("@\(tagSource)")
        }

        if let prefix = message.prefix {
            parts.append(":\(prefix.rawValue)")
        }

        parts.append(message.command.rawValue)
        parts.append(contentsOf: message.parameters)

        if let trailing = message.trailing {
            parts.append(":\(trailing)")
        }

        return parts.joined(separator: " ") + "\r\n"
    }

    private func parseTags(from cursor: inout String) -> [String: String?] {
        guard cursor.hasPrefix("@"), let endIndex = cursor.firstIndex(of: " ") else {
            return [:]
        }

        let rawTags = cursor[cursor.index(after: cursor.startIndex)..<endIndex]
        cursor.removeSubrange(cursor.startIndex...endIndex)

        var tags: [String: String?] = [:]
        for rawTag in rawTags.split(separator: ";", omittingEmptySubsequences: false) {
            let pair = rawTag.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
            let key = String(pair[0])
            let value = pair.count == 2 ? unescapeTagValue(String(pair[1])) : nil
            tags[key] = value
        }

        return tags
    }

    private func parsePrefix(from cursor: inout String) -> IRCPrefix? {
        trimLeadingSpaces(&cursor)
        guard cursor.hasPrefix(":"), let endIndex = cursor.firstIndex(of: " ") else {
            return nil
        }

        let start = cursor.index(after: cursor.startIndex)
        let rawPrefix = String(cursor[start..<endIndex])
        cursor.removeSubrange(cursor.startIndex...endIndex)
        return IRCPrefix(rawValue: rawPrefix)
    }

    private func consumeToken(from cursor: inout String) -> String? {
        trimLeadingSpaces(&cursor)
        guard !cursor.isEmpty else {
            return nil
        }

        if let endIndex = cursor.firstIndex(of: " ") {
            let token = String(cursor[..<endIndex])
            cursor.removeSubrange(cursor.startIndex...endIndex)
            return token
        }

        let token = cursor
        cursor.removeAll()
        return token
    }

    private func trimLeadingSpaces(_ value: inout String) {
        while value.first == " " {
            value.removeFirst()
        }
    }

    private func unescapeTagValue(_ value: String) -> String {
        value
            .replacingOccurrences(of: "\\:", with: ";")
            .replacingOccurrences(of: "\\s", with: " ")
            .replacingOccurrences(of: "\\r", with: "\r")
            .replacingOccurrences(of: "\\n", with: "\n")
            .replacingOccurrences(of: "\\\\", with: "\\")
    }

    private func escapeTagValue(_ value: String) -> String {
        value
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: ";", with: "\\:")
            .replacingOccurrences(of: " ", with: "\\s")
            .replacingOccurrences(of: "\r", with: "\\r")
            .replacingOccurrences(of: "\n", with: "\\n")
    }
}
