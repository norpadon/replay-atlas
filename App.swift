import SwiftUI
import UniformTypeIdentifiers

extension Color {
    static let sea = Color(red: 0.36, green: 0.84, blue: 0.76)
    static let gold = Color(red: 1, green: 0.79, blue: 0.39)
    static let base = Color(red: 0.068, green: 0.085, blue: 0.10)
    static let panel = Color(red: 0.106, green: 0.132, blue: 0.15)
}

extension Player {
    var tint: Color {
        let colors: [Color] = [
            .secondary, .init(red: 0.36, green: 0.62, blue: 1), .init(red: 1, green: 0.4, blue: 0.4),
            .init(red: 0.36, green: 0.83, blue: 0.42), .init(red: 1, green: 0.84, blue: 0.30),
            .cyan, .init(red: 1, green: 0.47, blue: 0.87), .init(white: 0.75), .orange,
        ]
        return colors.indices.contains(color) ? colors[color] : .secondary
    }
}

enum FollowState: String {
    case off = "Follow AoE2"
    case waiting = "Waiting for game"
    case replay = "Following replay"
    case live = "Live spectator"
}

@Observable @MainActor
final class Session {
    var library: [Recording] = []
    var selected: URL?
    var match: Match?
    var error: String?
    var scanning = false
    var follow: FollowState = .off
    var following: Bool { follow != .off }
    var time = 0.0
    var playing = false
    var rate = 1.0
    var player: Int?
    var filter: CommandKind?
    var query = ""
    var commands: [GameCommand] = []
    var revision = 0
    var selectedCommand: Int?
    var alert: String?

    func rescan() async {
        guard !scanning else { return }
        scanning = true
        var recordings = await Task.detached(priority: .userInitiated) { Recording.library() }.value
        // A recording opened from Finder can be outside the Feral library.
        if let selected, !recordings.contains(where: { $0.url == selected }),
            FileManager.default.fileExists(atPath: selected.path)
        {
            recordings.insert(Recording(selected), at: 0)
        }
        library = recordings
        scanning = false
        if !library.contains(where: { $0.url == selected }) { open(library.first?.url) }
    }

    func open(_ url: URL?) {
        let item = url.map(Recording.init)
        let snapshot = try? item.map(Match.init)
        show(snapshot, at: 0)
        if let item, snapshot == nil {
            selected = item.url
            error =
                "The file contains no recorded orders, is unfinished or uses an unsupported format.\n\(item.url.lastPathComponent)"
        }
    }

    private func show(_ snapshot: Match?, at position: Double) {
        let item = snapshot?.item
        if selected != item?.url {
            player = nil
            query = ""
            filter = nil
        }
        if let item, !library.contains(where: { $0.id == item.id }) {
            library.insert(item, at: 0)
        }
        selected = item?.url
        playing = false
        time = position
        error = nil
        match = snapshot
        applyFilters()
    }

    func applyFilters() {
        revision += 1
        let term = query.trimmingCharacters(in: .whitespaces)
        commands =
            match?.stream.commands.filter { c in
                (player == nil || player == c.player) && (filter == nil || filter == c.kind)
                    && (term.isEmpty || c.label.localizedCaseInsensitiveContains(term))
            } ?? []
        selectedCommand = nil
    }

    func seek(_ value: Double, selecting id: Int? = nil) {
        follow = .off
        playing = false
        selectedCommand = id
        time = min(max(0, value), match?.duration ?? 0)
    }

    func togglePlay() {
        follow = .off
        selectedCommand = nil
        if time >= match?.duration ?? 0 { time = 0 }
        playing.toggle()
    }

    func advance() async {
        guard playing, let match else { return }
        let start = ContinuousClock.now
        let origin = time
        while playing && !Task.isCancelled {
            let elapsed = (ContinuousClock.now - start).components
            time = min(origin + (Double(elapsed.seconds) + Double(elapsed.attoseconds) * 1e-18) * rate, match.duration)
            if time >= match.duration {
                playing = false
                return
            }
            try? await Task.sleep(for: .milliseconds(125))
        }
    }

