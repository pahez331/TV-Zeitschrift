import SwiftUI

struct ProgrammView: View {
    @EnvironmentObject var store: EPGStore
    @Binding var detail: Programme?
    @State private var showTimePicker = false
    @State private var showChannels = false
    @State private var showMenu = false
    @State private var singleChannel: Channel?

    var body: some View {
        NavigationStack {
            ZStack(alignment: .top) {
                AppBackground()
                ScrollView {
                    LazyVStack(spacing: 10) {
                        TimeChips(showPicker: $showTimePicker)
                            .padding(.bottom, 4)
                        if store.channels.isEmpty {
                            EmptyEPG()
                        }
                        ForEach(store.channels) { ch in
                            ChannelRow(channel: ch, detail: $detail) { singleChannel = ch }
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.bottom, 24)
                }
                .refreshable { await store.refresh() }
                StatusBanner().padding(.horizontal, 16).padding(.top, 70)
            }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { showMenu = true } label: { Image(systemName: "line.3.horizontal") }
                }
                ToolbarItem(placement: .principal) {
                    Button { showTimePicker = true } label: {
                        VStack(spacing: 0) {
                            HStack(spacing: 4) {
                                Text(Fmt.dayName(store.shownTime)).foregroundStyle(Theme.text)
                                Text(store.shownTime.hm).foregroundStyle(Theme.pink)
                                    .contentTransition(.numericText())
                            }
                            .font(.headline)
                            Text("\(store.channels.count) Sender").font(.caption).foregroundStyle(Theme.muted)
                        }
                    }
                    .buttonStyle(.plain)
                }
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button { showChannels = true } label: { Image(systemName: "tv") }
                }
            }
            .toolbarBackground(.ultraThinMaterial, for: .navigationBar)
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(item: $singleChannel) { ch in
                ChannelDayView(channel: ch, detail: $detail)
            }
            .sheet(isPresented: $showTimePicker) { TimePickerSheet().presentationDetents([.medium]) }
            .sheet(isPresented: $showChannels) {
                ChannelPickerSheet { ch in
                    showChannels = false
                    singleChannel = ch
                }
            }
            .sheet(isPresented: $showMenu) { MenuView() }
        }
    }
}

// MARK: - Zeitauswahl

struct TimeChips: View {
    @EnvironmentObject var store: EPGStore
    @Binding var showPicker: Bool

    private func at(_ h: Int, _ m: Int) -> Date {
        let base: Date
        if case .at(let d) = store.timeMode { base = d } else { base = Date() }
        var date = Calendar.current.date(bySettingHour: h, minute: m, second: 0, of: base) ?? base
        if h < 5 { date = Calendar.current.date(byAdding: .day, value: 1, to: date) ?? date }
        return date
    }

    private func isAt(_ h: Int, _ m: Int) -> Bool {
        guard store.syncTime == nil, case .at(let d) = store.timeMode else { return false }
        let c = Calendar.current.dateComponents([.hour, .minute], from: d)
        return c.hour == h && c.minute == m
    }

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                Chip(title: "Jetzt", icon: "dot.radiowaves.left.and.right", active: store.timeMode == .now && store.syncTime == nil) {
                    withAnimation { store.timeMode = .now }
                }
                Chip(title: "20:15", active: isAt(20, 15)) { withAnimation { store.timeMode = .at(at(20, 15)) } }
                Chip(title: "22:00", active: isAt(22, 0)) { withAnimation { store.timeMode = .at(at(22, 0)) } }
                Chip(title: "Nacht", icon: "moon.fill", active: isAt(0, 0)) { withAnimation { store.timeMode = .at(at(0, 0)) } }
                Chip(title: "Andere Zeit", icon: "clock", active: false) { showPicker = true }
            }
            .padding(.vertical, 6)
        }
    }
}

struct TimePickerSheet: View {
    @EnvironmentObject var store: EPGStore
    @Environment(\.dismiss) private var dismiss
    @State private var date = Date()

    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(store.availableDays, id: \.self) { d in
                            Chip(title: Fmt.dayName(d), active: Calendar.current.isDate(d, inSameDayAs: date)) {
                                let t = Calendar.current.dateComponents([.hour, .minute], from: date)
                                date = Calendar.current.date(bySettingHour: t.hour ?? 20, minute: t.minute ?? 15, second: 0, of: d) ?? d
                            }
                        }
                    }
                    .padding(.horizontal)
                }
                DatePicker("Uhrzeit", selection: $date, displayedComponents: .hourAndMinute)
                    .datePickerStyle(.wheel)
                    .labelsHidden()
                    .environment(\.locale, Locale(identifier: "de_DE"))
                Spacer()
            }
            .padding(.top, 8)
            .navigationTitle("Zeitpunkt")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Jetzt") { store.timeMode = .now; dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Anzeigen") { store.timeMode = .at(date); dismiss() }.bold()
                }
            }
            .onAppear { date = store.refTime }
        }
    }
}

