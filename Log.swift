import SwiftUI

extension CommandKind {
    var icon: String {
        switch self {
        case .build: "hammer"
        case .train: "person.badge.plus"
        case .research: "book"
        case .move: "arrow.up.right"
        case .military: "shield"
        case .economy: "chart.bar"
        case .other: "ellipsis"
        }
    }
}

extension Session {
    var focused: GameCommand? {
        if let selectedCommand { return commands.first { $0.id == selectedCommand } }
        return commands.last { $0.time <= time }
    }
}

struct CommandLog: View {
    @Bindable var session: Session
    let match: Match
    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Command log").font(.headline)
                Text(session.commands.count.formatted()).monospacedDigit().font(.callout).foregroundStyle(.secondary)
                Spacer()
                if session.player != nil || session.filter != nil || !session.query.isEmpty {
                    Button("Reset") {
                        session.filter = nil
                        session.player = nil
                        session.query = ""
                    }
                    .buttonStyle(.borderless)
                }
            }.padding(.bottom, 8)
            HStack(spacing: 8) {
                SearchBox(text: $session.query, hint: "Find an order")
                Picker("Player", selection: $session.player) {
                    Text("All players").tag(nil as Int?)
                    ForEach(match.tracks) { track in Text(track.player.name).tag(Optional(track.id)) }
                }.labelsHidden().frame(width: 124)
                Picker("Category", selection: $session.filter) {
                    Text("All types").tag(nil as CommandKind?)
                    ForEach(CommandKind.allCases, id: \.self) { type in
                        Text(type.rawValue.capitalized).tag(Optional(type))
                    }
                }.labelsHidden().frame(width: 100)
            }.padding(.bottom, 10)
            Divider()
            let active = session.focused?.id
            if session.commands.isEmpty {
                ContentUnavailableView("No matching orders", systemImage: "line.3.horizontal.decrease.circle")
            } else {
                OrdersTable(
                    session: session, match: match, commands: session.commands,
                    current: active, revision: session.revision)
            }
        }.padding(14).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .background(Color.panel, in: RoundedRectangle(cornerRadius: 14))
    }
}

private struct OrdersTable: NSViewRepresentable {
    let session: Session
    let match: Match
    let commands: [GameCommand]
    let current: Int?
    let revision: Int

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSScrollView()
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        let table = NSTableView()
        table.headerView = nil
        table.backgroundColor = .clear
        table.style = .plain
        table.focusRingType = .none
        table.rowHeight = 28
        table.intercellSpacing = .zero
        table.selectionHighlightStyle = .none
        let column = NSTableColumn(identifier: .init("command"))
        column.resizingMask = .autoresizingMask
        table.addTableColumn(column)
        table.columnAutoresizingStyle = .uniformColumnAutoresizingStyle
        table.dataSource = context.coordinator
        table.delegate = context.coordinator
        table.target = context.coordinator
        table.action = #selector(Coordinator.pick(_:))
        scroll.documentView = table
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        let table = scroll.documentView as! NSTableView
        let controller = context.coordinator
        let reload = controller.source.revision != revision
        controller.source = self
        let previous = controller.highlighted
        let index = current.flatMap { id in commands.firstIndex { $0.id == id } }
        controller.highlighted = index
        if reload { table.reloadData() }
        if reload || previous != index {
            if !reload {
                let changed = IndexSet([previous, index].compactMap { $0 })
                table.reloadData(forRowIndexes: changed, columnIndexes: [0])
            }
            if let index {
                let visible = table.rows(in: table.visibleRect)
                if !NSLocationInRange(index, visible) || index == NSMaxRange(visible) - 1 {
                    table.scrollRowToVisible(min(commands.count - 1, index + max(0, visible.length / 2)))
                    table.scrollRowToVisible(index)
                }
            } else if !commands.isEmpty {
                table.scrollRowToVisible(0)
            }
        }
    }

    @MainActor final class Coordinator: NSObject, NSTableViewDataSource, NSTableViewDelegate {
        var source: OrdersTable
        var highlighted: Int?
        init(_ source: OrdersTable) { self.source = source }
        func numberOfRows(in tableView: NSTableView) -> Int { source.commands.count }
        @objc func pick(_ table: NSTableView) {
            guard table.clickedRow >= 0 else { return }
            let command = source.commands[table.clickedRow]
            source.session.seek(command.time, selecting: command.id)
        }
        func tableView(_ table: NSTableView, viewFor column: NSTableColumn?, row: Int) -> NSView? {
            let command = source.commands[row]
            let view = CommandRow(
                command: command, player: source.match.players[command.player], active: row == highlighted)
            let id = NSUserInterfaceItemIdentifier("order")
            if let cell = table.makeView(withIdentifier: id, owner: nil) as? NSHostingView<CommandRow> {
                cell.rootView = view
                return cell
            }
            let cell = NSHostingView(rootView: view)
            cell.identifier = id
            cell.sizingOptions = []
            return cell
        }
    }
}

