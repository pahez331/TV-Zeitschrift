import SwiftUI

struct GenreView: View {
    @EnvironmentObject var store: EPGStore
    @Binding var detail: Programme?
    @State private var genre: Genre = .film
    @State private var day = Date()
    @State private var onlyUpcoming = true

    private var list: [Programme] {
        let (s, e) = store.tvDay(day)
        let from = (Calendar.current.isDateInToday(day) && onlyUpcoming) ? max(s, store.now) : s
        return store.allProgrammes
            .filter { $0.genre == genre && $0.stop > from && $0.start < e }
            .sorted { $0.start < $1.start }
    }

    private let cols = [GridItem(.adaptive(minimum: 100), spacing: 10)]

    var body: some View {
        NavigationStack {
            ZStack(alignment: .top) {
                AppBackground()
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        LazyVGrid(columns: cols, spacing: 10) {
                            ForEach(Genre.allCases) { g in
                                Button { withAnimation(.snappy) { genre = g } } label: {
                                    VStack(spacing: 6) {
                                        Image(systemName: g.icon).font(.title3)
                                        Text(g.rawValue).font(.caption.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.8)
                                    }
                                    .foregroundStyle(genre == g ? .white : Theme.dim)
                                    .frame(maxWidth: .infinity).padding(.vertical, 12)
                                    .background(
                                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                                            .fill(genre == g ? AnyShapeStyle(g.color.gradient) : AnyShapeStyle(Color.white.opacity(0.06)))
                                    )
                                    .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Color.white.opacity(0.1)))
                                }
                                .buttonStyle(.plain)
                            }
                        }

                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(store.availableDays, id: \.self) { d in
                                    Chip(title: Fmt.dayName(d), active: Calendar.current.isDate(d, inSameDayAs: day)) { day = d }
                                }
                            }
                        }

                        if Calendar.current.isDateInToday(day) {
                            Toggle("Nur was noch kommt", isOn: $onlyUpcoming)
                                .font(.subheadline).tint(Theme.pink)
                        }

                        SectionLabel(text: "\(genre.rawValue) · \(list.count) Sendungen")
                        if list.isEmpty {
                            Text("Keine Sendungen gefunden.").foregroundStyle(Theme.muted).padding(.top, 20)
                                .frame(maxWidth: .infinity)
                        }
                        LazyVStack(spacing: 10) {
                            ForEach(list) { p in ListRow(programme: p).onTapGesture { detail = p } }
                        }
                    }
                    .padding(14)
                }
                StatusBanner().padding(.horizontal, 16).padding(.top, 50)
            }
            .navigationTitle("Genre")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(.ultraThinMaterial, for: .navigationBar)
        }
    }
}
