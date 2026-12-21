import CryptoKit
import Foundation

/// One GitHub release and its files. An app names the files it needs in its own extension.
public struct Release: Sendable, Equatable {
    public struct Asset: Sendable, Equatable {
        public var name: String
        /// The API URL; with `Accept: application/octet-stream` it serves the file (private repositories too).
        public var apiURL: URL
        /// `sha256:<hex>` as GitHub reports it.
        public var digest: String?
        public var size: Int

        public init(name: String, apiURL: URL, digest: String?, size: Int) {
            self.name = name
            self.apiURL = apiURL
            self.digest = digest
            self.size = size
        }

        public var sha256: String? {
            guard let digest, digest.hasPrefix("sha256:") else { return nil }
            return String(digest.dropFirst("sha256:".count)).lowercased()
        }
    }

    public var tag: String
    public var version: ReleaseVersion
    public var assets: [Asset]

    public init(tag: String, version: ReleaseVersion, assets: [Asset]) {
        self.tag = tag
        self.version = version
        self.assets = assets
    }

    public func asset(named name: String) -> Asset? { assets.first { $0.name == name } }
}

/// Why a release could not be read or installed. The wording a person sees is
/// each app's own (its `LocalizedError` extension), since it names the app and
/// where its token is pasted.
public enum ReleaseError: Error, Equatable, Sendable {
    case needsToken
    /// GitHub refused the token (expired, revoked, or without access to the repository).
    case tokenRejected(Int)
    /// macOS would not let this copy read the saved token without asking.
    case tokenUnreadable
    case unavailable(String)
    case unverifiable(String)
    case checksumMismatch(String)
    case rejected(String)
}

/// An app's releases on GitHub, read through the API so a private repository
/// works with a read-only token. Nothing here depends on another app or server:
/// an app that carries this file updates from its own repository alone.
public struct ReleaseFeed: Sendable {
    public static let defaultAPI = URL(string: "https://api.github.com")!
    public var repository: String
    public var token: String?
    public var api: URL
    public var userAgent: String
    var session: URLSession

    /// `userAgent` defaults to the repository's name (GitHub refuses requests without one).
    public init(repository: String, token: String? = nil, session: URLSession = .shared,
                api: URL = ReleaseFeed.defaultAPI, userAgent: String? = nil) {
        self.repository = repository
        self.token = token
        self.session = session
        self.api = api
        self.userAgent = userAgent ?? String(repository.split(separator: "/").last ?? "app")
    }

    /// The headers every request to GitHub carries; an app gives the same ones
    /// to Sparkle for the feed and the download.
    public static func headers(token: String?, accept: String) -> [String: String] {
        var headers = ["Accept": accept, "X-GitHub-Api-Version": "2022-11-28"]
        if let token, !token.isEmpty { headers["Authorization"] = "Bearer \(token)" }
        return headers
    }

    public static func repositoryURL(_ repository: String, api: URL = defaultAPI) -> URL {
        api.appendingPathComponent("repos/\(repository)")
    }

    public var latestReleaseURL: URL { Self.repositoryURL(repository, api: api).appendingPathComponent("releases/latest") }

    private func request(_ url: URL, accept: String) -> URLRequest {
        var request = URLRequest(url: url, timeoutInterval: 30)
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        for (field, value) in Self.headers(token: token, accept: accept) { request.setValue(value, forHTTPHeaderField: field) }
        return request
    }

    public func latest() async throws -> Release {
        let (data, response): (Data, URLResponse)
        do {
            (data, response) = try await session.data(for: request(latestReleaseURL, accept: "application/vnd.github+json"))
        } catch {
            throw ReleaseError.unavailable(error.localizedDescription)
        }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        // A private repository answers 404 to anyone without access.
        if [401, 403, 404].contains(status) {
            // 403 without a token is GitHub's rate limit for anonymous callers.
            if token?.isEmpty ?? true { throw status == 403 ? ReleaseError.unavailable("HTTP 403") : ReleaseError.needsToken }
            throw ReleaseError.tokenRejected(status)
        }
        guard status == 200 else { throw ReleaseError.unavailable("HTTP \(status)") }
        return try Self.parse(data)
    }