private struct CommandRow: View {
    let command: GameCommand
    let player: Player?
    let active: Bool
    var body: some View {
        HStack(spacing: 7) {
            Text(timestamp(command.time)).font(.system(size: 11, design: .monospaced))
                .foregroundStyle(active ? Color.white : .secondary).frame(width: 43, alignment: .leading)
            Circle().fill(player?.tint ?? Color.secondary).frame(width: 7, height: 7)
            Text(player?.name ?? "Player \(command.player)").fontWeight(.medium).frame(width: 100, alignment: .leading)
            Image(systemName: command.kind.icon).foregroundStyle(command.age == nil ? Color.secondary : .gold).frame(
                width: 16)
            Text(command.label).foregroundStyle(command.age == nil ? Color.primary : .gold)
            Spacer(minLength: 0)
            if let x = command.x, let y = command.y {
                Text(String(format: "%.0f, %.0f", x, y)).monospacedDigit().font(.caption).foregroundStyle(.secondary)
            }
        }.font(.system(size: 12)).lineLimit(1).padding(.horizontal, 6).frame(height: 28)
            .background(active ? Color.sea.opacity(0.18) : .clear, in: RoundedRectangle(cornerRadius: 5))
            .contentShape(Rectangle()).help((player?.name ?? "") + " · " + command.label)
    }
}

struct Inspector: View {
    @Bindable var session: Session
    let match: Match
    @State private var ages = false
    var body: some View {
        VStack(spacing: 7) {
            Picker("Detail", selection: $ages) {
                Text("Order map").tag(false)
                Text("Age times").tag(true)
            }.pickerStyle(.segmented).labelsHidden()
            if ages {
                milestones
            } else {
                let focus = session.focused
                Text("Last 60 seconds · \(match.header.dimension) × \(match.header.dimension) tiles")
                    .font(.caption).foregroundStyle(.secondary)
                OrderMap(match: match, commands: session.commands, time: session.time, focused: focus)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                Divider()
                if let focus, let p = match.players[focus.player] {
                    HStack {
                        Text(p.name).foregroundStyle(p.tint)
                        Spacer()
                        Text(timestamp(focus.time)).monospacedDigit().foregroundStyle(.secondary)
                    }.font(.callout.bold()).lineLimit(1)
                    Text(focus.label).frame(maxWidth: .infinity, alignment: .leading).lineLimit(1)
                } else {
                    Text("Choose a command or drag the timeline.").font(.callout)
                        .foregroundStyle(.secondary).frame(height: 38)
                }
            }
        }.padding(14).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .background(Color.panel, in: RoundedRectangle(cornerRadius: 14))
    }

    private var milestones: some View {
        let labels = ["Feudal", "Castle", "Imperial"]
        return VStack(spacing: 7) {
            Text("Click a recorded age time to jump there.").font(.caption).foregroundStyle(.secondary)
            HStack(spacing: 2) {
                Spacer()
                ForEach(labels, id: \.self) { label in Text(label).frame(width: 46) }
            }.font(.caption).foregroundStyle(.secondary)
            ScrollView {
                VStack(spacing: 7) {
                    ForEach(match.tracks) { track in
                        HStack(spacing: 2) {
                            Text(track.player.name).foregroundStyle(track.player.tint).lineLimit(1)
                            Spacer(minLength: 1)
                            ForEach(labels, id: \.self) { label in
                                if let event = track.ages.first(where: { $0.age == label }) {
                                    Button(timestamp(event.time)) { session.seek(event.time) }
                                        .buttonStyle(.plain).monospacedDigit().frame(width: 46)
                                } else {
                                    Text("–").foregroundStyle(.secondary).frame(width: 46)
                                }
                            }
                        }.font(.system(size: 12))
                    }
                }
            }
        }.padding(.top, 4)
    }
}
