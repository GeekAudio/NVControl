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
            return "Downloaded S3-eDP-Wake-Fix archive is missing install.py or payload kexts."
        case .preflightFailed(let output):
            return "Pre-install verification blocked installation:\n\(output)"
        case .installFailed(let detail):
            return "S3 kext installation failed: \(detail)"
        }
    }
}

public enum S3KextInstaller {
    public static let releasesAPIURL = URL(string: "https://api.github.com/repos/xnpty/S3-eDP-Wake-Fix/releases?per_page=20")!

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

        let lowerVer = cleanVer.lowercased()
        let tagSuffix = "-v\(lowerVer)"
        let zipSuffix = "-v\(lowerVer).zip"

        for rel in releases {
            if rel.draft == true || rel.prerelease == true { continue }
            let assets = rel.assets ?? []
            let tagLower = rel.tag_name.lowercased()

            let zipAsset = assets.first { asset in
                let name = asset.name.lowercased()
                guard name.hasSuffix(".zip") else { return false }
                return tagLower.hasSuffix(tagSuffix) || tagLower == "v\(lowerVer)" || name.hasSuffix(zipSuffix)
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

    private static func makeGitHubRequest(_ url: URL, timeout: TimeInterval = 30) -> URLRequest {
        var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: timeout)
        req.setValue("NVControl/1.6.4 (macOS)", forHTTPHeaderField: "User-Agent")
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        return req
    }

    public static func fetchMatchingRelease(driverVersion: String) async throws -> S3KextReleaseAsset {
        let req = makeGitHubRequest(releasesAPIURL, timeout: 15)
        let (data, response): (Data, URLResponse)
        do {
            (data, response) = try await URLSession.shared.data(for: req)
        } catch {
            throw S3KextInstallError.downloadFailed(error.localizedDescription)
        }
        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw S3KextInstallError.downloadFailed("GitHub API HTTP \(http.statusCode)")
        }
        return try selectReleaseAsset(releasesData: data, driverVersion: driverVersion)
    }

    private static func findInstallScript(in root: URL) -> URL? {
        let fm = FileManager.default
        let direct = root.appendingPathComponent("install.py")
        if fm.fileExists(atPath: direct.path) {
            return direct
        }
        guard let children = try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles]) else {
            return nil
        }
        for child in children {
            let candidate = child.appendingPathComponent("install.py")
            let kitJSON = child.appendingPathComponent("kit.json")
            let nvrmKext = child.appendingPathComponent("payload/NVRM.kext")
            let nvrmFbKext = child.appendingPathComponent("payload/NVRMFB.kext")
            if fm.fileExists(atPath: candidate.path),
               fm.fileExists(atPath: kitJSON.path),
               fm.fileExists(atPath: nvrmKext.path),
               fm.fileExists(atPath: nvrmFbKext.path) {
                return candidate
            }
        }
        return nil
    }

    public static func downloadVerifyAndInstall(
        driverVersion: String,
        currentBootArgs: String,
        enableBootArgIfMissing: Bool = true
    ) async throws -> S3KextInstallResult {
        let asset = try await fetchMatchingRelease(driverVersion: driverVersion)

        let fm = FileManager.default
        let stageDir = URL(fileURLWithPath: "/tmp", isDirectory: true)
            .appendingPathComponent("nvcontrol-s3-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: stageDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: stageDir) }

        let zipPath = stageDir.appendingPathComponent(asset.zipName)
        do {
            let (zipData, resp) = try await URLSession.shared.data(for: makeGitHubRequest(asset.zipURL, timeout: 90))
            if let http = resp as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                throw S3KextInstallError.downloadFailed("Archive download HTTP \(http.statusCode)")
            }
            guard zipData.count > 1024, zipData.count <= 64 * 1024 * 1024 else {
                throw S3KextInstallError.downloadFailed("Unexpected archive size (\(zipData.count) bytes)")
            }
            try zipData.write(to: zipPath, options: .atomic)
        } catch let err as S3KextInstallError {
            throw err
        } catch {
            throw S3KextInstallError.downloadFailed(error.localizedDescription)
        }

        if let shaURL = asset.sha256SumsURL {
            do {
                let (shaData, resp) = try await URLSession.shared.data(for: makeGitHubRequest(shaURL, timeout: 20))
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
            } catch {
                throw S3KextInstallError.downloadFailed("SHA-256 checksum fetch failed: \(error.localizedDescription)")
            }
        }

        let extractDir = stageDir.appendingPathComponent("extracted", isDirectory: true)
        try fm.createDirectory(at: extractDir, withIntermediateDirectories: true)
        let unzipRes = await SystemAccess.runProcess(
            executable: "/usr/bin/ditto",
            arguments: ["-xk", zipPath.path, extractDir.path],
            timeoutSeconds: 30.0
        )
        guard unzipRes.exitCode == 0, let installPy = findInstallScript(in: extractDir) else {
            throw S3KextInstallError.missingInstallerInArchive
        }

        // Run non-privileged preflight check before requesting administrator privileges.
        let checkRes = await SystemAccess.runProcess(
            executable: "/usr/bin/python3",
            arguments: [installPy.path, "check"],
            timeoutSeconds: 20.0
        )
        let combinedCheck = (checkRes.stdout + "\n" + checkRes.stderr).trimmingCharacters(in: .whitespacesAndNewlines)
        guard checkRes.exitCode == 0 else {
            throw S3KextInstallError.preflightFailed(combinedCheck)
        }

        let alreadyPatched = combinedCheck.contains("ALREADY INSTALLED")
        let tokens = Set(currentBootArgs.split(whereSeparator: \.isWhitespace).map(String.init))
        let hasBootArg = tokens.contains("nvrms3fix=1") || tokens.contains("nvrmloqs3=1")

        var cmds: [String] = []
        if !alreadyPatched {
            cmds.append("/usr/bin/python3 \(SystemAccess.shellSingleQuote(installPy.path)) install")
        }

        var bootArgAdded = false
        if enableBootArgIfMissing && !hasBootArg {
            if let plan = try? ConfigEngine.buildPlan(
                desiredValues: ["nvrm-s3-fix": "1"],
                currentConfText: "",
                currentBootArgs: currentBootArgs
            ), let nextBootArgs = plan.newBootArgs {
                cmds.append("/usr/sbin/nvram boot-args=\(SystemAccess.shellSingleQuote(nextBootArgs))")
                bootArgAdded = true
            }
        }

        if !cmds.isEmpty {
            do {
                try await SystemAccess.runPrivilegedShell(cmds.joined(separator: " && "))
            } catch {
                throw S3KextInstallError.installFailed(error.localizedDescription)
            }
        }

        return S3KextInstallResult(
            releaseTag: asset.tagName,
            driverVersion: asset.driverVersion,
            bootArgAdded: bootArgAdded,
            alreadyPatched: alreadyPatched
        )
    }
}
