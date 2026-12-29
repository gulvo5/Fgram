import Foundation
import zlib

/// Minimal pure-Swift + libz IPA ZIP reader/writer & Info.plist patcher for offline iPhone use.
/// Zero third-party dependencies: works offline on any local `.ipa` imported from iOS Files.
enum LocalIpaPatcher {
    struct PatchOptions {
        let profile: String // "full" | "lite"
        let displayName: String?
        let bundleId: String?
        let defaultsJSON: Data?
        let plugins: [(filename: String, data: Data)]
    }

    struct ResultSummary {
        let outputURL: URL
        let sizeBytes: Int64
        let removedExtensions: [String]
    }

    private struct ZipCentralEntry {
        let filename: String
        let filenameData: Data
        let compressionMethod: UInt16
        let crc32: UInt32
        let compressedSize: UInt32
        let uncompressedSize: UInt32
        let externalAttr: UInt32
        let modTime: UInt16
        let modDate: UInt16
        let localHeaderOffset: UInt32
    }

    enum PatchError: LocalizedError {
        case invalidZip
        case missingAppDirectory
        case corruptedEntry(String)

        var errorDescription: String? {
            switch self {
            case .invalidZip: return "Файл не является корректным ZIP/IPA архивом"
            case .missingAppDirectory: return "В IPA не найдена папка Payload/*.app"
            case let .corruptedEntry(name): return "Не удалось распаковать \(name)"
            }
        }
    }

