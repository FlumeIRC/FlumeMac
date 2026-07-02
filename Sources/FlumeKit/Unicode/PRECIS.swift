import Foundation

public enum PRECISError: Error, Equatable, LocalizedError, Sendable {
    case empty
    case disallowedScalar(UInt32)
    case didNotStabilize

    public var errorDescription: String? {
        switch self {
        case .empty:
            "The prepared string is empty."
        case .disallowedScalar(let value):
            "Unicode scalar U+\(String(value, radix: 16, uppercase: true)) is not allowed."
        case .didNotStabilize:
            "Unicode preparation did not produce a stable result."
        }
    }
}

/// Client-side preparation and comparison helpers for the PRECIS profiles
/// defined by RFC 8265 and RFC 8266. Servers remain authoritative for final
/// profile enforcement.
public enum PRECIS {
    public static func prepareNickname(_ source: String) throws -> String {
        var current = source

        for _ in 0..<4 {
            let mapped = collapseASCIISpaces(in: mapNonASCIISpaces(in: current))
                .precomposedStringWithCompatibilityMapping
            try validateFreeform(mapped)

            guard !mapped.isEmpty else {
                throw PRECISError.empty
            }
            if mapped == current {
                return mapped
            }
            current = mapped
        }

        throw PRECISError.didNotStabilize
    }

    public static func nicknameComparisonKey(_ source: String) throws -> String {
        let prepared = try prepareNickname(source)
        return prepared.lowercased().precomposedStringWithCompatibilityMapping
    }

    public static func prepareUsernameCaseMapped(_ source: String) throws -> String {
        let widthMapped = source.applyingTransform(.fullwidthToHalfwidth, reverse: false) ?? source
        try validateIdentifier(widthMapped)

        let prepared = widthMapped.lowercased().precomposedStringWithCanonicalMapping
        guard !prepared.isEmpty else {
            throw PRECISError.empty
        }
        return prepared
    }

    public static func prepareOpaqueString(_ source: String) throws -> String {
        let prepared = mapNonASCIISpaces(in: source).precomposedStringWithCanonicalMapping
        try validateFreeform(prepared)
        guard !prepared.isEmpty else {
            throw PRECISError.empty
        }
        return prepared
    }

    private static func mapNonASCIISpaces(in source: String) -> String {
        String(source.unicodeScalars.map { scalar in
            scalar.properties.generalCategory == .spaceSeparator && scalar.value != 0x20
                ? " "
                : String(scalar)
        }.joined())
    }

    private static func collapseASCIISpaces(in source: String) -> String {
        source
            .split(separator: " ", omittingEmptySubsequences: true)
            .joined(separator: " ")
    }

    private static func validateFreeform(_ source: String) throws {
        for scalar in source.unicodeScalars where isUnsafe(scalar) {
            throw PRECISError.disallowedScalar(scalar.value)
        }
    }

    private static func validateIdentifier(_ source: String) throws {
        guard source.first != " ", source.last != " " else {
            throw PRECISError.disallowedScalar(0x20)
        }

        for scalar in source.unicodeScalars {
            if isUnsafe(scalar) {
                throw PRECISError.disallowedScalar(scalar.value)
            }

            if scalar.value < 0x80 {
                let allowedASCII = CharacterSet.alphanumerics
                    .union(CharacterSet(charactersIn: "-._~@ "))
                guard allowedASCII.contains(scalar) else {
                    throw PRECISError.disallowedScalar(scalar.value)
                }
                continue
            }

            switch scalar.properties.generalCategory {
            case .uppercaseLetter, .lowercaseLetter, .titlecaseLetter, .modifierLetter,
                 .otherLetter, .nonspacingMark, .spacingMark, .decimalNumber,
                 .connectorPunctuation:
                break
            default:
                throw PRECISError.disallowedScalar(scalar.value)
            }
        }
    }

    private static func isUnsafe(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.properties.generalCategory {
        case .control, .format, .privateUse, .surrogate, .unassigned,
             .lineSeparator, .paragraphSeparator:
            true
        default:
            false
        }
    }
}
