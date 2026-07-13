import Foundation

public struct IRCServerConfiguration: Codable, Equatable, Hashable, Sendable {
    public var host: String
    public var port: UInt16
    public var useTLS: Bool
    public var certificatePolicy: IRCCertificatePolicy
    public var nickname: String
    public var username: String
    public var realName: String
    public var identityProfiles: [IRCIdentityProfile]
    public var selectedIdentityProfileID: IRCIdentityProfile.ID?
    public var password: String?
    public var saslUsername: String?
    public var saslPassword: String?
    public var requestedCapabilities: [String]
    public var autoJoinChannels: [String]
    public var autoConnect: Bool

    private enum CodingKeys: String, CodingKey {
        case host
        case port
        case useTLS
        case certificatePolicy
        case nickname
        case username
        case realName
        case identityProfiles
        case selectedIdentityProfileID
        case password
        case saslUsername
        case saslPassword
        case requestedCapabilities
        case autoJoinChannels
        case autoConnect
    }

    public init(
        host: String,
        port: UInt16 = 6697,
        useTLS: Bool = true,
        certificatePolicy: IRCCertificatePolicy = .systemTrust,
        nickname: String,
        username: String? = nil,
        realName: String? = nil,
        identityProfiles: [IRCIdentityProfile] = [],
        selectedIdentityProfileID: IRCIdentityProfile.ID? = nil,
        password: String? = nil,
        saslUsername: String? = nil,
        saslPassword: String? = nil,
        requestedCapabilities: [String] = IRCCapabilityProfile.modernDefaults,
        autoJoinChannels: [String] = [],
        autoConnect: Bool = false
    ) {
        self.host = host
        self.port = port
        self.useTLS = useTLS
        self.certificatePolicy = certificatePolicy
        self.nickname = nickname
        self.username = username ?? nickname
        self.realName = realName ?? nickname
        self.identityProfiles = Self.normalizedIdentityProfiles(
            identityProfiles,
            fallback: IRCIdentityProfile(
                id: selectedIdentityProfileID ?? UUID(),
                name: "Default",
                nickname: nickname,
                username: username ?? nickname,
                realName: realName ?? nickname,
                saslUsername: saslUsername
            )
        )
        self.selectedIdentityProfileID = Self.selectedIdentityProfileID(
            selectedIdentityProfileID,
            profiles: self.identityProfiles
        )
        self.password = password
        self.saslUsername = saslUsername
        self.saslPassword = saslPassword
        var capabilities = requestedCapabilities
        if saslPassword != nil, !capabilities.contains(IRCCapabilityName.sasl) {
            capabilities.append(IRCCapabilityName.sasl)
        }
        self.requestedCapabilities = IRCCapabilityProfile.supportedNames(from: capabilities)
        self.autoJoinChannels = Self.normalizedAutoJoinChannels(autoJoinChannels)
        self.autoConnect = autoConnect
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let host = try container.decode(String.self, forKey: .host)
        let nickname = try container.decode(String.self, forKey: .nickname)

        self.init(
            host: host,
            port: try container.decodeIfPresent(UInt16.self, forKey: .port) ?? 6697,
            useTLS: try container.decodeIfPresent(Bool.self, forKey: .useTLS) ?? true,
            certificatePolicy: try container.decodeIfPresent(IRCCertificatePolicy.self, forKey: .certificatePolicy) ?? .systemTrust,
            nickname: nickname,
            username: try container.decodeIfPresent(String.self, forKey: .username),
            realName: try container.decodeIfPresent(String.self, forKey: .realName),
            identityProfiles: try container.decodeIfPresent([IRCIdentityProfile].self, forKey: .identityProfiles) ?? [],
            selectedIdentityProfileID: try container.decodeIfPresent(IRCIdentityProfile.ID.self, forKey: .selectedIdentityProfileID),
            password: try container.decodeIfPresent(String.self, forKey: .password),
            saslUsername: try container.decodeIfPresent(String.self, forKey: .saslUsername),
            saslPassword: try container.decodeIfPresent(String.self, forKey: .saslPassword),
            requestedCapabilities: try container.decodeIfPresent([String].self, forKey: .requestedCapabilities) ?? IRCCapabilityProfile.modernDefaults,
            autoJoinChannels: try container.decodeIfPresent([String].self, forKey: .autoJoinChannels) ?? [],
            autoConnect: try container.decodeIfPresent(Bool.self, forKey: .autoConnect) ?? false
        )
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(host, forKey: .host)
        try container.encode(port, forKey: .port)
        try container.encode(useTLS, forKey: .useTLS)
        try container.encode(certificatePolicy, forKey: .certificatePolicy)
        try container.encode(nickname, forKey: .nickname)
        try container.encode(username, forKey: .username)
        try container.encode(realName, forKey: .realName)
        try container.encode(identityProfiles, forKey: .identityProfiles)
        try container.encodeIfPresent(selectedIdentityProfileID, forKey: .selectedIdentityProfileID)
        try container.encodeIfPresent(password, forKey: .password)
        try container.encodeIfPresent(saslUsername, forKey: .saslUsername)
        try container.encodeIfPresent(saslPassword, forKey: .saslPassword)
        try container.encode(requestedCapabilities, forKey: .requestedCapabilities)
        try container.encode(autoJoinChannels, forKey: .autoJoinChannels)
        try container.encode(autoConnect, forKey: .autoConnect)
    }

