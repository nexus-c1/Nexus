import Foundation
import SwiftData

struct DebugStorageInspectionReport {
    struct Bucket: Identifiable {
        let name: String
        let path: String
        let sizeBytes: Int64

        var id: String { name + path }
    }

    struct FileItem: Identifiable {
        let path: String
        let sizeBytes: Int64

        var id: String { path }
        var name: String { URL(fileURLWithPath: path).lastPathComponent }
    }

    let buckets: [Bucket]
    let largestFiles: [FileItem]
    let totalBytes: Int64
}

enum DebugStorageInspector {
    static func makeReport() -> DebugStorageInspectionReport {
        let fileManager = FileManager.default
        let appSupportURL = (try? fileManager.url(
            for: .applicationSupportDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        ))
        let cachesURL = (try? fileManager.url(
            for: .cachesDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        ))
        let documentsURL = (try? fileManager.url(
            for: .documentDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        ))
        let temporaryURL = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
        let bundleDirectoryURL = appSupportURL?.appending(path: Bundle.main.bundleIdentifier ?? "Nexus", directoryHint: .isDirectory)
        let localRuntimeURL = bundleDirectoryURL?.appending(path: "LocalRuntime", directoryHint: .isDirectory)
        let localRuntimeModelsURL = localRuntimeURL?.appending(path: "Models", directoryHint: .isDirectory)
        let localRuntimeDownloadStateURL = localRuntimeURL?.appending(path: "DownloadState", directoryHint: .isDirectory)
        let localRuntimeStagedURL = localRuntimeURL?.appending(path: "StagedDownloads", directoryHint: .isDirectory)

        let bucketSpecs: [(id: String, name: String, url: URL?)] = [
            ("application-support", AppLocalization.string("Application Support", default: "Application Support"), appSupportURL),
            ("swiftdata-store", AppLocalization.string("SwiftData Store", default: "SwiftData Store"), appSupportURL?.appending(path: "default.store")),
            ("swiftdata-sidecars", AppLocalization.string("SwiftData Sidecars", default: "SwiftData Sidecars"), appSupportURL),
            ("bundle-app-support", AppLocalization.string("Bundle App Support", default: "Bundle App Support"), bundleDirectoryURL),
            ("local-runtime", AppLocalization.string("On-Device Models", default: "On-Device Models"), localRuntimeURL),
            ("local-runtime-models", AppLocalization.string("On-Device Models Library", default: "On-Device Models Library"), localRuntimeModelsURL),
            ("local-runtime-download-state", AppLocalization.string("On-Device Models Download State", default: "On-Device Models Download State"), localRuntimeDownloadStateURL),
            ("caches", AppLocalization.string("Caches", default: "Caches"), cachesURL),
            ("temporary", AppLocalization.string("Temporary", default: "Temporary"), temporaryURL),
            ("documents", AppLocalization.string("Documents", default: "Documents"), documentsURL)
        ]

        let buckets: [DebugStorageInspectionReport.Bucket] = bucketSpecs.compactMap { spec in
            let name = spec.name
            let url = spec.url
            guard let url else {
                return nil
            }
            let size: Int64
            switch spec.id {
            case "swiftdata-store":
                size = sizeForDirectChildren(in: url.deletingLastPathComponent()) { candidate in
                    candidate.lastPathComponent == "default.store"
                }
            case "swiftdata-sidecars":
                size = sizeForDirectChildren(in: url) { candidate in
                    let name = candidate.lastPathComponent
                    return name.hasPrefix("default.store") && name != "default.store"
                }
            default:
                size = recursiveSize(of: url)
            }
            return .init(name: name, path: url.path, sizeBytes: size)
        }
        .filter { $0.sizeBytes > 0 }

        let searchRoots = [appSupportURL, cachesURL, documentsURL, localRuntimeURL, URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)]
            .compactMap { $0 }
        let excludedRoots = [localRuntimeModelsURL, localRuntimeDownloadStateURL, localRuntimeStagedURL]
            .compactMap { $0 }
        let largestFiles = largestFiles(in: searchRoots, excludingDescendantsOf: excludedRoots, limit: 12)
        let totalBytes = uniqueTotalSize(in: [appSupportURL, cachesURL, documentsURL, temporaryURL].compactMap { $0 })

