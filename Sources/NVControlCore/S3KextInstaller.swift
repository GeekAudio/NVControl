import CryptoKit
import Foundation

public struct S3KextReleaseAsset: Equatable, Sendable {
    public let tagName: String
    public let driverVersion: String
    public let zipName: String
    public let zipURL: URL
    public let sha256SumsURL: URL?

    public init(tagName: String, driverVersion: String, zipName: String, zipURL: URL, sha256SumsURL: URL?) {
        self.tagName = tagName
        self.driverVersion = driverVersion
        self.zipName = zipName
        self.zipURL = zipURL
        self.sha256SumsURL = sha256SumsURL
    }
}

public enum S3KextInstallStage: Equatable, Sendable {
    case checkingRelease
    case downloading(receivedBytes: Int64, totalBytes: Int64, bytesPerSec: Double)
    case verifyingChecksum
    case extracting
    case preflightCheck
    case installingPrivileged
}

public struct S3AuxKCEntry: Equatable, Sendable {
    public let identifier: String
    public let version: String
    public let path: String
    public let uuid: String

    public init(identifier: String, version: String, path: String, uuid: String) {
        self.identifier = identifier
        self.version = version
        self.path = path
        self.uuid = uuid
    }
}

public struct S3KitKextSpec: Equatable, Sendable, Codable {
    public let version: String
    public let stock_uuid: String
    public let uuid: String
    public let binary_sha256: String
    public let plist_sha256: String

    public init(version: String, stock_uuid: String, uuid: String, binary_sha256: String, plist_sha256: String) {
        self.version = version
        self.stock_uuid = stock_uuid
        self.uuid = uuid
        self.binary_sha256 = binary_sha256
        self.plist_sha256 = plist_sha256
    }
}

public struct S3KitCompanionSpec: Equatable, Sendable, Decodable {
    public let version: String
    public let allowedUUIDs: [String]

    public init(version: String, allowedUUIDs: [String]) {
        self.version = version
        self.allowedUUIDs = allowedUUIDs
    }

    public init(from decoder: Decoder) throws {
        var container = try decoder.unkeyedContainer()
        self.version = try container.decode(String.self)
        if let many = try? container.decode([String].self) {
            self.allowedUUIDs = many
        } else {
            self.allowedUUIDs = [try container.decode(String.self)]
        }
    }
}

public struct S3KitManifest: Equatable, Sendable, Decodable {
    public let name: String
    public let version: String
    public let kexts: [String: S3KitKextSpec]
    public let companions: [String: S3KitCompanionSpec]

    public init(
        name: String,
        version: String,
        kexts: [String: S3KitKextSpec],
        companions: [String: S3KitCompanionSpec]
    ) {
        self.name = name
        self.version = version
        self.kexts = kexts
        self.companions = companions
    }
}

public struct S3PreflightSummary: Equatable, Sendable {
    public let kextsToUpdate: [String]
    public let auxEntries: [S3AuxKCEntry]
    public let alreadyPatched: Bool

    public init(kextsToUpdate: [String], auxEntries: [S3AuxKCEntry], alreadyPatched: Bool) {
        self.kextsToUpdate = kextsToUpdate
        self.auxEntries = auxEntries
        self.alreadyPatched = alreadyPatched
    }
}

public struct S3KextInstallResult: Equatable, Sendable {
    public let releaseTag: String
    public let driverVersion: String
    public let bootArgAdded: Bool
    public let alreadyPatched: Bool

    public init(releaseTag: String, driverVersion: String, bootArgAdded: Bool, alreadyPatched: Bool) {
        self.releaseTag = releaseTag
        self.driverVersion = driverVersion
        self.bootArgAdded = bootArgAdded
        self.alreadyPatched = alreadyPatched
    }
}

public enum S3KextInstallError: LocalizedError, Equatable {
    case unsupportedDriverVersion(String)
    case invalidReleaseData
    case downloadFailed(String)
    case checksumMismatch(expected: String, actual: String)
    case missingInstallerInArchive
    case preflightFailed(String)
    case installFailed(String)

    public var errorDescription: String? {
        switch self {
        case .unsupportedDriverVersion(let ver):
            let label = ver.isEmpty ? "unknown" : "v\(ver)"
            return "No prebuilt S3-eDP-Wake-Fix kext kit found for installed driver \(label). Check https://github.com/xnpty/S3-eDP-Wake-Fix."
        case .invalidReleaseData:
            return "Could not parse S3-eDP-Wake-Fix release metadata from GitHub."
        case .downloadFailed(let detail):
            return "Download failed: \(detail)"
        case .checksumMismatch(let expected, let actual):
            return "SHA-256 verification failed for S3 kext archive (expected \(expected.prefix(12))..., got \(actual.prefix(12))...)."
        case .missingInstallerInArchive:
            return "Downloaded S3-eDP-Wake-Fix archive is missing kit.json or payload kexts."
        case .preflightFailed(let output):
            return "Pre-install verification blocked installation:\n\(output)"
        case .installFailed(let detail):
            return "S3 kext installation failed: \(detail)"
        }
    }
}