    public static func parse(_ data: Data) throws -> Release {
        struct Body: Decodable {
            struct Asset: Decodable { var name: String; var url: URL; var digest: String?; var size: Int }
            var tag_name: String
            var assets: [Asset]
        }
        let body = try JSONDecoder().decode(Body.self, from: data)
        guard let version = ReleaseVersion(body.tag_name) else { throw ReleaseError.unavailable("unreadable tag \(body.tag_name)") }
        return Release(tag: body.tag_name, version: version,
                       assets: body.assets.map { Release.Asset(name: $0.name, apiURL: $0.url, digest: $0.digest, size: $0.size) })
    }

    /// An asset's bytes (an appcast), read with `Accept: application/octet-stream`.
    public func fetch(_ asset: Release.Asset) async throws -> Data {
        let (data, response): (Data, URLResponse)
        do {
            (data, response) = try await session.data(for: request(asset.apiURL, accept: "application/octet-stream"))
        } catch {
            throw ReleaseError.unavailable(error.localizedDescription)
        }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        if [401, 403, 404].contains(status), !(token?.isEmpty ?? true) { throw ReleaseError.tokenRejected(status) }
        guard status == 200 else { throw ReleaseError.unavailable("HTTP \(status) for \(asset.name)") }
        return data
    }

    /// Download an asset into `folder` and check it against GitHub's SHA-256.
    public func download(_ asset: Release.Asset, into folder: URL) async throws -> URL {
        guard let expected = asset.sha256 else { throw ReleaseError.unverifiable(asset.name) }
        let temporary: URL
        let response: URLResponse
        do {
            (temporary, response) = try await session.download(for: request(asset.apiURL, accept: "application/octet-stream"))
        } catch {
            throw ReleaseError.unavailable(error.localizedDescription)
        }
        guard (response as? HTTPURLResponse)?.statusCode == 200 else {
            throw ReleaseError.unavailable("HTTP \((response as? HTTPURLResponse)?.statusCode ?? 0) for \(asset.name)")
        }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let destination = folder.appendingPathComponent(asset.name)
        try? FileManager.default.removeItem(at: destination)
        try FileManager.default.moveItem(at: temporary, to: destination)
        guard try Checksum.sha256(of: destination) == expected else {
            try? FileManager.default.removeItem(at: destination)
            throw ReleaseError.checksumMismatch(asset.name)
        }
        return destination
    }

    /// Only this repository's release assets on the API host may be fetched
    /// with the token: `/repos/<owner>/<name>/releases/assets/<id>`.
    public static func isReleaseAsset(_ url: URL, repository: String, api: URL = defaultAPI) -> Bool {
        guard url.scheme == api.scheme, url.host == api.host, url.port == api.port,
              url.query == nil, url.fragment == nil, url.user == nil else { return false }
        let prefix = repositoryURL(repository, api: api).path + "/releases/assets/"
        let path = url.path
        guard path.hasPrefix(prefix) else { return false }
        let id = path.dropFirst(prefix.count)
        return !id.isEmpty && id.allSatisfy(\.isASCII) && id.allSatisfy(\.isNumber)
    }

    /// What Sparkle may download when the feed is a release asset
    /// (`…/releases/assets/<id>`): another asset in the same place, on the same host.
    public static func allowsDownload(_ file: URL, feed: String) -> Bool {
        guard let origin = URL(string: feed) else { return false }
        let folder = origin.deletingLastPathComponent().path
        let rest = file.path.dropFirst(folder.count + 1)
        return file.scheme == origin.scheme && file.host == origin.host && file.port == origin.port
            && folder.hasSuffix("/releases/assets") && file.path.hasPrefix(folder + "/")
            && !rest.isEmpty && !rest.contains("/")
    }
}

public enum Checksum {
    public static func sha256(of file: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        var hasher = SHA256()
        while let chunk = try handle.read(upToCount: 4 << 20), !chunk.isEmpty { hasher.update(data: chunk) }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }
}