// MARK: - Senderzeile (wischbar wie bei Klack)

struct ChannelRow: View {
    @EnvironmentObject var store: EPGStore
    let channel: Channel
    @Binding var detail: Programme?
    var openChannel: () -> Void
    @State private var pos: String?

    private var items: [Programme] { store.lineup(on: channel.id, at: store.refTime, count: 10) }

    /// Sendung, die zur gemeinsamen (gewischten) Zeit läuft
    private func target() -> String? {
        let list = items
        let t = store.shownTime
        return (list.first { $0.isRunning(at: t) } ?? list.first { $0.start >= t } ?? list.last)?.id
    }

    var body: some View {
        let ref = store.refTime
        let list = items
        Group {
            if list.isEmpty {
                HStack(spacing: 12) {
                    ChannelLogo(channel: channel, size: 40)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(channel.name).font(.headline)
                        Text("Keine Programmdaten").font(.subheadline).foregroundStyle(Theme.muted)
                    }
                    Spacer()
                }
                .padding(10)
                .glass(18)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: 10) {
                        ForEach(Array(list.enumerated()), id: \.element.id) { idx, p in
                            ProgrammeCard(programme: p, channel: channel, ref: ref,
                                          next: idx + 1 < list.count ? list[idx + 1] : store.next(after: p),
                                          openChannel: openChannel)
                                .containerRelativeFrame(.horizontal) { w, _ in w - 26 }
                                .onTapGesture { detail = p }
                        }
                    }
                    .scrollTargetLayout()
                }
                .scrollTargetBehavior(.viewAligned)
                .scrollClipDisabled()
                .scrollPosition(id: $pos, anchor: .leading)
                .onAppear { pos = target() }
                .onChange(of: store.syncTime) { _, _ in
                    let t = target()
                    if t != pos { withAnimation(.snappy) { pos = t } }
                }
                .onChange(of: list.first?.id) { _, _ in pos = target() }
                .onChange(of: pos) { _, new in
                    // Nur auf echtes Wischen reagieren, nicht auf das Mitlaufen
                    guard let new, new != target(), !store.isFollowerMoving(channel.id),
                          let p = list.first(where: { $0.id == new }) else { return }
                    store.markSync(origin: channel.id)
                    withAnimation(.snappy) {
                        store.syncTime = (p.id == list.first?.id) ? nil : p.start
                    }
                }
            }
        }
    }
}

struct ProgrammeCard: View {
    @EnvironmentObject var store: EPGStore
    let programme: Programme
    let channel: Channel
    let ref: Date
    let next: Programme?
    var openChannel: () -> Void = {}

    var body: some View {
        let running = programme.isRunning(at: ref)
        HStack(spacing: 0) {
            ZStack(alignment: .topLeading) {
                ProgrammeImage(programme: programme, channel: channel)
                    .frame(width: 96)
                    .frame(maxHeight: .infinity)
                Button(action: openChannel) {
                    ChannelLogo(channel: channel, size: 26)
                        .shadow(color: .black.opacity(0.4), radius: 4, y: 2)
                }
                .buttonStyle(.plain)
                .padding(6)
            }
            .frame(width: 96)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(channel.name).font(.caption2.weight(.bold)).foregroundStyle(Theme.dim).lineLimit(1)
                    Text("\(programme.start.hm)–\(programme.stop.hm)")
                        .font(.caption2.weight(.semibold).monospacedDigit())
                        .foregroundStyle(Theme.pink)
                    Spacer(minLength: 0)
                    if store.hasReminder(programme) || store.isFollowed(programme.title) {
                        Image(systemName: "bell.fill").font(.caption2).foregroundStyle(Theme.amber)
                    } else if store.isWatched(programme) {
                        Image(systemName: "bookmark.fill").font(.caption2).foregroundStyle(Theme.cyan)
                    }
                }
                Text(programme.title)
                    .font(Theme.display(16))
                    .foregroundStyle(Theme.text)
                    .lineLimit(1)
                Text(programme.genreLine)
                    .font(.caption2)
                    .foregroundStyle(Theme.muted)
                    .lineLimit(1)
                Spacer(minLength: 0)
                if running {
                    HStack(spacing: 8) {
                        ProgressLine(value: programme.progress(at: ref), height: 3)
                        Text("noch \(Fmt.minutes(programme.stop.timeIntervalSince(ref)))")
                            .font(.caption2.weight(.medium).monospacedDigit())
                            .foregroundStyle(Theme.muted)
                            .fixedSize()
                    }
                } else if programme.start > ref {
                    Text("in \(Fmt.minutes(programme.start.timeIntervalSince(ref)))")
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(Theme.muted)
                }
                if let next {
                    Text("Danach \(next.start.hm): \(next.title)")
                        .font(.caption2)
                        .foregroundStyle(Theme.dim)
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(height: 104)
        .glass(18)
        .contentShape(Rectangle())
    }
}

// MARK: - Ein Sender, ganzer Tag

struct ChannelDayView: View {
    @EnvironmentObject var store: EPGStore
    let channel: Channel
    @Binding var detail: Programme?
    @State private var day = Date()

