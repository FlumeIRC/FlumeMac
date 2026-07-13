import Foundation
import FlumeKit
import Security

struct NetworkCredentials: Equatable, Sendable {
    var serverPassword: String?
    var saslPassword: String?

    var isEmpty: Bool {
        serverPassword == nil && saslPassword == nil
    }
}

struct NetworkCredentialStore: Sendable {
    private enum CredentialKind: String {
        case serverPassword = "server-password"
        case saslPassword = "sasl-password"
        case scriptSecret = "script-secret"
    }

    private let service = "app.flume.network-credentials"

    func credentials(for networkID: IRCNetwork.ID) -> NetworkCredentials {
        NetworkCredentials(
            serverPassword: read(.serverPassword, networkID: networkID),
            saslPassword: read(.saslPassword, networkID: networkID)
        )
    }

    func save(_ credentials: NetworkCredentials, for networkID: IRCNetwork.ID) {
        write(credentials.serverPassword, kind: .serverPassword, networkID: networkID)
        write(credentials.saslPassword, kind: .saslPassword, networkID: networkID)
    }

    func deleteCredentials(for networkID: IRCNetwork.ID) {
        delete(.serverPassword, networkID: networkID)
        delete(.saslPassword, networkID: networkID)
    }

    func scriptSecret(named name: String) -> String? {
        guard let normalizedName = normalizedScriptSecretName(name) else {
            return nil
        }
        return read(.scriptSecret, account: normalizedName)
    }

    func saveScriptSecret(named name: String, value: String) {
        guard let normalizedName = normalizedScriptSecretName(name) else {
            return
        }
        write(value, kind: .scriptSecret, account: normalizedName)
    }

    func deleteScriptSecret(named name: String) {
        guard let normalizedName = normalizedScriptSecretName(name) else {
            return
        }
        delete(.scriptSecret, account: normalizedName)
    }

    func configurationByHydratingCredentials(_ configuration: IRCServerConfiguration, networkID: IRCNetwork.ID) -> IRCServerConfiguration {
        let credentials = credentials(for: networkID)
        return IRCServerConfiguration(
            host: configuration.host,
            port: configuration.port,
            useTLS: configuration.useTLS,
            certificatePolicy: configuration.certificatePolicy,
            nickname: configuration.nickname,
            username: configuration.username,
            realName: configuration.realName,
            identityProfiles: configuration.identityProfiles,
            selectedIdentityProfileID: configuration.selectedIdentityProfileID,
            password: credentials.serverPassword,
            saslUsername: configuration.saslUsername,
            saslPassword: credentials.saslPassword,
            requestedCapabilities: configuration.requestedCapabilities,
            autoJoinChannels: configuration.autoJoinChannels,
            autoConnect: configuration.autoConnect
        )
    }

    private func read(_ kind: CredentialKind, networkID: IRCNetwork.ID) -> String? {
        read(kind, account: account(kind: kind, networkID: networkID))
    }

    private func read(_ kind: CredentialKind, account: String) -> String? {
        var query = baseQuery(kind: kind, account: account)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne

        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess,
              let data = result as? Data,
              let value = String(data: data, encoding: .utf8),
              !value.isEmpty
        else {
            return nil
        }

        return value
    }

    private func write(_ value: String?, kind: CredentialKind, networkID: IRCNetwork.ID) {
        write(value, kind: kind, account: account(kind: kind, networkID: networkID))
    }

    private func write(_ value: String?, kind: CredentialKind, account: String) {
        guard let value, !value.isEmpty else {
            delete(kind, account: account)
            return
        }

        let data = Data(value.utf8)
        let query = baseQuery(kind: kind, account: account)
        let attributes: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        ]

        let updateStatus = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        if updateStatus == errSecItemNotFound {
            var addQuery = query
            addQuery[kSecValueData as String] = data
            addQuery[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            SecItemAdd(addQuery as CFDictionary, nil)
        }
    }

    private func delete(_ kind: CredentialKind, networkID: IRCNetwork.ID) {
        delete(kind, account: account(kind: kind, networkID: networkID))
    }

    private func delete(_ kind: CredentialKind, account: String) {
        SecItemDelete(baseQuery(kind: kind, account: account) as CFDictionary)
    }

    private func baseQuery(kind: CredentialKind, networkID: IRCNetwork.ID) -> [String: Any] {
        baseQuery(kind: kind, account: account(kind: kind, networkID: networkID))
    }

    private func baseQuery(kind: CredentialKind, account: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
    }

    private func account(kind: CredentialKind, networkID: IRCNetwork.ID) -> String {
        "\(networkID.uuidString).\(kind.rawValue)"
    }

    private func normalizedScriptSecretName(_ name: String) -> String? {
        let normalized = name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return normalized.isEmpty ? nil : "script-secret.\(normalized)"
    }
}

extension NetworkCredentialStore: ScriptSecretProvider {
    func secret(named name: String, for script: ScriptDefinition) -> String? {
        guard script.allowsKeychainSecret(named: name) else {
            return nil
        }
        return scriptSecret(named: name)
    }
}
