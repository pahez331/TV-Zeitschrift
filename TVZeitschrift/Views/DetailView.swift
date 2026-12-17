import SwiftUI

struct DetailView: View {
    @EnvironmentObject var store: EPGStore
    @Environment(\.dismiss) private var dismiss
    @State var programme: Programme
    @State private var showPreview = false

    var body: some View {
        let ch = store.channel(programme.channelID)
        let now = store.now
        ZStack {
            AppBackground()
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    ZStack(alignment: .bottomLeading) {
                        ProgrammeImage(programme: programme, channel: ch)
                            .frame(height: 240)
                            .frame(maxWidth: .infinity)
                        LinearGradient(colors: [.clear, Theme.bg], startPoint: .center, endPoint: .bottom)
                        HStack(spacing: 8) {
                            Label(programme.genre.rawValue, systemImage: programme.genre.icon)
                                .font(.caption.weight(.bold))
                                .padding(.horizontal, 10).padding(.vertical, 5)
                                .background(Capsule().fill(programme.genre.color.opacity(0.85)))
                            if programme.isTip {
                                Label("Tipp", systemImage: "star.fill")
                                    .font(.caption.weight(.bold))
                                    .padding(.horizontal, 10).padding(.vertical, 5)
                                    .background(Capsule().fill(Theme.amber.opacity(0.9)))
                                    .foregroundStyle(.black)
                            }
                        }
                        .padding(16)
                    }
                    .frame(height: 240)
                    .clipped()

                    VStack(alignment: .leading, spacing: 14) {
                        HStack(spacing: 10) {
                            ChannelLogo(channel: ch, size: 34)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(ch?.name ?? "").font(.subheadline.weight(.bold))
                                Text("\(Fmt.dayName(programme.start)), \(programme.start.hm)–\(programme.stop.hm) · \(Fmt.minutes(programme.duration))")
                                    .font(.caption.monospacedDigit()).foregroundStyle(Theme.pink)
                            }
                        }

                        Text(programme.title).font(Theme.display(26)).foregroundStyle(Theme.text)
                        if let s = programme.subtitle {
                            Text(s).font(.title3.weight(.medium)).foregroundStyle(Theme.dim)
                        }
                        Text([programme.genreLine, programme.episode].compactMap { $0 }.joined(separator: " · "))
                            .font(.subheadline).foregroundStyle(Theme.muted)

                        if programme.isRunning(at: now) {
                            VStack(alignment: .leading, spacing: 6) {
                                ProgressLine(value: programme.progress(at: now), height: 5)
                                Text("Läuft seit \(Fmt.minutes(now.timeIntervalSince(programme.start))) · noch \(Fmt.minutes(programme.stop.timeIntervalSince(now)))")
                                    .font(.caption).foregroundStyle(Theme.muted)
                            }
                        }

                        actions(ch)

                        let following = store.isFollowed(programme.title)
                        Button {
                            Task { await store.toggleFollow(programme.title) }
                        } label: {
                            Label(following ? "Erinnerung bei jeder Folge ist an" : "Bei jeder Folge erinnern",
                                  systemImage: following ? "bell.badge.fill" : "bell.badge")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(following ? Theme.amber : Theme.dim)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 11)
                                .glass(14)
                        }
                        .buttonStyle(.plain)

                        if ![.film, .news, .sport].contains(programme.genre) {
                            Button { showPreview = true } label: {
                                Label("Was passiert in den nächsten Folgen?", systemImage: "text.book.closed.fill")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(Theme.dim)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 11)
                                    .glass(14)
                            }
                            .buttonStyle(.plain)
                        }

                        if let d = programme.desc {
                            Text(d).font(.body).foregroundStyle(Theme.dim).lineSpacing(3)
                        }

                        if !programme.directors.isEmpty || !programme.actors.isEmpty {
                            VStack(alignment: .leading, spacing: 6) {
                                if !programme.directors.isEmpty {
                                    infoLine("Regie", programme.directors.joined(separator: ", "))
                                }
                                if !programme.actors.isEmpty {
                                    infoLine("Darsteller", programme.actors.joined(separator: ", "))
                                }
                            }
                            .padding(14).frame(maxWidth: .infinity, alignment: .leading).glass(16)
                        }

