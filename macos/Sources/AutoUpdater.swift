import Cocoa
import CryptoKit
import Foundation

enum UpdateStatus: Int {
    case idle = 0
    case checking = 1
    case upToDate = 2
    case downloading = 3
    case readyToRestart = 4
    case error = 5
}

/// Zero-rate-limit GitHub release auto-updater for macOS with CryptoKit SHA-256 verification.
/// - Reads latest tag from releases/latest redirect (never hits GitHub REST API limits).
/// - Downloads WPMPill-macOS-vX.Y.Z.zip + .sha256.txt, verifies hash, and stages cleanly.
/// - On Click to Restart, swaps the .app bundle via ditto and relaunches WPMPill.
final class AutoUpdater: NSObject {
    private static let latestReleaseURL = URL(string: "https://github.com/TashinIshrak/WPM-Pill/releases/latest")!
    private static let downloadBase = "https://github.com/TashinIshrak/WPM-Pill/releases/download/"

    private let lock = NSLock()
    private var busy = false

    private(set) var status: UpdateStatus = .idle
    private(set) var latestTag: String?
    private(set) var statusMessage: String = "Current version · \(AutoUpdater.currentVersionTag)"
    private(set) var stagedZipURL: URL?

    var onStateChanged: (() -> Void)?

    static var currentVersionTuple: (Int, Int, Int) {
        let raw = (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "1.6.0"
        return parseVersion(raw) ?? (1, 6, 0)
    }

    static var currentVersionTag: String {
        let v = currentVersionTuple
        return "v\(v.0).\(v.1).\(v.2)"
    }

    func checkInBackground(autoDownload: Bool) {
        lock.lock()
        if busy {
            lock.unlock()
            return
        }
        if status == .readyToRestart, let staged = stagedZipURL, FileManager.default.fileExists(atPath: staged.path) {
            lock.unlock()
            notifyStateChanged()
            return
        }
        busy = true
        lock.unlock()

        setState(.checking, tag: latestTag, message: "Checking for updates...")

        DispatchQueue.global(qos: .utility).async { [weak self] in
            self?.runCheckAndDownload(autoDownload: autoDownload)
        }
    }

    private func runCheckAndDownload(autoDownload: Bool) {
        defer {
            lock.lock()
            busy = false
            lock.unlock()
        }

        guard let tag = fetchLatestReleaseTag(), let remoteVer = Self.parseVersion(tag) else {
            setState(.error, tag: latestTag, message: "Could not check for updates")
            return
        }

        if !Self.isNewer(remoteVer, than: Self.currentVersionTuple) {
            setState(.upToDate, tag: tag, message: "Up to date · \(Self.currentVersionTag)")
            return
        }

        if !autoDownload {
            setState(.idle, tag: tag, message: "Update available: \(tag)")
            return
        }

        setState(.downloading, tag: tag, message: "Downloading \(tag)...")

        guard let cachesDir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first else {
            setState(.error, tag: tag, message: "Update cache unavailable")
            return
        }

        let updateDir = cachesDir.appendingPathComponent("WPMPill/update", isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: updateDir, withIntermediateDirectories: true)
        } catch {
            setState(.error, tag: tag, message: "Could not prepare update folder")
            return
        }

        let zipName = "WPMPill-macOS-\(tag).zip"
        let shaName = "WPMPill-macOS-\(tag).sha256.txt"
        guard let zipURL = URL(string: "\(Self.downloadBase)\(tag)/\(zipName)"),
              let shaURL = URL(string: "\(Self.downloadBase)\(tag)/\(shaName)") else {
            setState(.error, tag: tag, message: "Invalid release URL")
            return
        }

        let destZip = updateDir.appendingPathComponent(zipName)
        guard downloadFileSync(from: zipURL, to: destZip) else {
            setState(.error, tag: tag, message: "Download failed · offline?")
            return
        }

        if let expectedHash = fetchExpectedSha256(from: shaURL, fileName: zipName) {
            let actualHash = computeSha256(of: destZip)
            if actualHash == nil || actualHash!.lowercased() != expectedHash.lowercased() {
                try? FileManager.default.removeItem(at: destZip)
                setState(.error, tag: tag, message: "Checksum mismatch for \(tag)")
                return
            }
        }

        stagedZipURL = destZip
        setState(.readyToRestart, tag: tag, message: "This app has been updated to \(tag) — Click to restart")
    }

    @discardableResult
    func applyUpdateAndRestart(exitCurrentApp: () -> Void) -> Bool {
        guard status == .readyToRestart, let zip = stagedZipURL, FileManager.default.fileExists(atPath: zip.path) else {
            return false
        }

        let bundleURL = Bundle.main.bundleURL
        guard bundleURL.pathExtension == "app" else {
            NSWorkspace.shared.open(URL(string: "https://github.com/TashinIshrak/WPM-Pill/releases/latest")!)
            return false
        }

        let pid = ProcessInfo.processInfo.processIdentifier
        let targetApp = bundleURL.path
        let zipPath = zip.path
        let stageDir = zip.deletingLastPathComponent().appendingPathComponent("extract_\(pid)").path

        let script = """
        #!/bin/sh
        PID=\(pid)
        i=0
        while kill -0 "$PID" 2>/dev/null && [ $i -lt 50 ]; do
            sleep 0.1
            i=$((i + 1))
        done
        rm -rf \(shellQuote(stageDir))
        mkdir -p \(shellQuote(stageDir))
        if ditto -xk \(shellQuote(zipPath)) \(shellQuote(stageDir)); then
            NEW_APP=\(shellQuote(stageDir))/WPMPill.app
            if [ -d "$NEW_APP" ]; then
                rm -rf \(shellQuote(targetApp))
                mv "$NEW_APP" \(shellQuote(targetApp))
                xattr -dr com.apple.quarantine \(shellQuote(targetApp)) 2>/dev/null || true
                open -n \(shellQuote(targetApp))
            fi
        fi
        rm -rf \(shellQuote(stageDir)) \(shellQuote(zipPath))
        """

        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/bin/sh")
        proc.arguments = ["-c", script]
        do {
            try proc.run()
            exitCurrentApp()
            return true
        } catch {
            return false
        }
    }

