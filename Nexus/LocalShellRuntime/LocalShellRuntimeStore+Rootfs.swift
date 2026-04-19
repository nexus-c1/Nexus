import Foundation
import Combine
import SwiftUI
import SQLite3
#if canImport(Compression)
import Compression
#endif
#if canImport(Darwin)
import Darwin
#endif
import OSLog


extension LocalShellRuntimeStore {
    func embeddedRootfsDirectoryURL(for location: LocalShellRuntimeStorageLocation) throws -> URL {
        try storageDirectoryURL(for: location)
            .appending(path: "embedded-rootfs", directoryHint: .isDirectory)
    }

    func ensureEmbeddedLinuxRootfsReady(for location: LocalShellRuntimeStorageLocation) async throws -> String {
        if let existingTask = rootfsPreparationTasks[location] {
            appendStartupLog("Waiting for existing rootfs preparation task")
            return try await existingTask.value
        }
        let task = Task { @MainActor in
            try await self.prepareEmbeddedLinuxRootfs(for: location)
        }
        rootfsPreparationTasks[location] = task
        defer { rootfsPreparationTasks[location] = nil }
        return try await task.value
    }

    func prepareEmbeddedLinuxRootfs(for location: LocalShellRuntimeStorageLocation) async throws -> String {
        let rootfsURL = try embeddedRootfsDirectoryURL(for: location)
        appendStartupLog("Preparing rootfs at \(rootfsURL.path)")
        let runtimeManager = EmbeddedLocalShellRuntimeManager.shared()
        if runtimeManager.isBooted() {
            if let bootedRootPath = runtimeManager.bootedRootPath(), bootedRootPath == rootfsURL.path {
                appendStartupLog("Embedded runtime already booted for this rootfs")
                return rootfsURL.path
            }
            appendStartupLog("Embedded runtime is already booted for a different rootfs")
            throw LocalShellRuntimeError.embeddedRuntimeUnavailable
        }
        try migrateEmbeddedRootfsLayoutIfNeeded(at: rootfsURL)
        if try embeddedRootfsIsReady(at: rootfsURL) {
            appendStartupLog("Existing rootfs is ready")
            return rootfsURL.path
        }
        let dataURL = rootfsURL.appending(path: "data", directoryHint: .isDirectory)
        if try Self.directoryExists(at: dataURL), try extractedRootfsLooksUsable(at: dataURL) {
            appendStartupLog("Repairing existing extracted rootfs")
            try await Task.detached(priority: .userInitiated) {
                try Self.importExtractedEmbeddedRootfs(at: rootfsURL)
            }.value
            if try embeddedRootfsIsReady(at: rootfsURL) {
                appendStartupLog("Existing rootfs repaired")
                return rootfsURL.path
            }
        }

        try ensureDirectoryExists(for: location)
        let tempRootURL = try embeddedRootfsDirectoryURL(for: location)
            .deletingLastPathComponent()
            .appending(path: "embedded-rootfs-installing", directoryHint: .isDirectory)
        if fileManager.fileExists(atPath: tempRootURL.path) {
            appendStartupLog("Removing stale temp rootfs directory")
            try fileManager.removeItem(at: tempRootURL)
        }
        try fileManager.createDirectory(at: tempRootURL, withIntermediateDirectories: true)
        let tempDataURL = tempRootURL.appending(path: "data", directoryHint: .isDirectory)
        try fileManager.createDirectory(at: tempDataURL, withIntermediateDirectories: true)

        let archiveURL = try await resolveBundledOrDownloadedAlpineRootfsArchiveURL()
        appendStartupLog("Extracting Alpine rootfs archive")
        try await Task.detached(priority: .userInitiated) {
            try Self.extractTarGzArchive(at: archiveURL, to: tempDataURL)
            try Self.importExtractedEmbeddedRootfs(at: tempRootURL)
        }.value
        appendStartupLog("Installing imported rootfs")

        if fileManager.fileExists(atPath: rootfsURL.path) {
            try fileManager.removeItem(at: rootfsURL)
        }
        try fileManager.moveItem(at: tempRootURL, to: rootfsURL)
        guard try embeddedRootfsIsReady(at: rootfsURL) else {
            appendStartupLog("Rootfs validation failed after install")
            throw LocalShellRuntimeError.embeddedRuntimeUnavailable
        }
        appendStartupLog("Rootfs is ready")
        return rootfsURL.path
    }

