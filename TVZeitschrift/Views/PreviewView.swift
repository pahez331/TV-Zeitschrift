import SwiftUI

/// Was in den kommenden Folgen passiert (bis zu ca. 4 Wochen im Voraus)
struct EpisodePreviewView: View {
    @EnvironmentObject var store: EPGStore
    let title: String
    @State private var episodes: [PreviewEpisode] = []
    @State private var error: String?
    @State private var loading = true

    var body: some View {
        ZStack {
            AppBackground()
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 12) {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(title).font(Theme.display(22)).foregroundStyle(Theme.text)
                            if let last = episodes.last?.date {
                                Text("Vorschau bis \(Fmt.dayName(last))").font(.caption).foregroundStyle(Theme.muted)
                            }
                        }
                        Spacer()
                        FollowBell(title: title)
                    }

                    if loading {
                        HStack(spacing: 10) {
                            ProgressView().tint(.white)
                            Text("Folgen werden geladen …").font(.subheadline).foregroundStyle(Theme.muted)
                        }
                        .padding(.top, 30).frame(maxWidth: .infinity)
                    } else if let error {
                        VStack(spacing: 10) {
                            Text(error).font(.subheadline).foregroundStyle(Theme.muted).multilineTextAlignment(.center)
                            if let url = EpisodePreview.pageURL(for: title) {
                                Link("Auf fernsehserien.de ansehen", destination: url).font(.subheadline.weight(.semibold))
                            }
                        }
                        .padding(.top, 30).frame(maxWidth: .infinity)
                    }

                    ForEach(episodes) { e in episodeCard(e) }

                    if !episodes.isEmpty {
                        Text("Inhalte: fernsehserien.de").font(.caption2).foregroundStyle(Theme.muted)
                            .frame(maxWidth: .infinity).padding(.top, 6)
                    }
                }
                .padding(14)
            }
            .refreshable { await load(force: true) }
        }
        .navigationTitle("Vorschau")
        .navigationBarTitleDisplayMode(.inline)
        .task { await load(force: false) }
    }

    private func load(force: Bool) async {
        loading = episodes.isEmpty
        do {
            episodes = try await EpisodePreview.load(title: title, force: force)
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
        loading = false
    }

    private func episodeCard(_ e: PreviewEpisode) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Text("\(Fmt.dayName(e.date)), \(e.date.hm)")
                    .font(.caption.weight(.semibold).monospacedDigit())
                    .foregroundStyle(Theme.pink)
                if let n = e.number {
                    Text("Folge \(n)").font(.caption).foregroundStyle(Theme.muted)
                }
                Spacer()
                if e.premiere {
                    Text("NEU").font(.caption2.weight(.heavy))
                        .padding(.horizontal, 7).padding(.vertical, 3)
                        .background(Capsule().fill(Theme.accent))
                }
            }
            Text(e.title).font(.headline).foregroundStyle(Theme.text)
            if let s = e.summary {
                Text(s).font(.subheadline).foregroundStyle(Theme.dim)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Link("Inhalt auf fernsehserien.de", destination: URL(string: e.url)!)
                    .font(.caption)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glass(18)
    }
}

/// Kleine Glocke „jede Folge erinnern“
struct FollowBell: View {
    @EnvironmentObject var store: EPGStore
    let title: String
    var body: some View {
        let on = store.isFollowed(title)
        Button { Task { await store.toggleFollow(title) } } label: {
            Image(systemName: on ? "bell.fill" : "bell.badge")
                .font(.headline)
                .foregroundStyle(on ? .white : Theme.dim)
                .frame(width: 40, height: 40)
                .background {
                    if on { Circle().fill(Theme.accent) } else { Circle().fill(Color.white.opacity(0.08)) }
                }
        }
        .buttonStyle(.plain)
    }
}
