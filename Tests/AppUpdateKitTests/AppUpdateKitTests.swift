#if os(macOS)
import XCTest
@testable import AppUpdateKit

private final class StubProtocol: URLProtocol, @unchecked Sendable {
    nonisolated(unsafe) static var answers: [String: (Int, Data)] = [:]
    nonisolated(unsafe) static var seen: [URLRequest] = []

    static var session: URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StubProtocol.self]
        return URLSession(configuration: configuration)
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        Self.seen.append(request)
        let (status, body) = Self.answers[request.url!.path] ?? (404, Data())
        let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: body)
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

final class AppUpdateKitTests: XCTestCase {
    override func setUp() {
        StubProtocol.answers = [:]
        StubProtocol.seen = []
    }

    func testVersionsCompareNumerically() throws {
        XCTAssertLessThan(try XCTUnwrap(ReleaseVersion("v0.9.0")), try XCTUnwrap(ReleaseVersion("0.10.0")))
        XCTAssertEqual(ReleaseVersion("0.10"), ReleaseVersion("v0.10.0"))
        XCTAssertEqual(ReleaseVersion("1.2.3-2-gabc")?.description, "1.2.3")
        XCTAssertNil(ReleaseVersion("latest"))
        XCTAssertNil(ReleaseVersion("1.2.3.4.5"))
    }

