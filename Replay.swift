import Foundation

struct Names: Decodable, Sendable {
    let objects: [Int: String]
    let technologies: [Int: String]
    let maps: [Int: String]
    let civilizations: [Int: String]
    let terrain: [Int: Int]
    let ageMessages: [String: String]

    static let shared = try! JSONDecoder().decode(
        Names.self,
        from: Data(
            contentsOf:
                Bundle.main.url(forResource: "Names", withExtension: "json")!))

    func unit(_ id: Int) -> String { objects[id] ?? "Unit #\(id)" }
    func tech(_ id: Int) -> String { technologies[id] ?? "Technology #\(id)" }
}

extension Player {
    var civ: String { Names.shared.civilizations[civID] ?? "Civilization \(civID)" }
}

func timestamp(_ seconds: Double) -> String {
    String(format: "%02d:%02d", Int(seconds) / 60, Int(seconds) % 60)
}

struct Recording: Identifiable, Sendable {
    let url: URL
    let date: Date
    let header: ReplayHeader?
    var id: URL { url }
    var players: [Player] { header?.players ?? [] }
    var title: String {
        guard let header else { return url.deletingPathExtension().lastPathComponent }
        return header.mapName ?? Names.shared.maps[header.mapID] ?? "Map \(header.mapID)"
    }
    var matchup: String {
        let groups = Dictionary(grouping: players, by: \.team)
        if groups.count > 1 && groups[0] == nil {
            return groups.keys.sorted().map { String(groups[$0]!.count) }.joined(separator: "v")
        }
        return "\(players.count)P"
    }
    func matches(_ query: String) -> Bool {
        query.isEmpty || title.localizedCaseInsensitiveContains(query)
            || matchup.localizedCaseInsensitiveContains(query)
            || url.lastPathComponent.localizedCaseInsensitiveContains(query)
            || players.contains {
                $0.name.localizedCaseInsensitiveContains(query) || $0.civ.localizedCaseInsensitiveContains(query)
            }
    }

    init(_ url: URL) {
        self.url = url
        date = (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
        header = try? ReplayHeader.read(FileHandle(forReadingFrom: url).read(upToCount: 65536) ?? Data())
    }

    static func library() -> [Recording] {
        let folder = URL.applicationSupportDirectory.appending(
            path:
                "Feral Interactive/Age Of Empires II/VFS/User/Games/Age of Empires 2 DE")
        let profiles = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        return profiles.filter { UInt64($0.lastPathComponent) != nil }.flatMap { profile in
            (try? FileManager.default.contentsOfDirectory(
                at: profile.appending(path: "savegame"),
                includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        }.filter { $0.pathExtension.lowercased() == "aoe2record" }.map(Recording.init).sorted { $0.date > $1.date }
    }
}

struct Track: Identifiable, Sendable {
    let player: Player
    let histogram: [Int]
    let count: Int
    let resources: [EconomySample]
    let ages: [AgeAdvance]
    var id: Int { player.id }
}

struct Match: Sendable {
    let item: Recording
    let header: ReplayHeader
    let stream: CommandStream
    let tracks: [Track]
    let players: [Int: Player]
    let peak: Int
    let peakStock: Int
    let terrain: [UInt8]?
    let bin: Double
    var duration: Double { stream.duration }

    init(_ item: Recording) throws {
        let data = try Data(contentsOf: item.url, options: .mappedIfSafe)
        let header = try ReplayHeader.read(data)
        guard header.bodyOffset < data.count else { throw CocoaError(.fileReadCorruptFile) }
        let stream = try CommandStream.read(data, header: header, names: .shared)
        guard stream.duration > 0, !stream.commands.isEmpty else { throw CocoaError(.fileReadCorruptFile) }
        self.item = item
        self.header = header
        self.stream = stream
        players = Dictionary(uniqueKeysWithValues: header.players.map { ($0.id, $0) })
        terrain = try? ReplayHeader.terrain(data)
        let bin = max(1, ceil(stream.duration / 140))
        self.bin = bin
        let buckets = Int(ceil(stream.duration / bin))
        tracks = header.players.sorted { ($0.team, $0.color) < ($1.team, $1.color) }.map { player in
            var histogram = Array(repeating: 0, count: buckets)
            for c in stream.commands where c.player == player.id {
                histogram[min(Int(c.time / bin), buckets - 1)] += 1
            }
            return Track(
                player: player, histogram: histogram, count: histogram.reduce(0, +),
                resources: stream.economy.filter { $0.player == player.id },
                ages: stream.ages.filter { $0.player == player.id })
        }
        peak = max(1, tracks.compactMap { $0.histogram.max() }.max() ?? 0)
        peakStock = max(1, stream.economy.map(\.resources).max() ?? 0)
    }

    // The Feral runtime reads 4 KiB chunks. Interpolate at the center of its current buffer.
    func position(at offset: Int64) -> Double {
        let byte = Int(offset) - 2048
        let commands = stream.commands
        guard let i = commands.firstIndex(where: { $0.id > byte }) else { return duration }
        let next = commands[i]
        let prevByte = i == 0 ? header.bodyOffset : commands[i - 1].id
        let prevTime = i == 0 ? 0 : commands[i - 1].time
        let fraction = Double(max(0, byte - prevByte)) / Double(max(1, next.id - prevByte))
        return prevTime + (next.time - prevTime) * fraction
    }
}
