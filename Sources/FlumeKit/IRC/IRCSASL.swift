import Foundation

public enum IRCSASL {
    public static func plainPayload(username: String, password: String, authorizationIdentity: String = "") -> String {
        let source = "\(authorizationIdentity)\u{0}\(username)\u{0}\(password)"
        return Data(source.utf8).base64EncodedString()
    }

    public static func authenticateChunks(for payload: String) -> [String] {
        let chunks = stride(from: 0, to: payload.utf8.count, by: 400).map { offset in
            let start = payload.index(payload.startIndex, offsetBy: offset)
            let end = payload.index(start, offsetBy: min(400, payload.distance(from: start, to: payload.endIndex)))
            return String(payload[start..<end])
        }
        if payload.utf8.count.isMultiple(of: 400) {
            return chunks + ["+"]
        }
        return chunks
    }
}
