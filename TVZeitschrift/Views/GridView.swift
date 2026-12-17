import SwiftUI

/// Programm-Übersicht als Zeitleiste (Sender untereinander, Zeit nach rechts)
struct GridView: View {
    @EnvironmentObject var store: EPGStore
    @Binding var detail: Programme?
    @State private var day = Date()

    private let perMinute: CGFloat = 4
    private let rowHeight: CGFloat = 68
    private let logoWidth: CGFloat = 46
    private let headerHeight: CGFloat = 30

    var body: some View {
        NavigationStack {
            ZStack(alignment: .top) {
                AppBackground()
                VStack(spacing: 8) {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(store.availableDays, id: \.self) { d in
                                Chip(title: Fmt.dayName(d), active: Calendar.current.isDate(d, inSameDayAs: day)) { day = d }
                            }
                        }
                        .padding(.horizontal, 14)
                    }
                    if store.channels.isEmpty { EmptyEPG() } else { grid }
                }
                StatusBanner().padding(.horizontal, 16).padding(.top, 50)
            }
            .navigationTitle("Übersicht")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(.ultraThinMaterial, for: .navigationBar)
        }
    }

    private var grid: some View {
        let (start, end) = store.tvDay(day)
        let width = CGFloat(end.timeIntervalSince(start) / 60) * perMinute
        let now = store.now
        return ScrollView(.vertical) {
            HStack(alignment: .top, spacing: 0) {
                // Senderspalte
                VStack(spacing: 0) {
                    Color.clear.frame(width: logoWidth, height: headerHeight)
                    ForEach(store.channels) { ch in
                        ChannelLogo(channel: ch, size: 36)
                            .frame(width: logoWidth, height: rowHeight)
                    }
                }
                .frame(width: logoWidth)
                .padding(.leading, 6)

                ScrollViewReader { proxy in
                    ScrollView(.horizontal, showsIndicators: false) {
                        ZStack(alignment: .topLeading) {
                            VStack(alignment: .leading, spacing: 0) {
                                timeHeader(start: start, width: width)
                                ForEach(store.channels) { ch in
                                    row(ch, start: start, end: end, width: width)
                                }
                            }
                            // Jetzt-Linie
                            if now > start && now < end {
                                Rectangle()
                                    .fill(Theme.pink)
                                    .frame(width: 2)
                                    .frame(height: headerHeight + rowHeight * CGFloat(store.channels.count))
                                    .offset(x: CGFloat(now.timeIntervalSince(start) / 60) * perMinute)
                                    .shadow(color: Theme.pink.opacity(0.7), radius: 4)
                            }
                        }
                        .frame(width: width, alignment: .leading)
                    }
                    .onAppear { scroll(proxy, start: start) }
                    .onChange(of: day) { _, _ in scroll(proxy, start: store.tvDay(day).0) }
                }
            }
            .padding(.bottom, 20)
        }
    }

    private func scroll(_ proxy: ScrollViewProxy, start: Date) {
        let target: Date
        if Calendar.current.isDateInToday(day) {
            target = Date().addingTimeInterval(-30 * 60)
        } else {
            target = Calendar.current.date(bySettingHour: 20, minute: 0, second: 0, of: day) ?? start
        }
        let hour = max(0, min(23, Int(target.timeIntervalSince(start) / 3600)))
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
            proxy.scrollTo("h\(hour)", anchor: .leading)
        }
    }

    private func timeHeader(start: Date, width: CGFloat) -> some View {
        HStack(spacing: 0) {
            ForEach(0..<24, id: \.self) { h in
                let t = start.addingTimeInterval(TimeInterval(h * 3600))
                ZStack(alignment: .leading) {
                    Text(t.hm)
                        .font(.caption.weight(.semibold).monospacedDigit())
                        .foregroundStyle(Theme.dim)
                        .padding(.leading, 6)
                    Text(t.addingTimeInterval(1800).hm)
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(Theme.muted)
                        .offset(x: 30 * perMinute + 6)
                }
                .frame(width: 60 * perMinute, height: headerHeight, alignment: .leading)
                .overlay(alignment: .leading) { Rectangle().fill(Theme.line).frame(width: 1) }
                .id("h\(h)")
            }
        }
        .frame(width: width, alignment: .leading)
    }

    private func row(_ ch: Channel, start: Date, end: Date, width: CGFloat) -> some View {
        let items = store.programmes(for: ch.id).filter { $0.stop > start && $0.start < end }
        let now = store.now
        return ZStack(alignment: .topLeading) {
            Rectangle().fill(Color.white.opacity(0.02)).frame(width: width, height: rowHeight)
            ForEach(items) { p in
                let s = max(p.start, start)
                let e = min(p.stop, end)
                let x = CGFloat(s.timeIntervalSince(start) / 60) * perMinute
                let w = max(8, CGFloat(e.timeIntervalSince(s) / 60) * perMinute - 3)
                let running = p.isRunning(at: now)
                VStack(alignment: .leading, spacing: 2) {
                    Text(p.start.hm).font(.caption2.monospacedDigit()).foregroundStyle(running ? Theme.pink : Theme.muted)
                    Text(p.title).font(.caption.weight(.semibold)).foregroundStyle(Theme.text).lineLimit(2)
                }
                .padding(.horizontal, 6).padding(.vertical, 5)
                .frame(width: w, height: rowHeight - 6, alignment: .topLeading)
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(running ? AnyShapeStyle(LinearGradient(colors: [Theme.pink.opacity(0.35), Theme.violet.opacity(0.25)], startPoint: .leading, endPoint: .trailing))
                                      : AnyShapeStyle(p.genre.color.opacity(p.stop < now ? 0.06 : 0.14)))
                )
                .overlay(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 2).fill(p.genre.color).frame(width: 3).padding(.vertical, 8)
                }
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .offset(x: x, y: 3)
                .onTapGesture { detail = p }
            }
        }
        .frame(width: width, height: rowHeight, alignment: .topLeading)
    }
}
