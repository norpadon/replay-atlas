import Foundation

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
        if !stream.isComplete { partial += 1 }
        builds.insert(match.header.build)
        orders += commands.count
        advances += stream.ages.count
    } catch {
        print("No readable orders in", recording.url.lastPathComponent)
    }
}
print("Read \(parsed) of \(library.count) files, including \(partial) partial timelines. Builds", builds.sorted())
print(
    "\(orders) commands, \(terrains) maps, \(advances) recorded age completions, \(missingOrders) without a matching order."
)
if parsed == 0 { exit(1) }
