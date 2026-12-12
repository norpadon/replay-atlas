import Foundation

enum CommandKind: String, CaseIterable, Sendable {
    case build, train, research, economy, military, move, other
}

struct GameCommand: Sendable, Identifiable {
    let id: Int  // byte offset of the operation
    let time: Double
    let player: Int
    let kind: CommandKind
    let label: String
    let x: Double?
    let y: Double?
    let age: String?
}

struct EconomySample: Sendable {
    let time: Double
    let player: Int
    let resources: Int
}

struct AgeAdvance: Sendable {
    let time: Double
    let player: Int
    let age: String
}

struct CommandStream: Sendable {
    let duration: Double
    let commands: [GameCommand]
    let economy: [EconomySample]
    let ages: [AgeAdvance]
    let isComplete: Bool
    let isSpectator: Bool

    // DE log operations and timings follow the aoc-mgz fast parser.
    static func read(_ data: Data, header: ReplayHeader, names: Names) throws -> CommandStream {
        try data.withUnsafeBytes { bytes in
            func word(_ offset: Int) throws -> Int {
                Int(try bytes.read(offset, as: UInt32.self))
            }

            let bodyOffset = header.bodyOffset
            guard try word(bodyOffset) == 5, try word(bodyOffset + 4) == 500 else {
                throw CocoaError(.fileReadUnknown)
            }
            var cursor = bodyOffset + 32
            var elapsed = 0
            var commands: [GameCommand] = []
            var economy: [EconomySample] = []
            var ages: [AgeAdvance] = []
            var complete = false
            // In Feral MP logs a spectator records slot 1 with successive syncs.
            // A player's recording includes their camera after the first sync.
            var spectator =
                try bytes.count >= cursor + 12 && word(bodyOffset + 16) == 1
                && word(cursor) == 2 && word(cursor + 8) == 2
            operations: while cursor + 4 <= bytes.count {
                let code = try word(cursor)
                let time = Double(elapsed) / 1000
                switch code {
                case 1:  // command, then a 4-byte simulation timestamp
                    guard cursor + 12 <= bytes.count else { break operations }
                    let length = try word(cursor + 4)
                    let end = cursor + 8 + length
                    guard end + 4 <= bytes.count else { break operations }
                    guard length == 4 + Int(try bytes.read(cursor + 10, as: UInt16.self)) else {
                        throw CocoaError(.fileReadCorruptFile)
                    }
                    let payload = UnsafeRawBufferPointer(rebasing: bytes[cursor + 12..<end])
                    let controller = Int(bytes[cursor + 9])
                    let action = try GameCommand.decode(
                        bytes[cursor + 8], payload, names: names,
                        offset: cursor, time: time, player: header.controllerSlots[controller] ?? controller)
                    commands.append(action)
                    cursor = end + 4
                case 2:  // time increment followed by an optional checksum block
                    guard cursor + 8 <= bytes.count else { break operations }
                    elapsed += try word(cursor + 4)
                    cursor += 8
                    if cursor + 4 <= bytes.count, try word(cursor) == 0 {
                        guard cursor + 360 <= bytes.count else { break operations }
                        // Eight 11-word records. Co-op players share a stockpile.
                        var sampled: Set<Int> = []
                        for slot in 0..<8 {
                            let row = cursor + 4 + slot * 44
                            let player = try word(row + 32)
                            let total = Int(try bytes.read(row + 4, as: Int32.self))
                            if (1...8).contains(player), total >= 0, sampled.insert(player).inserted {
                                economy.append(
                                    EconomySample(
                                        time: Double(elapsed) / 1000,
                                        player: player, resources: total))
                            }
                        }
                        cursor += 360
                    }
                case 3:
                    spectator = false
                    cursor += 16
                case 4:  // system notifications and chat
                    guard cursor + 12 <= bytes.count else { break operations }
                    let end = cursor + 12 + (try word(cursor + 8))
                    guard end <= bytes.count else { break operations }
                    let message = bytes[cursor + 12..<end]
                    // A saved chapter may repeat earlier age notifications.
                    if let advance = AgeAdvance.notification(message, time: time, names: names),
                        !ages.contains(where: { $0.player == advance.player && $0.age == advance.age })
                    {
                        ages.append(advance)
                    }
                    cursor = end
                case 5: cursor += 12  // scenario event
                case 6:
                    complete = true
                    break operations
                default:  // A saved chapter holds the absolute offset of the next operation.
                    guard code > cursor + 8, code <= bytes.count else { break operations }
                    cursor = code
                }
            }
            return CommandStream(
                duration: Double(elapsed) / 1000, commands: commands,
                economy: economy, ages: ages, isComplete: complete, isSpectator: spectator)
        }
    }
}