private final class StreamingDownloadDelegate: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    private let destinationURL: URL
    private let onProgress: @Sendable (Int64, Int64, Double) -> Void
    private let lock = NSLock()
    private var continuation: CheckedContinuation<Void, Error>?
    private var session: URLSession?
    private var task: URLSessionDownloadTask?
    private let startTime = Date()
    private var lastReportTime = Date.distantPast
    private var finished = false

    init(destinationURL: URL, onProgress: @escaping @Sendable (Int64, Int64, Double) -> Void) {
        self.destinationURL = destinationURL
        self.onProgress = onProgress
        super.init()
    }

    func download(request: URLRequest) async throws {
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
                lock.lock()
                if finished {
                    lock.unlock()
                    cont.resume(throwing: CancellationError())
                    return
                }
                self.continuation = cont
                let cfg = URLSessionConfiguration.ephemeral
                cfg.timeoutIntervalForRequest = 30
                cfg.timeoutIntervalForResource = 180
                cfg.requestCachePolicy = .reloadIgnoringLocalCacheData
                let sess = URLSession(configuration: cfg, delegate: self, delegateQueue: nil)
                let dlTask = sess.downloadTask(with: request)
                self.session = sess
                self.task = dlTask
                lock.unlock()
                dlTask.resume()
            }
        } onCancel: {
            cancelDownload()
        }
    }

    private func cancelDownload() {
        lock.lock()
        let dlTask = task
        let sess = session
        let cont = finishLocked()
        lock.unlock()
        dlTask?.cancel()
        sess?.invalidateAndCancel()
        cont?.resume(throwing: CancellationError())
    }

    private func finishLocked() -> CheckedContinuation<Void, Error>? {
        guard !finished else { return nil }
        finished = true
        let cont = continuation
        continuation = nil
        return cont
    }

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didWriteData bytesWritten: Int64,
        totalBytesWritten: Int64,
        totalBytesExpectedToWrite: Int64
    ) {
        let now = Date()
        lock.lock()
        let shouldEmit = now.timeIntervalSince(lastReportTime) >= 0.15
            || (totalBytesExpectedToWrite > 0 && totalBytesWritten >= totalBytesExpectedToWrite)
        if shouldEmit {
            lastReportTime = now
        }
        lock.unlock()
        guard shouldEmit else { return }

        let elapsed = max(0.05, now.timeIntervalSince(startTime))
        let speed = Double(totalBytesWritten) / elapsed
        onProgress(totalBytesWritten, totalBytesExpectedToWrite, speed)
    }

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didFinishDownloadingTo location: URL
    ) {
        if let http = downloadTask.response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            lock.lock()
            let cont = finishLocked()
            lock.unlock()
            session.finishTasksAndInvalidate()
            cont?.resume(throwing: S3KextInstallError.downloadFailed("Archive download HTTP \(http.statusCode)"))
            return
        }

        do {
            let fm = FileManager.default
            if fm.fileExists(atPath: destinationURL.path) {
                try fm.removeItem(at: destinationURL)
            }
            try fm.moveItem(at: location, to: destinationURL)
            let attrs = try fm.attributesOfItem(atPath: destinationURL.path)
            let size = (attrs[.size] as? NSNumber)?.int64Value ?? 0
            guard size > 1024, size <= 64 * 1024 * 1024 else {
                throw S3KextInstallError.downloadFailed("Unexpected archive size (\(size) bytes)")
            }
            let elapsed = max(0.05, Date().timeIntervalSince(startTime))
            onProgress(size, size, Double(size) / elapsed)

            lock.lock()
            let cont = finishLocked()
            lock.unlock()
            session.finishTasksAndInvalidate()
            cont?.resume()
        } catch {
            lock.lock()
            let cont = finishLocked()
            lock.unlock()
            session.finishTasksAndInvalidate()
            cont?.resume(throwing: error)
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let error else {
            session.finishTasksAndInvalidate()
            return
        }
        lock.lock()
        let cont = finishLocked()
        lock.unlock()
        session.finishTasksAndInvalidate()

        let nsErr = error as NSError
        if nsErr.domain == NSURLErrorDomain && nsErr.code == NSURLErrorCancelled {
            cont?.resume(throwing: CancellationError())
        } else {
            cont?.resume(throwing: S3KextInstallError.downloadFailed(error.localizedDescription))
        }
    }
}

