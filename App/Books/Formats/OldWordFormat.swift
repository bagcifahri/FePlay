import Foundation

/// Word 97–2003 belgesi (DOC). iOS bu türü açamadığı için yazısı doğrudan dosyadan çıkarılır.
///
/// Dosya, içinde akışlar bulunan küçük bir disk gibidir. Yazı `WordDocument` akışındadır; hangi parçasının nerede
/// ve hangi kodlamayla durduğunu tablo akışındaki "parça tablosu" söyler.
enum OldWordFormat {
    static func read(_ data: Data) throws -> BookDraft {
        let disk = try CompoundFile(data)
        guard let document = disk.stream("WordDocument"), document.number16(at: 0) == 0xA5EC else { throw BookError.damaged }
        let flags = document.number16(at: 0x0A)
        guard flags & 0x0100 == 0 else { throw BookError.locked }
        guard let table = disk.stream(flags & 0x0200 != 0 ? "1Table" : "0Table") else { throw BookError.unsupported }

        let characters = try text(document, table, length: document.number32(at: 0x4C))
        var draft = BookDraft()
        var run = ""
        /// İç içe alanlarda (bağlantı, içindekiler) yalnızca sonuç okunur, komut okunmaz.
        var fields: [Bool] = []
        func flush() {
            draft.add(run)
            run = ""
        }
        for scalar in characters.unicodeScalars {
            switch scalar.value {
            case 0x13: fields.append(true)
            case 0x14: if !fields.isEmpty { fields[fields.count - 1] = false }
            case 0x15: _ = fields.popLast()
            case _ where fields.contains(true): break
            case 0x0D, 0x07:
                flush()
                draft.endParagraph()
            case 0x0C:
                flush()
                draft.endParagraph()
                draft.breakPage(skippingEmpty: true)
            case 0x0B, 0x09: run += " "
            case 0x1E: run += "-"
            default: run.unicodeScalars.append(scalar)
            }
        }
        flush()
        draft.endParagraph()
        return draft
    }

    private static func text(_ document: Data, _ table: Data, length: Int) throws -> String {
        var position = document.number32(at: 0x01A2)
        let end = position + document.number32(at: 0x01A6)
        // Parça tablosundan önce biçim kayıtları gelebilir.
        while position < end, position < table.count, table[table.startIndex + position] == 1 {
            position += 3 + table.number16(at: position + 1)
        }
        guard position < min(end, table.count), table[table.startIndex + position] == 2 else { throw BookError.damaged }
        let size = table.number32(at: position + 1)
        let count = (size - 4) / 12
        let start = position + 5
        guard count > 0, start + size <= table.count else { throw BookError.damaged }

        var result = ""
        for index in 0..<count {
            let from = table.number32(at: start + index * 4)
            // Sonrası dipnot, üst bilgi gibi ana yazıya ait olmayan bölümlerdir.
            let to = min(length, table.number32(at: start + (index + 1) * 4))
            guard to > from else { continue }
            let place = table.number32(at: start + (count + 1) * 4 + index * 8 + 2)
            let isCompressed = place & 0x4000_0000 != 0
            let offset = isCompressed ? (place & 0x3FFF_FFFF) / 2 : place & 0x3FFF_FFFF
            let bytes = (to - from) * (isCompressed ? 1 : 2)
            guard offset + bytes <= document.count else { throw BookError.damaged }
            let piece = document.subdata(in: (document.startIndex + offset)..<(document.startIndex + offset + bytes))
            if isCompressed {
                // Tek tek çevrilir: kodlamada karşılığı olmayan bir bayt bütün parçayı düşürmesin.
                for byte in piece { result.unicodeScalars.append(windows[Int(byte)]) }
            } else {
                result += String(decoding: stride(from: 0, to: bytes, by: 2).map { UInt16(piece.number16(at: $0)) }, as: UTF16.self)
            }
        }
        return result
    }

    private static let windows: [Unicode.Scalar] = (0...255).map { byte in
        String(data: Data([UInt8(byte)]), encoding: .windowsCP1252)?.unicodeScalars.first ?? Unicode.Scalar(UInt8(byte))
    }
}

/// Eski Office dosyalarının içindeki akışları okur.
struct CompoundFile {
    private static let endOfChain = 0xFFFF_FFFE

    private let data: Data
    private let sectorSize: Int
    private var table: [Int] = []
    private var smallTable: [Int] = []
    private var smallStream = Data()
    private var streams: [String: (start: Int, size: Int)] = [:]

    init(_ data: Data) throws {
        self.data = data
        let shift = data.number16(at: 30)
        guard data.count > 512, shift == 9 || shift == 12 else { throw BookError.damaged }
        sectorSize = 1 << shift

        // Tablonun sektörlerinin ilk 109'u başlıktadır, gerisi zincirlenir.
        var sectors = (0..<109).map { data.number32(at: 76 + $0 * 4) }
        var next = data.number32(at: 68)
        var left = min(data.number32(at: 72), data.count / sectorSize)
        while left > 0, let offset = offset(of: next) {
            let perSector = sectorSize / 4 - 1
            sectors += (0..<perSector).map { data.number32(at: offset + $0 * 4) }
            next = data.number32(at: offset + perSector * 4)
            left -= 1
        }
        for sector in sectors {
            guard let offset = offset(of: sector) else { continue }
            table += (0..<(sectorSize / 4)).map { data.number32(at: offset + $0 * 4) }
        }

        let directory = chain(from: data.number32(at: 48))
        var root: (start: Int, size: Int)?
        for position in stride(from: 0, to: directory.count - 127, by: 128) {
            let nameLength = directory.number16(at: position + 64)
            guard (2...64).contains(nameLength) else { continue }
            let name = String(
                decoding: stride(from: 0, to: nameLength - 2, by: 2).map { UInt16(directory.number16(at: position + $0)) },
                as: UTF16.self
            )
            let entry = (start: directory.number32(at: position + 116), size: directory.number32(at: position + 120))
            switch directory[position + 66] {
            case 5: root = entry
            case 2: streams[name] = entry
            default: break
            }
        }
        let small = chain(from: data.number32(at: 60))
        smallTable = stride(from: 0, to: small.count - 3, by: 4).map { small.number32(at: $0) }
        if let root { smallStream = chain(from: root.start) }
    }

    /// Küçük akışlar 64 baytlık parçalarla ayrı bir alanda durur.
    func stream(_ name: String) -> Data? {
        guard let entry = streams[name] else { return nil }
        guard entry.size < 4096 else {
            let content = chain(from: entry.start)
            return content.count >= entry.size ? content.prefix(entry.size) : nil
        }
        var result = Data()
        var sector = entry.start
        while result.count < entry.size, sector < smallTable.count, (sector + 1) * 64 <= smallStream.count {
            result += smallStream[(sector * 64)..<((sector + 1) * 64)]
            sector = smallTable[sector]
        }
        return result.count >= entry.size ? result.prefix(entry.size) : nil
    }

    private func offset(of sector: Int) -> Int? {
        let offset = (sector + 1) * sectorSize
        return sector < Self.endOfChain && offset + sectorSize <= data.count ? offset : nil
    }

    private func chain(from start: Int) -> Data {
        var result = Data()
        var sector = start
        // Bozuk dosyada zincir kendine dönebilir; dosyanın boyu aşılamaz.
        while result.count < data.count, sector < table.count, let offset = offset(of: sector) {
            result += data[(data.startIndex + offset)..<(data.startIndex + offset + sectorSize)]
            sector = table[sector]
        }
        return result
    }
}
