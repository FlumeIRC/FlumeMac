import Foundation

public enum IRCCaseMapping: String, Codable, Hashable, Sendable {
    case ascii
    case rfc1459
    case strictRFC1459 = "strict-rfc1459"

    public func fold(_ source: String) -> String {
        var result = source.lowercased()
        guard self != .ascii else {
            return result
        }

        result = result
            .replacingOccurrences(of: "[", with: "{")
            .replacingOccurrences(of: "]", with: "}")
            .replacingOccurrences(of: "\\", with: "|")
        if self == .rfc1459 {
            result = result.replacingOccurrences(of: "^", with: "~")
        }
        return result
    }
}

public struct IRCChannelModes: Codable, Hashable, Sendable {
    public var list: String
    public var alwaysHasParameter: String
    public var parameterWhenSet: String
    public var noParameter: String

    public init(source: String = "b,k,l,imnst") {
        let groups = source.split(separator: ",", omittingEmptySubsequences: false).map(String.init)
        list = groups.indices.contains(0) ? groups[0] : ""
        alwaysHasParameter = groups.indices.contains(1) ? groups[1] : ""
        parameterWhenSet = groups.indices.contains(2) ? groups[2] : ""
        noParameter = groups.indices.contains(3) ? groups[3] : ""
    }
}

public struct IRCServerFeatures: Codable, Hashable, Sendable {
    public var tokens: [String: String?]
    public var caseMapping: IRCCaseMapping
    public var channelTypes: String
    public var prefixModes: String
    public var prefixSymbols: String
    public var channelModes: IRCChannelModes

    public init(
        tokens: [String: String?] = [:],
        caseMapping: IRCCaseMapping = .rfc1459,
        channelTypes: String = "#&",
        prefixModes: String = "qaohv",
        prefixSymbols: String = "~&@%+",
        channelModes: IRCChannelModes = IRCChannelModes()
    ) {
        self.tokens = tokens
        self.caseMapping = caseMapping
        self.channelTypes = channelTypes
        self.prefixModes = prefixModes
        self.prefixSymbols = prefixSymbols
        self.channelModes = channelModes
    }

    public mutating func applyISupport(parameters: ArraySlice<String>) {
        for token in parameters {
            if token.hasPrefix("-") {
                let key = String(token.dropFirst()).uppercased()
                tokens.removeValue(forKey: key)
                resetFeature(for: key)
                continue
            }

            let pieces = token.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
            let key = String(pieces[0]).uppercased()
            let value = pieces.count == 2 ? String(pieces[1]) : nil
            tokens[key] = value

            switch key {
            case "CASEMAPPING":
                if let value, let mapping = IRCCaseMapping(rawValue: value.lowercased()) {
                    caseMapping = mapping
                }
            case "CHANTYPES":
                if let value, !value.isEmpty {
                    channelTypes = value
                }
            case "PREFIX":
                if let value,
                   value.hasPrefix("("),
                   let end = value.firstIndex(of: ")") {
                    prefixModes = String(value[value.index(after: value.startIndex)..<end])
                    prefixSymbols = String(value[value.index(after: end)...])
                }
            case "CHANMODES":
                if let value {
                    channelModes = IRCChannelModes(source: value)
                }
            default:
                break
            }
        }
    }

    private mutating func resetFeature(for key: String) {
        let defaults = IRCServerFeatures()
        switch key {
        case "CASEMAPPING":
            caseMapping = defaults.caseMapping
        case "CHANTYPES":
            channelTypes = defaults.channelTypes
        case "PREFIX":
            prefixModes = defaults.prefixModes
            prefixSymbols = defaults.prefixSymbols
        case "CHANMODES":
            channelModes = defaults.channelModes
        default:
            break
        }
    }

    public func memberMode(forMode character: Character) -> MemberMode? {
        guard let index = prefixModes.firstIndex(of: character) else {
            return MemberMode(mode: character)
        }
        let offset = prefixModes.distance(from: prefixModes.startIndex, to: index)
        guard let symbolIndex = prefixSymbols.index(prefixSymbols.startIndex, offsetBy: offset, limitedBy: prefixSymbols.endIndex),
              symbolIndex < prefixSymbols.endIndex else {
            return MemberMode(mode: character)
        }
        return MemberMode(prefix: prefixSymbols[symbolIndex])
    }

    public func prefixModeMap() -> [Character: MemberMode] {
        Dictionary(uniqueKeysWithValues: zip(prefixSymbols, prefixModes).compactMap { symbol, mode in
            memberMode(forMode: mode).map { (symbol, $0) }
        })
    }
}
