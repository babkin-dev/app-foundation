#if os(macOS)
import Foundation
import Network

/// Hands Sparkle the appcast the app downloaded itself.
///
/// Sparkle requests an appcast with `Accept: application/rss+xml` and won't let
/// the app change it, and GitHub's API answers that with the asset's JSON
/// rather than the file, which Sparkle then rejects as an unsigned feed.
/// Sparkle also refuses `file:` feeds. So the app fetches its appcast itself
/// (with the token and `Accept: application/octet-stream`) and serves that copy
/// on 127.0.0.1, on a random port and an unguessable path, to this Mac only.
/// Sparkle still checks the feed's EdDSA signature (`SURequireSignedFeed`) and
/// the archive's, so the copy is trusted no more than what GitHub returned.
/// Each `serve` replaces the bytes; `stop` closes the listener, and an app whose
/// Sparkle schedules its own checks leaves it open while it runs.
public final class LoopbackFeed: @unchecked Sendable {
    private let queue: DispatchQueue
    private let lock = NSLock()
    private var listener: NWListener?
    private var address: URL?
    private var body = Data()
    private let path: String
    public static let readyLimit: TimeInterval = 3

    /// `fileName` is the last path component Sparkle sees, e.g. `appcast.xml`.
    public init(fileName: String = "appcast.xml", label: String = "app-update.loopback-feed") {
        path = "/\(UUID().uuidString)/\(fileName)"
        queue = DispatchQueue(label: label)
    }

    /// Serve `data` from now on and return the feed's address: the same one
    /// until `stop`. Throws within `readyLimit`, so a listener that never
    /// becomes ready cannot hold a check.
    public func serve(_ data: Data) async throws -> URL {
        lock.withLock { body = data }
        if let address = lock.withLock({ self.address }) { return address }
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .hostPort(host: .ipv4(.loopback), port: .any)
        parameters.acceptLocalOnly = true
        let listener = try NWListener(using: parameters)
        let path = path
        listener.newConnectionHandler = { [weak self] connection in
            guard let self else { connection.cancel(); return }
            connection.start(queue: self.queue)
            connection.receive(minimumIncompleteLength: 1, maximumLength: 16 * 1024) { request, _, _, _ in
                let line = request.flatMap { String(data: $0.prefix(512), encoding: .utf8) }?.split(separator: "\r\n").first ?? ""
                let found = line == "GET \(path) HTTP/1.1" || line == "GET \(path) HTTP/1.0"
                let data = found ? self.lock.withLock { self.body } : Data()
                let head = "HTTP/1.1 \(found ? "200 OK" : "404 Not Found")\r\nContent-Type: application/rss+xml\r\nContent-Length: \(data.count)\r\nConnection: close\r\n\r\n"
                connection.send(content: Data(head.utf8) + data, completion: .contentProcessed { _ in connection.cancel() })
            }
        }
        let queue = queue
        let port: UInt16 = try await withCheckedThrowingContinuation { continuation in
            let once = Once()  // the handlers run on `queue`, one at a time
            listener.stateUpdateHandler = { state in
                guard !once.done else { return }
                switch state {
                case .ready:
                    once.done = true
                    continuation.resume(returning: listener.port?.rawValue ?? 0)
                case .failed(let error), .waiting(let error):
                    once.done = true
                    listener.cancel()
                    continuation.resume(throwing: error)
                case .cancelled:
                    once.done = true
                    continuation.resume(throwing: CancellationError())
                default: break
                }
            }
            listener.start(queue: queue)
            queue.asyncAfter(deadline: .now() + Self.readyLimit) {
                guard !once.done else { return }
                once.done = true
                listener.cancel()
                continuation.resume(throwing: URLError(.timedOut))
            }
        }
        guard port != 0, let url = URL(string: "http://127.0.0.1:\(port)\(path)") else {
            listener.cancel()
            throw URLError(.cannotFindHost)
        }
        lock.withLock {
            self.listener = listener
            self.address = url
        }
        return url
    }

    public func stop() {
        lock.withLock {
            listener?.cancel()
            listener = nil
            address = nil
        }
    }
}

private final class Once: @unchecked Sendable { var done = false }
#endif