public enum S3KextInstaller {
    public static let releasesAPIURL = URL(string: "https://api.github.com/repos/xnpty/S3-eDP-Wake-Fix/releases?per_page=20")!
    public static let auxKCPath = "/Library/KernelCollections/AuxiliaryKernelExtensions.kc"
    public static let bootKCPath = "/System/Library/KernelCollections/BootKernelExtensions.kc"
    public static let systemKCPath = "/System/Library/KernelCollections/SystemKernelExtensions.kc"
    public static let extensionsPath = "/Library/Extensions"
    public static let backupRootPath = "/Library/NullMoth"

    private struct GitHubRelease: Decodable {
        let tag_name: String
        let draft: Bool?
        let prerelease: Bool?
        let assets: [GitHubAsset]?
    }

    private struct GitHubAsset: Decodable {
        let name: String
        let browser_download_url: String
    }

    private static func isTrustedGitHubURL(_ url: URL) -> Bool {
        guard url.scheme?.lowercased() == "https",
              let host = url.host?.lowercased() else {
            return false
        }
        return host == "github.com"
            || host == "api.github.com"
            || host.hasSuffix(".githubusercontent.com")
    }

    public static func selectReleaseAsset(releasesData: Data, driverVersion: String) throws -> S3KextReleaseAsset {
        let trimmed = driverVersion.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanVer = trimmed.hasPrefix("v") || trimmed.hasPrefix("V") ? String(trimmed.dropFirst()) : trimmed
        guard !cleanVer.isEmpty else {
            throw S3KextInstallError.unsupportedDriverVersion("")
        }

        let releases: [GitHubRelease]
        do {
            releases = try JSONDecoder().decode([GitHubRelease].self, from: releasesData)
        } catch {
            throw S3KextInstallError.invalidReleaseData
        }

        var candidateVersions = [cleanVer.lowercased()]
        let parts = cleanVer.split(separator: ".")
        if parts.count >= 3 {
            let majorMinor = "\(parts[0]).\(parts[1])".lowercased()
            if !candidateVersions.contains(majorMinor) {
                candidateVersions.append(majorMinor)
            }
        }

        for ver in candidateVersions {
            let tagSuffix = "-v\(ver)"
            let zipSuffix = "-v\(ver).zip"

            for rel in releases {
                if rel.draft == true || rel.prerelease == true { continue }
                let assets = rel.assets ?? []
                let tagLower = rel.tag_name.lowercased()

                let zipAsset = assets.first { asset in
                    let name = asset.name.lowercased()
                    guard name.hasSuffix(".zip") else { return false }
                    return tagLower.hasSuffix(tagSuffix) || tagLower == "v\(ver)" || name.hasSuffix(zipSuffix)
                }
                guard let zip = zipAsset,
                      let zipURL = URL(string: zip.browser_download_url),
                      isTrustedGitHubURL(zipURL) else {
                    continue
                }

                let shaAsset = assets.first { asset in
                    let name = asset.name.lowercased()
                    return name == "sha256sums" || name.hasSuffix(".sha256sums") || name.hasSuffix(".sha256")
                }
                let shaURL: URL? = shaAsset.flatMap { URL(string: $0.browser_download_url) }.flatMap {
                    isTrustedGitHubURL($0) ? $0 : nil
                }

                return S3KextReleaseAsset(
                    tagName: rel.tag_name,
                    driverVersion: cleanVer,
                    zipName: zip.name,
                    zipURL: zipURL,
                    sha256SumsURL: shaURL
                )
            }
        }

        throw S3KextInstallError.unsupportedDriverVersion(cleanVer)
    }

    public static func parseSha256Sums(_ text: String, filename: String) -> String? {
        let targetBase = (filename as NSString).lastPathComponent
        for rawLine in text.split(whereSeparator: \.isNewline) {
            let parts = rawLine.split(whereSeparator: \.isWhitespace)
            guard parts.count >= 2 else { continue }
            let digest = String(parts[0]).lowercased()
            guard digest.count == 64, digest.allSatisfy({ $0.isHexDigit }) else { continue }
            var name = String(parts[1])
            if name.hasPrefix("*") { name.removeFirst() }
            if (name as NSString).lastPathComponent == targetBase {
                return digest
            }
        }
        return nil
    }

