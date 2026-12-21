import Foundation

/// The one previous version an app keeps before an update replaces it.
public enum PreviousCopy {
    /// Copies `app` to `folder/name`, replacing the copy kept before. `name` must
    /// not end in `.app`: Sparkle relaunches the installed path just after
    /// replacing it, and a second registered bundle with the same identifier can
    /// be the one macOS opens. `stale` are older names to remove from `folder`.
    /// The copy lands under a temporary name first, so a failure keeps the old one.
    public static func keep(_ app: URL, in folder: URL, named name: String, removing stale: [String] = []) throws {
        precondition(!name.hasSuffix(".app"), "a kept copy must not be an app bundle macOS can launch")
        let files = FileManager.default
        let previous = folder.appendingPathComponent(name)
        let incoming = folder.appendingPathComponent(".incoming")
        try files.createDirectory(at: folder, withIntermediateDirectories: true)
        if files.fileExists(atPath: incoming.path) { try files.removeItem(at: incoming) }
        try files.copyItem(at: app, to: incoming)
        if files.fileExists(atPath: previous.path) {
            _ = try files.replaceItemAt(previous, withItemAt: incoming)
        } else {
            try files.moveItem(at: incoming, to: previous)
        }
        for old in stale.map(folder.appendingPathComponent) where files.fileExists(atPath: old.path) {
            try files.removeItem(at: old)
        }
    }
}