    private let releaseJSON = Data(#"""
    {"tag_name":"v1.4.0","assets":[
      {"name":"appcast.xml","url":"https://api.github.com/repos/o/r/releases/assets/11","digest":"sha256:ABCDEF","size":10},
      {"name":"App-1.4.0.zip","url":"https://api.github.com/repos/o/r/releases/assets/12","size":20}]}
    """#.utf8)

    func testAReleaseIsParsedWithItsAssets() throws {
        let release = try ReleaseFeed.parse(releaseJSON)
        XCTAssertEqual(release.version, ReleaseVersion("1.4.0"))
        XCTAssertEqual(release.asset(named: "appcast.xml")?.sha256, "abcdef")
        XCTAssertNil(release.asset(named: "App-1.4.0.zip")?.sha256)
        XCTAssertNil(release.asset(named: "missing"))
    }

    func testTheLatestReleaseIsReadWithTheTokenAndTheAppsOwnRepository() async throws {
        StubProtocol.answers["/repos/o/r/releases/latest"] = (200, releaseJSON)
        let feed = ReleaseFeed(repository: "o/r", token: "github_pat_token", session: StubProtocol.session)
        let release = try await feed.latest()
        XCTAssertEqual(release.tag, "v1.4.0")
        let request = try XCTUnwrap(StubProtocol.seen.first)
        XCTAssertEqual(request.url?.host, "api.github.com")
        XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer github_pat_token")
        XCTAssertEqual(request.value(forHTTPHeaderField: "User-Agent"), "r")
    }

    func testAPrivateRepositoryWithoutATokenAsksForOne() async {
        let feed = ReleaseFeed(repository: "o/r", session: StubProtocol.session)
        do { _ = try await feed.latest(); XCTFail("expected needsToken") } catch { XCTAssertEqual(error as? ReleaseError, .needsToken) }
        let refused = ReleaseFeed(repository: "o/r", token: "github_pat_expired", session: StubProtocol.session)
        do { _ = try await refused.latest(); XCTFail("expected tokenRejected") } catch { XCTAssertEqual(error as? ReleaseError, .tokenRejected(404)) }
    }

    func testAnAssetIsFetchedAsItsBytes() async throws {
        StubProtocol.answers["/repos/o/r/releases/assets/11"] = (200, Data("<rss/>".utf8))
        let feed = ReleaseFeed(repository: "o/r", token: "t", session: StubProtocol.session)
        let asset = try XCTUnwrap(try ReleaseFeed.parse(releaseJSON).asset(named: "appcast.xml"))
        let data = try await feed.fetch(asset)
        XCTAssertEqual(data, Data("<rss/>".utf8))
        XCTAssertEqual(StubProtocol.seen.last?.value(forHTTPHeaderField: "Accept"), "application/octet-stream")
    }

    func testADownloadWithoutAChecksumIsRefused() async throws {
        let feed = ReleaseFeed(repository: "o/r", token: "t", session: StubProtocol.session)
        let asset = try XCTUnwrap(try ReleaseFeed.parse(releaseJSON).asset(named: "App-1.4.0.zip"))
        do { _ = try await feed.download(asset, into: FileManager.default.temporaryDirectory); XCTFail("expected unverifiable") }
        catch { XCTAssertEqual(error as? ReleaseError, .unverifiable("App-1.4.0.zip")) }
        XCTAssertTrue(StubProtocol.seen.isEmpty, "nothing is downloaded that cannot be verified")
    }

    func testOnlyThisRepositorysAssetsGetTheToken() {
        let ok = URL(string: "https://api.github.com/repos/o/r/releases/assets/123")!
        XCTAssertTrue(ReleaseFeed.isReleaseAsset(ok, repository: "o/r"))
        for bad in ["https://api.github.com/repos/o/other/releases/assets/123", "https://evil.example/repos/o/r/releases/assets/123",
                    "http://api.github.com/repos/o/r/releases/assets/123", "https://api.github.com/repos/o/r/releases/assets/12a",
                    "https://api.github.com/repos/o/r/releases/assets/123?x=1", "https://api.github.com/repos/o/r/releases/assets/"] {
            XCTAssertFalse(ReleaseFeed.isReleaseAsset(URL(string: bad)!, repository: "o/r"), bad)
        }
    }

    func testSparkleMayDownloadOnlyASiblingAsset() {
        let feed = "https://api.github.com/repos/o/r/releases/assets/11"
        XCTAssertTrue(ReleaseFeed.allowsDownload(URL(string: "https://api.github.com/repos/o/r/releases/assets/12")!, feed: feed))
        XCTAssertFalse(ReleaseFeed.allowsDownload(URL(string: "https://evil.example/repos/o/r/releases/assets/12")!, feed: feed))
        XCTAssertFalse(ReleaseFeed.allowsDownload(URL(string: "https://api.github.com/repos/o/r/releases/assets/12/x")!, feed: feed))
        XCTAssertFalse(ReleaseFeed.allowsDownload(URL(string: "https://api.github.com/repos/o/other/releases/assets/12")!, feed: feed))
    }

    func testTheLoopbackFeedServesOnlyItsOwnPathAndTheNewestBytes() async throws {
        let loopback = LoopbackFeed(fileName: "appcast.xml")
        defer { loopback.stop() }
        let address = try await loopback.serve(Data("first".utf8))
        XCTAssertEqual(address.host, "127.0.0.1")
        XCTAssertEqual(address.lastPathComponent, "appcast.xml")
        let again = try await loopback.serve(Data("second".utf8))
        XCTAssertEqual(again, address)
        let session = URLSession(configuration: .ephemeral)
        let (data, response) = try await session.data(from: address)
        XCTAssertEqual(String(decoding: data, as: UTF8.self), "second")
        XCTAssertEqual((response as? HTTPURLResponse)?.statusCode, 200)
        let other = try XCTUnwrap(URL(string: "http://127.0.0.1:\(try XCTUnwrap(address.port))/appcast.xml"))
        let (_, missing) = try await session.data(from: other)
        XCTAssertEqual((missing as? HTTPURLResponse)?.statusCode, 404)
    }

    func testAMemoryStoreNeverNeedsTheKeychain() throws {
        let store = MemoryTokenStore()
        XCTAssertEqual(store.read(), .missing)
        XCTAssertFalse(store.exists())
        try store.setToken("github_pat_value")
        XCTAssertEqual(store.token(), "github_pat_value")
        store.removeToken()
        XCTAssertNil(store.token())
    }

    func testAPastedTokenIsTrimmedAndChecked() {
        XCTAssertEqual(UpdateTokenText.cleaned("  github_pat_11AAAAAAAAAAAAAAAA\n"), "github_pat_11AAAAAAAAAAAAAAAA")
        XCTAssertNil(UpdateTokenText.cleaned("short"))
        XCTAssertNil(UpdateTokenText.cleaned("github_pat_11AAAA AAAAAAAAAAAA"))
    }

    func testThePreviousCopyReplacesTheOneKeptBeforeAndIsNotAnAppBundle() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let app = root.appendingPathComponent("Installed/App.app")
        try FileManager.default.createDirectory(at: app, withIntermediateDirectories: true)
        try Data("one".utf8).write(to: app.appendingPathComponent("version"))
        let folder = root.appendingPathComponent("Support/Previous")
        try FileManager.default.createDirectory(at: folder.appendingPathComponent("App.app"), withIntermediateDirectories: true)
        try PreviousCopy.keep(app, in: folder, named: "App.app.previous", removing: ["App.app"])
        try Data("two".utf8).write(to: app.appendingPathComponent("version"))
        try PreviousCopy.keep(app, in: folder, named: "App.app.previous", removing: ["App.app"])
        XCTAssertEqual(try String(contentsOf: folder.appendingPathComponent("App.app.previous/version"), encoding: .utf8), "two")
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: folder.path), ["App.app.previous"])
    }
}
#endif
