import Foundation

/// Başka bir uygulamanın `NSKeyedArchiver` ile yazdığı dosyayı, içindeki sınıfları bilmeden okur.
/// iOS'un kendi okuyucusu bilmediği sınıfta hata verir, bozuk dosyada uygulamayı kapatabilir.
struct KeyedArchive: Sendable {
    private enum Value {
        case nothing
        case bool(Bool)
        case number(Double)
        case text(String)
        case date(Date)
        case list([Int])
        case map([(key: Int, value: Int)])
        case reference(Int)
    }

    /// Arşivdeki bir nesne ya da değer.
    struct Node {
        fileprivate let archive: KeyedArchive
        fileprivate let index: Int

        private var value: Value { archive.value(index) }

        var text: String? {
            if case let .text(text) = value { return text == "$null" ? nil : text }
            // Değiştirilebilir yazılar bir nesnenin içindedir.
            guard let inner = property("NS.string"), case let .text(text) = inner.value else { return nil }
            return text
        }

        var number: Int? {
            if case let .number(number) = value { return Int(exactly: number.rounded()) }
            return nil
        }

        var date: Date? {
            if case let .date(date) = value { return date }
            guard let time = property("NS.time"), case let .number(seconds) = time.value else { return nil }
            return Date(timeIntervalSinceReferenceDate: seconds)
        }

        /// Dizinin öğeleri.
        var items: [Node] {
            if case let .list(indexes) = value { return indexes.compactMap(archive.node) }
            guard let objects = property("NS.objects"), case let .list(indexes) = objects.value else { return [] }
            return indexes.compactMap(archive.node)
        }

        /// Sözlükteki anahtarın ya da nesnedeki alanın değeri.
        subscript(key: String) -> Node? {
            guard let keys = property("NS.keys") else { return property(key) }
            guard let place = keys.items.firstIndex(where: { $0.text == key }) else { return nil }
            let items = items
            return place < items.count ? items[place] : nil
        }

        private func property(_ name: String) -> Node? {
            guard case let .map(entries) = value else { return nil }
            for entry in entries {
                if case let .text(key) = archive.value(entry.key), key == name { return archive.node(entry.value) }
            }
            return nil
        }
    }

    private let bytes: [UInt8]
    private let offsetSize: Int
    private let referenceSize: Int
    private let count: Int
    private let table: Int
    /// Arşivin nesneleri; başvurular bu dizinin sırasını gösterir.
    private var objects: [Int] = []
    private var rootIndex = 0

    var root: Node { Node(archive: self, index: rootIndex) }

    /// Dosya bir arşiv değilse `nil`.
    init?(_ data: Data) {
        bytes = [UInt8](data)
        guard bytes.count > 40, bytes.starts(with: "bplist0".utf8) else { return nil }
        let trailer = bytes.count - 32
        offsetSize = Int(bytes[trailer + 6])
        referenceSize = Int(bytes[trailer + 7])
        guard
            (1...8).contains(offsetSize), (1...8).contains(referenceSize),
            let count = Self.integer(bytes, at: trailer + 8, size: 8), (1...bytes.count).contains(count),
            let top = Self.integer(bytes, at: trailer + 16, size: 8), (0..<count).contains(top),
            let table = Self.integer(bytes, at: trailer + 24, size: 8), (0..<bytes.count).contains(table)
        else { return nil }
        self.count = count
        self.table = table

        guard case let .map(entries) = value(top) else { return nil }
        var parts: [String: Int] = [:]
        for entry in entries { if case let .text(key) = value(entry.key) { parts[key] = entry.value } }
        guard
            let list = parts["$objects"], case let .list(objects) = value(list),
            let start = parts["$top"], case let .map(starts) = value(start)
        else { return nil }
        self.objects = objects
        guard let first = starts.first, let root = node(first.value) else { return nil }
        rootIndex = root.index
    }

    /// Başvuruysa gösterdiği nesne.
    private func node(_ index: Int) -> Node? {
        guard case let .reference(place) = value(index) else { return Node(archive: self, index: index) }
        return objects.indices.contains(place) ? Node(archive: self, index: objects[place]) : nil
    }

    // MARK: İkili biçim

    private static func integer(_ bytes: [UInt8], at place: Int, size: Int) -> Int? {
        guard size > 0, place >= 0, place <= bytes.count - size else { return nil }
        return Int(truncatingIfNeeded: bytes[place..<(place + size)].suffix(8).reduce(UInt64(0)) { $0 << 8 | UInt64($1) })
    }

    private func value(_ index: Int) -> Value {
        guard
            (0..<count).contains(index), let place = Self.integer(bytes, at: table + index * offsetSize, size: offsetSize),
            bytes.indices.contains(place)
        else { return .nothing }
        let low = Int(bytes[place] & 15)
        switch bytes[place] >> 4 {
        case 0: return low == 8 ? .bool(false) : low == 9 ? .bool(true) : .nothing
        case 1: return low <= 4 ? Self.integer(bytes, at: place + 1, size: 1 << low).map { .number(Double($0)) } ?? .nothing : .nothing
        case 2: return real(at: place + 1, size: 1 << low).map { .number($0) } ?? .nothing
        case 3: return real(at: place + 1, size: 8).map { .date(Date(timeIntervalSinceReferenceDate: $0)) } ?? .nothing
        case 5: return slice(at: place, itemSize: 1).map { .text(String(decoding: $0, as: UTF8.self)) } ?? .nothing
        case 6:
            guard let slice = slice(at: place, itemSize: 2) else { return .nothing }
            let units = stride(from: slice.startIndex, to: slice.endIndex, by: 2).map { UInt16(slice[$0]) << 8 | UInt16(slice[$0 + 1]) }
            return .text(String(decoding: units, as: UTF16.self))
        case 8: return Self.integer(bytes, at: place + 1, size: low + 1).map { .reference($0) } ?? .nothing
        case 10: return slice(at: place, itemSize: referenceSize).map { .list(references($0)) } ?? .nothing
        case 13:
            guard let slice = slice(at: place, itemSize: referenceSize * 2) else { return .nothing }
            let all = references(slice)
            return .map(zip(all.prefix(all.count / 2), all.suffix(all.count / 2)).map { (key: $0, value: $1) })
        default: return .nothing
        }
    }

    private func real(at place: Int, size: Int) -> Double? {
        guard let bits = Self.integer(bytes, at: place, size: size) else { return nil }
        let value: Double
        switch size {
        case 4: value = Double(Float(bitPattern: UInt32(truncatingIfNeeded: bits)))
        case 8: value = Double(bitPattern: UInt64(bitPattern: Int64(bits)))
        default: return nil
        }
        return value.isFinite ? value : nil
    }

    /// Uzunluğu başında yazan değerin içeriği.
    private func slice(at place: Int, itemSize: Int) -> ArraySlice<UInt8>? {
        var count = Int(bytes[place] & 15)
        var start = place + 1
        if count == 15 {
            guard bytes.indices.contains(start), bytes[start] >> 4 == 1, bytes[start] & 15 <= 3 else { return nil }
            let size = 1 << Int(bytes[start] & 15)
            guard let length = Self.integer(bytes, at: start + 1, size: size) else { return nil }
            count = length
            start += 1 + size
        }
        guard count >= 0, start <= bytes.count, count <= (bytes.count - start) / itemSize else { return nil }
        return bytes[start..<(start + count * itemSize)]
    }

    private func references(_ slice: ArraySlice<UInt8>) -> [Int] {
        stride(from: slice.startIndex, to: slice.endIndex, by: referenceSize).compactMap {
            Self.integer(bytes, at: $0, size: referenceSize)
        }
    }
}
