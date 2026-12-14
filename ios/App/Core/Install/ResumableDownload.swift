import CryptoKit
import Foundation

/// Downloads a file into a partial copy on disk, so a download that breaks off (bad
/// Wi-Fi, AltLoad closed or suspended) goes on from where it stopped. The server has to
/// say it's still the same file (its ETag or date); otherwise it starts from the beginning.
enum ResumableDownload {
    /// What's known about a partial file, next to it on disk.
    private struct Info: Codable {
        /// The ETag, or the date the file last changed, as the server sent it.
        let validator: String
    }

    /// Times in a row a download may break off without getting any further.
    private static let maxStalls = 4
    /// Partial files nobody came back for are deleted after this long.
    private static let keepFor: TimeInterval = 7 * 24 * 3600

    private static var folder: URL {
        let dir = StoreCatalog.cacheDirectory.appendingPathComponent("Partial", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    /// The downloaded file, for the caller to move, and the server's answer. An HTTP
    /// error comes back as the answer, with whatever the server sent as the file.
    static func fetch(_ url: URL, configuration: URLSessionConfiguration = .default,
                      progress: @escaping @Sendable (Double) -> Void) async throws -> (URL, URLResponse) {
        removeOld()
        let name = SHA256.hash(data: Data(url.absoluteString.utf8)).map { String(format: "%02x", $0) }.joined()
        // The same file twice at once (an automatic refresh and an install): the second
        // gets a partial file of its own.
        let claimed = await InUse.shared.claim(name)
        let base = claimed ? name : UUID().uuidString
        let part = folder.appendingPathComponent("\(base).part")
        let infoFile = folder.appendingPathComponent("\(base).json")
        func release() async { if claimed { await InUse.shared.release(name) } }

        do {
            var stalls = 0
            while true {
                let before = size(of: part)
                do {
                    let response = try await attempt(url, part: part, infoFile: infoFile, configuration: configuration, progress: progress)
                    let done = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).download")
                    try FileManager.default.moveItem(at: part, to: done)
                    try? FileManager.default.removeItem(at: infoFile)
                    await release()
                    return (done, response)
                } catch {
                    guard !Task.isCancelled, isWorthRetrying(error) else { throw error }
                    let got = size(of: part)
                    stalls = got > before ? 0 : stalls + 1
                    guard stalls < maxStalls else { throw error }
                    AppLog.shared.info(.install, "The download broke off at \(got / 1024) KB, going on: \(error.localizedDescription)")
                    try await Task.sleep(for: .seconds(1 << stalls))
                }
            }
        } catch {
            if !claimed { try? FileManager.default.removeItem(at: part) }
            await release()
            throw error
        }
    }

    private static func attempt(_ url: URL, part: URL, infoFile: URL, configuration: URLSessionConfiguration,
                                progress: @escaping @Sendable (Double) -> Void) async throws -> URLResponse {
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 30)
        // Compressed on the way, the byte counts wouldn't match the file.
        request.setValue("identity", forHTTPHeaderField: "Accept-Encoding")
        let have = size(of: part)
        if have > 0, let info = (try? Data(contentsOf: infoFile)).flatMap({ try? JSONDecoder().decode(Info.self, from: $0) }) {
            request.setValue("bytes=\(have)-", forHTTPHeaderField: "Range")
            request.setValue(info.validator, forHTTPHeaderField: "If-Range")
        }
        let writer = Writer(part: part, have: have, progress: progress) { validator in
            if let validator, let data = try? JSONEncoder().encode(Info(validator: validator)) {
                try? data.write(to: infoFile, options: .atomic)
            } else {
                try? FileManager.default.removeItem(at: infoFile)
            }
        }
        let session = URLSession(configuration: configuration, delegate: writer, delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }
        let task = session.dataTask(with: request)
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                writer.start(continuation)
                task.resume()
            }
        } onCancel: {
            task.cancel()
        }
    }

    private static func isWorthRetrying(_ error: Error) -> Bool {
        if error is Restart { return true }
        guard let code = (error as? URLError)?.code else { return false }
        return [.timedOut, .networkConnectionLost, .notConnectedToInternet, .cannotConnectToHost, .cannotFindHost, .dnsLookupFailed,
                .dataNotAllowed, .internationalRoamingOff, .secureConnectionFailed].contains(code)
    }

    private static func size(of file: URL) -> Int64 {
        ((try? FileManager.default.attributesOfItem(atPath: file.path))?[.size] as? NSNumber)?.int64Value ?? 0
    }

    private static func removeOld() {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        for file in files {
            let date = (try? file.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .now
            if date.timeIntervalSinceNow < -keepFor { try? FileManager.default.removeItem(at: file) }
        }
    }

    /// The partial file didn't fit what the server has, so it was thrown away.
    private struct Restart: Error {}

    private actor InUse {
        static let shared = InUse()
        private var names: Set<String> = []
        func claim(_ name: String) -> Bool { names.insert(name).inserted }
        func release(_ name: String) { names.remove(name) }
    }

    /// Writes what arrives to the partial file. URLSession calls it on one queue.
    private final class Writer: NSObject, URLSessionDataDelegate, @unchecked Sendable {
        private let part: URL
        private var have: Int64
        private let progress: @Sendable (Double) -> Void
        private let remember: (String?) -> Void
        private var continuation: CheckedContinuation<URLResponse, Error>?
        private var handle: FileHandle?
        private var response: URLResponse?
        private var total: Int64 = -1
        private var problem: Error?
        private var shown = 0.0

        init(part: URL, have: Int64, progress: @escaping @Sendable (Double) -> Void, remember: @escaping (String?) -> Void) {
            self.part = part
            self.have = have
            self.progress = progress
            self.remember = remember
        }

        func start(_ continuation: CheckedContinuation<URLResponse, Error>) { self.continuation = continuation }

        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
            // GitHub sends downloads on to another host, which has to see these as well.
            var request = request
            for field in ["Range", "If-Range", "Accept-Encoding"] {
                request.setValue(task.originalRequest?.value(forHTTPHeaderField: field), forHTTPHeaderField: field)
            }
            completionHandler(request)
        }

        func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
                        completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
            self.response = response
            let http = response as? HTTPURLResponse
            let status = http?.statusCode ?? 200
            do {
                if status == 206 {
                    // "bytes 100-999/1000": it has to start where the file ends.
                    let range = http?.value(forHTTPHeaderField: "Content-Range") ?? ""
                    guard range.lowercased().hasPrefix("bytes \(have)-") else { throw restart() }
                    total = range.split(separator: "/").last.flatMap { Int64($0) } ?? -1
                } else if status == 416 {
                    throw restart()
                } else {
                    if !(200..<300).contains(status), have > 0 {
                        // An error page mustn't replace what's already here.
                        problem = StatusOnly()
                        completionHandler(.cancel)
                        return
                    }
                    have = 0
                    FileManager.default.createFile(atPath: part.path, contents: nil)
                    total = response.expectedContentLength
                    // A weak ETag doesn't promise the same bytes.
                    let etag = http?.value(forHTTPHeaderField: "ETag").flatMap { $0.hasPrefix("W/") ? nil : $0 }
                    remember(status == 200 ? etag ?? http?.value(forHTTPHeaderField: "Last-Modified") : nil)
                }
                handle = try FileHandle(forWritingTo: part)
                try handle?.seekToEnd()
                completionHandler(.allow)
            } catch {
                problem = error
                completionHandler(.cancel)
            }
        }

        func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
            do {
                try handle?.write(contentsOf: data)
                have += Int64(data.count)
            } catch {
                problem = error
                dataTask.cancel()
                return
            }
            guard total > 0 else { return }
            let fraction = min(Double(have) / Double(total), 1)
            // Every packet would be far more often than the bar can show.
            if fraction - shown >= 0.005 || fraction == 1 {
                shown = fraction
                progress(fraction)
            }
        }

        func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
            try? handle?.close()
            handle = nil
            defer { continuation = nil }
            if problem is StatusOnly, let response {
                // The caller reads the status; the next try still finds the partial file.
                continuation?.resume(throwing: HTTPError(response: response))
            } else if let failure = problem ?? error {
                continuation?.resume(throwing: failure)
            } else if total > 0, have < total {
                continuation?.resume(throwing: URLError(.networkConnectionLost))
            } else if let response {
                continuation?.resume(returning: response)
            } else {
                continuation?.resume(throwing: URLError(.badServerResponse))
            }
        }

        private func restart() -> Error {
            try? FileManager.default.removeItem(at: part)
            remember(nil)
            return Restart()
        }

        private struct StatusOnly: Error {}
    }

    /// The server refused to go on with a partial file, which is kept.
    struct HTTPError: LocalizedError {
        let response: URLResponse
        var errorDescription: String? {
            String(localized: "The download returned HTTP \((response as? HTTPURLResponse)?.statusCode ?? 0). Try again later; AltLoad goes on from where it stopped.")
        }
    }
}
