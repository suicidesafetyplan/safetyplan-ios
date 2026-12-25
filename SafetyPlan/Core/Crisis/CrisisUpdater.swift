import Foundation

/// The hotline file in use: the one inside the app, or a newer one downloaded since.
nonisolated struct CrisisLibrary: Sendable {
    var folder = URL.applicationSupportDirectory.appending(path: "Crisis")
    var builtIn: CrisisFile = CrisisLibrary.loadBuiltIn()
    var file = SafeFile()

    private var downloadURL: URL { folder.appending(path: "lines.json") }

    static func loadBuiltIn(bundle: Bundle = .main) -> CrisisFile {
        guard let url = bundle.url(forResource: "lines", withExtension: "json"), let data = try? Data(contentsOf: url),
              let file = try? CrisisFile(data: data) else { return .empty }
        return file
    }

    /// The download is checked again each time. After an app update the higher revision wins.
    func current() -> CrisisFile {
        guard case .data(let data) = SafeFile.read(downloadURL), let download = try? CrisisFile(data: data),
              download.revision > builtIn.revision, hasEnoughCountries(download) else { return builtIn }
        return download
    }

    /// Keeps a download if every condition holds, and returns it. Otherwise nothing changes.
    func accept(_ download: CrisisDownload, inUse: CrisisFile) -> CrisisFile? {
        guard download.status == 200, CrisisDownload.isAllowed(download.finalURL),
              download.data.count < CrisisDownload.sizeLimit,
              let new = try? CrisisFile(data: download.data),
              hasEnoughCountries(new), new.revision > inUse.revision,
              (try? file.write(download.data, downloadURL)) != nil else { return nil }
        var url = downloadURL
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? url.setResourceValues(values)
        return new
    }

    /// A file that lost many countries is a mistake.
    private func hasEnoughCountries(_ file: CrisisFile) -> Bool { file.countries.count * 10 >= builtIn.countries.count * 9 }
}

/// What came back from the website.
nonisolated struct CrisisDownload: Sendable {
    var status: Int
    /// After any redirects.
    var finalURL: URL?
    var data: Data

    static let address = URL(string: "https://suicidesafetyplan.app/crisis/v1/lines.json")!
    static let sizeLimit = 2_000_000

    static func isAllowed(_ url: URL?) -> Bool {
        url?.scheme?.lowercased() == "https" && url?.host()?.lowercased() == address.host() && url?.port == nil
    }

    /// Fetches the whole file. The request says nothing about the person: no cookies, country, app or phone
    /// details, and a neutral language, which the system would otherwise fill in.
    @concurrent
    static func fetch() async throws -> CrisisDownload {
        let session = URLSession(configuration: configuration, delegate: RedirectGuard(), delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }
        let (bytes, response) = try await session.bytes(from: address)
        guard let response = response as? HTTPURLResponse, response.expectedContentLength < Int64(sizeLimit) else {
            throw URLError(.dataLengthExceedsMaximum)
        }
        var data = Data()
        for try await byte in bytes {
            data.append(byte)
            guard data.count < sizeLimit else { throw URLError(.dataLengthExceedsMaximum) }
        }
        return CrisisDownload(status: response.statusCode, finalURL: response.url, data: data)
    }

    static var configuration: URLSessionConfiguration {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpAdditionalHeaders = ["Accept": "application/json", "Accept-Language": "*", "User-Agent": "SafetyPlan"]
        configuration.httpShouldSetCookies = false
        configuration.httpCookieAcceptPolicy = .never
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.timeoutIntervalForRequest = 30
        configuration.timeoutIntervalForResource = 120
        return configuration
    }

    /// Doesn't even follow a redirect to another host. (The async form of this method crashes the Swift 6.4
    /// compiler.)
    private final class RedirectGuard: NSObject, URLSessionTaskDelegate {
        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
            completionHandler(CrisisDownload.isAllowed(request.url) ? request : nil)
        }
    }
}