    public static func computeSHA256(fileURL: URL) throws -> String {
        let data = try Data(contentsOf: fileURL, options: .mappedIfSafe)
        let digest = SHA256.hash(data: data)
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    public static func readMachOUUID(at fileURL: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: fileURL)
        defer { try? handle.close() }
        let data = try handle.read(upToCount: 1024 * 1024) ?? Data()
        guard data.count >= 32 else {
            throw S3KextInstallError.preflightFailed("Expected x86_64 Mach-O executable at \(fileURL.path)")
        }

        func readU32LE(_ offset: Int) -> UInt32 {
            UInt32(data[offset])
                | (UInt32(data[offset + 1]) << 8)
                | (UInt32(data[offset + 2]) << 16)
                | (UInt32(data[offset + 3]) << 24)
        }

        let magic = readU32LE(0)
        let cpuType = readU32LE(4)
        guard magic == 0xfeedfacf, cpuType == 0x01000007 else {
            throw S3KextInstallError.preflightFailed("Unsupported Mach-O architecture at \(fileURL.path)")
        }

        let ncmds = Int(readU32LE(16))
        let sizeofcmds = Int(readU32LE(20))
        let cmdsEnd = 32 + sizeofcmds
        guard sizeofcmds <= 1024 * 1024, cmdsEnd <= data.count else {
            throw S3KextInstallError.preflightFailed("Invalid Mach-O header at \(fileURL.path)")
        }

        var offset = 32
        for _ in 0..<ncmds {
            guard offset + 8 <= cmdsEnd else { break }
            let cmd = readU32LE(offset)
            let cmdsize = Int(readU32LE(offset + 4))
            guard cmdsize >= 8, offset + cmdsize <= cmdsEnd else { break }
            if cmd == 0x1B && cmdsize == 24 {
                let bytes = [UInt8](data[(offset + 8)..<(offset + 24)])
                let uuid = UUID(uuid: (
                    bytes[0], bytes[1], bytes[2], bytes[3],
                    bytes[4], bytes[5], bytes[6], bytes[7],
                    bytes[8], bytes[9], bytes[10], bytes[11],
                    bytes[12], bytes[13], bytes[14], bytes[15]
                ))
                return uuid.uuidString.uppercased()
            }
            offset += cmdsize
        }

        throw S3KextInstallError.preflightFailed("Missing LC_UUID in \(fileURL.path)")
    }

    public static func parseKitJSON(_ data: Data) throws -> S3KitManifest {
        do {
            return try JSONDecoder().decode(S3KitManifest.self, from: data)
        } catch {
            throw S3KextInstallError.missingInstallerInArchive
        }
    }

    public static func parseAuxKCInventory(_ output: String) -> [String: S3AuxKCEntry] {
        var entries: [String: S3AuxKCEntry] = [:]
        for line in output.split(whereSeparator: \.isNewline) {
            let cols = line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
            guard cols.count >= 3 else { continue }
            let ident = cols[0].trimmingCharacters(in: .whitespacesAndNewlines)
            guard !ident.isEmpty, ident.contains(".") else { continue }
            let version = cols[1].trimmingCharacters(in: .whitespacesAndNewlines)
            let path = cols[2].trimmingCharacters(in: .whitespacesAndNewlines)
            let rawUUID = cols.count >= 4 ? cols[3] : ""
            let uuid = rawUUID
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .trimmingCharacters(in: CharacterSet(charactersIn: "()"))
                .uppercased()
            entries[ident] = S3AuxKCEntry(identifier: ident, version: version, path: path, uuid: uuid)
        }
        return entries
    }

    public static func isVersionCompatible(_ installed: String, expected: String) -> Bool {
        installed == expected
            || installed.hasPrefix("\(expected).")
            || installed == "0.1"
    }