    func followGame() async {
        guard following else { return }
        playing = false
        selectedCommand = nil
        var previous: Playback?
        while following && !Task.isCancelled {
            let playback = await Task.detached { Playback.current() }.value
            guard following && !Task.isCancelled else { return }
            if playback != previous {
                switch playback {
                case .replay(let url, let offset):
                    if selected != url || follow != .replay { open(url) }
                    if let match {
                        follow = .replay
                        time = match.position(at: offset)
                    } else {
                        follow = .waiting
                    }
                case .recording(let url, _):
                    await refreshSpectator(url)
                case nil:
                    // The final buffered orders may arrive as the descriptor closes.
                    if follow == .live, let selected { await refreshSpectator(selected) }
                    if following && !Task.isCancelled { follow = .waiting }
                }
                previous = playback
            }
            try? await Task.sleep(for: .seconds(1.5))
        }
    }

    private func refreshSpectator(_ url: URL) async {
        let item = selected == url ? match?.item : nil
        let snapshot = await Task.detached { try? Match(item ?? Recording(url)) }.value
        guard following && !Task.isCancelled else { return }
        guard let snapshot, snapshot.stream.isSpectator else {
            follow = .waiting
            return
        }
        show(snapshot, at: snapshot.duration)
        follow = snapshot.stream.isComplete ? .waiting : .live
    }

    func chooseFile() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [UTType(filenameExtension: "aoe2record")!]
        if panel.runModal() == .OK, let url = panel.url {
            follow = .off
            open(url)
        }
    }

    func export() {
        guard let match else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.commaSeparatedText]
        panel.nameFieldStringValue = "\(match.item.title) commands.csv"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        var csv = "Seconds,Clock,Color,Player,Civilization,Category,Command,X,Y\r\n"
        for c in commands {
            let p = match.players[c.player]
            let fields = [
                String(c.time), timestamp(c.time), String(p?.color ?? c.player), p?.name ?? "",
                p?.civ ?? "", c.kind.rawValue, c.label, c.x.map { String($0) } ?? "", c.y.map { String($0) } ?? "",
            ]
            csv +=
                fields.map { value in
                    let prefix = value.first.map { "=+-@\t\r".contains($0) } == true ? "'" : ""
                    return "\"" + prefix + value.replacingOccurrences(of: "\"", with: "\"\"") + "\""
                }.joined(separator: ",") + "\r\n"
        }
        do { try csv.write(to: url, atomically: true, encoding: .utf8) } catch { alert = error.localizedDescription }
    }
}

@main struct ReplayAtlas: App {
    @State private var session = Session()

    var body: some Scene {
        Window("Replay Atlas", id: "main") {
            LibraryView(session: session)
                .preferredColorScheme(.dark)
                .tint(.sea)
                .frame(minWidth: 1030, minHeight: 735)
                .onOpenURL { url in
                    if url.isFileURL && url.pathExtension.lowercased() == "aoe2record" {
                        session.follow = .off
                        session.open(url)
                    }
                }
        }
        .defaultSize(width: 1330, height: 875)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("Open Recording…", action: session.chooseFile).keyboardShortcut("o")
                Button("Refresh Library") { Task { await session.rescan() } }.keyboardShortcut("r")
                Button("Export Filtered Commands…", action: session.export)
                    .keyboardShortcut("e").disabled(session.commands.isEmpty)
            }
        }
    }
}

