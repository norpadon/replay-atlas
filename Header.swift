import Compression
import Foundation

// Current Macs and the DE recording format are both little-endian.
extension UnsafeRawBufferPointer {
    func read<T: BitwiseCopyable>(_ offset: Int, as type: T.Type) throws -> T {
        guard offset >= 0, offset <= count - MemoryLayout<T>.size else {
            throw CocoaError(.fileReadCorruptFile)
        }
        return loadUnaligned(fromByteOffset: offset, as: type)
    }
}

struct Player: Identifiable, Sendable, Codable {
    let id: Int  // Simulation slot, independent of the displayed player color.
    var name: String
    let civID: Int
    let color: Int
    let team: Int
}

struct ReplayHeader: Sendable, Codable {
    let build: Int
    let mapID: Int
    let mapName: String?
    let players: [Player]
    let controllerSlots: [Int: Int]
    let bodyOffset: Int
    let dimension: Int
    let speed: Double

    static func read(_ data: Data) throws -> ReplayHeader {
        // Only the lobby is needed for the library. Do not expand the whole simulation.
        let lobby = try inflate(data, limit: 16384)
        let bodyOffset = try data.withUnsafeBytes { Int(try $0.read(0, as: UInt32.self)) }
        return try lobby.withUnsafeBytes { bytes in
            var cursor = try HeaderCursor(bytes)
            let build = Int(try bytes.read(16, as: UInt32.self))
            let requestedSize = Int(try bytes.read(cursor.options + 4, as: UInt32.self))
            let mapID = Int(try bytes.read(cursor.options + 12, as: Int32.self))
            let speed = Double(try bytes.read(cursor.options + 48, as: Float.self))
            let (players, controllerSlots) = try cursor.players()
            // A random map script can override the size selected in the lobby.
            let dimension = (try? cursor.mapSize()) ?? requestedSize
            guard (1...1024).contains(dimension), speed.isFinite, speed > 0, !players.isEmpty else {
                throw CocoaError(.fileReadCorruptFile)
            }
            return ReplayHeader(
                build: build, mapID: mapID, mapName: mapID == -3 ? "Scenario" : nil,
                players: players, controllerSlots: controllerSlots, bodyOffset: bodyOffset,
                dimension: dimension, speed: speed)
        }
    }

    static func terrain(_ data: Data) throws -> [UInt8] {
        // DE stores pathfinding zones before the row-major array of 10-byte tiles.
        let snapshot = try inflate(data, limit: 8 * 1024 * 1024)
        return try snapshot.withUnsafeBytes { bytes in
            var cursor = try HeaderCursor(bytes)
            _ = try cursor.players()
            let side = try cursor.mapSize()
            let count = side * side
            let zones = try cursor.uint32()
            for _ in 0..<zones {
                cursor.offset += 2048 + 2 * count
                let floats = try cursor.uint32()
                cursor.offset += 4 * floats + 4
            }
            let start = cursor.offset + 2
            guard start + 10 * count <= bytes.count else { throw CocoaError(.fileReadCorruptFile) }
            return (0..<count).map { bytes[start + 10 * $0] }
        }
    }

    private static func inflate(_ data: Data, limit: Int) throws -> Data {
        var result = Data(count: limit)
        let written = try data.withUnsafeBytes { source in
            let end = min(data.count, Int(try source.read(0, as: UInt32.self)))
            guard end > 8 else { throw CocoaError(.fileReadCorruptFile) }
            return result.withUnsafeMutableBytes { destination in
                compression_decode_buffer(
                    destination.baseAddress!.assumingMemoryBound(to: UInt8.self), limit,
                    source.baseAddress!.advanced(by: 8).assumingMemoryBound(to: UInt8.self), end - 8, nil,
                    COMPRESSION_ZLIB)
            }
        }
        guard written > 0 else { throw CocoaError(.fileReadCorruptFile) }
        result.count = written
        return result
    }
}

private struct HeaderCursor {
    let bytes: UnsafeRawBufferPointer
    let options: Int
    var offset: Int

    init(_ bytes: UnsafeRawBufferPointer) throws {
        guard bytes.starts(with: "VER 9.4\0".utf8),
            try bytes.read(12, as: UInt32.self) >= 67 << 16
        else {
            throw CocoaError(.fileReadUnknown)
        }
        self.bytes = bytes
        options = 40 + 4 * Int(try bytes.read(36, as: UInt32.self))  // after DLC IDs
        offset = options + 106
    }

    mutating func uint32() throws -> Int {
        defer { offset += 4 }
        return Int(try bytes.read(offset, as: UInt32.self))
    }

    mutating func string() throws -> String {
        guard try bytes.read(offset, as: UInt16.self) == 0x0a60 else { throw CocoaError(.fileReadCorruptFile) }
        let length = Int(try bytes.read(offset + 2, as: UInt16.self))
        offset += 4 + length
        guard offset <= bytes.count else { throw CocoaError(.fileReadCorruptFile) }
        return String(decoding: bytes[(offset - length)..<offset], as: UTF8.self)
    }

    mutating func players() throws -> ([Player], [Int: Int]) {
        var slots: [Int: Player] = [:]
        var controllers: [Int: Int] = [:]
        for controller in 1...8 {
            let color = Int(try bytes.read(offset + 4, as: Int32.self)) + 1
            let team = Int(try bytes.read(offset + 10, as: UInt8.self))
            let civID = Int(try bytes.read(offset + 20, as: UInt32.self))
            let choices = Int(try bytes.read(offset + 24, as: UInt32.self))
            offset += 28 + 4 * choices
            _ = try string()  // AI script
            offset += 1
            let ai = try string()
            _ = try string()  // filtered name
            let name = try string()
            let id = Int(try bytes.read(offset + 12, as: Int32.self))
            offset += 30
            _ = try string()  // added in DE 67.2
            guard id > 0 else { continue }
            controllers[controller] = id
            let label = name.isEmpty ? ai : name
            if slots[id] != nil {
                // Co-op partners issue commands for one civilization.
                slots[id]?.name += " + " + label
            } else {
                slots[id] = Player(id: id, name: label, civID: civID, color: color, team: max(0, team - 1))
            }
        }
        return (slots.values.sorted { $0.id < $1.id }, controllers)
    }

    mutating func mapSize() throws -> Int {
        offset += 29  // lobby preferences and spectator settings
        for block in 0..<21 {
            if block == 1 { offset += 8 }
            // Each mod entry has a CRC and a DE string. A small nonzero integer ends the block.
            while !(1...254).contains(try uint32()) { _ = try string() }
        }
        let strategicNumbers = try uint32()
        offset += 4 * strategicNumbers
        let aiFiles = try bytes.read(offset, as: UInt64.self)
        offset += 8
        for _ in 0..<aiFiles {
            offset += 4
            _ = try string()
            offset += 4
        }
        offset += 24  // game IDs
        _ = try string()  // lobby
        offset += 8
        _ = try string()  // dataset
        offset += 27
        _ = try string()  // scenario
        offset += 61
        let entries = try uint32()
        offset += 12 + 4 * entries
        _ = try string()
        offset += 24
        // Embedded AI snapshots have their own layout.
        guard try uint32() == 0 else { throw CocoaError(.fileReadUnknown) }
        let slots = Int(try bytes.read(offset + 47, as: UInt8.self))
        offset += 82 + 4 * slots
        let width = try uint32()
        guard (1...1024).contains(width), try uint32() == width else { throw CocoaError(.fileReadCorruptFile) }
        return width
    }
}