    func resolveBundledOrDownloadedAlpineRootfsArchiveURL() async throws -> URL {
        if let bundledArchiveURL = bundledAlpineRootfsArchiveURL() {
            appendStartupLog("Using bundled Alpine rootfs archive")
            return bundledArchiveURL
        }
        appendStartupLog("Downloading Alpine rootfs archive")
        return try await downloadLatestAlpineRootfsArchive()
    }

    func bundledAlpineRootfsArchiveURL() -> URL? {
        if let localShellRuntimeURL = Bundle.main.url(
            forResource: "alpine-minirootfs-x86",
            withExtension: "tar.gz",
            subdirectory: "LocalShellRuntime"
        ) {
            return localShellRuntimeURL
        }
        if let directURL = Bundle.main.url(
            forResource: "alpine-minirootfs-x86",
            withExtension: "tar.gz",
            subdirectory: "Resources/LocalShellRuntime"
        ) {
            return directURL
        }
        if let flattenedURL = Bundle.main.url(
            forResource: "alpine-minirootfs-x86",
            withExtension: "tar.gz"
        ) {
            return flattenedURL
        }
        return nil
    }

    func migrateEmbeddedRootfsLayoutIfNeeded(at rootfsURL: URL) throws {
        let legacyShellURL = rootfsURL
            .appending(path: "bin", directoryHint: .isDirectory)
            .appending(path: "sh", directoryHint: .notDirectory)
        let dataURL = rootfsURL.appending(path: "data", directoryHint: .isDirectory)
        if fileManager.fileExists(atPath: legacyShellURL.path) == false || fileManager.fileExists(atPath: dataURL.path) {
            return
        }

        try fileManager.createDirectory(at: dataURL, withIntermediateDirectories: true)
        let contents = try fileManager.contentsOfDirectory(at: rootfsURL, includingPropertiesForKeys: nil)
        for item in contents where item.lastPathComponent != "data" && item.lastPathComponent != "meta.db" {
            try fileManager.moveItem(at: item, to: dataURL.appending(path: item.lastPathComponent, directoryHint: .inferFromPath))
        }
        try Self.importExtractedEmbeddedRootfs(at: rootfsURL)
    }

    nonisolated private static func initializeEmbeddedRootfsMetadata(at rootfsURL: URL) throws {
        let metaURL = rootfsURL.appending(path: "meta.db", directoryHint: .notDirectory)
        var database: OpaquePointer?
        guard sqlite3_open_v2(metaURL.path, &database, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE, nil) == SQLITE_OK else {
            if let database {
                sqlite3_close(database)
            }
            throw LocalShellRuntimeError.embeddedRuntimeUnavailable
        }
        defer { sqlite3_close(database) }

        let journalStatement = "pragma journal_mode=wal;"
        sqlite3_exec(database, journalStatement, nil, nil, nil)

        let schema = """
        create table if not exists meta (id integer unique default 0, db_inode integer);
        insert or ignore into meta (id, db_inode) values (0, 0);
        create table if not exists stats (inode integer primary key, stat blob);
        create table if not exists paths (path blob primary key, inode integer references stats(inode));
        create index if not exists inode_to_path on paths (inode, path);
        pragma user_version=3;
        """
        guard sqlite3_exec(database, schema, nil, nil, nil) == SQLITE_OK else {
            throw LocalShellRuntimeError.embeddedRuntimeUnavailable
        }
    }