    static func patch(sourceURL: URL, outputURL: URL, options: PatchOptions, progress: @escaping (Double, String) -> Void) throws -> ResultSummary {
        let raw = try Data(contentsOf: sourceURL, options: .mappedIfSafe)
        let entries = try parseCentralDirectory(data: raw)
        guard !entries.isEmpty else { throw PatchError.invalidZip }

        var appDir: String?
        var allExtNames = Set<String>()
        for e in entries {
            let parts = e.filename.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
            if parts.count >= 2 && parts[0] == "Payload" && parts[1].hasSuffix(".app") {
                if appDir == nil { appDir = parts[1] }
                if parts.count >= 4 && parts[2] == "PlugIns" && parts[3].hasSuffix(".appex") {
                    allExtNames.insert(parts[3])
                }
            }
        }
        guard let appDir else { throw PatchError.missingAppDirectory }

        let mainInfoEntry = "Payload/\(appDir)/Info.plist"
        var oldBundleId: String?
        if let mainInfo = entries.first(where: { $0.filename == mainInfoEntry }),
           let infoBytes = try? extractUncompressed(data: raw, entry: mainInfo),
           let plist = try? PropertyListSerialization.propertyList(from: infoBytes, format: nil) as? [String: Any] {
            oldBundleId = plist["CFBundleIdentifier"] as? String
        }

        let isLite = (options.profile == "lite")
        var removedExtensions = Set<String>()
        var keptEntries: [(ZipCentralEntry, Data?)] = []

        let defaultsPath = "Payload/\(appDir)/fgram_defaults.json"
        let pluginPaths = Dictionary(uniqueKeysWithValues: options.plugins.map { ("Payload/\(appDir)/fgram_plugins/\($0.filename)", $0.data) })

        let totalCount = Double(entries.count)
        for (idx, entry) in entries.enumerated() {
            if idx % 150 == 0 {
                progress(0.15 + 0.55 * (Double(idx) / max(1.0, totalCount)), "Обработка файлов IPA...")
            }
            let parts = entry.filename.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
            if isLite && parts.count >= 3 && parts[0] == "Payload" && parts[1] == appDir {
                if parts[2] == "PlugIns" {
                    if parts.count >= 4 && parts[3].hasSuffix(".appex") {
                        removedExtensions.insert(parts[3])
                    }
                    continue
                }
                if parts[2] == "Watch" {
                    removedExtensions.insert("Watch")
                    continue
                }
            }
            if options.defaultsJSON != nil && entry.filename == defaultsPath {
                continue
            }
            if pluginPaths[entry.filename] != nil {
                continue
            }

            let isMainPlist = (entry.filename == mainInfoEntry)
            let isExtPlist = (parts.count == 5 && parts[0] == "Payload" && parts[1] == appDir && parts[2] == "PlugIns" && parts[3].hasSuffix(".appex") && parts[4] == "Info.plist")

            if (isMainPlist || isExtPlist) && (options.displayName != nil || options.bundleId != nil) {
                let decoded = try extractUncompressed(data: raw, entry: entry)
                let patched = rewritePlist(decoded, displayName: options.displayName, oldBundleId: oldBundleId, newBundleId: options.bundleId, isMain: isMainPlist)
                keptEntries.append((entry, patched))
            } else {
                keptEntries.append((entry, nil))
            }
        }

        progress(0.75, "Запись IPA...")
        if FileManager.default.fileExists(atPath: outputURL.path) {
            try FileManager.default.removeItem(at: outputURL)
        }
        FileManager.default.createFile(atPath: outputURL.path, contents: nil)
        let handle = try FileHandle(forWritingTo: outputURL)
        defer { try? handle.close() }

        var writtenCD: [(nameData: Data, method: UInt16, crc: UInt32, cSize: UInt32, uSize: UInt32, extAttr: UInt32, modTime: UInt16, modDate: UInt16, offset: UInt32)] = []

        for (entry, overridePlain) in keptEntries {
            let currentOffset = UInt32(handle.offsetInFile)
            if let plain = overridePlain {
                let compressed = deflateRaw(plain)
                let useDeflate = compressed.count < plain.count
                let payload = useDeflate ? compressed : plain
                let method: UInt16 = useDeflate ? 8 : 0
                let crc = computeCRC32(plain)
                let lfh = buildLocalFileHeader(nameData: entry.filenameData, method: method, crc: crc, cSize: UInt32(payload.count), uSize: UInt32(plain.count), modTime: entry.modTime, modDate: entry.modDate)
                handle.write(lfh)
                handle.write(payload)
                writtenCD.append((entry.filenameData, method, crc, UInt32(payload.count), UInt32(plain.count), entry.externalAttr, entry.modTime, entry.modDate, currentOffset))
            } else {
                let rawCompressed = extractCompressedPayload(data: raw, entry: entry)
                let lfh = buildLocalFileHeader(nameData: entry.filenameData, method: entry.compressionMethod, crc: entry.crc32, cSize: UInt32(rawCompressed.count), uSize: entry.uncompressedSize, modTime: entry.modTime, modDate: entry.modDate)
                handle.write(lfh)
                handle.write(rawCompressed)
                writtenCD.append((entry.filenameData, entry.compressionMethod, entry.crc32, UInt32(rawCompressed.count), entry.uncompressedSize, entry.externalAttr, entry.modTime, entry.modDate, currentOffset))
            }
        }

        // Append extra custom defaults & bundled JS plugins
        var extraFiles: [(String, Data)] = []
        if let defaultsData = options.defaultsJSON {
            extraFiles.append((defaultsPath, defaultsData))
        }
        for (pName, pData) in options.plugins {
            extraFiles.append(("Payload/\(appDir)/fgram_plugins/\(pName)", pData))
        }
        for (path, data) in extraFiles {
            let offset = UInt32(handle.offsetInFile)
            let nameData = Data(path.utf8)
            let compressed = deflateRaw(data)
            let useDeflate = compressed.count < data.count
            let payload = useDeflate ? compressed : data
            let method: UInt16 = useDeflate ? 8 : 0
            let crc = computeCRC32(data)
            let lfh = buildLocalFileHeader(nameData: nameData, method: method, crc: crc, cSize: UInt32(payload.count), uSize: UInt32(data.count), modTime: 0, modDate: 0x5421)
            handle.write(lfh)
            handle.write(payload)
            writtenCD.append((nameData, method, crc, UInt32(payload.count), UInt32(data.count), 0o100644 << 16, 0, 0x5421, offset))
        }

        progress(0.92, "Финализация архива...")
        let cdOffset = UInt32(handle.offsetInFile)
        var cdSize: UInt32 = 0
        for item in writtenCD {
            let cdr = buildCentralDirRecord(item)
            handle.write(cdr)
            cdSize += UInt32(cdr.count)
        }
        let eocd = buildEndOfCentralDir(entryCount: UInt16(writtenCD.count), cdSize: cdSize, cdOffset: cdOffset)
        handle.write(eocd)

        let attrs = try FileManager.default.attributesOfItem(atPath: outputURL.path)
        let size = (attrs[.size] as? NSNumber)?.int64Value ?? 0
        progress(1.0, "Готово")
        return ResultSummary(outputURL: outputURL, sizeBytes: size, removedExtensions: removedExtensions.sorted())
    }

