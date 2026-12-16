import dnssd
import ExplorerCore
import Foundation
import Network

/// The state of one Bonjour browser.
public enum BonjourBrowserState: Sendable, Hashable {
    case ready
    /// Waiting for the network; `policyDenied` when Local Network access is denied
    /// (`kDNSServiceErr_PolicyDenied`, DEV-042).
    case waiting(policyDenied: Bool)
    case failed(policyDenied: Bool)

    /// Whether the state reports a Local Network denial.
    public var isPolicyDenied: Bool {
        switch self {
        case .ready: false
        case .waiting(let denied), .failed(let denied): denied
        }
    }
}

/// An event of a Bonjour browse.
public enum BonjourBrowseEvent: Sendable, Hashable {
    case added(BonjourServiceRecord)
    case removed(BonjourServiceID)
    case changed(BonjourServiceRecord)
    /// The state of the browser for one service type changed.
    case state(type: String, BonjourBrowserState)
}

/// Bonjour browsing and resolution. Production: ``SystemBonjourBrowser`` (`NWBrowser`,
/// `DNSServiceResolve`); tests inject fake results.
public protocol BonjourBrowsing: Sendable {
    /// Browses the service types; the stream ends when the consumer cancels.
    func browse(types: [String]) -> AsyncStream<BonjourBrowseEvent>
    /// Resolves a service to its host target, port and addresses.
    func resolve(_ service: BonjourServiceID, timeout: Duration) async throws -> ResolvedEndpoint
}

/// `kDNSServiceErr_PolicyDenied` (−65570): Local Network access is denied.
let dnsServicePolicyDenied = Int32(kDNSServiceErr_PolicyDenied)

/// `NWBrowser` for browsing and `DNSServiceResolve` + `DNSServiceGetAddrInfo` for resolution.
///
/// Every handler is built here as a `@Sendable` closure outside any actor and runs on a private
/// serial queue.
public final class SystemBonjourBrowser: BonjourBrowsing {
    private let queue = DispatchQueue(label: "de.macexplorer.system.bonjour")

    public init() {}

    public func browse(types: [String]) -> AsyncStream<BonjourBrowseEvent> {
        let (stream, continuation) = AsyncStream.makeStream(of: BonjourBrowseEvent.self, bufferingPolicy: .bufferingNewest(1024))
        var browsers: [NWBrowser] = []
        for type in types {
            let parameters = NWParameters()
            parameters.includePeerToPeer = false
            let browser = NWBrowser(for: .bonjourWithTXTRecord(type: type, domain: "local."), using: parameters)
            browser.stateUpdateHandler = { @Sendable state in
                switch state {
                case .ready: continuation.yield(.state(type: type, .ready))
                case .waiting(let error): continuation.yield(.state(type: type, .waiting(policyDenied: Self.isPolicyDenied(error))))
                case .failed(let error): continuation.yield(.state(type: type, .failed(policyDenied: Self.isPolicyDenied(error))))
                default: break
                }
            }
            browser.browseResultsChangedHandler = { @Sendable _, changes in
                for change in changes {
                    switch change {
                    case .added(let result):
                        if let record = Self.record(result) { continuation.yield(.added(record)) }
                    case .removed(let result):
                        if let record = Self.record(result) { continuation.yield(.removed(record.id)) }
                    case .changed(_, let new, _):
                        if let record = Self.record(new) { continuation.yield(.changed(record)) }
                    case .identical:
                        break
                    @unknown default:
                        break
                    }
                }
            }
            browser.start(queue: queue)
            browsers.append(browser)
        }
        let all = browsers
        continuation.onTermination = { @Sendable _ in
            for browser in all { browser.cancel() }
        }
        return stream
    }

    public func resolve(_ service: BonjourServiceID, timeout: Duration) async throws -> ResolvedEndpoint {
        let operation = DNSSDResolveOperation(service: service, queue: DispatchQueue(label: "de.macexplorer.system.dnssd"))
        return try await withTaskCancellationHandler {
            try await operation.run(timeout: timeout)
        } onCancel: {
            operation.cancel()
        }
    }

    static func isPolicyDenied(_ error: NWError) -> Bool {
        if case .dns(let code) = error { return code == dnsServicePolicyDenied }
        return false
    }

    static func record(_ result: NWBrowser.Result) -> BonjourServiceRecord? {
        guard case .service(let name, let type, let domain, _) = result.endpoint else { return nil }
        var txt: [String: String] = [:]
        if case .bonjour(let record) = result.metadata {
            txt = record.dictionary
        }
        return BonjourServiceRecord(id: BonjourServiceID(name: name, type: type, domain: domain), txt: txt)
    }
}

/// One `DNSServiceResolve` followed by `DNSServiceGetAddrInfo` for the host target.
///
/// All state is touched on `queue` only (the DNS-SD callbacks are delivered there through
/// `DNSServiceSetDispatchQueue`); the object keeps itself alive through an unmanaged
/// reference until it finishes.
private final class DNSSDResolveOperation: @unchecked Sendable {
    // @unchecked: every mutable property is only read and written on `queue`.
    private let service: BonjourServiceID
    private let queue: DispatchQueue
    private var resolveRef: DNSServiceRef?
    private var addressRef: DNSServiceRef?
    private var continuation: CheckedContinuation<ResolvedEndpoint, any Error>?
    private var hostName: String?
    private var port: UInt16 = 0
    private var addresses: [String] = []
    private var finished = false
    private var retained: Unmanaged<DNSSDResolveOperation>?