extension AgeAdvance {
    fileprivate static func notification(_ bytes: Slice<UnsafeRawBufferPointer>, time: Double, names: Names) -> Self? {
        // Match the engine's player tag and a localized string from the game.
        guard bytes.contains(UInt8(ascii: "@")) else { return nil }
        let message = String(decoding: bytes, as: UTF8.self)
        guard let match = message.firstMatch(of: #/@#[1-8]<player_id,([1-8]),0>/#),
            let player = Int(match.1),
            let age = names.ageMessages[message.replacingCharacters(in: match.range, with: "%s")]
        else {
            return nil
        }
        return Self(time: time, player: player, age: age)
    }
}

extension GameCommand {
    // Offsets are relative to the DE action payload following opcode, player and size.
    fileprivate static func decode(
        _ opcode: UInt8, _ data: UnsafeRawBufferPointer, names: Names,
        offset: Int, time: Double, player: Int
    ) throws -> GameCommand {
        func short(_ index: Int) throws -> Int { Int(try data.read(index, as: UInt16.self)) }
        func number(_ index: Int) throws -> Double { Double(try data.read(index, as: Float.self)) }
        var position: (Double, Double)?
        var age: String?
        let kind: CommandKind
        let label: String
        switch opcode {
        case 0, 3:
            let count = try short(12)
            kind = .move
            let action = opcode == 3 ? "Move" : "Target order"
            label = count > 1 ? "\(action) · \(count) units" : action
            position = try (number(4), number(8))
        case 1: (kind, label) = (.move, "Stop")
        case 11: (kind, label) = (.other, "Resign")
        case 18:
            let stances = [0: "Aggressive", 1: "Defensive", 2: "Stand ground", 3: "No attack"]
            (kind, label) = (.military, try stances[short(4)] ?? "Change stance")
        case 19: (kind, label) = (.military, "Guard")
        case 20: (kind, label) = (.move, "Follow")
        case 21, 33:
            (kind, label) = (.military, opcode == 21 ? "Patrol" : "Attack move")
            position = try (number(8), number(48))
        case 23:
            let formations = [2: "Line", 4: "Box", 7: "Staggered", 8: "Flank"]
            (kind, label) = (.military, try (formations[short(4)] ?? "Change") + " formation")
        case 32: (kind, label) = (.other, "Save chapter")
        case 38: (kind, label) = (.move, "Auto scout")
        case 41: (kind, label) = (.other, "Transform object")
        case 43: (kind, label) = (.military, "Change unit mode")
        case 44: (kind, label) = (.move, "Seek shelter")
        case 45, 120:
            (kind, label) = (.move, opcode == 45 ? "Queue rally point" : "Set rally point")
            position = try (number(4), number(8))
        case 100, 129:
            let amount = opcode == 129 ? try short(10) : 1
            let unit = try names.unit(short(8))
            (kind, label) = (.train, amount == 1 ? "Queue \(unit)" : "Queue \(amount) × \(unit)")
        case 101:
            let technology = try short(6)
            age = [101: "Feudal", 102: "Castle", 103: "Imperial"][technology]
            (kind, label) = (.research, "Research \(names.tech(technology))")
        case 102, 105:
            let building = Int(try data.read(12, as: UInt32.self))
            (kind, label) = (.build, "Build \(names.unit(building))")
            position = opcode == 105 ? try (Double(short(4)), Double(short(6))) : try (number(4), number(8))
        case 103:
            let options = [
                0: "Diplomacy", 1: "Game speed", 5: "Allied victory", 6: "Cheat",
                10: "Spies", 13: "Queue farm", 14: "Cancel farm", 16: "Auto-reseed farms",
                17: "Queue fish trap", 18: "Cancel fish trap", 19: "Auto-reseed fish traps",
                20: "Default stance", 21: "Queue pasture", 22: "Cancel pasture",
            ]
            let key = try short(0)
            (kind, label) = (.other, options[key] ?? "Game option \(key)")
        case 106: (kind, label) = (.other, "Delete object")
        case 107:
            (kind, label) = (.military, "Attack ground")
            position = try (number(4), number(8))
        case 110: (kind, label) = (.economy, "Repair")
        case 111:
            (kind, label) = (.military, "Ungarrison")
            position = try (number(4), number(8))
        case 114: (kind, label) = (.military, "Toggle gate lock")
        case 115:
            (kind, label) = (.other, "Flare")
            position = try (number(4), number(8))
        case 117:
            switch try data.read(24, as: UInt8.self) {
            case 1: (kind, label) = (.other, "Trade order")
            case 2: (kind, label) = (.military, "Transform unit")
            case 4: (kind, label) = (.other, "Cancel queue item")
            case 5: (kind, label) = (.military, "Garrison")
            case 6, 7, 8: (kind, label) = (.economy, "Drop off resources")
            default: (kind, label) = (.other, "Unit order")
            }
        case 122, 123:
            let resource = try [0: "food", 1: "wood", 2: "stone", 3: "gold"][short(0)] ?? "resources"
            let amount = try short(2) * 100
            (kind, label) = (.economy, "\(opcode == 122 ? "Sell" : "Buy") \(amount) \(resource)")
        case 126: (kind, label) = (.other, "Drop relic")
        case 127: (kind, label) = (.other, "Town bell")
        case 128, 140:
            (kind, label) = (.economy, opcode == 128 ? "Back to work" : "All back to work")
        case 196:
            var gifts: [String] = []
            for (i, resource) in ["wood", "food", "gold", "stone"].enumerated() {
                let amount = try number(i * 4)
                if amount > 0, amount.isFinite {
                    gifts.append("\(amount.formatted(.number.precision(.fractionLength(0)))) \(resource)")
                }
            }
            (kind, label) = (.economy, "Tribute " + gifts.joined(separator: ", "))
        default: (kind, label) = (.other, "Command \(opcode)")
        }
        if let (x, y) = position, !(x.isFinite && y.isFinite && x >= 0 && y >= 0) { position = nil }
        return GameCommand(
            id: offset, time: time, player: player, kind: kind, label: label,
            x: position?.0, y: position?.1, age: age)
    }
}