    // MARK: - Plist

    private static func rewritePlist(_ raw: Data, displayName: String?, oldBundleId: String?, newBundleId: String?, isMain: Bool) -> Data {
        guard var plist = (try? PropertyListSerialization.propertyList(from: raw, options: .mutableContainersAndLeaves, format: nil)) as? [String: Any] else {
            return raw
        }
        var changed = false
        if isMain, let name = displayName, !name.isEmpty {
            plist["CFBundleDisplayName"] = name
            plist["CFBundleName"] = name
            changed = true
        }
        if let newId = newBundleId, !newId.isEmpty, let oldId = oldBundleId, newId != oldId {
            if isMain {
                plist["CFBundleIdentifier"] = newId
                changed = true
            } else if let curr = plist["CFBundleIdentifier"] as? String, curr.hasPrefix(oldId + ".") {
                plist["CFBundleIdentifier"] = newId + String(curr.dropFirst(oldId.count))
                changed = true
            }
            if let comp = plist["WKCompanionAppBundleIdentifier"] as? String, comp == oldId {
                plist["WKCompanionAppBundleIdentifier"] = newId
                changed = true
            }
        }
        guard changed, let encoded = try? PropertyListSerialization.data(fromPropertyList: plist, format: .binary, options: 0) else {
            return raw
        }
        return encoded
    }

    // MARK: - ZIP Binary Helpers

    private static func readUInt16(_ data: Data, _ offset: Int) -> UInt16 {
        UInt16(data[offset]) | (UInt16(data[offset + 1]) << 8)
    }

    private static func readUInt32(_ data: Data, _ offset: Int) -> UInt32 {
        UInt32(data[offset])
            | (UInt32(data[offset + 1]) << 8)
            | (UInt32(data[offset + 2]) << 16)
            | (UInt32(data[offset + 3]) << 24)
    }

    private static func appendLE(_ out: inout Data, _ v: UInt16) {
        out.append(UInt8(v & 0xff))
        out.append(UInt8((v >> 8) & 0xff))
    }

    private static func appendLE(_ out: inout Data, _ v: UInt32) {
        out.append(UInt8(v & 0xff))
        out.append(UInt8((v >> 8) & 0xff))
        out.append(UInt8((v >> 16) & 0xff))
        out.append(UInt8((v >> 24) & 0xff))
    }