    init(service: BonjourServiceID, queue: DispatchQueue) {
        self.service = service
        self.queue = queue
    }

    func run(timeout: Duration) async throws -> ResolvedEndpoint {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<ResolvedEndpoint, any Error>) in
            queue.async { [self] in
                self.continuation = continuation
                start()
            }
            queue.asyncAfter(deadline: .now() + DeviceSupport.seconds(timeout)) { [self] in
                if let hostName { finish(.success(ResolvedEndpoint(hostName: hostName, port: port, addresses: addresses))) }
                else { finish(.failure(ExplorerError(.timeout, itemName: service.name))) }
            }
        }
    }

    func cancel() {
        queue.async { [self] in finish(.failure(ExplorerError(.cancelled, itemName: service.name))) }
    }

    private func start() {
        let unmanaged = Unmanaged.passRetained(self)
        retained = unmanaged
        var ref: DNSServiceRef?
        let error = DNSServiceResolve(&ref, 0, 0, service.name, service.type, service.domain, dnssdResolveCallback, unmanaged.toOpaque())
        guard error == kDNSServiceErr_NoError, let ref else {
            finish(.failure(Self.error(error, name: service.name)))
            return
        }
        resolveRef = ref
        DNSServiceSetDispatchQueue(ref, queue)
    }

    fileprivate func resolved(error: DNSServiceErrorType, hostTarget: String?, port networkPort: UInt16) {
        guard !finished else { return }
        if let ref = resolveRef {
            DNSServiceRefDeallocate(ref)
            resolveRef = nil
        }
        guard error == kDNSServiceErr_NoError, let hostTarget else {
            finish(.failure(Self.error(error, name: service.name)))
            return
        }
        hostName = hostTarget
        port = UInt16(bigEndian: networkPort)
        var ref: DNSServiceRef?
        let context = retained?.toOpaque()
        let status = DNSServiceGetAddrInfo(&ref, 0, 0, DNSServiceProtocol(kDNSServiceProtocol_IPv4 | kDNSServiceProtocol_IPv6), hostTarget,
                                           dnssdAddressCallback, context)
        guard status == kDNSServiceErr_NoError, let ref else {
            finish(.success(ResolvedEndpoint(hostName: hostTarget, port: port)))
            return
        }
        addressRef = ref
        DNSServiceSetDispatchQueue(ref, queue)
    }

    fileprivate func address(error: DNSServiceErrorType, flags: DNSServiceFlags, address: String?) {
        guard !finished else { return }
        if error == kDNSServiceErr_NoError, let address, !addresses.contains(address) { addresses.append(address) }
        if flags & DNSServiceFlags(kDNSServiceFlagsMoreComing) == 0, let hostName {
            finish(.success(ResolvedEndpoint(hostName: hostName, port: port, addresses: addresses)))
        }
    }

    private func finish(_ result: Result<ResolvedEndpoint, any Error>) {
        guard !finished else { return }
        finished = true
        if let ref = resolveRef { DNSServiceRefDeallocate(ref) }
        if let ref = addressRef { DNSServiceRefDeallocate(ref) }
        resolveRef = nil
        addressRef = nil
        continuation?.resume(with: result)
        continuation = nil
        let retained = retained
        self.retained = nil
        retained?.release()
    }

    static func error(_ code: DNSServiceErrorType, name: String) -> ExplorerError {
        if code == dnsServicePolicyDenied {
            return ExplorerError(.privacyDenied, itemName: name, domain: "DNSServiceErrorDomain", code: Int(code))
        }
        return ExplorerError(.network(.unreachable), itemName: name, domain: "DNSServiceErrorDomain", code: Int(code))
    }
}

private let dnssdResolveCallback: DNSServiceResolveReply = { _, _, _, error, _, hostTarget, port, _, _, context in
    guard let context else { return }
    let operation = Unmanaged<DNSSDResolveOperation>.fromOpaque(context).takeUnretainedValue()
    operation.resolved(error: error, hostTarget: hostTarget.map { String(cString: $0) }, port: port)
}

private let dnssdAddressCallback: DNSServiceGetAddrInfoReply = { _, flags, _, error, _, address, _, context in
    guard let context else { return }
    let operation = Unmanaged<DNSSDResolveOperation>.fromOpaque(context).takeUnretainedValue()
    operation.address(error: error, flags: flags, address: address.flatMap(numericHost))
}

/// The numeric host of a socket address ("192.168.1.20", "fe80::1%en0").
func numericHost(_ address: UnsafePointer<sockaddr>) -> String? {
    var buffer = [CChar](repeating: 0, count: Int(NI_MAXHOST))
    let length = socklen_t(address.pointee.sa_family == sa_family_t(AF_INET6) ? MemoryLayout<sockaddr_in6>.size : MemoryLayout<sockaddr_in>.size)
    guard getnameinfo(address, length, &buffer, socklen_t(buffer.count), nil, 0, NI_NUMERICHOST) == 0 else { return nil }
    return String(decoding: buffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
}
