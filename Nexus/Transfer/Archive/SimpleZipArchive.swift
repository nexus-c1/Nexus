import Foundation
#if canImport(Compression)
import Compression
#endif

enum SimpleZipArchive {
    nonisolated static let defaultMaximumUncompressedArchiveBytes = 256 * 1024 * 1024

    struct Entry: Sendable {
        let path: String
        let data: Data
    }

    nonisolated static func makeArchive(entries: [Entry]) throws -> Data {
        guard entries.count <= Int(UInt16.max) else {
            throw ChatTransferError.invalidArchive
        }

        var localRecords = Data()
        var centralDirectory = Data()
        var offset: UInt32 = 0

        for entry in entries {
            let pathData = Data(entry.path.utf8)
            guard !entry.path.isEmpty, pathData.count <= Int(UInt16.max) else {
                throw ChatTransferError.invalidArchiveEntry(entry.path)
            }
            guard entry.data.count <= Int(UInt32.max),
                  localRecords.count <= Int(UInt32.max),
                  centralDirectory.count <= Int(UInt32.max) else {
                throw ChatTransferError.archiveTooLarge(Int64(entry.data.count))
            }
            let checksum = CRC32.checksum(for: entry.data)
            let dosTimeDate = dosTimestamp(for: Date())
            let localHeaderOffset = offset

            localRecords.appendLE(UInt32(0x04034b50))
            localRecords.appendLE(UInt16(20))
            localRecords.appendLE(UInt16(0))
            localRecords.appendLE(UInt16(0))
            localRecords.appendLE(dosTimeDate.time)
            localRecords.appendLE(dosTimeDate.date)
            localRecords.appendLE(checksum)
            localRecords.appendLE(UInt32(entry.data.count))
            localRecords.appendLE(UInt32(entry.data.count))
            localRecords.appendLE(UInt16(pathData.count))
            localRecords.appendLE(UInt16(0))
            localRecords.append(pathData)
            localRecords.append(entry.data)

            centralDirectory.appendLE(UInt32(0x02014b50))
            centralDirectory.appendLE(UInt16(20))
            centralDirectory.appendLE(UInt16(20))
            centralDirectory.appendLE(UInt16(0))
            centralDirectory.appendLE(UInt16(0))
            centralDirectory.appendLE(dosTimeDate.time)
            centralDirectory.appendLE(dosTimeDate.date)
            centralDirectory.appendLE(checksum)
            centralDirectory.appendLE(UInt32(entry.data.count))
            centralDirectory.appendLE(UInt32(entry.data.count))
            centralDirectory.appendLE(UInt16(pathData.count))
            centralDirectory.appendLE(UInt16(0))
            centralDirectory.appendLE(UInt16(0))
            centralDirectory.appendLE(UInt16(0))
            centralDirectory.appendLE(UInt16(0))
            centralDirectory.appendLE(UInt32(0))
            centralDirectory.appendLE(localHeaderOffset)
            centralDirectory.append(pathData)

            offset = UInt32(localRecords.count)
        }

        guard localRecords.count <= Int(UInt32.max),
              centralDirectory.count <= Int(UInt32.max) else {
            throw ChatTransferError.archiveTooLarge(Int64(localRecords.count + centralDirectory.count))
        }

        var endRecord = Data()
        endRecord.appendLE(UInt32(0x06054b50))
        endRecord.appendLE(UInt16(0))
        endRecord.appendLE(UInt16(0))
        endRecord.appendLE(UInt16(entries.count))
        endRecord.appendLE(UInt16(entries.count))
        endRecord.appendLE(UInt32(centralDirectory.count))
        endRecord.appendLE(UInt32(localRecords.count))
        endRecord.appendLE(UInt16(0))

        return localRecords + centralDirectory + endRecord
    }

    nonisolated static func readArchive(
        data: Data,
        maximumUncompressedBytes: Int = defaultMaximumUncompressedArchiveBytes
    ) throws -> [Entry] {
        var cursor = 0
        var entries: [Entry] = []
        var totalUncompressedBytes = 0

        while cursor + 4 <= data.count {
            let signature = data.readUInt32LE(at: cursor)
            if signature == 0x04034b50 {
                guard cursor + 30 <= data.count else {
                    throw ChatTransferError.invalidArchive
                }
                let method = data.readUInt16LE(at: cursor + 8)
                let compressedSize = Int(data.readUInt32LE(at: cursor + 18))
                let uncompressedSize = Int(data.readUInt32LE(at: cursor + 22))
                let fileNameLength = Int(data.readUInt16LE(at: cursor + 26))
                let extraLength = Int(data.readUInt16LE(at: cursor + 28))
                let nameStart = cursor + 30
                let dataStart = nameStart + fileNameLength + extraLength
                let endOffset = dataStart + compressedSize
                guard
                    fileNameLength >= 0,
                    extraLength >= 0,
                    compressedSize >= 0,
                    nameStart <= data.count,
                    dataStart <= data.count,
                    endOffset <= data.count
                else {
                    throw ChatTransferError.invalidArchive
                }
                let fileNameData = data.subdata(in: nameStart..<(nameStart + fileNameLength))
                let payloadData = try decodedPayload(
                    data.subdata(in: dataStart..<endOffset),
                    compressionMethod: method,
                    expectedUncompressedSize: uncompressedSize
                )
                guard let path = String(data: fileNameData, encoding: .utf8) else {
                    throw ChatTransferError.invalidArchive
                }
                guard !path.isEmpty else {
                    throw ChatTransferError.invalidArchiveEntry(path)
                }
                totalUncompressedBytes += payloadData.count
                if totalUncompressedBytes > maximumUncompressedBytes {
                    throw ChatTransferError.archiveTooLarge(Int64(totalUncompressedBytes))
                }
                entries.append(Entry(path: path, data: payloadData))
                cursor = endOffset
            } else if signature == 0x02014b50 || signature == 0x06054b50 {
                break
            } else {
                throw ChatTransferError.invalidArchive
            }
        }

        guard !entries.isEmpty else {
            throw ChatTransferError.invalidArchive
        }

        return entries
    }