    public static func evaluatePreflight(
        manifest: S3KitManifest,
        machine: String,
        darwinMajor: Int,
        macosDescription: String,
        auxEntries: [String: S3AuxKCEntry],
        extensionsRoot: URL = URL(fileURLWithPath: extensionsPath, isDirectory: true),
        readUUID: (URL) throws -> String = readMachOUUID(at:),
        computeDigest: (URL) throws -> String = computeSHA256(fileURL:)
    ) throws -> S3PreflightSummary {
        var failures: [String] = []

        if machine != "x86_64" || darwinMajor < 24 {
            failures.append("Platform: \(macosDescription) — requires Intel x86_64 macOS 15 Sequoia or newer (Darwin 24+).")
        }
        if auxEntries.isEmpty {
            failures.append("AuxKC: Could not inspect \(auxKCPath).")
        } else {
            for (ident, spec) in manifest.companions.sorted(by: { $0.key < $1.key }) {
                guard let actual = auxEntries[ident], isVersionCompatible(actual.version, expected: spec.version) else {
                    let found = auxEntries[ident].map { "\($0.version) (\($0.uuid))" } ?? "not installed"
                    failures.append("Companion \(ident): found \(found), expected \(spec.version).x.")
                    continue
                }
            }

            var kextsToUpdate: [String] = []
            for name in manifest.kexts.keys.sorted() {
                guard let spec = manifest.kexts[name] else { continue }
                let identifier = "com.nullmoth.\(name)"
                let bundleURL = extensionsRoot.appendingPathComponent("\(name).kext", isDirectory: true)
                let exeURL = bundleURL.appendingPathComponent("Contents/MacOS/\(name)")
                let plistURL = bundleURL.appendingPathComponent("Contents/Info.plist")

                guard let entry = auxEntries[identifier],
                      entry.path == bundleURL.path || entry.path == "\(extensionsPath)/\(name).kext",
                      isVersionCompatible(entry.version, expected: spec.version) else {
                    let found = auxEntries[identifier].map { "\($0.version) at \($0.path)" } ?? "missing"
                    failures.append("Installed \(name): found \(found), expected \(spec.version).x in \(extensionsPath).")
                    continue
                }

                let fm = FileManager.default
                var isDir: ObjCBool = false
                let attrs = try? fm.attributesOfItem(atPath: bundleURL.path)
                let isSym = (attrs?[.type] as? FileAttributeType) == .typeSymbolicLink
                guard !isSym, fm.fileExists(atPath: bundleURL.path, isDirectory: &isDir), isDir.boolValue,
                      fm.fileExists(atPath: plistURL.path), fm.fileExists(atPath: exeURL.path) else {
                    failures.append("Installed \(name): bundle or Info.plist missing at \(bundleURL.path).")
                    continue
                }

                let diskUUID: String
                do {
                    diskUUID = try readUUID(exeURL)
                } catch {
                    failures.append("Installed \(name): invalid Mach-O executable (\(error.localizedDescription)).")
                    continue
                }

                if !entry.uuid.isEmpty && diskUUID != entry.uuid {
                    failures.append("Installed \(name): Disk UUID \(diskUUID) differs from AuxKC UUID \(entry.uuid).")
                    continue
                }

                if diskUUID == spec.uuid {
                    let diskDigest = (try? computeDigest(exeURL)) ?? ""
                    if diskDigest != spec.binary_sha256 {
                        failures.append("Installed \(name): patched executable SHA-256 mismatch.")
                    }
                } else {
                    kextsToUpdate.append(name)
                }
            }

            if !failures.isEmpty {
                throw S3KextInstallError.preflightFailed(failures.joined(separator: "\n"))
            }

            return S3PreflightSummary(
                kextsToUpdate: kextsToUpdate,
                auxEntries: Array(auxEntries.values),
                alreadyPatched: kextsToUpdate.isEmpty
            )
        }

        throw S3KextInstallError.preflightFailed(failures.joined(separator: "\n"))
    }

    public static func verifyPayload(manifest: S3KitManifest, kitDir: URL) async throws {
        let payloadDir = kitDir.appendingPathComponent("payload", isDirectory: true)
        for (name, spec) in manifest.kexts.sorted(by: { $0.key < $1.key }) {
            let bundleURL = payloadDir.appendingPathComponent("\(name).kext", isDirectory: true)
            let exeURL = bundleURL.appendingPathComponent("Contents/MacOS/\(name)")
            let plistURL = bundleURL.appendingPathComponent("Contents/Info.plist")

            guard FileManager.default.fileExists(atPath: exeURL.path),
                  FileManager.default.fileExists(atPath: plistURL.path) else {
                throw S3KextInstallError.missingInstallerInArchive
            }

            let binSha = try computeSHA256(fileURL: exeURL)
            guard binSha == spec.binary_sha256 else {
                throw S3KextInstallError.checksumMismatch(expected: spec.binary_sha256, actual: binSha)
            }
            let plistSha = try computeSHA256(fileURL: plistURL)
            guard plistSha == spec.plist_sha256 else {
                throw S3KextInstallError.checksumMismatch(expected: spec.plist_sha256, actual: plistSha)
            }
            let actualUUID = try readMachOUUID(at: exeURL)
            guard actualUUID == spec.uuid else {
                throw S3KextInstallError.preflightFailed("Payload \(name) UUID mismatch: expected \(spec.uuid), got \(actualUUID)")
            }

            let signRes = await SystemAccess.runProcess(
                executable: "/usr/bin/codesign",
                arguments: ["--verify", "--strict", bundleURL.path],
                timeoutSeconds: 15.0
            )
            guard signRes.exitCode == 0 else {
                throw S3KextInstallError.preflightFailed("codesign verification failed for payload \(name).kext")
            }
        }
    }