    private func setState(_ newStatus: UpdateStatus, tag: String?, message: String) {
        lock.lock()
        status = newStatus
        if let t = tag { latestTag = t }
        statusMessage = message
        lock.unlock()
        notifyStateChanged()
    }

    private func notifyStateChanged() {
        DispatchQueue.main.async { [weak self] in
            self?.onStateChanged?()
        }
    }

    private func fetchLatestReleaseTag() -> String? {
        final class NoRedirectDelegate: NSObject, URLSessionTaskDelegate {
            var redirectLocation: String?
            func urlSession(
                _ session: URLSession,
                task: URLSessionTask,
                willPerformHTTPRedirection response: HTTPURLResponse,
                newRequest request: URLRequest,
                completionHandler: @escaping (URLRequest?) -> Void
            ) {
                redirectLocation = response.allHeaderFields["Location"] as? String ?? request.url?.absoluteString
                completionHandler(nil)
            }
        }

        let del = NoRedirectDelegate()
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 10
        config.timeoutIntervalForResource = 12
        let session = URLSession(configuration: config, delegate: del, delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }

        var req = URLRequest(url: Self.latestReleaseURL)
        req.httpMethod = "GET"
        req.setValue("WPMPill-Updater/\(Self.currentVersionTag)", forHTTPHeaderField: "User-Agent")

        let sem = DispatchSemaphore(value: 0)
        var finalLocation: String?
        let task = session.dataTask(with: req) { _, resp, _ in
            if let loc = del.redirectLocation {
                finalLocation = loc
            } else if let http = resp as? HTTPURLResponse {
                finalLocation = http.allHeaderFields["Location"] as? String ?? http.url?.absoluteString
            }
            sem.signal()
        }
        task.resume()
        _ = sem.wait(timeout: .now() + 12)

        guard let loc = finalLocation else { return nil }
        if let range = loc.range(of: #"/tag/(v\d+\.\d+\.\d+)"#, options: .regularExpression) {
            let matched = String(loc[range])
            return matched.replacingOccurrences(of: "/tag/", with: "")
        }
        return nil
    }

    private func downloadFileSync(from url: URL, to destination: URL) -> Bool {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 20
        config.timeoutIntervalForResource = 60
        let session = URLSession(configuration: config)
        defer { session.finishTasksAndInvalidate() }

        var req = URLRequest(url: url)
        req.setValue("WPMPill-Updater/\(Self.currentVersionTag)", forHTTPHeaderField: "User-Agent")

        let sem = DispatchSemaphore(value: 0)
        var ok = false
        let task = session.downloadTask(with: req) { tmpURL, resp, err in
            defer { sem.signal() }
            guard err == nil,
                  let tmp = tmpURL,
                  let http = resp as? HTTPURLResponse,
                  (200...299).contains(http.statusCode) else { return }
            do {
                if FileManager.default.fileExists(atPath: destination.path) {
                    try FileManager.default.removeItem(at: destination)
                }
                try FileManager.default.moveItem(at: tmp, to: destination)
                ok = true
            } catch {
                ok = false
            }
        }
        task.resume()
        _ = sem.wait(timeout: .now() + 65)
        return ok
    }

    private func fetchExpectedSha256(from url: URL, fileName: String) -> String? {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 10
        let session = URLSession(configuration: config)
        defer { session.finishTasksAndInvalidate() }

        let sem = DispatchSemaphore(value: 0)
        var result: String?
        let task = session.dataTask(with: url) { data, resp, err in
            defer { sem.signal() }
            guard err == nil,
                  let data = data,
                  let http = resp as? HTTPURLResponse,
                  (200...299).contains(http.statusCode),
                  let text = String(data: data, encoding: .utf8) else { return }
            for line in text.components(separatedBy: .newlines) {
                if line.localizedCaseInsensitiveContains(fileName) {
                    if let r = line.range(of: #"\b[0-9a-fA-F]{64}\b"#, options: .regularExpression) {
                        result = String(line[r])
                        break
                    }
                }
            }
        }
        task.resume()
        _ = sem.wait(timeout: .now() + 12)
        return result
    }

    private func computeSha256(of url: URL) -> String? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        let digest = SHA256.hash(data: data)
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    private static func parseVersion(_ raw: String) -> (Int, Int, Int)? {
        let clean = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "v", with: "", options: [.anchored, .caseInsensitive])
        let parts = clean.split(separator: ".").compactMap { Int($0) }
        guard parts.count >= 2 else { return nil }
        return (parts[0], parts[1], parts.count >= 3 ? parts[2] : 0)
    }

    private static func isNewer(_ a: (Int, Int, Int), than b: (Int, Int, Int)) -> Bool {
        if a.0 != b.0 { return a.0 > b.0 }
        if a.1 != b.1 { return a.1 > b.1 }
        return a.2 > b.2
    }

    private func shellQuote(_ s: String) -> String {
        "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }
}
