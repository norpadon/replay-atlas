import SwiftUI

struct Review: View {
    @Bindable var session: Session
    let match: Match
    @State private var stocks = false
    var body: some View {
        VStack(spacing: 14) {
            HStack(spacing: 16) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 9) {
                        Text(match.item.title).font(.system(size: 23, weight: .semibold, design: .rounded)).lineLimit(1)
                        Text(match.item.matchup).font(.callout.bold()).foregroundStyle(Color.sea)
                        if session.follow == .live {
                            Label("LIVE", systemImage: "dot.radiowaves.left.and.right")
                                .font(.caption.bold()).foregroundStyle(Color.sea)
                                .help("The newest commands recorded by AoE2. Updates arrive in batches.")
                        } else if !match.stream.isComplete {
                            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Color.gold)
                                .help("No end-of-game record. This timeline may be incomplete.")
                        }
                    }
                    Text(
                        match.item.date.formatted(date: .abbreviated, time: .shortened)
                            + "   ·   Build \(match.header.build)   ·   \(match.stream.commands.count.formatted()) orders"
                    )
                    .font(.callout).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer()
                transport
            }
            VStack(spacing: 8) {
                HStack(spacing: 14) {
                    Picker("Metric", selection: $stocks) {
                        Text("Commands").tag(false)
                        Text("Stockpile").tag(true)
                    }.labelsHidden().pickerStyle(.segmented).frame(width: 201)
                    Text(stocks ? "Combined resources · estimate" : "Orders per \(Int(match.bin))s")
                        .foregroundStyle(.secondary).lineLimit(1)
                    Spacer()
                    HStack(spacing: 4) {
                        Image(systemName: "diamond.fill").font(.caption2).foregroundStyle(Color.gold)
                        Text("Age reached")
                    }.foregroundStyle(.secondary)
                    Button("All players") { session.player = nil }.disabled(session.player == nil).buttonStyle(
                        .borderless)
                }.font(.callout)
                HStack(alignment: .top, spacing: 14) {
                    VStack(spacing: 0) {
                        ForEach(match.tracks) { track in
                            playerButton(track).frame(height: rowHeight)
                        }
                    }.frame(width: 201)
                    Timeline(
                        match: match, stocks: stocks, row: rowHeight, time: session.time, player: session.player,
                        seek: { session.seek($0) })
                }
            }.padding(14).background(Color.panel, in: RoundedRectangle(cornerRadius: 14))
            HStack(alignment: .top, spacing: 14) {
                CommandLog(session: session, match: match)
                Inspector(session: session, match: match).frame(minWidth: 245, idealWidth: 310, maxWidth: 350)
            }.frame(maxHeight: .infinity)
        }
        .padding(.horizontal, 18).padding(.top, 6).padding(.bottom, 16)
        .onChange(of: session.player) { session.applyFilters() }
        .onChange(of: session.filter) { session.applyFilters() }
        .onChange(of: session.query) { session.applyFilters() }
    }

    private var rowHeight: CGFloat { match.tracks.count > 6 ? 33 : 40 }

    private var transport: some View {
        HStack(spacing: 11) {
            Button("Back 10 seconds", systemImage: "gobackward.10") { session.seek(session.time - 10) }
            Button(action: session.togglePlay) {
                Image(systemName: session.playing ? "pause.circle.fill" : "play.circle.fill")
                    .font(.system(size: 33)).foregroundStyle(Color.sea)
            }.help("Play or pause the command timeline")
            Button("Forward 10 seconds", systemImage: "goforward.10") { session.seek(session.time + 10) }
            HStack(spacing: 4) {
                Text((session.follow == .replay ? "≈ " : "") + timestamp(session.time)).foregroundStyle(
                    Color.gold)
                if session.follow != .live { Text("/ " + timestamp(match.duration)).foregroundStyle(.secondary) }
            }.font(.system(size: 14, weight: .medium, design: .monospaced))
            Picker("Rate", selection: $session.rate) {
                ForEach([1.0, 2, 4, 8, 16], id: \.self) { Text("\(Int($0))×").tag($0) }
            }.labelsHidden().frame(width: 62)
        }.buttonStyle(.plain).labelStyle(.iconOnly).font(.system(size: 17))
    }

    private func playerButton(_ track: Track) -> some View {
        let p = track.player
        let active = session.player == p.id
        return Button {
            session.player = active ? nil : p.id
        } label: {
            HStack(spacing: 8) {
                Text("\(p.color)").font(.system(size: 11, weight: .bold, design: .rounded))
                    .frame(width: 22, height: 22).background(p.tint, in: RoundedRectangle(cornerRadius: 6))
                    .foregroundStyle(.black)
                VStack(alignment: .leading, spacing: 0) {
                    Text(p.name).font(.system(size: 12.5, weight: .semibold))
                    Text((p.team > 0 ? "T\(p.team) · " : "") + p.civ).font(.system(size: 10.5)).foregroundStyle(
                        .secondary)
                }.lineLimit(1)
                Spacer(minLength: 1)
                Text(
                    stocks
                        ? (track.resources.last { $0.time <= session.time }?.resources.formatted() ?? "–")
                        : track.count.formatted()
                )
                .monospacedDigit().font(.caption).foregroundStyle(p.tint)
            }.padding(.horizontal, 5).frame(maxHeight: .infinity).contentShape(Rectangle())
                .background(active ? p.tint.opacity(0.14) : Color.clear, in: RoundedRectangle(cornerRadius: 6))
        }.buttonStyle(.plain).opacity(active || session.player == nil ? 1 : 0.62)
            .help("Filter commands by \(p.name) · \(p.civ)")
    }
}