    private static func parseCentralDirectory(data: Data) throws -> [ZipCentralEntry] {
        let minScan = max(0, data.count - 65560)
        var eocdOffset: Int?
        var i = data.count - 22
        while i >= minScan {
            if data[i] == 0x50 && data[i + 1] == 0x4b && data[i + 2] == 0x05 && data[i + 3] == 0x06 {
                eocdOffset = i
                break
            }
            i -= 1
        }
        guard let eocd = eocdOffset else { throw PatchError.invalidZip }
        let totalEntries = Int(readUInt16(data, eocd + 10))
        let cdOffset = Int(readUInt32(data, eocd + 16))
        guard cdOffset >= 0, cdOffset < data.count else { throw PatchError.invalidZip }

        var result: [ZipCentralEntry] = []
        result.reserveCapacity(totalEntries)
        var pos = cdOffset
        for _ in 0 ..< totalEntries {
            guard pos + 46 <= data.count, readUInt32(data, pos) == 0x02014b50 else { break }
            let method = readUInt16(data, pos + 10)
            let modTime = readUInt16(data, pos + 12)
            let modDate = readUInt16(data, pos + 14)
            let crc = readUInt32(data, pos + 16)
            let cSize = readUInt32(data, pos + 20)
            let uSize = readUInt32(data, pos + 24)
            let nameLen = Int(readUInt16(data, pos + 28))
            let extraLen = Int(readUInt16(data, pos + 30))
            let commentLen = Int(readUInt16(data, pos + 32))
            let extAttr = readUInt32(data, pos + 38)
            let lfhOffset = readUInt32(data, pos + 42)
            let nameData = data.subdata(in: (pos + 46) ..< (pos + 46 + nameLen))
            let filename = String(data: nameData, encoding: .utf8) ?? ""
            result.append(ZipCentralEntry(
                filename: filename,
                filenameData: nameData,
                compressionMethod: method,
                crc32: crc,
                compressedSize: cSize,
                uncompressedSize: uSize,
                externalAttr: extAttr,
                modTime: modTime,
                modDate: modDate,
                localHeaderOffset: lfhOffset
            ))
            pos += 46 + nameLen + extraLen + commentLen
        }
        return result
    }

    private static func extractCompressedPayload(data: Data, entry: ZipCentralEntry) -> Data {
        let off = Int(entry.localHeaderOffset)
        let nameLen = Int(readUInt16(data, off + 26))
        let extraLen = Int(readUInt16(data, off + 28))
        let start = off + 30 + nameLen + extraLen
        let end = min(data.count, start + Int(entry.compressedSize))
        return data.subdata(in: start ..< end)
    }

    private static func extractUncompressed(data: Data, entry: ZipCentralEntry) throws -> Data {
        let payload = extractCompressedPayload(data: data, entry: entry)
        if entry.compressionMethod == 0 {
            return payload
        }
        guard entry.compressionMethod == 8 else {
            throw PatchError.corruptedEntry(entry.filename)
        }
        return try inflateRaw(payload, expectedSize: Int(entry.uncompressedSize))
    }

    private static func computeCRC32(_ data: Data) -> UInt32 {
        data.withUnsafeBytes { rawBuf -> UInt32 in
            guard let ptr = rawBuf.bindMemory(to: Bytef.self).baseAddress else { return 0 }
            return UInt32(zlib.crc32(0, ptr, uInt(data.count)))
        }
    }

    private static func deflateRaw(_ input: Data) -> Data {
        var stream = z_stream()
        guard deflateInit2_(&stream, 4, Z_DEFLATED, -MAX_WBITS, 8, Z_DEFAULT_STRATEGY, ZLIB_VERSION, Int32(MemoryLayout<z_stream>.size)) == Z_OK else {
            return input
        }
        defer { deflateEnd(&stream) }
        var output = Data(count: max(64, input.count + 64))
        let resultSize: Int = input.withUnsafeBytes { inBuf in
            guard let inPtr = inBuf.bindMemory(to: Bytef.self).baseAddress else { return 0 }
            stream.next_in = UnsafeMutablePointer(mutating: inPtr)
            stream.avail_in = uInt(input.count)
            return output.withUnsafeMutableBytes { outBuf in
                guard let outPtr = outBuf.bindMemory(to: Bytef.self).baseAddress else { return 0 }
                stream.next_out = outPtr
                stream.avail_out = uInt(outBuf.count)
                let status = zlib.deflate(&stream, Z_FINISH)
                return status == Z_STREAM_END ? Int(stream.total_out) : 0
            }
        }
        return resultSize > 0 ? output.prefix(resultSize) : input
    }

