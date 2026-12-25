import Foundation

/// Reads and writes whole files so that a crash, a dead battery or a full disk leaves either the old file or
/// the new one, never half of one. Tests replace `write` to fail on purpose.
nonisolated struct SafeFile: Sendable {
    enum Contents: Sendable {
        case missing
        case data(Data)
        /// It is there, but can't be read right now, as before the first unlock after a restart.
        case unreadable
    }

    var write: @Sendable (Data, URL) throws -> Void = SafeFile.writeToDisk

    static func read(_ url: URL) -> Contents {
        do {
            return .data(try Data(contentsOf: url))
        } catch CocoaError.fileReadNoSuchFile, CocoaError.fileNoSuchFile {
            return .missing
        } catch {
            return .unreadable
        }
    }

    /// Writes beside the file, makes sure it reached the disk, checks it, then swaps it in.
    /// Readable whenever the phone has been unlocked once since it started.
    static func writeToDisk(_ data: Data, to url: URL) throws {
        let folder = url.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let temporary = folder.appending(path: ".\(url.lastPathComponent).\(UUID().uuidString)")
        do {
            try data.write(to: temporary, options: .completeFileProtectionUntilFirstUserAuthentication)
            let handle = try FileHandle(forWritingTo: temporary)
            try handle.synchronize()
            try handle.close()
            guard try Data(contentsOf: temporary) == data else { throw CocoaError(.fileWriteUnknown) }
            guard rename(temporary.path, url.path) == 0 else {
                throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
            }
        } catch {
            try? FileManager.default.removeItem(at: temporary)
            throw error
        }
    }

    /// Renames, which needs no free space.
    static func move(_ url: URL, to destination: URL) throws {
        guard rename(url.path, destination.path) == 0 else { throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno)) }
    }
}