private struct Timeline: View {
    let match: Match
    let stocks: Bool
    let row: CGFloat
    let time: Double
    let player: Int?
    let seek: (Double) -> Void
    @State private var hover: CGPoint?
    private var height: CGFloat { row * CGFloat(match.tracks.count) }

    var body: some View {
        GeometryReader { frame in
            let width = frame.size.width
            let x = width * time / match.duration
            ZStack(alignment: .topLeading) {
                Canvas { ctx, size in
                    for division in 0...6 {
                        let fraction = Double(division) / 6
                        let mark = size.width * fraction
                        ctx.fill(
                            Path(CGRect(x: mark, y: 0, width: 1, height: height)), with: .color(.white.opacity(0.085)))
                        let tick = Text(timestamp(match.duration * fraction)).font(.caption.monospacedDigit())
                            .foregroundColor(.secondary)
                        ctx.draw(
                            tick, at: CGPoint(x: mark, y: height + 12),
                            anchor: division == 0 ? .leading : division == 6 ? .trailing : .center)
                    }
                    for (index, track) in match.tracks.enumerated() {
                        let y = row * Double(index)
                        let bottom = y + row - 4
                        let tint = track.player.tint.opacity(player == nil || track.id == player ? 1 : 0.28)
                        ctx.fill(
                            Path(CGRect(x: 0, y: y + row - 1, width: size.width, height: 1)),
                            with: .color(.white.opacity(0.055)))
                        if stocks {
                            var path = Path()
                            for (i, sample) in track.resources.enumerated() {
                                let point = CGPoint(
                                    x: size.width * sample.time / match.duration,
                                    y: bottom - (row - 8) * Double(sample.resources) / Double(match.peakStock))
                                if i == 0 { path.move(to: point) } else { path.addLine(to: point) }
                            }
                            ctx.stroke(path, with: .color(tint), lineWidth: 1.6)
                        } else {
                            let w = size.width * match.bin / match.duration
                            var bars = Path()
                            for (i, n) in track.histogram.enumerated() where n > 0 {
                                let h = max(2, (row - 7) * Double(n) / Double(match.peak))
                                let start = Double(i) * w
                                bars.addRect(
                                    CGRect(
                                        x: start, y: bottom - h, width: min(max(w - 0.9, 1), size.width - start),
                                        height: h))
                            }
                            ctx.fill(
                                bars,
                                with: .linearGradient(
                                    Gradient(colors: [tint, tint.opacity(0.54)]),
                                    startPoint: CGPoint(x: 0, y: y + 4), endPoint: CGPoint(x: 0, y: bottom)))
                        }
                        for milestone in track.ages {
                            let mid = CGPoint(x: size.width * milestone.time / match.duration, y: y + row * 0.40)
                            var gem = Path()
                            gem.move(to: CGPoint(x: mid.x, y: mid.y - 6))
                            gem.addLine(to: CGPoint(x: mid.x + 5, y: mid.y))
                            gem.addLine(to: CGPoint(x: mid.x, y: mid.y + 6))
                            gem.addLine(to: CGPoint(x: mid.x - 5, y: mid.y))
                            gem.closeSubpath()
                            ctx.stroke(gem, with: .color(.base), lineWidth: 2.5)
                            ctx.fill(gem, with: .color(.gold))
                        }
                    }
                }
                Rectangle().fill(Color.white.opacity(0.86)).frame(width: 1.5, height: height).offset(x: x)
                Circle().fill(.white).frame(width: 7, height: 7).offset(x: x - 3, y: -2)
                if let hover, width > 0 {
                    let seconds = hover.x / width * match.duration
                    let index = min(match.tracks.count - 1, max(0, Int(hover.y / row)))
                    let ages = match.tracks[index].ages
                    let near = ages.first { abs($0.time - seconds) < match.duration * 7 / width }
                    let label = near.map { "\($0.age) · \(timestamp($0.time))" } ?? timestamp(seconds)
                    Rectangle().fill(Color.gold.opacity(0.52)).frame(width: 1, height: height).offset(x: hover.x)
                    Text(label).font(.caption.bold().monospacedDigit()).foregroundStyle(Color.gold)
                        .padding(.vertical, 4).frame(width: 116).background(.black.opacity(0.93), in: Capsule())
                        .offset(
                            x: min(width - 116, max(0, hover.x - 58)), y: hover.y < 30 ? hover.y + 12 : hover.y - 28
                        )
                        .allowsHitTesting(false)
                }
            }.contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0).onChanged { event in
                        if width > 0 { seek(event.location.x / width * match.duration) }
                    }
                )
                .onContinuousHover { phase in
                    switch phase {
                    case .active(let point): hover = point
                    case .ended: hover = nil
                    }
                }
                .accessibilityLabel("Replay timeline at \(timestamp(time))")
        }.frame(height: height + 19)
    }
}
