import Foundation

public struct IRCCTCPMessage: Equatable, Hashable, Sendable {
    public var command: String
    public var parameters: String?

    public init(command: String, parameters: String? = nil) {
        self.command = command.uppercased()
        self.parameters = parameters
    }

    public static func parse(_ source: String) -> IRCCTCPMessage? {
        guard source.hasPrefix("\u{1}"), source.hasSuffix("\u{1}"), source.count >= 2 else {
            return nil
        }
        let content = source.dropFirst().dropLast()
        let pieces = content.split(separator: " ", maxSplits: 1, omittingEmptySubsequences: true)
        guard let command = pieces.first, !command.isEmpty else {
            return nil
        }
        return IRCCTCPMessage(
            command: String(command),
            parameters: pieces.count == 2 ? String(pieces[1]) : nil
        )
    }

    public var encoded: String {
        "\u{1}\(command)\(parameters.map { " \($0)" } ?? "")\u{1}"
    }
}

public enum IRCMessageSplitter {
    public static func split(_ source: String, maximumBytes: Int) -> [String] {
        guard maximumBytes > 0, source.utf8.count > maximumBytes else {
            return [source]
        }

        var chunks: [String] = []
        var current = ""
        var currentBytes = 0

        for character in source {
            let value = String(character)
            let bytes = value.utf8.count
            if currentBytes + bytes > maximumBytes, !current.isEmpty {
                chunks.append(current)
                current = ""
                currentBytes = 0
            }

            if bytes > maximumBytes {
                continue
            }
            current.append(character)
            currentBytes += bytes
        }

        if !current.isEmpty {
            chunks.append(current)
        }
        return chunks.isEmpty ? [""] : chunks
    }

    public static func trailingChunks(
        command: String,
        parameters: [String],
        tags: [String: String?] = [:],
        text: String,
        wrappingPrefix: String = "",
        wrappingSuffix: String = "",
        maximumLineBytes: Int = 512
    ) -> [String] {
        let template = RawIRCMessage(
            tags: tags,
            command: IRCCommand(command),
            parameters: parameters,
            trailing: wrappingPrefix + wrappingSuffix
        )
        let overhead = IRCParser().serialize(template).utf8.count
        return split(text, maximumBytes: max(1, maximumLineBytes - overhead))
    }
}