    var body: some View {
        ZStack {
            AppBackground()
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(spacing: 10) {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(store.availableDays, id: \.self) { d in
                                    Chip(title: Fmt.dayName(d), active: Calendar.current.isDate(d, inSameDayAs: day)) { day = d }
                                }
                            }
                        }
                        if let url = LiveLinks.url(for: channel) {
                            Link(destination: url) {
                                Label("Live im Netz schauen", systemImage: "play.circle.fill")
                                    .font(.subheadline.weight(.semibold))
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 10)
                                    .glass(14)
                            }
                        }
                        let list = store.day(on: channel.id, day)
                        if list.isEmpty {
                            Text("Für diesen Tag liegen keine Daten vor.").foregroundStyle(Theme.muted).padding(.top, 40)
                        }
                        ForEach(list) { p in
                            ListRow(programme: p, showChannel: false, showDesc: true)
                                .id(p.id)
                                .onTapGesture { detail = p }
                        }
                    }
                    .padding(14)
                }
                .onAppear {
                    if let cur = store.programme(on: channel.id, at: Date()) {
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { proxy.scrollTo(cur.id, anchor: .top) }
                    }
                }
            }
        }
        .navigationTitle(channel.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) { ChannelLogo(channel: channel, size: 30) }
        }
    }
}

/// Kompakte Listenzeile (Senderansicht, Suche, Genre, Tipps)
struct ListRow: View {
    @EnvironmentObject var store: EPGStore
    let programme: Programme
    var showChannel = true
    var showDay = false
    /// Vorschautext in voller Länge zeigen
    var showDesc = false

    var body: some View {
        let now = store.now
        let running = programme.isRunning(at: now)
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                if showDay {
                    Text(Fmt.dayName(programme.start)).font(.caption2.weight(.semibold)).foregroundStyle(Theme.muted)
                }
                Text(programme.start.hm)
                    .font(.system(.headline, design: .rounded).monospacedDigit())
                    .foregroundStyle(running ? Theme.pink : Theme.text)
                if showChannel {
                    ChannelLogo(channel: store.channel(programme.channelID), size: 28).padding(.top, 4)
                }
            }
            .frame(width: 52, alignment: .leading)

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(programme.title).font(.headline).foregroundStyle(Theme.text).lineLimit(2)
                    if programme.isTip { Image(systemName: "star.fill").font(.caption2).foregroundStyle(Theme.amber) }
                    if store.hasReminder(programme) || store.isFollowed(programme.title) { Image(systemName: "bell.fill").font(.caption2).foregroundStyle(Theme.amber) }
                }
                if let s = programme.subtitle {
                    Text(s).font(.subheadline).foregroundStyle(Theme.dim).lineLimit(1)
                }
                Text(showChannel ? "\(store.channel(programme.channelID)?.name ?? "") · \(programme.genreLine)" : programme.genreLine)
                    .font(.caption).foregroundStyle(Theme.muted).lineLimit(1)
                if showDesc, let d = programme.desc {
                    Text(d).font(.subheadline).foregroundStyle(Theme.dim)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 2)
                }
                if running { ProgressLine(value: programme.progress(at: now), height: 3).padding(.top, 4) }
            }
            Spacer(minLength: 0)
            if programme.image != nil {
                ProgrammeImage(programme: programme, channel: store.channel(programme.channelID))
                    .frame(width: 84, height: 56)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
        }
        .padding(12)
        .glass(18)
        .opacity(programme.stop < now ? 0.5 : 1)
        .contentShape(Rectangle())
    }
}
