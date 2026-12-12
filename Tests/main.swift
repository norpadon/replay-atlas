import Foundation

// Exercise both Feral file modes without needing a game process.
let mp = URL(fileURLWithPath: "/tmp/MP Replay example.aoe2record")
let reader = "f90\0ar\0o0t4096\0n\(mp.path)\0"
let writer = "f77\0au\0o0t8192\0n\(mp.path)\0"
precondition(Playback.descriptor(in: reader) == .replay(mp, offset: 4096))
precondition(Playback.descriptor(in: writer) == .recording(mp, offset: 8192))
precondition(Playback.descriptor(in: "f77\0au\0o0t8192\0n/tmp/SP Replay test.aoe2record\0") == nil)
precondition(Playback.descriptor(in: "f90\0ar\0o0t0\0n/tmp/game.log\0") == nil)

// Two syncs, a complete Stop order, then a split Resign order.
let fixture = ReplayHeader(
    build: 188329, mapID: 9, mapName: nil, players: [], controllerSlots: [:],
    bodyOffset: 0, dimension: 120, speed: 1.7)
var words: [UInt32] = [5, 500, 1, 1, 1, 0, 0, 0, 2, 104, 2, 104, 1, 4, 0x0101, 208, 1, 4, 0x010b, 208]
let bytes = words.withUnsafeBytes { Data($0) }
let partialOrder = try CommandStream.read(bytes.dropLast(1), header: fixture, names: .shared)
let received = try CommandStream.read(bytes, header: fixture, names: .shared)
precondition(partialOrder.isSpectator && partialOrder.commands.map(\.label) == ["Stop"])
precondition(received.isSpectator && received.commands.map(\.label) == ["Stop", "Resign"])
words.append(contentsOf: [3, 0, 0, 0])  // Camera event invalidates a spectator candidate.
let camera = try CommandStream.read(words.withUnsafeBytes { Data($0) }, header: fixture, names: .shared)
precondition(!camera.isSpectator)
print("Passed file access, spectator detection and split order checks.")
if CommandLine.arguments.dropFirst() == ["--self-test"] { exit(0) }

// Run against real recordings so a game patch that changes the format is easy to spot.
let files = CommandLine.arguments.dropFirst().map { Recording(URL(fileURLWithPath: $0)) }
let library = files.isEmpty ? Recording.library() : files
var parsed = 0
var partial = 0
var orders = 0
var advances = 0
var terrains = 0
var missingOrders = 0
var builds = Set<Int>()
var spectators = 0

for recording in library {
    do {
        let match = try Match(recording)
        let stream = match.stream
        let commands = stream.commands
        let size = match.header.dimension
        precondition(commands.last!.time <= match.duration)
        precondition(zip(commands, commands.dropFirst()).allSatisfy { $0.id < $1.id && $0.time <= $1.time })
        precondition(match.tracks.reduce(0) { $0 + $1.count } == commands.count)
        precondition(stream.economy.allSatisfy { match.players[$0.player] != nil && $0.time <= match.duration })
        precondition(match.position(at: Int64(match.header.bodyOffset)) == 0)
        precondition(match.position(at: Int64(commands.last!.id) + 2048) == match.duration)
        if let tiles = match.terrain {
            precondition(tiles.count == size * size)
            terrains += 1
        }
        for event in stream.ages {
            precondition(match.players[event.player] != nil && event.time <= match.duration)
            if !commands.contains(where: { $0.age == event.age && $0.player == event.player && $0.time <= event.time })
            {
                missingOrders += 1
            }
        }
        parsed += 1
        if stream.isSpectator { spectators += 1 }
        if !stream.isComplete { partial += 1 }
        builds.insert(match.header.build)
        orders += commands.count
        advances += stream.ages.count
    } catch {
        print("No readable orders in", recording.url.lastPathComponent)
    }
}
print(
    "Read \(parsed) of \(library.count) files. Partial timelines: \(partial). Spectator recordings: \(spectators). Builds",
    builds.sorted())
print(
    "\(orders) commands, \(terrains) maps, \(advances) recorded age completions, \(missingOrders) without a matching order."
)
if parsed == 0 { exit(1) }