    private static func inflateRaw(_ input: Data, expectedSize: Int) throws -> Data {
        var stream = z_stream()
        guard inflateInit2_(&stream, -MAX_WBITS, ZLIB_VERSION, Int32(MemoryLayout<z_stream>.size)) == Z_OK else {
            throw PatchError.corruptedEntry("zlib init")
        }
        defer { inflateEnd(&stream) }
        var output = Data(count: max(128, expectedSize))
        var status: Int32 = Z_OK
        input.withUnsafeBytes { inBuf in
            guard let inPtr = inBuf.bindMemory(to: Bytef.self).baseAddress else { return }
            stream.next_in = UnsafeMutablePointer(mutating: inPtr)
            stream.avail_in = uInt(input.count)
            output.withUnsafeMutableBytes { outBuf in
                guard let outPtr = outBuf.bindMemory(to: Bytef.self).baseAddress else { return }
                stream.next_out = outPtr
                stream.avail_out = uInt(outBuf.count)
                status = zlib.inflate(&stream, Z_FINISH)
            }
        }
        guard status == Z_STREAM_END else {
            throw PatchError.corruptedEntry("inflate")
        }
        return output.prefix(Int(stream.total_out))
    }

    private static func buildLocalFileHeader(nameData: Data, method: UInt16, crc: UInt32, cSize: UInt32, uSize: UInt32, modTime: UInt16, modDate: UInt16) -> Data {
        var d = Data(capacity: 30 + nameData.count)
        appendLE(&d, UInt32(0x04034b50))
        appendLE(&d, UInt16(20))
        appendLE(&d, UInt16(0x0800)) // UTF-8 filename flag
        appendLE(&d, method)
        appendLE(&d, modTime)
        appendLE(&d, modDate)
        appendLE(&d, crc)
        appendLE(&d, cSize)
        appendLE(&d, uSize)
        appendLE(&d, UInt16(nameData.count))
        appendLE(&d, UInt16(0))
        d.append(nameData)
        return d
    }

    private static func buildCentralDirRecord(_ item: (nameData: Data, method: UInt16, crc: UInt32, cSize: UInt32, uSize: UInt32, extAttr: UInt32, modTime: UInt16, modDate: UInt16, offset: UInt32)) -> Data {
        var d = Data(capacity: 46 + item.nameData.count)
        appendLE(&d, UInt32(0x02014b50))
        appendLE(&d, UInt16(0x031e)) // Unix + ZIP 3.0 preserves executable/symlink mode bits
        appendLE(&d, UInt16(20))
        appendLE(&d, UInt16(0x0800))
        appendLE(&d, item.method)
        appendLE(&d, item.modTime)
        appendLE(&d, item.modDate)
        appendLE(&d, item.crc)
        appendLE(&d, item.cSize)
        appendLE(&d, item.uSize)
        appendLE(&d, UInt16(item.nameData.count))
        appendLE(&d, UInt16(0))
        appendLE(&d, UInt16(0))
        appendLE(&d, UInt16(0))
        appendLE(&d, UInt16(0))
        appendLE(&d, item.extAttr)
        appendLE(&d, item.offset)
        d.append(item.nameData)
        return d
    }

    private static func buildEndOfCentralDir(entryCount: UInt16, cdSize: UInt32, cdOffset: UInt32) -> Data {
        var d = Data(capacity: 22)
        appendLE(&d, UInt32(0x06054b50))
        appendLE(&d, UInt16(0))
        appendLE(&d, UInt16(0))
        appendLE(&d, entryCount)
        appendLE(&d, entryCount)
        appendLE(&d, cdSize)
        appendLE(&d, cdOffset)
        appendLE(&d, UInt16(0))
        return d
    }
}
