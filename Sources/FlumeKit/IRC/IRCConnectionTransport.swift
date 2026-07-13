import Foundation
import CryptoKit
import Network
import Security

public enum IRCConnectionTransportState: Equatable, Sendable {
    case ready
    case failed(String)
    case cancelled
    case waiting(String)
}

public protocol IRCConnectionTransport: AnyObject, Sendable {
    var stateUpdateHandler: (@Sendable (IRCConnectionTransportState) -> Void)? { get set }

    func start(queue: DispatchQueue)
    func send(content: Data, completion: @escaping @Sendable (String?) -> Void)
    func receive(
        minimumIncompleteLength: Int,
        maximumLength: Int,
        completion: @escaping @Sendable (Data?, Bool, String?) -> Void
    )
    func cancel()
}

public typealias IRCConnectionTransportFactory = @Sendable (IRCServerConfiguration) throws -> any IRCConnectionTransport

public final class NetworkIRCConnectionTransport: IRCConnectionTransport, @unchecked Sendable {
    public var stateUpdateHandler: (@Sendable (IRCConnectionTransportState) -> Void)?

    private let connection: NWConnection

    public init(configuration: IRCServerConfiguration) throws {
        guard let nwPort = NWEndpoint.Port(rawValue: configuration.port) else {
            throw IRCSessionError.invalidPort
        }

        let parameters = Self.parameters(for: configuration)
        connection = NWConnection(
            host: NWEndpoint.Host(configuration.host),
            port: nwPort,
            using: parameters
        )

        connection.stateUpdateHandler = { [weak self] state in
            guard let self else { return }
            switch state {
            case .ready:
                self.stateUpdateHandler?(.ready)
            case .failed(let error):
                self.stateUpdateHandler?(.failed(error.localizedDescription))
            case .cancelled:
                self.stateUpdateHandler?(.cancelled)
            case .waiting(let error):
                self.stateUpdateHandler?(.waiting(error.localizedDescription))
            case .preparing, .setup:
                break
            @unknown default:
                break
            }
        }
    }

    public func start(queue: DispatchQueue) {
        connection.start(queue: queue)
    }

    public func send(content: Data, completion: @escaping @Sendable (String?) -> Void) {
        connection.send(content: content, completion: .contentProcessed { error in
            completion(error?.localizedDescription)
        })
    }

    public func receive(
        minimumIncompleteLength: Int,
        maximumLength: Int,
        completion: @escaping @Sendable (Data?, Bool, String?) -> Void
    ) {
        connection.receive(
            minimumIncompleteLength: minimumIncompleteLength,
            maximumLength: maximumLength
        ) { data, _, isComplete, error in
            completion(data, isComplete, error?.localizedDescription)
        }
    }

    public func cancel() {
        connection.cancel()
    }

    private static func parameters(for configuration: IRCServerConfiguration) -> NWParameters {
        guard configuration.useTLS else {
            return .tcp
        }

        let tlsOptions = NWProtocolTLS.Options()
        configureTLSOptions(tlsOptions, certificatePolicy: configuration.certificatePolicy)
        return NWParameters(tls: tlsOptions)
    }

    private static func configureTLSOptions(
        _ options: NWProtocolTLS.Options,
        certificatePolicy: IRCCertificatePolicy
    ) {
        sec_protocol_options_set_verify_block(
            options.securityProtocolOptions,
            { _, trust, completion in
                completion(evaluate(trust: trust, certificatePolicy: certificatePolicy))
            },
            DispatchQueue.global(qos: .utility)
        )
    }

    private static func evaluate(
        trust: sec_trust_t,
        certificatePolicy: IRCCertificatePolicy
    ) -> Bool {
        switch certificatePolicy {
        case .systemTrust:
            return evaluateSystemTrust(trust)
        case .pinnedLeafSHA256(let fingerprint):
            return leafCertificateSHA256(trust: trust) == normalizedFingerprint(fingerprint)
        case .allowUntrustedCertificates:
            return true
        }
    }

    private static func evaluateSystemTrust(_ trust: sec_trust_t) -> Bool {
        guard let secTrust = sec_trust_copy_ref(trust).takeRetainedValue() as SecTrust? else {
            return false
        }
        return SecTrustEvaluateWithError(secTrust, nil)
    }

    private static func leafCertificateSHA256(trust: sec_trust_t) -> String? {
        guard
            let secTrust = sec_trust_copy_ref(trust).takeRetainedValue() as SecTrust?,
            let chain = SecTrustCopyCertificateChain(secTrust) as? [SecCertificate],
            let leaf = chain.first
        else {
            return nil
        }

        let data = SecCertificateCopyData(leaf) as Data
        return SHA256.hash(data: data)
            .map { String(format: "%02x", $0) }
            .joined()
    }

    private static func normalizedFingerprint(_ fingerprint: String) -> String {
        fingerprint
            .filter { $0.isHexDigit }
            .lowercased()
    }
}