    public static func generateAtomicInstallScript(
        kitDir: URL,
        manifest: S3KitManifest,
        kextsToUpdate: [String],
        auxEntries: [S3AuxKCEntry],
        newBootArgs: String?,
        hasSystemKernel: Bool
    ) -> String {
        var lines: [String] = [
            "#!/bin/sh",
            "set -eu",
            "EXT=\(SystemAccess.shellSingleQuote(extensionsPath))",
            "AUXKC=\(SystemAccess.shellSingleQuote(auxKCPath))",
            "BACKUPS=\(SystemAccess.shellSingleQuote(backupRootPath))"
        ]

        if !kextsToUpdate.isEmpty {
            let payloadDir = kitDir.appendingPathComponent("payload", isDirectory: true)
            let bundlePaths = Array(Set(auxEntries.map(\.path).filter { !$0.isEmpty })).sorted()

            lines.append("mkdir -p \"$BACKUPS\"")
            lines.append("WORK=$(mktemp -d \"$BACKUPS/NVControl-S3-$(date +%Y%m%d-%H%M%S)-XXXXXX\")")
            lines.append("mkdir -p \"$WORK/original\" \"$WORK/stage\"")
            lines.append("BACKUP_READY=0")
            lines.append("SWAPPED_NAMES=\"\"")
            lines.append("cleanup() {")
            lines.append("  rc=$?")
            lines.append("  if [ \"$rc\" -ne 0 ] && [ \"$BACKUP_READY\" -eq 1 ]; then")
            lines.append("    for n in $SWAPPED_NAMES; do")
            lines.append("      if [ -d \"$WORK/original/$n.kext\" ]; then")
            lines.append("        rm -rf \"$EXT/$n.kext\" 2>/dev/null || true")
            lines.append("        mv \"$WORK/original/$n.kext\" \"$EXT/$n.kext\" 2>/dev/null || true")
            lines.append("      fi")
            lines.append("    done")
            lines.append("  fi")
            lines.append("  exit \"$rc\"")
            lines.append("}")
            lines.append("trap cleanup EXIT")
            lines.append("cp -p \"$AUXKC\" \"$WORK/AuxiliaryKernelExtensions.kc\"")

            for name in kextsToUpdate {
                let srcKext = payloadDir.appendingPathComponent("\(name).kext", isDirectory: true).path
                let qName = SystemAccess.shellSingleQuote(name)
                lines.append("test -d \(SystemAccess.shellSingleQuote(srcKext))")
                lines.append("/usr/bin/ditto --noqtn \(SystemAccess.shellSingleQuote(srcKext)) \"$WORK/stage/\(name).kext\"")
                lines.append("/usr/sbin/chown -R root:wheel \"$WORK/stage/\(name).kext\"")
                lines.append("/bin/chmod -R go-w \"$WORK/stage/\(name).kext\"")
                lines.append("/usr/bin/codesign --verify --strict \"$WORK/stage/\(name).kext\"")
                lines.append("SWAPPED_NAMES=\"$SWAPPED_NAMES \(qName)\"")
            }

            lines.append("BACKUP_READY=1")
            for name in kextsToUpdate {
                lines.append("mv \"$EXT/\(name).kext\" \"$WORK/original/\(name).kext\"")
                lines.append("mv \"$WORK/stage/\(name).kext\" \"$EXT/\(name).kext\"")
            }

            lines.append("OUT_KC=\"$WORK/linked.kc\"")
            var kmArgs = [
                "/usr/bin/kmutil", "create",
                "-V", "release",
                "-a", "x86_64",
                "--new", "aux",
                "--volume-root", "/",
                "--allow-missing-kdk"
            ]
            if hasSystemKernel {
                kmArgs.append(contentsOf: ["--kernel", "/System/Library/Kernels/kernel"])
            }
            kmArgs.append(contentsOf: [
                "--explicit-only",
                "-B", bootKCPath,
                "-S", systemKCPath,
                "-A", "__OUT_KC__",
                "--no-authorization"
            ])
            for path in bundlePaths {
                kmArgs.append(contentsOf: ["--bundle-path", path])
            }
            let renderedKmCmd = kmArgs.map { arg -> String in
                arg == "__OUT_KC__" ? "\"$OUT_KC\"" : SystemAccess.shellSingleQuote(arg)
            }.joined(separator: " ")
            lines.append(renderedKmCmd)

            lines.append("INSPECT_OUT=$(/usr/bin/kmutil inspect -V release --no-header --show-kext-uuids -A \"$OUT_KC\")")
            for name in kextsToUpdate {
                if let spec = manifest.kexts[name] {
                    lines.append("printf '%s\\n' \"$INSPECT_OUT\" | /usr/bin/grep -q \(SystemAccess.shellSingleQuote("com.nullmoth.\(name)"))")
                    lines.append("printf '%s\\n' \"$INSPECT_OUT\" | /usr/bin/grep -iq \(SystemAccess.shellSingleQuote(spec.uuid))")
                }
            }

            lines.append("/bin/chmod 644 \"$OUT_KC\"")
            lines.append("mv -f \"$OUT_KC\" \"$AUXKC\"")
            lines.append("trap - EXIT")
        }

        if let newBootArgs {
            lines.append("/usr/sbin/nvram \(SystemAccess.shellSingleQuote("boot-args=\(newBootArgs)"))")
        }

        return lines.joined(separator: "\n") + "\n"
    }

