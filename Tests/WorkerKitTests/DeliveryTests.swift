import CryptoKit
import Foundation
import Testing
import WorkerKit

@Test func authenticatedPackage() throws {
    let key = Curve25519.Signing.PrivateKey()
    let bytes = Data("sample".utf8)
    let digest = SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
    let header = Data("""
    {"product":"example","platform":"mac","version":"1.2.0","build":3,"protocolVersion":1,"sha256":"\(digest)"}
    """.utf8)
    let size = withUnsafeBytes(of: UInt32(header.count).bigEndian) { Data($0) }
    let signed = try size + key.signature(for: header) + header + bytes
    func read(_ data: Data, _ product: String = "example") throws -> WorkerPackage {
        try WorkerPackage(data: data, publicKey: key.publicKey.rawRepresentation, product: product, platform: "mac")
    }
    let package = try read(signed)
    let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: url) }
    #expect(throws: WorkerPackage.Failure.incompatible) { try package.stage(at: url, installedBuild: 3) }
    try package.stage(at: url, installedBuild: 2)
    #expect(try Data(contentsOf: url) == bytes)
    #expect(throws: (any Error).self) { try package.stage(at: url, installedBuild: 1) }
    #expect(throws: WorkerPackage.Failure.incompatible) { try read(signed, "different") }
    for index in [0, 4, 70, signed.count - 1] {
        var corrupted = signed
        corrupted[index] ^= 1
        #expect(throws: (any Error).self) { try read(corrupted) }
    }
}