    public var usesSASLPlain: Bool {
        saslPassword != nil
    }

    public var selectedIdentityProfile: IRCIdentityProfile? {
        guard let selectedIdentityProfileID else {
            return identityProfiles.first
        }
        return identityProfiles.first { $0.id == selectedIdentityProfileID } ?? identityProfiles.first
    }

    private static func normalizedAutoJoinChannels(_ channels: [String]) -> [String] {
        var seen = Set<String>()
        return channels.compactMap { channel in
            let trimmed = channel.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else {
                return nil
            }

            let normalized = isChannelName(trimmed) ? trimmed : "#\(trimmed)"
            guard seen.insert(normalized.lowercased()).inserted else {
                return nil
            }
            return normalized
        }
    }

    private static func isChannelName(_ value: String) -> Bool {
        value.hasPrefix("#") || value.hasPrefix("&") || value.hasPrefix("+") || value.hasPrefix("!")
    }

    private static func normalizedIdentityProfiles(
        _ profiles: [IRCIdentityProfile],
        fallback: IRCIdentityProfile
    ) -> [IRCIdentityProfile] {
        var seen = Set<IRCIdentityProfile.ID>()
        let normalized = profiles.compactMap { profile -> IRCIdentityProfile? in
            guard seen.insert(profile.id).inserted else {
                return nil
            }
            return profile.normalized()
        }
        return normalized.isEmpty ? [fallback.normalized()] : normalized
    }

    private static func selectedIdentityProfileID(
        _ selectedID: IRCIdentityProfile.ID?,
        profiles: [IRCIdentityProfile]
    ) -> IRCIdentityProfile.ID? {
        if let selectedID, profiles.contains(where: { $0.id == selectedID }) {
            return selectedID
        }
        return profiles.first?.id
    }
}

public struct IRCIdentityProfile: Identifiable, Codable, Equatable, Hashable, Sendable {
    public var id: UUID
    public var name: String
    public var nickname: String
    public var username: String
    public var realName: String
    public var saslUsername: String?

    public init(
        id: UUID = UUID(),
        name: String,
        nickname: String,
        username: String? = nil,
        realName: String? = nil,
        saslUsername: String? = nil
    ) {
        self.id = id
        self.name = name
        self.nickname = nickname
        self.username = username ?? nickname
        self.realName = realName ?? nickname
        self.saslUsername = saslUsername
    }

    public func normalized() -> IRCIdentityProfile {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedNickname = nickname.trimmingCharacters(in: .whitespacesAndNewlines)
        let fallbackNickname = trimmedNickname.isEmpty ? "nickname" : trimmedNickname
        let trimmedUsername = username.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedRealName = realName.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedSASLUsername = saslUsername?.trimmingCharacters(in: .whitespacesAndNewlines)
        return IRCIdentityProfile(
            id: id,
            name: trimmedName.isEmpty ? fallbackNickname : trimmedName,
            nickname: fallbackNickname,
            username: trimmedUsername.isEmpty ? fallbackNickname : trimmedUsername,
            realName: trimmedRealName.isEmpty ? fallbackNickname : trimmedRealName,
            saslUsername: trimmedSASLUsername?.isEmpty == false ? trimmedSASLUsername : nil
        )
    }
}