    nonisolated private static func decodedPayload(
        _ data: Data,
        compressionMethod: UInt16,
        expectedUncompressedSize: Int
    ) throws -> Data {
        switch compressionMethod {
        case 0:
            return data
        case 8:
            return try inflateDeflatePayload(data, expectedUncompressedSize: expectedUncompressedSize)
        default:
            throw ChatTransferError.unsupportedCompressionMethod(compressionMethod)
        }
    }

    #if canImport(Compression)
    nonisolated private static func inflateDeflatePayload(_ data: Data, expectedUncompressedSize: Int) throws -> Data {
        try data.withUnsafeBytes { rawBuffer -> Data in
            guard let srcBase = rawBuffer.bindMemory(to: UInt8.self).baseAddress else {
                return Data()
            }

            let destinationBufferSize = max(expectedUncompressedSize, 64 * 1024)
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
                throw ChatTransferError.invalidArchive
            }
            defer { compression_stream_destroy(&stream) }

            let destinationBuffer = UnsafeMutablePointer<UInt8>.allocate(capacity: destinationBufferSize)
            defer { destinationBuffer.deallocate() }

            stream.src_ptr = srcBase
            stream.src_size = data.count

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
                    throw ChatTransferError.invalidArchive
                }
            } while status == COMPRESSION_STATUS_OK

            guard status == COMPRESSION_STATUS_END else {
                throw ChatTransferError.invalidArchive
            }
            return output
        }
    }
    #else
    nonisolated private static func inflateDeflatePayload(_ data: Data, expectedUncompressedSize: Int) throws -> Data {
        _ = data
        _ = expectedUncompressedSize
        throw ChatTransferError.unsupportedCompressionMethod(8)
    }
    #endif

    nonisolated private static func dosTimestamp(for date: Date) -> (time: UInt16, date: UInt16) {
        let components = Calendar(identifier: .gregorian).dateComponents(
            [.year, .month, .day, .hour, .minute, .second],
            from: date
        )
        let year = max((components.year ?? 1980) - 1980, 0)
        let month = components.month ?? 1
        let day = components.day ?? 1
        let hour = components.hour ?? 0
        let minute = components.minute ?? 0
        let second = (components.second ?? 0) / 2

        let time = UInt16((hour << 11) | (minute << 5) | second)
        let dateValue = UInt16((year << 9) | (month << 5) | day)
        return (time, dateValue)
    }
}

private enum CRC32 {
    nonisolated private static let table: [UInt32] = (0..<256).map { index in
        var value = UInt32(index)
        for _ in 0..<8 {
            if value & 1 == 1 {
                value = 0xedb88320 ^ (value >> 1)
            } else {
                value >>= 1
            }
        }
        return value
    }

    nonisolated static func checksum(for data: Data) -> UInt32 {
        var crc: UInt32 = 0xffffffff
        for byte in data {
            let tableIndex = Int((crc ^ UInt32(byte)) & 0xff)
            crc = table[tableIndex] ^ (crc >> 8)
        }
        return crc ^ 0xffffffff
    }
}

private extension Data {
    nonisolated mutating func appendLE<T: FixedWidthInteger>(_ value: T) {
        var littleEndian = value.littleEndian
        Swift.withUnsafeBytes(of: &littleEndian) { append(contentsOf: $0) }
    }

    nonisolated func readUInt16LE(at offset: Int) -> UInt16 {
        let lower = UInt16(self[offset])
        let upper = UInt16(self[offset + 1]) << 8
        return lower | upper
    }

    nonisolated func readUInt32LE(at offset: Int) -> UInt32 {
        let byte0 = UInt32(self[offset])
        let byte1 = UInt32(self[offset + 1]) << 8
        let byte2 = UInt32(self[offset + 2]) << 16
        let byte3 = UInt32(self[offset + 3]) << 24
        return byte0 | byte1 | byte2 | byte3
    }
}