    nonisolated private static func resetEmbeddedRootfsMetadata(at rootfsURL: URL) throws {
        let fileManager = FileManager.default
        let metaURL = rootfsURL.appending(path: "meta.db", directoryHint: .notDirectory)
        let walURL = rootfsURL.appending(path: "meta.db-wal", directoryHint: .notDirectory)
        let shmURL = rootfsURL.appending(path: "meta.db-shm", directoryHint: .notDirectory)
        if fileManager.fileExists(atPath: metaURL.path) {
            try fileManager.removeItem(at: metaURL)
        }
        if fileManager.fileExists(atPath: walURL.path) {
            try fileManager.removeItem(at: walURL)
        }
        if fileManager.fileExists(atPath: shmURL.path) {
            try fileManager.removeItem(at: shmURL)
        }
        try Self.initializeEmbeddedRootfsMetadata(at: rootfsURL)
    }

    func embeddedRootfsIsReady(at rootfsURL: URL) throws -> Bool {
        let dataURL = rootfsURL.appending(path: "data", directoryHint: .isDirectory)
        guard try Self.directoryExists(at: dataURL) else {
            return false
        }
        let busyboxURL = dataURL
            .appending(path: "bin", directoryHint: .isDirectory)
            .appending(path: "busybox", directoryHint: .notDirectory)
        guard fileManager.fileExists(atPath: busyboxURL.path) else {
            return false
        }

        let metaURL = rootfsURL.appending(path: "meta.db", directoryHint: .notDirectory)
        guard fileManager.fileExists(atPath: metaURL.path) else {
            return false
        }

        var database: OpaquePointer?
        guard sqlite3_open_v2(metaURL.path, &database, SQLITE_OPEN_READONLY, nil) == SQLITE_OK else {
            if let database {
                sqlite3_close(database)
            }
            return false
        }
        defer { sqlite3_close(database) }

        guard try Self.sqliteQueryInt(
            database,
            sql: "select count(*) from paths where path in ('', '/bin/sh', '/bin/busybox')"
        ) >= 3 else {
            return false
        }
        return try embeddedRootfsShellMetadataLooksValid(database)
    }

    func extractedRootfsLooksUsable(at dataURL: URL) throws -> Bool {
        let busyboxURL = dataURL
            .appending(path: "bin", directoryHint: .isDirectory)
            .appending(path: "busybox", directoryHint: .notDirectory)
        if fileManager.fileExists(atPath: busyboxURL.path) {
            return true
        }
        let contents = try fileManager.contentsOfDirectory(at: dataURL, includingPropertiesForKeys: nil)
        return contents.isEmpty == false
    }

    nonisolated private static func directoryExists(at url: URL) throws -> Bool {
        let fileManager = FileManager.default
        var isDirectory: ObjCBool = false
        guard fileManager.fileExists(atPath: url.path, isDirectory: &isDirectory) else {
            return false
        }
        return isDirectory.boolValue
    }

