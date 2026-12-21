import CryptoKit
import Foundation

/// The release key authenticates the product, platform, version and payload digest together.
public struct WorkerPackage: Sendable {
    public enum Failure: Error, Equatable { case malformed, untrusted, incompatible, damaged, refused(Int) }
    public struct Manifest: Codable, Sendable {
        public let product, platform, version, sha256: String
        public let build: UInt64
        public let protocolVersion: UInt16
    }
    public let manifest: Manifest
    private let archive: Data
    private let offset: Int
    public static let maximumBytes = 512 * 1024 * 1024

    public init(data: Data, publicKey: Data, product: String, platform: String) throws {
        guard (69...Self.maximumBytes).contains(data.count) else { throw Failure.malformed }
        let length = data.prefix(4).reduce(0) { ($0 << 8) | Int($1) }
        guard (1...4096).contains(length), data.count > 68 + length else { throw Failure.malformed }
        let header = data.dropFirst(68).prefix(length)
        let key = try Curve25519.Signing.PublicKey(rawRepresentation: publicKey)
        guard key.isValidSignature(data.dropFirst(4).prefix(64), for: header) else { throw Failure.untrusted }
        let value = try JSONDecoder().decode(Manifest.self, from: header)
        guard value.protocolVersion == 1, value.product == product, value.platform == platform,
              !product.isEmpty, !platform.isEmpty, value.build > 0,
              value.version.wholeMatch(of: /[0-9]+\.[0-9]+\.[0-9]+/) != nil else { throw Failure.incompatible }
        let digest = SHA256.hash(data: data.dropFirst(68 + length)).map { String(format: "%02x", $0) }.joined()
        guard value.sha256 == digest else { throw Failure.damaged }
        manifest = value
        archive = data
        offset = 68 + length
    }

    public var target: WorkerTarget {
        WorkerTarget(product: manifest.product, platform: manifest.platform, build: manifest.build, protocols: 1...1)
    }

    /// Only create a fresh file in a caller-owned directory. Activation still requires an idle check.
    public func stage(at url: URL, installedBuild: UInt64) throws {
        guard manifest.build > installedBuild else { throw Failure.incompatible }
        try archive.dropFirst(offset).write(to: url, options: .withoutOverwriting)
    }

    /// Only opt into HTTP for a paired endpoint on an independently protected network.
    public func send(to url: URL, bearer: String, allowPrivateHTTP: Bool = false,
                     session: URLSession = .shared) async throws {
        guard !bearer.isEmpty, url.scheme == "https" || (allowPrivateHTTP && url.scheme == "http"),
              url.host != nil, url.user == nil, url.password == nil else { throw Failure.incompatible }
        var request = URLRequest(url: url, timeoutInterval: 600)
        request.httpShouldHandleCookies = false
        request.httpMethod = "POST"
        request.setValue("application/octet-stream", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer " + bearer, forHTTPHeaderField: "Authorization")
        let (_, response) = try await session.upload(for: request, from: archive, delegate: NoRedirect())
        guard let http = response as? HTTPURLResponse, http.statusCode == 202 else {
            throw Failure.refused((response as? HTTPURLResponse)?.statusCode ?? 0)
        }
    }
}

private final class NoRedirect: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}
