import SwiftUI

struct StreamingService: Identifiable {
    let id = UUID()
    let name: String
    let url: String
    let color: Color
    let icon: String
}

struct StreamingView: View {
    @EnvironmentObject var store: EPGStore

    private let mediatheken: [StreamingService] = [
        .init(name: "ARD Mediathek", url: "https://www.ardmediathek.de", color: Color(hex: 0x1E4DB7), icon: "1.circle.fill"),
        .init(name: "ZDF", url: "https://www.zdf.de", color: Color(hex: 0xFA7D19), icon: "2.circle.fill"),
        .init(name: "arte", url: "https://www.arte.tv/de/", color: Color(hex: 0xF05A28), icon: "a.circle.fill"),
        .init(name: "3sat", url: "https://www.3sat.de", color: Color(hex: 0xA3218C), icon: "3.circle.fill"),
        .init(name: "SWR", url: "https://www.ardmediathek.de/swr", color: Color(hex: 0x0D2C59), icon: "s.circle.fill"),
        .init(name: "Joyn", url: "https://www.joyn.de", color: Color(hex: 0x5B2EE5), icon: "j.circle.fill"),
        .init(name: "RTL+", url: "https://plus.rtl.de", color: Color(hex: 0xE4002B), icon: "r.circle.fill"),
    ]

    private let streaming: [StreamingService] = [
        .init(name: "Netflix", url: "https://www.netflix.com", color: Color(hex: 0xE50914), icon: "n.circle.fill"),
        .init(name: "Prime Video", url: "https://www.primevideo.com", color: Color(hex: 0x00A8E1), icon: "p.circle.fill"),
        .init(name: "Disney+", url: "https://www.disneyplus.com", color: Color(hex: 0x113CCF), icon: "d.circle.fill"),
        .init(name: "Apple TV", url: "https://tv.apple.com", color: Color(hex: 0x2B2B2B), icon: "applelogo"),
        .init(name: "WOW", url: "https://www.wowtv.de", color: Color(hex: 0x6E2BD9), icon: "w.circle.fill"),
        .init(name: "Paramount+", url: "https://www.paramountplus.com/de/", color: Color(hex: 0x0064FF), icon: "mountain.2.fill"),
        .init(name: "YouTube", url: "https://www.youtube.com", color: Color(hex: 0xFF0000), icon: "play.rectangle.fill"),
    ]

    private let cols = [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)]

    var body: some View {
        NavigationStack {
            ZStack {
                AppBackground()
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        let live = store.channels.filter { LiveLinks.url(for: $0) != nil }
                        if !live.isEmpty {
                            SectionLabel(text: "Live-TV im Netz")
                            LazyVStack(spacing: 10) {
                                ForEach(live) { ch in liveRow(ch) }
                            }
                        }
                        SectionLabel(text: "Mediatheken")
                        LazyVGrid(columns: cols, spacing: 12) {
                            ForEach(mediatheken) { tile($0) }
                        }
                        SectionLabel(text: "Streaming-Dienste")
                        LazyVGrid(columns: cols, spacing: 12) {
                            ForEach(streaming) { tile($0) }
                        }
                    }
                    .padding(14)
                }
            }
            .navigationTitle("Streaming")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(.ultraThinMaterial, for: .navigationBar)
        }
    }

    private func liveRow(_ ch: Channel) -> some View {
        let p = store.programme(on: ch.id, at: store.now)
        return Link(destination: LiveLinks.url(for: ch)!) {
            HStack(spacing: 12) {
                ChannelLogo(channel: ch, size: 40)
                VStack(alignment: .leading, spacing: 3) {
                    Text(ch.name).font(.caption.weight(.bold)).foregroundStyle(Theme.muted)
                    Text(p?.title ?? "Live").font(.headline).foregroundStyle(Theme.text).lineLimit(1)
                    if let p { ProgressLine(value: p.progress(at: store.now), height: 3) }
                }
                Spacer()
                Image(systemName: "play.circle.fill").font(.title2).foregroundStyle(Theme.pink)
            }
            .padding(12)
            .glass(18)
        }
    }

    private func tile(_ s: StreamingService) -> some View {
        Link(destination: URL(string: s.url)!) {
            HStack(spacing: 10) {
                Image(systemName: s.icon)
                    .font(.title3)
                    .foregroundStyle(.white)
                    .frame(width: 40, height: 40)
                    .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(s.color.gradient))
                Text(s.name).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.text).lineLimit(1)
                    .minimumScaleFactor(0.8)
                Spacer(minLength: 0)
            }
            .padding(10)
            .glass(16)
        }
    }
}
