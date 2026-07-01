import Foundation

public enum IRCSASL {
    public static func plainPayload(username: String, password: String, authorizationIdentity: String = "") -> String {
        let source = "\(authorizationIdentity)\u{0}\(username)\u{0}\(password)"
        return Data(source.utf8).base64EncodedString()
    }
}
