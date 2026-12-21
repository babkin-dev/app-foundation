import Foundation

/// `0.10.0` / `v0.10.0`, compared numerically. Anything after `-` is ignored.
public struct ReleaseVersion: Comparable, CustomStringConvertible, Sendable, Hashable {
    public let parts: [Int]

    public init?(_ text: String) {
        var value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if value.hasPrefix("v") { value.removeFirst() }
        value = String(value.split(separator: "-").first ?? "")
        let parts = value.split(separator: ".").map { Int($0) }
        guard !parts.isEmpty, parts.count <= 4, parts.allSatisfy({ $0 != nil }) else { return nil }
        self.parts = parts.compactMap { $0 }
    }

    public var description: String { parts.map(String.init).joined(separator: ".") }

    /// `0.10` and `0.10.0` are the same version.
    private var significant: [Int] {
        var parts = parts
        while parts.count > 1, parts.last == 0 { parts.removeLast() }
        return parts
    }
    public static func == (lhs: ReleaseVersion, rhs: ReleaseVersion) -> Bool { lhs.significant == rhs.significant }
    public func hash(into hasher: inout Hasher) { hasher.combine(significant) }

    public static func < (lhs: ReleaseVersion, rhs: ReleaseVersion) -> Bool {
        let count = max(lhs.parts.count, rhs.parts.count)
        for index in 0..<count {
            let left = index < lhs.parts.count ? lhs.parts[index] : 0
            let right = index < rhs.parts.count ? rhs.parts[index] : 0
            if left != right { return left < right }
        }
        return false
    }
}