    nonisolated private static func importExtractedEmbeddedRootfs(at rootfsURL: URL) throws {
#if canImport(Darwin)
        let dataURL = rootfsURL.appending(path: "data", directoryHint: .isDirectory)
        guard try Self.directoryExists(at: dataURL) else {
            throw LocalShellRuntimeError.embeddedRuntimeUnavailable
        }

        let symlinkMap = try Self.normalizeExtractedSymlinks(in: dataURL, relativePath: "")
        try Self.resetEmbeddedRootfsMetadata(at: rootfsURL)

        let metaURL = rootfsURL.appending(path: "meta.db", directoryHint: .notDirectory)
        var database: OpaquePointer?
        guard sqlite3_open_v2(metaURL.path, &database, SQLITE_OPEN_READWRITE, nil) == SQLITE_OK else {
            if let database {
                sqlite3_close(database)
            }
            throw LocalShellRuntimeError.embeddedRuntimeUnavailable
        }
        defer { sqlite3_close(database) }

        guard sqlite3_exec(database, "begin immediate transaction", nil, nil, nil) == SQLITE_OK else {
            throw LocalShellRuntimeError.embeddedRuntimeUnavailable
        }
        defer { sqlite3_exec(database, "rollback", nil, nil, nil) }

        let insertStat = try Self.sqlitePrepare(database, sql: "insert into stats (inode, stat) values (?, ?)")
        defer { sqlite3_finalize(insertStat) }
        let insertPath = try Self.sqlitePrepare(database, sql: "insert or replace into paths (path, inode) values (?, ?)")
        defer { sqlite3_finalize(insertPath) }

        var inodeMap: [String: Int64] = [:]
        var nextSyntheticInode: Int64 = 1
        try Self.importEmbeddedRootfsEntry(
            database: database,
            insertStat: insertStat,
            insertPath: insertPath,
            itemURL: dataURL,
            relativePath: "",
            symlinkMap: symlinkMap,
            inodeMap: &inodeMap,
            nextSyntheticInode: &nextSyntheticInode
        )

        guard sqlite3_exec(database, "commit", nil, nil, nil) == SQLITE_OK else {
            throw LocalShellRuntimeError.embeddedRuntimeUnavailable
        }
#else
        throw LocalShellRuntimeError.unavailableOnCurrentPlatform
#endif
    }

#if canImport(Darwin)
    nonisolated private static func normalizeExtractedSymlinks(in directoryURL: URL, relativePath: String) throws -> [String: EmbeddedImportedSymlink] {
        let fileManager = FileManager.default
        var symlinkMap: [String: EmbeddedImportedSymlink] = [:]
        let children = try fileManager.contentsOfDirectory(
            at: directoryURL,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles]
        )
        for childURL in children {
            let childRelativePath = relativePath + "/" + childURL.lastPathComponent
            let status = try Self.lstatEntry(at: childURL)
            let fileType = status.st_mode & S_IFMT
            if fileType == S_IFLNK {
                let target = try fileManager.destinationOfSymbolicLink(atPath: childURL.path)
                symlinkMap[childRelativePath] = EmbeddedImportedSymlink(
                    target: target,
                    uid: UInt32(status.st_uid),
                    gid: UInt32(status.st_gid)
                )
                try fileManager.removeItem(at: childURL)
                fileManager.createFile(
                    atPath: childURL.path,
                    contents: Data(target.utf8)
                )
                continue
            }
            if fileType == S_IFDIR {
                let nested = try Self.normalizeExtractedSymlinks(in: childURL, relativePath: childRelativePath)
                for (path, symlink) in nested {
                    symlinkMap[path] = symlink
                }
            }
        }
        return symlinkMap
    }

    nonisolated private static func importEmbeddedRootfsEntry(
        database: OpaquePointer?,
        insertStat: OpaquePointer?,
        insertPath: OpaquePointer?,
        itemURL: URL,
        relativePath: String,
        symlinkMap: [String: EmbeddedImportedSymlink],
        inodeMap: inout [String: Int64],
        nextSyntheticInode: inout Int64
    ) throws {
        let fileManager = FileManager.default
        let status = try Self.lstatEntry(at: itemURL)
        let logicalPath = Self.normalizedEmbeddedRootfsPath(relativePath)
        let identity = Self.embeddedFileIdentityKey(device: UInt64(status.st_dev), inode: UInt64(status.st_ino))
        let inode = inodeMap[identity] ?? {
            let value = nextSyntheticInode
            nextSyntheticInode += 1
            inodeMap[identity] = value
            return value
        }()

        let existingStatCount = try Self.sqliteQueryInt(database, sql: "select count(*) from stats where inode = \(inode)")
        if existingStatCount == 0 {
            let symlinkInfo = symlinkMap[relativePath]
            var ishStat = EmbeddedIshStat(
                mode: symlinkInfo == nil ? UInt32(status.st_mode) : UInt32(S_IFLNK | 0o777),
                uid: symlinkInfo?.uid ?? UInt32(status.st_uid),
                gid: symlinkInfo?.gid ?? UInt32(status.st_gid),
                rdev: 0
            )
            if symlinkInfo == nil {
                ishStat.rdev = UInt32(status.st_rdev)
            }
            try Self.sqliteBind(insertStat, index: 1, int64: inode)
            try withUnsafeBytes(of: &ishStat) { bytes in
                guard sqlite3_bind_blob(insertStat, 2, bytes.baseAddress, Int32(bytes.count), embeddedSQLiteTransient) == SQLITE_OK else {
                    throw LocalShellRuntimeError.embeddedRuntimeUnavailable
                }
            }
            guard sqlite3_step(insertStat) == SQLITE_DONE else {
                throw LocalShellRuntimeError.embeddedRuntimeUnavailable
            }
            sqlite3_reset(insertStat)
            sqlite3_clear_bindings(insertStat)
        }

        try Self.sqliteBind(insertPath, index: 1, string: logicalPath)
        try Self.sqliteBind(insertPath, index: 2, int64: inode)
        guard sqlite3_step(insertPath) == SQLITE_DONE else {
            throw LocalShellRuntimeError.embeddedRuntimeUnavailable
        }
        sqlite3_reset(insertPath)
        sqlite3_clear_bindings(insertPath)

        guard (status.st_mode & S_IFMT) == S_IFDIR else {
            return
        }

        let children = try fileManager.contentsOfDirectory(
            at: itemURL,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles]
        ).sorted { $0.lastPathComponent < $1.lastPathComponent }
        for childURL in children {
            let childRelativePath = relativePath + "/" + childURL.lastPathComponent
            try Self.importEmbeddedRootfsEntry(
                database: database,
                insertStat: insertStat,
                insertPath: insertPath,
                itemURL: childURL,
                relativePath: childRelativePath,
                symlinkMap: symlinkMap,
                inodeMap: &inodeMap,
                nextSyntheticInode: &nextSyntheticInode
            )
        }
    }

    nonisolated private static func normalizedEmbeddedRootfsPath(_ relativePath: String) -> String {
        guard relativePath.isEmpty == false else {
            return ""
        }
        let standardized = URL(fileURLWithPath: relativePath).standardizedFileURL.path
        return standardized == "/" ? "" : standardized
    }

    nonisolated private static func lstatEntry(at url: URL) throws -> stat {
        var status = stat()
        let result = url.path.withCString { path in
            lstat(path, &status)
        }
        guard result == 0 else {
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
        }
        return status
    }

    nonisolated private static func sqlitePrepare(_ database: OpaquePointer?, sql: String) throws -> OpaquePointer? {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK else {
            throw LocalShellRuntimeError.embeddedRuntimeUnavailable
        }
        return statement
    }

    nonisolated private static func sqliteQueryInt(_ database: OpaquePointer?, sql: String) throws -> Int {
        let statement = try Self.sqlitePrepare(database, sql: sql)
        defer { sqlite3_finalize(statement) }
        guard sqlite3_step(statement) == SQLITE_ROW else {
            throw LocalShellRuntimeError.embeddedRuntimeUnavailable
        }
        return Int(sqlite3_column_int(statement, 0))
    }

    nonisolated private static func sqliteBind(_ statement: OpaquePointer?, index: Int32, int64 value: Int64) throws {
        guard sqlite3_bind_int64(statement, index, sqlite3_int64(value)) == SQLITE_OK else {
            throw LocalShellRuntimeError.embeddedRuntimeUnavailable
        }
    }

    nonisolated private static func sqliteBind(_ statement: OpaquePointer?, index: Int32, string value: String) throws {
        guard sqlite3_bind_text(statement, index, value, -1, embeddedSQLiteTransient) == SQLITE_OK else {
            throw LocalShellRuntimeError.embeddedRuntimeUnavailable
        }
    }

    private func embeddedRootfsShellMetadataLooksValid(_ database: OpaquePointer?) throws -> Bool {
        let statement = try Self.sqlitePrepare(
            database,
            sql: "select path, stat from stats join paths using(inode) where path in ('/bin/sh', '/bin/busybox') order by path"
        )
        defer { sqlite3_finalize(statement) }

        var sawShell = false
        var sawBusybox = false
        while sqlite3_step(statement) == SQLITE_ROW {
            guard
                let pathPointer = sqlite3_column_text(statement, 0),
                let statPointer = sqlite3_column_blob(statement, 1)
            else {
                continue
            }
            let path = String(cString: pathPointer)
            let ishStat = statPointer.assumingMemoryBound(to: EmbeddedIshStat.self).pointee
            let fileTypeMask = UInt32(S_IFMT)
            if path == "/bin/sh" {
                sawShell = (ishStat.mode & fileTypeMask) == UInt32(S_IFLNK)
            } else if path == "/bin/busybox" {
                sawBusybox = (ishStat.mode & 0o111) != 0
            }
        }
        return sawShell && sawBusybox
    }