struct LibraryView: View {
    @Bindable var session: Session
    @State private var search = ""
    @State private var help = false
    var body: some View {
        NavigationSplitView {
            let filtered = session.library.filter { $0.matches(search) }
            VStack(spacing: 8) {
                HStack {
                    Text("Recordings").font(.title3.bold())
                    Spacer()
                    if session.scanning {
                        ProgressView().controlSize(.small)
                    } else {
                        Text(filtered.count.formatted()).monospacedDigit().foregroundStyle(.secondary)
                    }
                }.padding(.horizontal, 16)
                SearchBox(text: $search, hint: "Map, player, civ or date").padding(.horizontal, 12)
                List(
                    selection: Binding(
                        get: { session.selected },
                        set: { value in
                            if let value {
                                session.follow = .off
                                session.open(value)
                            }
                        })
                ) {
                    ForEach(filtered) { item in
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text(item.title).fontWeight(.semibold).lineLimit(1)
                                Spacer()
                                Text(item.matchup).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                            }
                            Text(item.date.formatted(.dateTime.month(.abbreviated).day().hour().minute().second()))
                                .font(.caption).monospacedDigit().foregroundStyle(.secondary)
                        }.padding(.vertical, 5).tag(item.url)
                            .help(item.url.lastPathComponent + "\n" + item.players.map(\.name).joined(separator: ", "))
                    }
                }.listStyle(.sidebar)
                HStack {
                    Button("Open…", systemImage: "folder", action: session.chooseFile)
                    Spacer()
                    Button("Refresh", systemImage: "arrow.clockwise") { Task { await session.rescan() } }
                        .labelStyle(.iconOnly).disabled(session.scanning)
                }.padding(.horizontal, 14).padding(.bottom, 14).buttonStyle(.borderless)
            }.padding(.top, 8).navigationSplitViewColumnWidth(min: 218, ideal: 248, max: 370)
        } detail: {
            Group {
                if let match = session.match {
                    Review(session: session, match: match).id(match.item.url)
                } else if session.scanning {
                    ProgressView("Reading replay headers…")
                } else {
                    ContentUnavailableView {
                        Label(
                            session.error == nil ? "Open a Mac recording" : "No readable commands",
                            systemImage: "film.stack")
                    } description: {
                        Text(session.error ?? "Choose an AoE2 Definitive Edition .aoe2record file.")
                    } actions: {
                        Button("Open Recording…", action: session.chooseFile)
                    }
                }
            }.frame(maxWidth: .infinity, maxHeight: .infinity).background(Color.base)
                .navigationTitle("Replay Atlas")
                .toolbar {
                    ToolbarItemGroup {
                        Button {
                            session.follow = session.following ? .off : .waiting
                        } label: {
                            HStack {
                                Image(systemName: session.following ? "link.circle.fill" : "link")
                                Text(session.follow.rawValue)
                            }
                            .foregroundStyle(session.following ? Color.sea : .primary)
                        }.help(
                            "Follow a saved replay or a live match you are spectating in AoE2. Click again to disconnect."
                        )
                        Button("Reveal recording", systemImage: "folder") {
                            if let url = session.selected { NSWorkspace.shared.activateFileViewerSelecting([url]) }
                        }.disabled(session.selected == nil)
                        Button("Export filtered commands", systemImage: "square.and.arrow.up", action: session.export)
                            .disabled(session.commands.isEmpty)
                        Button("How to use Replay Atlas", systemImage: "questionmark.circle") { help.toggle() }
                            .popover(isPresented: $help) { QuickHelp() }
                    }
                }.toolbarRole(.automatic)
        }
        .task { await session.rescan() }
        .task(id: session.following) { await session.followGame() }
        .task(id: session.playing ? session.rate : 0) { await session.advance() }
        .alert("Export failed", isPresented: Binding(get: { session.alert != nil }, set: { _ in session.alert = nil }))
        {
            Button("OK") {}
        } message: {
            Text(session.alert ?? "")
        }
    }
}

struct SearchBox: View {
    @Binding var text: String
    var hint: String
    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField(hint, text: $text).textFieldStyle(.plain)
            if !text.isEmpty {
                Button {
                    text = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                }.buttonStyle(.plain)
            }
        }.padding(.horizontal, 9).frame(height: 29).background(
            .white.opacity(0.065), in: RoundedRectangle(cornerRadius: 8))
    }
}

struct QuickHelp: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Review a match").font(.title2.bold())
            Text(
                "Pick a recording or press ⌘O. Click a player to isolate their orders. Drag across the timeline to seek, or click a command to locate it on the map."
            )
            Text(
                "Bars count commands per interval. Diamonds mark recorded age completions. Research entries show when the order was issued. Stockpile estimates combine all four resources from replay checksums."
            )
            Text(
                "Choose Follow AoE2 while spectating a match or playing a replay in the native Mac game. Live spectator follows the latest recorded orders in batches, with the game's spectator delay and extra buffering. Replay times are approximate. Seeking here disconnects without controlling AoE2."
            )
            Text("⌘R refreshes your library. ⌘E exports the filtered orders as CSV. All analysis stays on this Mac.")
                .foregroundStyle(.secondary)
        }.frame(width: 345).fixedSize(horizontal: false, vertical: true).padding(22)
    }
}