    private static func makeGitHubAPIRequest(_ url: URL, timeout: TimeInterval = 20) -> URLRequest {
        var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: timeout)
        req.setValue("NVControl/2.0 (macOS)", forHTTPHeaderField: "User-Agent")
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        return req
    }

    private static func makeAssetDownloadRequest(_ url: URL, timeout: TimeInterval = 30) -> URLRequest {
        var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: timeout)
        req.setValue("NVControl/2.0 (macOS)", forHTTPHeaderField: "User-Agent")
        return req
    }

    public static func fetchMatchingRelease(driverVersion: String) async throws -> S3KextReleaseAsset {
        let req = makeGitHubAPIRequest(releasesAPIURL, timeout: 20)
        let (data, response): (Data, URLResponse)
        do {
            (data, response) = try await URLSession.shared.data(for: req)
        } catch is CancellationError {
            throw CancellationError()
        } catch let nsErr as NSError where nsErr.domain == NSURLErrorDomain && nsErr.code == NSURLErrorCancelled {
            throw CancellationError()
        } catch {
            throw S3KextInstallError.downloadFailed(error.localizedDescription)
        }
        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw S3KextInstallError.downloadFailed("GitHub API HTTP \(http.statusCode)")
        }
        return try selectReleaseAsset(releasesData: data, driverVersion: driverVersion)
    }

    private static func findKitRoot(in root: URL) -> URL? {
        let fm = FileManager.default
        let directKit = root.appendingPathComponent("kit.json")
        if fm.fileExists(atPath: directKit.path) {
            return root
        }
        guard let children = try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles]) else {
            return nil
        }
        for child in children {
            let kitJSON = child.appendingPathComponent("kit.json")
            let nvrmKext = child.appendingPathComponent("payload/NVRM.kext")
            let nvrmFbKext = child.appendingPathComponent("payload/NVRMFB.kext")
            if fm.fileExists(atPath: kitJSON.path),
               fm.fileExists(atPath: nvrmKext.path),
               fm.fileExists(atPath: nvrmFbKext.path) {
                return child
            }
        }
        return nil
    }

    public static func downloadVerifyAndInstall(
        driverVersion: String,
        currentBootArgs: String,
        enableBootArgIfMissing: Bool = true,
        onProgress: (@Sendable (S3KextInstallStage) -> Void)? = nil
    ) async throws -> S3KextInstallResult {
        onProgress?(.checkingRelease)
        let asset = try await fetchMatchingRelease(driverVersion: driverVersion)
        try Task.checkCancellation()

        let fm = FileManager.default
        let stageDir = URL(fileURLWithPath: "/tmp", isDirectory: true)
            .appendingPathComponent("nvcontrol-s3-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: stageDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: stageDir) }

        let zipPath = stageDir.appendingPathComponent(asset.zipName)
        onProgress?(.downloading(receivedBytes: 0, totalBytes: -1, bytesPerSec: 0))
        let downloader = StreamingDownloadDelegate(destinationURL: zipPath) { received, total, speed in
            onProgress?(.downloading(receivedBytes: received, totalBytes: total, bytesPerSec: speed))
        }
        try await downloader.download(request: makeAssetDownloadRequest(asset.zipURL, timeout: 30))
        try Task.checkCancellation()

        if let shaURL = asset.sha256SumsURL {
            onProgress?(.verifyingChecksum)
            do {
                let (shaData, resp) = try await URLSession.shared.data(for: makeAssetDownloadRequest(shaURL, timeout: 20))
                if let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode),
                   let sumsText = String(data: shaData, encoding: .utf8),
                   let expected = parseSha256Sums(sumsText, filename: asset.zipName) {
                    let actual = try computeSHA256(fileURL: zipPath)
                    if actual != expected {
                        throw S3KextInstallError.checksumMismatch(expected: expected, actual: actual)
                    }
                }
            } catch let err as S3KextInstallError {
                throw err
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                throw S3KextInstallError.downloadFailed("SHA-256 checksum fetch failed: \(error.localizedDescription)")
            }
        }
        try Task.checkCancellation()

        onProgress?(.extracting)
        let extractDir = stageDir.appendingPathComponent("extracted", isDirectory: true)
        try fm.createDirectory(at: extractDir, withIntermediateDirectories: true)
        let unzipRes = await SystemAccess.runProcess(
            executable: "/usr/bin/ditto",
            arguments: ["-xk", zipPath.path, extractDir.path],
            timeoutSeconds: 30.0
        )
        guard unzipRes.exitCode == 0, let kitDir = findKitRoot(in: extractDir) else {
            throw S3KextInstallError.missingInstallerInArchive
        }
        try Task.checkCancellation()

        onProgress?(.preflightCheck)
        let manifestData = try Data(contentsOf: kitDir.appendingPathComponent("kit.json"))
        let manifest = try parseKitJSON(manifestData)
        try await verifyPayload(manifest: manifest, kitDir: kitDir)

        let inspectRes = await SystemAccess.runProcess(
            executable: "/usr/bin/kmutil",
            arguments: ["inspect", "-V", "release", "--no-header", "--show-kext-uuids", "-A", auxKCPath],
            timeoutSeconds: 15.0
        )
        let auxEntries = inspectRes.exitCode == 0 ? parseAuxKCInventory(inspectRes.stdout) : [:]
        if auxEntries.isEmpty {
            let errText = inspectRes.stderr.trimmingCharacters(in: .whitespacesAndNewlines)
            throw S3KextInstallError.preflightFailed(
                errText.isEmpty ? "Could not inspect \(auxKCPath)" : errText
            )
        }

        var uts = utsname()
        uname(&uts)
        let machine = withUnsafePointer(to: &uts.machine) {
            $0.withMemoryRebound(to: CChar.self, capacity: Int(_SYS_NAMELEN)) { String(cString: $0) }
        }
        let release = withUnsafePointer(to: &uts.release) {
            $0.withMemoryRebound(to: CChar.self, capacity: Int(_SYS_NAMELEN)) { String(cString: $0) }
        }
        let darwinMajor = release.split(separator: ".").first.flatMap { Int($0) } ?? 0
        let verStr = ProcessInfo.processInfo.operatingSystemVersionString

        let preflight = try evaluatePreflight(
            manifest: manifest,
            machine: machine,
            darwinMajor: darwinMajor,
            macosDescription: "\(verStr), \(machine)",
            auxEntries: auxEntries
        )
        try Task.checkCancellation()

        let tokens = Set(currentBootArgs.split(whereSeparator: \.isWhitespace).map(String.init))
        let hasBootArg = tokens.contains("nvrms3fix=1") || tokens.contains("nvrmloqs3=1")

        var nextBootArgs: String? = nil
        var bootArgAdded = false
        if enableBootArgIfMissing && !hasBootArg {
            if let plan = try? ConfigEngine.buildPlan(
                desiredValues: ["nvrm-s3-fix": "1"],
                currentConfText: "",
                currentBootArgs: currentBootArgs
            ) {
                nextBootArgs = plan.newBootArgs
                bootArgAdded = nextBootArgs != nil
            }
        }

        if !preflight.kextsToUpdate.isEmpty || nextBootArgs != nil {
            onProgress?(.installingPrivileged)
            let hasSystemKernel = fm.fileExists(atPath: "/System/Library/Kernels/kernel")
            let script = generateAtomicInstallScript(
                kitDir: kitDir,
                manifest: manifest,
                kextsToUpdate: preflight.kextsToUpdate,
                auxEntries: preflight.auxEntries,
                newBootArgs: nextBootArgs,
                hasSystemKernel: hasSystemKernel
            )
            let scriptURL = stageDir.appendingPathComponent("install.sh")
            try script.write(to: scriptURL, atomically: true, encoding: .utf8)
            try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: scriptURL.path)

            do {
                try await SystemAccess.runPrivilegedShell("/bin/sh \(SystemAccess.shellSingleQuote(scriptURL.path))")
            } catch SystemCommandError.cancelledByUser {
                throw CancellationError()
            } catch {
                throw S3KextInstallError.installFailed(error.localizedDescription)
            }
        }

        return S3KextInstallResult(
            releaseTag: asset.tagName,
            driverVersion: asset.driverVersion,
            bootArgAdded: bootArgAdded,
            alreadyPatched: preflight.alreadyPatched
        )
    }
}
