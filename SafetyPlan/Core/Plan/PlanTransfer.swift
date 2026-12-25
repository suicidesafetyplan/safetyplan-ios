import Foundation

/// Moving a plan between phones: one file, the same in both apps.
nonisolated enum PlanTransfer {
    static let fileName = "My Safety Plan.safetyplan"
    /// The file type in Info.plist.
    static let contentType = "com.moodtools.safetyplan.plan"
    /// Far more than anyone writes. A file from elsewhere with more would make the app too slow to use, for good.
    static let biggest = 1_000_000, mostEntries = 2_000

    /// Writes the file to share or save. Say `share.fileWarning` first. `cleanUp()` removes it afterwards.
    static func export(_ plan: Plan) throws -> URL {
        cleanUp()
        let url = folder.appending(path: fileName)
        try SafeFile.writeToDisk(PlanFile.encode(plan), to: url)
        return url
    }

    static func cleanUp() { try? FileManager.default.removeItem(at: folder) }

    private static var folder: URL { URL.temporaryDirectory.appending(path: "Export") }

    /// Reads a file someone chose, and checks all of it. Changes nothing: pass the plan to
    /// `PlanStore.add(_:)` or `replace(with:)`.
    static func read(_ url: URL) throws(PlanFileProblem) -> Plan {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        var failure: NSError?
        var result: Result<Data, PlanFileProblem> = .failure(.unreadable)
        // The coordinator fetches a file that is still in iCloud.
        NSFileCoordinator().coordinate(readingItemAt: url, options: .withoutChanges, error: &failure) { url in
            if let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize, size > biggest {
                result = .failure(.tooBig)
            } else if let data = try? Data(contentsOf: url) {
                result = .success(data)
            }
        }
        let plan = try PlanFile.decode(try result.get())
        guard PlanImport.count(plan) <= mostEntries else { throw .tooBig }
        return plan
    }
}