        return DebugStorageInspectionReport(buckets: buckets, largestFiles: largestFiles, totalBytes: totalBytes)
    }

    private static func recursiveSize(of url: URL) -> Int64 {
        let fileManager = FileManager.default
        let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .fileSizeKey, .totalFileAllocatedSizeKey, .fileAllocatedSizeKey])
        if values?.isDirectory == false {
            return fileSize(from: values)
        }

        let enumerator = fileManager.enumerator(
            at: url,
            includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey, .totalFileAllocatedSizeKey, .fileAllocatedSizeKey],
            options: [.skipsHiddenFiles]
        )

        var total: Int64 = 0
        while let candidate = enumerator?.nextObject() as? URL {
            let values = try? candidate.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey, .totalFileAllocatedSizeKey, .fileAllocatedSizeKey])
            guard values?.isRegularFile == true else {
                continue
            }
            total += fileSize(from: values)
        }
        return total
    }

    private static func sizeForDirectChildren(in directoryURL: URL, predicate: (URL) -> Bool) -> Int64 {
        let fileManager = FileManager.default
        let children = (try? fileManager.contentsOfDirectory(
            at: directoryURL,
            includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey, .totalFileAllocatedSizeKey, .fileAllocatedSizeKey],
            options: [.skipsHiddenFiles]
        )) ?? []
        var total: Int64 = 0
        for candidate in children {
            guard predicate(candidate) else {
                continue
            }
            let values = try? candidate.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey, .totalFileAllocatedSizeKey, .fileAllocatedSizeKey])
            guard values?.isRegularFile == true else {
                continue
            }
            total += fileSize(from: values)
        }
        return total
    }

    private static func uniqueTotalSize(in roots: [URL]) -> Int64 {
        let files = collectFiles(in: roots)
        return files.values.reduce(into: 0) { $0 += $1.sizeBytes }
    }

    private static func largestFiles(
        in roots: [URL],
        excludingDescendantsOf excludedRoots: [URL] = [],
        limit: Int
    ) -> [DebugStorageInspectionReport.FileItem] {
        let files = collectFiles(in: roots, excludingDescendantsOf: excludedRoots)
        return files.values
            .sorted { left, right in
                if left.sizeBytes == right.sizeBytes {
                    return left.path < right.path
                }
                return left.sizeBytes > right.sizeBytes
            }
            .prefix(limit)
            .map { $0 }
    }

    private static func collectFiles(
        in roots: [URL],
        excludingDescendantsOf excludedRoots: [URL] = []
    ) -> [String: DebugStorageInspectionReport.FileItem] {
        var files: [DebugStorageInspectionReport.FileItem] = []

        for root in roots {
            let enumerator = FileManager.default.enumerator(
                at: root,
                includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey, .totalFileAllocatedSizeKey, .fileAllocatedSizeKey],
                options: [.skipsHiddenFiles]
            )

            while let candidate = enumerator?.nextObject() as? URL {
                if excludedRoots.contains(where: { isDescendant(candidate, of: $0) }) {
                    continue
                }
                let values = try? candidate.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey, .totalFileAllocatedSizeKey, .fileAllocatedSizeKey])
                guard values?.isRegularFile == true else {
                    continue
                }
                files.append(.init(path: candidate.path, sizeBytes: fileSize(from: values)))
            }
        }

        return Dictionary(files.map { ($0.path, $0) }, uniquingKeysWith: { first, _ in first })
    }

    private static func fileSize(from values: URLResourceValues?) -> Int64 {
        if let totalAllocated = values?.totalFileAllocatedSize {
            return Int64(totalAllocated)
        }
        if let allocated = values?.fileAllocatedSize {
            return Int64(allocated)
        }
        if let fileSize = values?.fileSize {
            return Int64(fileSize)
        }
        return 0
    }

    private static func isDescendant(_ candidate: URL, of root: URL) -> Bool {
        let candidatePath = candidate.standardizedFileURL.path
        let rootPath = root.standardizedFileURL.path
        let rootPrefix = rootPath.hasSuffix("/") ? rootPath : rootPath + "/"
        return candidatePath == rootPath || candidatePath.hasPrefix(rootPrefix)
    }
}
