import Foundation
import Network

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

        let parameters: NWParameters = configuration.useTLS ? .tls : .tcp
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
}