#endif

    func downloadLatestAlpineRootfsArchive() async throws -> URL {
        let indexURL = URL(string: "https://dl-cdn.alpinelinux.org/alpine/latest-stable/releases/x86/")!
        let (indexData, _) = try await URLSession.shared.data(from: indexURL)
        guard let html = String(data: indexData, encoding: .utf8) else {
            throw LocalShellRuntimeError.embeddedRuntimeUnavailable
        }

        let regex = try NSRegularExpression(pattern: #"alpine-minirootfs-[0-9.]+-x86\.tar\.gz"#)
        let matches = regex.matches(in: html, range: NSRange(location: 0, length: html.utf16.count))
        let filenames = matches.compactMap { match -> String? in
            guard let range = Range(match.range, in: html) else { return nil }
            return String(html[range])
        }
        guard let filename = filenames.sorted(by: compareAlpineVersionFilenames).last else {
            throw LocalShellRuntimeError.embeddedRuntimeUnavailable
        }

        let downloadURL = indexURL.appending(path: filename, directoryHint: .notDirectory)
        let (archiveData, _) = try await URLSession.shared.data(from: downloadURL)
        let destinationURL = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
            .appending(path: filename, directoryHint: .notDirectory)
        try archiveData.write(to: destinationURL, options: [.atomic])
        return destinationURL
    }


    func compareAlpineVersionFilenames(_ lhs: String, _ rhs: String) -> Bool {
        versionComponents(in: lhs).lexicographicallyPrecedes(versionComponents(in: rhs))
    }

    func versionComponents(in filename: String) -> [Int] {
        let versionPart = filename
            .replacingOccurrences(of: "alpine-minirootfs-", with: "")
            .replacingOccurrences(of: "-x86.tar.gz", with: "")
        return versionPart.split(separator: ".").compactMap { Int($0) }
    }

    nonisolated private static func extractTarGzArchive(at archiveURL: URL, to destinationURL: URL) throws {
        #if os(macOS)
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/tar")
        process.arguments = ["-xzf", archiveURL.path, "-C", destinationURL.path]
        let stderrPipe = Pipe()
        process.standardError = stderrPipe
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            let stderr = String(decoding: stderrPipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
            throw NSError(
                domain: "LocalShellRuntime",
                code: Int(process.terminationStatus),
                userInfo: [NSLocalizedDescriptionKey: stderr.isEmpty ? "Failed to extract Alpine rootfs." : stderr]
            )
        }
        #else
        let archiveData = try Data(contentsOf: archiveURL)
        let tarData = try gzipInflatedData(from: archiveData)
        try extractTarArchiveData(tarData, to: destinationURL)
        #endif
    }

    #if canImport(Compression)
    nonisolated private static func gzipInflatedData(from data: Data) throws -> Data {
        let deflateRange = try gzipDeflatePayloadRange(in: data)
        let deflateData = data.subdata(in: deflateRange)

        return try deflateData.withUnsafeBytes { rawBuffer -> Data in
            guard let srcBase = rawBuffer.bindMemory(to: UInt8.self).baseAddress else {
                return Data()
            }

            let destinationBufferSize = 64 * 1024
            let sourceSize = deflateRange.count
            let initialSourceStorage = UnsafeMutablePointer<UInt8>.allocate(capacity: 1)
            let initialDestinationPointer = UnsafeMutablePointer<UInt8>.allocate(capacity: 1)
            defer {
                initialSourceStorage.deallocate()
                initialDestinationPointer.deallocate()
            }
            let initialSourcePointer = UnsafePointer(initialSourceStorage)

            var stream = compression_stream(
                dst_ptr: initialDestinationPointer,
                dst_size: 0,
                src_ptr: initialSourcePointer,
                src_size: 0,
                state: nil
            )
            var status = compression_stream_init(&stream, COMPRESSION_STREAM_DECODE, COMPRESSION_ZLIB)
            guard status != COMPRESSION_STATUS_ERROR else {
                throw LocalShellRuntimeError.embeddedRuntimeUnavailable
            }
            defer { compression_stream_destroy(&stream) }

            let destinationBuffer = UnsafeMutablePointer<UInt8>.allocate(capacity: destinationBufferSize)
            defer { destinationBuffer.deallocate() }

            stream.src_ptr = srcBase
            stream.src_size = sourceSize

            var output = Data()
            repeat {
                stream.dst_ptr = destinationBuffer
                stream.dst_size = destinationBufferSize
                status = compression_stream_process(&stream, Int32(COMPRESSION_STREAM_FINALIZE.rawValue))
                let producedCount = destinationBufferSize - stream.dst_size
                if producedCount > 0 {
                    output.append(destinationBuffer, count: producedCount)
                }
                if status == COMPRESSION_STATUS_ERROR {
                    throw LocalShellRuntimeError.embeddedRuntimeUnavailable
                }
            } while status == COMPRESSION_STATUS_OK

            guard status == COMPRESSION_STATUS_END else {
                throw LocalShellRuntimeError.embeddedRuntimeUnavailable
            }
            return output
        }
    }
    #else
    nonisolated private static func gzipInflatedData(from data: Data) throws -> Data {
        _ = data
        throw LocalShellRuntimeError.embeddedRuntimeUnavailable
    }
    #endif

    nonisolated private static func gzipDeflatePayloadRange(in data: Data) throws -> Range<Int> {
        let bytes = [UInt8](data)
        guard bytes.count >= 18, bytes[0] == 0x1f, bytes[1] == 0x8b, bytes[2] == 0x08 else {
            throw LocalShellRuntimeError.embeddedRuntimeUnavailable
        }

        let flags = bytes[3]
        var index = 10

        func require(_ count: Int) throws {
            guard index + count <= bytes.count else {
                throw LocalShellRuntimeError.embeddedRuntimeUnavailable
            }
        }

        if flags & 0x04 != 0 {
            try require(2)
            let extraLength = Int(bytes[index]) | (Int(bytes[index + 1]) << 8)
            index += 2
            try require(extraLength)
            index += extraLength
        }

        if flags & 0x08 != 0 {
            while index < bytes.count, bytes[index] != 0 {
                index += 1
            }
            index += 1
        }

        if flags & 0x10 != 0 {
            while index < bytes.count, bytes[index] != 0 {
                index += 1
            }
            index += 1
        }

        if flags & 0x02 != 0 {
            try require(2)
            index += 2
        }

        guard index <= bytes.count - 8 else {
            throw LocalShellRuntimeError.embeddedRuntimeUnavailable
        }

        return index..<(bytes.count - 8)
    }

    nonisolated private static func extractTarArchiveData(_ tarData: Data, to destinationURL: URL) throws {
        let fileManager = FileManager.default
        var offset = 0
        var longPath: String?
        var longLink: String?
        var paxHeaders: [String: String] = [:]

        while offset + 512 <= tarData.count {
            let headerData = tarData.subdata(in: offset..<(offset + 512))
            offset += 512

            if headerData.allSatisfy({ $0 == 0 }) {
                break
            }

            let header = try TarHeader(data: headerData)
            let payloadSize = Int(header.size)
            guard offset + payloadSize <= tarData.count else {
                throw LocalShellRuntimeError.embeddedRuntimeUnavailable
            }

            let payloadRange = offset..<(offset + payloadSize)
            let payloadData = tarData.subdata(in: payloadRange)
            offset += ((payloadSize + 511) / 512) * 512

            switch header.typeFlag {
            case "L":
                longPath = trimNullTerminator(from: payloadData)
                continue
            case "K":
                longLink = trimNullTerminator(from: payloadData)
                continue
            case "x", "g":
                paxHeaders.merge(parsePAXHeaders(from: payloadData), uniquingKeysWith: { _, new in new })
                continue
            default:
                break
            }

            let rawPath = paxHeaders["path"] ?? longPath ?? header.path
            let rawLink = paxHeaders["linkpath"] ?? longLink ?? header.linkName
            longPath = nil
            longLink = nil
            paxHeaders = [:]

            guard let relativePath = sanitizeTarPath(rawPath), relativePath.isEmpty == false else {
                continue
            }

            let itemURL = destinationURL.appendingPathComponent(relativePath, isDirectory: header.typeFlag == "5")
            let parentURL = itemURL.deletingLastPathComponent()
            try fileManager.createDirectory(at: parentURL, withIntermediateDirectories: true)

            switch header.typeFlag {
            case "0", "\0", "7":
                fileManager.createFile(atPath: itemURL.path, contents: payloadData)
                try applyPOSIXPermissions(header.mode, to: itemURL)
            case "5":
                try fileManager.createDirectory(at: itemURL, withIntermediateDirectories: true)
                try applyPOSIXPermissions(header.mode, to: itemURL)
            case "2":
                guard let linkTarget = sanitizeTarLinkTarget(rawLink) else { break }
                try? fileManager.removeItem(at: itemURL)
                try fileManager.createSymbolicLink(at: itemURL, withDestinationURL: URL(fileURLWithPath: linkTarget))
            case "1":
                guard let linkPath = sanitizeTarPath(rawLink) else { break }
                let targetURL = destinationURL.appendingPathComponent(linkPath, isDirectory: false)
                try? fileManager.removeItem(at: itemURL)
                try fileManager.linkItem(at: targetURL, to: itemURL)
            default:
                continue
            }
        }
    }

    nonisolated private static func applyPOSIXPermissions(_ mode: UInt16, to url: URL) throws {
        try FileManager.default.setAttributes([.posixPermissions: NSNumber(value: Int(mode & 0o7777))], ofItemAtPath: url.path)
    }

    nonisolated private static func trimNullTerminator(from data: Data) -> String {
        var bytes = [UInt8](data)
        while let last = bytes.last, last == 0 || last == 10 {
            bytes.removeLast()
        }
        return String(decoding: bytes, as: UTF8.self)
    }

    nonisolated private static func parsePAXHeaders(from data: Data) -> [String: String] {
        let text = String(decoding: data, as: UTF8.self)
        var headers: [String: String] = [:]
        for line in text.split(separator: "\n", omittingEmptySubsequences: true) {
            guard let spaceIndex = line.firstIndex(of: " ") else { continue }
            let record = line[line.index(after: spaceIndex)...]
            guard let equalsIndex = record.firstIndex(of: "=") else { continue }
            let key = String(record[..<equalsIndex])
            let value = String(record[record.index(after: equalsIndex)...])
            headers[key] = value
        }
        return headers
    }

    nonisolated private static func sanitizeTarPath(_ rawPath: String) -> String? {
        let normalized = rawPath.replacingOccurrences(of: "\\", with: "/")
        guard normalized.isEmpty == false, normalized.hasPrefix("/") == false else {
            return nil
        }
        let components = normalized.split(separator: "/", omittingEmptySubsequences: true)
        guard components.contains("..") == false else {
            return nil
        }
        return components.joined(separator: "/")
    }

    nonisolated private static func sanitizeTarLinkTarget(_ rawPath: String) -> String? {
        let normalized = rawPath.replacingOccurrences(of: "\\", with: "/")
        guard normalized.isEmpty == false else {
            return nil
        }
        let components = normalized.split(separator: "/", omittingEmptySubsequences: false)
        guard components.contains("..") == false else {
            return nil
        }
        return normalized
    }

    nonisolated private static func embeddedFileIdentityKey(device: UInt64, inode: UInt64) -> String {
        "\(device):\(inode)"
    }

}
