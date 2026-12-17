import SwiftUI

struct TippsView: View {
    @EnvironmentObject var store: EPGStore
    @Binding var detail: Programme?
    @State private var day = Date()

    private var primetime: [Programme] {
        guard let a = Calendar.current.date(bySettingHour: 20, minute: 0, second: 0, of: day),
              let b = Calendar.current.date(bySettingHour: 20, minute: 31, second: 0, of: day) else { return [] }
        let list = store.channels.compactMap { ch in
            store.programmes(for: ch.id).first { $0.start >= a && $0.start < b }
                ?? store.programmes(for: ch.id).first { $0.isRunning(at: a.addingTimeInterval(15 * 60)) }
        }
        return list
    }

    private var films: [Programme] {
        let (s, e) = store.tvDay(day)
        let from = Calendar.current.isDateInToday(day) ? max(s, store.now.addingTimeInterval(-20 * 60)) : s
        return store.allProgrammes
            .filter { $0.genre == .film && $0.start >= from && $0.start < e && $0.duration >= 70 * 60 }
            .sorted { ($0.isTip ? 0 : 1, $0.start) < ($1.isTip ? 0 : 1, $1.start) }
    }

    private var runningFilms: [Programme] {
        let now = store.now
        return store.channels.compactMap { store.programme(on: $0.id, at: now) }.filter { $0.genre == .film || $0.isTip }
    }

    var body: some View {
        NavigationStack {
            ZStack(alignment: .top) {
                AppBackground()
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(store.availableDays, id: \.self) { d in
                                    Chip(title: Fmt.dayName(d), active: Calendar.current.isDate(d, inSameDayAs: day)) { day = d }
                                }
                            }
                        }

                        if store.channels.isEmpty { EmptyEPG() }

                        if Calendar.current.isDateInToday(day), !runningFilms.isEmpty {
                            SectionLabel(text: "Läuft gerade")
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 12) {
                                    ForEach(runningFilms) { p in PosterCard(programme: p).onTapGesture { detail = p } }
                                }
                            }
                            .scrollClipDisabled()
                        }

                        if !primetime.isEmpty {
                            SectionLabel(text: "\(Fmt.dayName(day)) um 20:15")
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 12) {
                                    ForEach(primetime) { p in PosterCard(programme: p).onTapGesture { detail = p } }
                                }
                            }
                            .scrollClipDisabled()
                        }

                        if !films.isEmpty {
                            SectionLabel(text: "Spielfilme \(Fmt.dayName(day).lowercased() == "heute" ? "heute" : "am " + Fmt.dayName(day))")
                            LazyVStack(spacing: 10) {
                                ForEach(films) { p in ListRow(programme: p).onTapGesture { detail = p } }
                            }
                        }

                        if !store.watchlist.isEmpty {
                            SectionLabel(text: "Meine Merkliste")
                            LazyVStack(spacing: 10) {
                                ForEach(store.watchlist) { p in ListRow(programme: p, showDay: true).onTapGesture { detail = p } }
                            }
                        }
                    }
                    .padding(14)
                }
                StatusBanner().padding(.horizontal, 16).padding(.top, 50)
            }
            .navigationTitle("Tipps")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(.ultraThinMaterial, for: .navigationBar)
        }
    }
}

/// Großes Bild-Kärtchen
struct PosterCard: View {
    @EnvironmentObject var store: EPGStore
    let programme: Programme

    var body: some View {
        let ch = store.channel(programme.channelID)
        ZStack(alignment: .bottomLeading) {
            ProgrammeImage(programme: programme, channel: ch)
                .frame(width: 230, height: 150)
            LinearGradient(colors: [.clear, .black.opacity(0.85)], startPoint: .center, endPoint: .bottom)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    ChannelLogo(channel: ch, size: 22)
                    Text("\(programme.start.hm) · \(ch?.name ?? "")").font(.caption.weight(.semibold)).foregroundStyle(.white.opacity(0.85))
                    if programme.isTip { Image(systemName: "star.fill").font(.caption2).foregroundStyle(Theme.amber) }
                }
                Text(programme.title).font(Theme.display(16)).foregroundStyle(.white).lineLimit(2)
                if programme.isRunning(at: store.now) {
                    ProgressLine(value: programme.progress(at: store.now), height: 3).padding(.top, 2)
                }
            }
            .padding(10)
        }
        .frame(width: 230, height: 150)
        .glass(18)
    }
}