public enum IRCCertificatePolicy: Codable, Equatable, Hashable, Sendable {
    case systemTrust
    case pinnedLeafSHA256(String)
    case allowUntrustedCertificates

    private enum CodingKeys: String, CodingKey {
        case mode
        case fingerprint
    }

    private enum Mode: String, Codable {
        case systemTrust
        case pinnedLeafSHA256
        case allowUntrustedCertificates
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let mode = try container.decodeIfPresent(Mode.self, forKey: .mode) ?? .systemTrust
        switch mode {
        case .systemTrust:
            self = .systemTrust
        case .pinnedLeafSHA256:
            self = .pinnedLeafSHA256(try container.decodeIfPresent(String.self, forKey: .fingerprint) ?? "")
        case .allowUntrustedCertificates:
            self = .allowUntrustedCertificates
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .systemTrust:
            try container.encode(Mode.systemTrust, forKey: .mode)
        case .pinnedLeafSHA256(let fingerprint):
            try container.encode(Mode.pinnedLeafSHA256, forKey: .mode)
            try container.encode(fingerprint, forKey: .fingerprint)
        case .allowUntrustedCertificates:
            try container.encode(Mode.allowUntrustedCertificates, forKey: .mode)
        }
    }
}

public enum IRCSessionState: Equatable, Sendable {
    case idle
    case connecting
    case connected
    case registered
    case waitingToReconnect(seconds: Double)
    case disconnected
    case failed(String)
}

public enum IRCSessionEvent: Equatable, Sendable {
    case stateChanged(IRCSessionState)
    case message(RawIRCMessage)
    case parseError(line: String, reason: String)
    case outbound(String)
    case capabilitiesUpdated(IRCCapabilityProfile)
}

public enum IRCSessionError: Error, Equatable {
    case alreadyConnected
    case invalidPort
    case notConnected
    case encodingFailed
}

public typealias IRCReconnectDelayProvider = @Sendable (_ attempt: Int) -> Double