                        if let r = programme.rating {
                            infoLine("Bewertung", r)
                        }

                        let more = store.otherAirings(of: programme)
                        if !more.isEmpty {
                            SectionLabel(text: "Weitere Termine")
                            ForEach(more.prefix(8)) { p in
                                Button { withAnimation { programme = p } } label: {
                                    ListRow(programme: p, showDay: true)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    .padding(.horizontal, 18)
                    .padding(.bottom, 30)
                }
            }
            .ignoresSafeArea(edges: .top)
        }
        .sheet(isPresented: $showPreview) {
            NavigationStack { EpisodePreviewView(title: programme.title) }
                .environmentObject(store)
        }
    }

    private func infoLine(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.caption.weight(.semibold)).foregroundStyle(Theme.muted)
            Text(value).font(.subheadline).foregroundStyle(Theme.text)
        }
    }

    private func actions(_ ch: Channel?) -> some View {
        let watched = store.isWatched(programme)
        let reminded = store.hasReminder(programme)
        let future = programme.start > store.now
        return HStack(spacing: 10) {
            ActionButton(title: watched ? "Gemerkt" : "Merken", icon: watched ? "bookmark.fill" : "bookmark", active: watched) {
                store.toggleWatch(programme)
            }
            if future {
                ActionButton(title: reminded ? "Erinnert" : "Erinnern", icon: reminded ? "bell.fill" : "bell", active: reminded) {
                    Task { await store.toggleReminder(programme) }
                }
            }
            if let ch, let url = LiveLinks.url(for: ch), programme.isRunning(at: store.now) {
                Link(destination: url) { ActionLabel(title: "Live", icon: "play.fill", active: true) }
            } else if let url = mediathekURL {
                Link(destination: url) { ActionLabel(title: "Mediathek", icon: "magnifyingglass", active: false) }
            }
            ShareLink(item: "\(programme.title) – \(Fmt.dayName(programme.start)) \(programme.start.hm) auf \(ch?.name ?? "TV")") {
                ActionLabel(title: "Teilen", icon: "square.and.arrow.up", active: false)
            }
        }
    }

    private var mediathekURL: URL? {
        let q = programme.title.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
        let keys = store.channel(programme.channelID).map(DefaultChannels.keys(of:)) ?? []
        if keys.contains(where: { ["zdf", "zdfneo", "zdfinfo", "3sat"].contains($0) }) {
            return URL(string: "https://www.zdf.de/suche?q=\(q)")
        }
        if keys.contains(where: { ["prosieben", "sat1", "kabeleins", "sixx", "prosiebenmaxx", "sat1gold"].contains($0) }) {
            return URL(string: "https://www.joyn.de/suche?q=\(q)")
        }
        if keys.contains(where: { ["rtl", "vox", "rtlzwei", "ntv", "nitro", "superrtl"].contains($0) }) {
            return URL(string: "https://plus.rtl.de/suche?q=\(q)")
        }
        return URL(string: "https://www.ardmediathek.de/suche/\(q)")
    }
}

struct ActionLabel: View {
    let title: String
    let icon: String
    let active: Bool
    var body: some View {
        VStack(spacing: 5) {
            Image(systemName: icon).font(.headline)
            Text(title).font(.caption2.weight(.semibold)).lineLimit(1)
        }
        .foregroundStyle(active ? .white : Theme.dim)
        .frame(maxWidth: .infinity).padding(.vertical, 10)
        .background {
            if active { RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Theme.accent) }
            else { RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.white.opacity(0.07)) }
        }
    }
}

struct ActionButton: View {
    let title: String
    let icon: String
    let active: Bool
    let action: () -> Void
    var body: some View {
        Button(action: action) { ActionLabel(title: title, icon: icon, active: active) }
            .buttonStyle(.plain)
    }
}