public actor IRCSession {
    public nonisolated let events: AsyncStream<IRCSessionEvent>

    private let configuration: IRCServerConfiguration
    private let parser: IRCParser
    private let queue: DispatchQueue
    private let eventContinuation: AsyncStream<IRCSessionEvent>.Continuation
    private let transportFactory: IRCConnectionTransportFactory
    private let reconnectDelayProvider: IRCReconnectDelayProvider

    private var connection: (any IRCConnectionTransport)?
    private var state: IRCSessionState = .idle
    private var inboundBuffer = Data()
    private var reconnectAttempt = 0
    private var shouldReconnect = true
    private var reconnectTask: Task<Void, Never>?
    private var pendingCapabilities = Set<String>()
    private var capabilityProfile: IRCCapabilityProfile
    private var isAuthenticatingWithSASL = false
    private var didSendCapEnd = false
    private var isCollectingCapabilityList = false
    private var queuedLines: [String] = []
    private var outboundDrainTask: Task<Void, Never>?

    public init(
        configuration: IRCServerConfiguration,
        parser: IRCParser = IRCParser(),
        transportFactory: @escaping IRCConnectionTransportFactory = { try NetworkIRCConnectionTransport(configuration: $0) },
        reconnectDelayProvider: @escaping IRCReconnectDelayProvider = { min(pow(2.0, Double($0)), 30.0) }
    ) {
        self.configuration = configuration
        self.parser = parser
        self.transportFactory = transportFactory
        self.reconnectDelayProvider = reconnectDelayProvider
        capabilityProfile = IRCCapabilityProfile(requested: configuration.requestedCapabilities)
        queue = DispatchQueue(label: "app.flume.irc-session.\(configuration.host)")

        var continuation: AsyncStream<IRCSessionEvent>.Continuation!
        events = AsyncStream { streamContinuation in
            continuation = streamContinuation
        }
        eventContinuation = continuation
    }

    deinit {
        eventContinuation.finish()
    }

    public func connect() throws {
        guard connection == nil else {
            throw IRCSessionError.alreadyConnected
        }

        shouldReconnect = true
        reconnectTask?.cancel()
        reconnectTask = nil
        pendingCapabilities.removeAll()
        inboundBuffer.removeAll()
        isAuthenticatingWithSASL = false
        didSendCapEnd = false
        isCollectingCapabilityList = false
        queuedLines.removeAll()
        outboundDrainTask?.cancel()
        outboundDrainTask = nil
        capabilityProfile = IRCCapabilityProfile(requested: configuration.requestedCapabilities)
        eventContinuation.yield(.capabilitiesUpdated(capabilityProfile))
        transition(to: .connecting)

        let transport = try transportFactory(configuration)
        connection = transport

        transport.stateUpdateHandler = { [weak self, weak transport] newState in
            guard let transport else { return }
            guard let self else { return }
            Task {
                await self.handleConnectionState(newState, connection: transport)
            }
        }

        receive(on: transport)
        transport.start(queue: queue)
    }

    public func disconnect() {
        shouldReconnect = false
        reconnectTask?.cancel()
        reconnectTask = nil
        pendingCapabilities.removeAll()
        isAuthenticatingWithSASL = false
        didSendCapEnd = false
        isCollectingCapabilityList = false
        queuedLines.removeAll()
        outboundDrainTask?.cancel()
        outboundDrainTask = nil
        capabilityProfile = IRCCapabilityProfile(requested: configuration.requestedCapabilities)
        eventContinuation.yield(.capabilitiesUpdated(capabilityProfile))
        connection?.cancel()
        connection = nil
        transition(to: .disconnected)
    }

    public func send(_ message: RawIRCMessage) throws {
        try sendRaw(parser.serialize(message))
    }

    public func sendCommand(_ command: String, parameters: [String] = [], trailing: String? = nil) throws {
        try send(
            RawIRCMessage(
                command: IRCCommand(command),
                parameters: parameters,
                trailing: trailing
            )
        )
    }

    public func sendRaw(_ line: String) throws {
        guard let connection else {
            throw IRCSessionError.notConnected
        }

        let terminatedLine = line.hasSuffix("\r\n") ? line : line + "\r\n"
        guard let data = terminatedLine.data(using: .utf8) else {
            throw IRCSessionError.encodingFailed
        }

        eventContinuation.yield(.outbound(terminatedLine.trimmingCharacters(in: CharacterSet(charactersIn: "\r\n"))))
        connection.send(content: data) { [weak self] error in
            guard let self, let error else { return }
            Task {
                await self.fail(error)
            }
        }
    }

    public func sendQueued(_ message: RawIRCMessage) throws {
        guard connection != nil else {
            throw IRCSessionError.notConnected
        }
        queuedLines.append(parser.serialize(message))
        guard outboundDrainTask == nil else {
            return
        }

        outboundDrainTask = Task { [weak self] in
            await self?.drainOutboundQueue()
        }
    }

    private func drainOutboundQueue() async {
        while !Task.isCancelled, !queuedLines.isEmpty {
            let line = queuedLines.removeFirst()
            do {
                try sendRaw(line)
            } catch {
                fail(String(describing: error))
                break
            }
            if !queuedLines.isEmpty {
                try? await Task.sleep(for: .milliseconds(650))
            }
        }
        outboundDrainTask = nil
    }

    private func handleConnectionState(_ newState: IRCConnectionTransportState, connection sourceConnection: any IRCConnectionTransport) {
        guard isCurrentConnection(sourceConnection) else {
            return
        }

        switch newState {
        case .ready:
            reconnectTask?.cancel()
            reconnectTask = nil
            transition(to: .connected)
            register()
        case .failed(let reason):
            fail(reason)
            scheduleReconnect()
        case .cancelled:
            connection = nil
            transition(to: .disconnected)
        case .waiting(let reason):
            transition(to: .failed(reason))
        }
    }

    private func register() {
        do {
            if !configuration.requestedCapabilities.isEmpty {
                isCollectingCapabilityList = true
                try sendCommand("CAP", parameters: ["LS", "302"])
            }

            if let password = configuration.password {
                try sendCommand("PASS", parameters: [password])
            }

            try sendCommand("NICK", parameters: [configuration.nickname])
            try sendCommand("USER", parameters: [configuration.username, "0", "*"], trailing: configuration.realName)

        } catch {
            fail(String(describing: error))
        }
    }

    private func receive(on connection: any IRCConnectionTransport) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 4096) { [weak self, weak connection] data, isComplete, error in
            guard let self else { return }
            guard let connection else { return }

            Task {
                await self.handleReceive(data: data, isComplete: isComplete, error: error, connection: connection)
            }
        }
    }

    private func handleReceive(data: Data?, isComplete: Bool, error: String?, connection: any IRCConnectionTransport) {
        guard isCurrentConnection(connection) else {
            return
        }

        if let data, !data.isEmpty {
            inboundBuffer.append(data)
            drainInboundBuffer()
        }

        if let error {
            fail(error)
            scheduleReconnect()
            return
        }

        if isComplete {
            transition(to: .disconnected)
            scheduleReconnect()
            return
        }

        receive(on: connection)
    }

    private func isCurrentConnection(_ sourceConnection: any IRCConnectionTransport) -> Bool {
        guard let connection else {
            return false
        }
        return (connection as AnyObject) === (sourceConnection as AnyObject)
    }

    private func drainInboundBuffer() {
        let delimiter = Data([13, 10])

        while let range = inboundBuffer.range(of: delimiter) {
            let lineData = inboundBuffer.subdata(in: inboundBuffer.startIndex..<range.lowerBound)
            inboundBuffer.removeSubrange(inboundBuffer.startIndex..<range.upperBound)

            guard let line = String(data: lineData, encoding: .utf8) else {
                eventContinuation.yield(.parseError(line: "<non-utf8>", reason: "Line was not valid UTF-8"))
                continue
            }

            handleLine(line)
        }
    }

    private func handleLine(_ line: String) {
        do {
            let message = try parser.parse(line)
            eventContinuation.yield(.message(message))
            handleProtocolMessage(message)
        } catch {
            eventContinuation.yield(.parseError(line: line, reason: String(describing: error)))
        }
    }

    private func handleProtocolMessage(_ message: RawIRCMessage) {
        switch message.command {
        case .named("CAP"):
            handleCapabilityMessage(message)
        case .named("PING"):
            let token = message.trailing ?? message.parameters.first ?? configuration.host
            try? sendCommand("PONG", trailing: token)
        case .named("AUTHENTICATE"):
            if message.parameters.first == "+", isAuthenticatingWithSASL {
                sendSASLPlainPayload()
            }
        case .numeric(1):
            reconnectAttempt = 0
            transition(to: .registered)
        case .numeric(903):
            isAuthenticatingWithSASL = false
            sendCapEndIfReady()
        case .numeric(904), .numeric(905), .numeric(906):
            handleSASLAuthenticationFailure(message.trailing ?? "SASL authentication failed")
        case .numeric(907):
            isAuthenticatingWithSASL = false
            sendCapEndIfReady()
        default:
            break
        }
    }

    private func handleCapabilityMessage(_ message: RawIRCMessage) {
        guard message.parameters.count >= 2 else {
            return
        }

        let subcommand = message.parameters[1].uppercased()
        switch subcommand {
        case "LS":
            let source = message.trailing ?? message.parameters.dropFirst(2).joined(separator: " ")
            capabilityProfile.updateAvailable(IRCCapabilityProfile.parseList(source))
            eventContinuation.yield(.capabilitiesUpdated(capabilityProfile))
            let hasContinuation = message.parameters.dropFirst(2).contains("*")
            guard !hasContinuation else {
                return
            }

            isCollectingCapabilityList = false
            capabilityProfile.acknowledge([IRCCapabilityName.capNotify])
            let availableNames = Set(capabilityProfile.available.map(\.name))
            let requestable = configuration.requestedCapabilities.filter {
                $0 != IRCCapabilityName.capNotify && availableNames.contains($0)
            }
            pendingCapabilities = Set(requestable)
            eventContinuation.yield(.capabilitiesUpdated(capabilityProfile))
            if requestable.isEmpty {
                sendCapEndIfReady()
            } else {
                try? sendCommand("CAP", parameters: ["REQ"], trailing: requestable.joined(separator: " "))
            }
        case "ACK", "NAK":
            let source = message.trailing ?? message.parameters.dropFirst(2).joined(separator: " ")
            let capabilities = IRCCapabilityProfile.names(from: source)

            for capability in capabilities {
                pendingCapabilities.remove(capability)
            }

            if subcommand == "ACK" {
                capabilityProfile.acknowledge(capabilities)
                if capabilities.contains(IRCCapabilityName.sasl), configuration.usesSASLPlain {
                    startSASLPlainAuthentication()
                }
            } else {
                capabilityProfile.reject(capabilities)
            }
            eventContinuation.yield(.capabilitiesUpdated(capabilityProfile))

            sendCapEndIfReady()
        case "NEW":
            let source = message.trailing ?? message.parameters.dropFirst(2).joined(separator: " ")
            let capabilities = IRCCapabilityProfile.parseList(source)
            capabilityProfile.updateAvailable(capabilities)
            eventContinuation.yield(.capabilitiesUpdated(capabilityProfile))

            let requestable = capabilities
                .map(\.name)
                .filter { configuration.requestedCapabilities.contains($0) && !capabilityProfile.acknowledged.contains($0) }
            if !requestable.isEmpty {
                pendingCapabilities.formUnion(requestable)
                try? sendCommand("CAP", parameters: ["REQ"], trailing: requestable.joined(separator: " "))
            }
        case "DEL":
            let source = message.trailing ?? message.parameters.dropFirst(2).joined(separator: " ")
            let deleted = Set(IRCCapabilityProfile.names(from: source))
            capabilityProfile.available.removeAll { deleted.contains($0.name) }
            capabilityProfile.acknowledged.subtract(deleted)
            capabilityProfile.rejected.subtract(deleted)
            eventContinuation.yield(.capabilitiesUpdated(capabilityProfile))
        default:
            break
        }
    }

    private func scheduleReconnect() {
        guard shouldReconnect else {
            return
        }
        guard reconnectTask == nil else {
            return
        }

        connection?.cancel()
        connection = nil
        pendingCapabilities.removeAll()
        inboundBuffer.removeAll()
        isAuthenticatingWithSASL = false
        didSendCapEnd = false
        isCollectingCapabilityList = false
        queuedLines.removeAll()
        outboundDrainTask?.cancel()
        outboundDrainTask = nil
        capabilityProfile = IRCCapabilityProfile(requested: configuration.requestedCapabilities)
        eventContinuation.yield(.capabilitiesUpdated(capabilityProfile))

        reconnectAttempt += 1
        let delay = reconnectDelayProvider(reconnectAttempt)
        transition(to: .waitingToReconnect(seconds: delay))

        reconnectTask = Task {
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled, shouldReconnect, connection == nil else {
                return
            }

            do {
                reconnectTask = nil
                try connect()
            } catch {
                reconnectTask = nil
                fail(String(describing: error))
            }
        }
    }

    private func fail(_ reason: String) {
        transition(to: .failed(reason))
    }

    private func startSASLPlainAuthentication() {
        guard !isAuthenticatingWithSASL else {
            return
        }

        isAuthenticatingWithSASL = true
        try? sendCommand("AUTHENTICATE", parameters: ["PLAIN"])
    }

    private func sendSASLPlainPayload() {
        guard let password = configuration.saslPassword else {
            isAuthenticatingWithSASL = false
            sendCapEndIfReady()
            return
        }

        let username = configuration.saslUsername?.isEmpty == false ? configuration.saslUsername! : configuration.nickname
        let payload = IRCSASL.plainPayload(username: username, password: password)
        for chunk in IRCSASL.authenticateChunks(for: payload) {
            try? sendCommand("AUTHENTICATE", parameters: [chunk])
        }
    }

    private func handleSASLAuthenticationFailure(_ reason: String) {
        isAuthenticatingWithSASL = false
        shouldReconnect = false
        pendingCapabilities.removeAll()
        queuedLines.removeAll()
        outboundDrainTask?.cancel()
        outboundDrainTask = nil
        fail(reason)
        connection?.cancel()
        connection = nil
    }

    private func sendCapEndIfReady() {
        guard !isCollectingCapabilityList, pendingCapabilities.isEmpty, !isAuthenticatingWithSASL, !didSendCapEnd else {
            return
        }

        didSendCapEnd = true
        try? sendCommand("CAP", parameters: ["END"])
    }

    private func transition(to newState: IRCSessionState) {
        state = newState
        eventContinuation.yield(.stateChanged(newState))
    }
}
