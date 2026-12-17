import SwiftUI

// MARK: - Suche mit Erinnerungen

struct SearchGroup: Identifiable {
    var id: String { title }
    let title: String
    let items: [Programme]
}

struct SearchView: View {
    @EnvironmentObject var store: EPGStore
    @Binding var detail: Programme?
    @State private var query = ""

    var body: some View {
        NavigationStack {
            ZStack(alignment: .top) {
                AppBackground()
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 10) {
                        if query.trimmingCharacters(in: .whitespaces).count < 2 {
                            overview
                        } else {
                            results
                        }
                    }
                    .padding(14)
                }
                .scrollDismissesKeyboard(.immediately)
                StatusBanner().padding(.horizontal, 16).padding(.top, 10)
            }
            .navigationTitle("Suche")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(.ultraThinMaterial, for: .navigationBar)
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Sendung, Serie, Film – z. B. GZSZ")
        }
    }

    private func groups(_ list: [Programme]) -> [SearchGroup] {
        var order: [String] = []
        var map: [String: [Programme]] = [:]
        for p in list {
            if map[p.title] == nil { order.append(p.title) }
            map[p.title, default: []].append(p)
        }
        return order.map { SearchGroup(title: $0, items: map[$0] ?? []) }
    }

    @ViewBuilder
    private var results: some View {
        let list = store.search(query)
        if list.isEmpty {
            Text("Nichts gefunden. Gesucht wird in den nächsten \(store.days) Tagen auf deinen Sendern.")
                .font(.subheadline).foregroundStyle(Theme.muted).padding(.top, 30)
        }
        ForEach(groups(list)) { g in
            FollowHeader(title: g.title, count: g.items.count)
                .padding(.top, 8)
            ForEach(g.items.prefix(30)) { p in
                ListRow(programme: p, showDay: true, showDesc: true)
                    .onTapGesture { detail = p }
            }
        }
    }

    @ViewBuilder
    private var overview: some View {
        if store.followed.isEmpty && !store.watchlist.contains(where: { store.hasReminder($0) }) {
            VStack(spacing: 12) {
                Image(systemName: "bell.badge.fill")
                    .font(.system(size: 44, weight: .light))
                    .foregroundStyle(Theme.accent)
                Text("Nie wieder etwas verpassen").font(Theme.display(20))
                Text("Suche nach einer Sendung, z. B. „GZSZ“, und tippe auf die Glocke. Du bekommst dann vor jeder Folge eine Mitteilung.")
                    .font(.subheadline).foregroundStyle(Theme.muted).multilineTextAlignment(.center)
            }
            .padding(30).frame(maxWidth: .infinity)
        }
        if !store.followed.isEmpty {
            SectionLabel(text: "Serien-Erinnerungen")
            ForEach(store.followed, id: \.self) { key in
                let next = store.followedAirings().filter { $0.title.lowercased() == key }
                FollowHeader(title: next.first?.title ?? key.capitalized, count: next.count)
            }
            let upcoming = Array(store.followedAirings().prefix(10))
            if !upcoming.isEmpty {
                SectionLabel(text: "Nächste Folgen").padding(.top, 8)
                ForEach(upcoming) { p in
                    ListRow(programme: p, showDay: true, showDesc: true).onTapGesture { detail = p }
                }
            }
        }
        let single = store.watchlist.filter { store.hasReminder($0) && $0.stop > Date() }
        if !single.isEmpty {
            SectionLabel(text: "Einzelne Erinnerungen").padding(.top, 8)
            ForEach(single) { p in ListRow(programme: p, showDay: true).onTapGesture { detail = p } }
        }
    }
}

/// Titelzeile mit Glocke „bei jeder Folge erinnern“
struct FollowHeader: View {
    @EnvironmentObject var store: EPGStore
    let title: String
    let count: Int

    var body: some View {
        let on = store.isFollowed(title)
        HStack(spacing: 12) {
            NavigationLink {
                EpisodePreviewView(title: title)
            } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(Theme.display(18)).foregroundStyle(Theme.text).lineLimit(2)
                        .multilineTextAlignment(.leading)
                    HStack(spacing: 4) {
                        Text(count == 1 ? "1 Termin ·" : "\(count) Termine ·")
                        Text("Vorschau").foregroundStyle(Theme.pink)
                        Image(systemName: "chevron.right").font(.caption2.weight(.bold)).foregroundStyle(Theme.pink)
                    }
                    .font(.caption).foregroundStyle(Theme.muted)
                }
            }
            .buttonStyle(.plain)
            Spacer()
            Button {
                Task { await store.toggleFollow(title) }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: on ? "bell.fill" : "bell.badge")
                    Text(on ? "Erinnert" : "Jede Folge")
                }
                .font(.caption.weight(.bold))
                .padding(.horizontal, 12).padding(.vertical, 8)
                .foregroundStyle(on ? .white : Theme.dim)
                .background {
                    if on { Capsule().fill(Theme.accent) } else { Capsule().fill(Color.white.opacity(0.08)) }
                }
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 4)
    }
}

// MARK: - Senderwahl (TV-Knopf)

struct ChannelPickerSheet: View {
    @EnvironmentObject var store: EPGStore
    @Environment(\.dismiss) private var dismiss
    var onPick: (Channel) -> Void

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Button {
                        dismiss()
                    } label: {
                        Label("Alle Sender", systemImage: "square.stack.3d.up.fill").foregroundStyle(Theme.pink)
                    }
                }
                Section("Einzelnen Sender anzeigen") {
                    ForEach(store.channels) { ch in
                        Button { onPick(ch) } label: {
                            HStack(spacing: 12) {
                                ChannelLogo(channel: ch, size: 34)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(ch.name).foregroundStyle(Theme.text)
                                    if let p = store.programme(on: ch.id, at: store.now) {
                                        Text("\(p.start.hm) \(p.title)").font(.caption).foregroundStyle(Theme.muted).lineLimit(1)
                                    }
                                }
                            }
                        }
                    }
                }
                Section {
                    NavigationLink("Senderliste bearbeiten") { ChannelEditor() }
                }
            }
            .navigationTitle("Sender")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Fertig") { dismiss() } } }
        }
    }
}

// MARK: - Senderliste bearbeiten

struct ChannelEditor: View {
    @EnvironmentObject var store: EPGStore
    @State private var filter = ""

    private var others: [Channel] {
        let sel = Set(store.selectedIDs)
        return store.allChannels.filter {
            !sel.contains($0.id) && (filter.isEmpty || $0.name.localizedCaseInsensitiveContains(filter))
        }
    }

    var body: some View {
        List {
            Section {
                ForEach(store.channels) { ch in
                    HStack(spacing: 12) {
                        ChannelLogo(channel: ch, size: 30)
                        Text(ch.name)
                    }
                }
                .onMove { from, to in
                    var ids = store.channels.map(\.id)
                    ids.move(fromOffsets: from, toOffset: to)
                    store.selectedIDs = ids
                }
                .onDelete { idx in
                    let ids = idx.map { store.channels[$0].id }
                    store.selectedIDs.removeAll { ids.contains($0) }
                }
            } header: {
                Text("Meine Sender (\(store.channels.count))")
            } footer: {
                Text("Ziehen zum Sortieren, nach links wischen zum Entfernen.")
            }

            Section("Weitere Sender (\(others.count))") {
                ForEach(others) { ch in
                    Button {
                        store.selectedIDs.append(ch.id)
                    } label: {
                        HStack(spacing: 12) {
                            ChannelLogo(channel: ch, size: 30)
                            Text(ch.name).foregroundStyle(Theme.text)
                            Spacer()
                            Image(systemName: "plus.circle.fill").foregroundStyle(Theme.green)
                        }
                    }
                }
            }
        }
        .searchable(text: $filter, prompt: "Sender suchen")
        .navigationTitle("Senderliste")
        .toolbar { EditButton() }
        .onDisappear { Task { await store.applySelectionIfNeeded() } }
    }
}

// MARK: - Menü / Einstellungen

struct MenuView: View {
    @EnvironmentObject var store: EPGStore
    @Environment(\.dismiss) private var dismiss
    @State private var customURL = ""

    var body: some View {
        NavigationStack {
            List {
                Section("Sender") {
                    NavigationLink { ChannelEditor() } label: {
                        Label("Senderliste bearbeiten", systemImage: "list.number")
                    }
                }

                Section {
                    Picker("Erinnern", selection: $store.leadMinutes) {
                        Text("Zum Beginn").tag(0)
                        Text("5 Min. vorher").tag(5)
                        Text("10 Min. vorher").tag(10)
                        Text("15 Min. vorher").tag(15)
                        Text("30 Min. vorher").tag(30)
                    }
                    .onChange(of: store.leadMinutes) { _, _ in Task { await store.rescheduleEverything() } }
                } header: {
                    Text("Mitteilungen")
                }

                Section {
                    NavigationLink { WatchlistView() } label: {
                        Label("Merkliste (\(store.watchlist.count))", systemImage: "bookmark.fill")
                    }
                }

                Section {
                    Button {
                        Task { await store.refresh() }
                    } label: {
                        Label("Programm jetzt aktualisieren", systemImage: "arrow.clockwise")
                    }
                    if let l = store.lastUpdate {
                        LabeledContent("Stand", value: "\(Fmt.dayName(l)), \(l.hm) Uhr")
                    }
                    Stepper("Tage im Voraus: \(store.days)", value: $store.days, in: 1...7)
                } header: {
                    Text("Programmdaten")
                } footer: {
                    Text("Mehr Tage brauchen mehr Speicher. Änderungen gelten ab der nächsten Aktualisierung.")
                }

                Section {
                    ForEach(EPGStore.sources, id: \.url) { s in
                        Button {
                            store.sourceURL = s.url
                            Task { await store.refresh() }
                        } label: {
                            HStack {
                                Text(s.name).foregroundStyle(Theme.text)
                                Spacer()
                                if store.sourceURL == s.url { Image(systemName: "checkmark").foregroundStyle(Theme.pink) }
                            }
                        }
                    }
                    TextField("Eigene XMLTV-Adresse (.xml oder .xml.gz)", text: $customURL)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .onSubmit {
                            guard !customURL.isEmpty else { return }
                            store.sourceURL = customURL
                            Task { await store.refresh() }
                        }
                } header: {
                    Text("Programmquelle")
                } footer: {
                    Text("Die App liest TV-Programme im offenen XMLTV-Format. Die Daten stammen von freien, inoffiziellen Quellen und sind nur für den privaten Gebrauch gedacht.")
                }
            }
            .navigationTitle("Menü")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Fertig") { dismiss() } } }
            .onAppear {
                if !EPGStore.sources.contains(where: { $0.url == store.sourceURL }) { customURL = store.sourceURL }
            }
        }
    }
}

struct WatchlistView: View {
    @EnvironmentObject var store: EPGStore
    @State private var detail: Programme?

    var body: some View {
        List {
            if store.watchlist.isEmpty {
                Text("Noch nichts gemerkt. Tippe in einer Sendung auf „Merken“.").foregroundStyle(Theme.muted)
            }
            ForEach(store.watchlist) { p in
                Button { detail = p } label: {
                    HStack(spacing: 12) {
                        ChannelLogo(channel: store.channel(p.channelID), size: 30)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(p.title).foregroundStyle(Theme.text)
                            Text("\(Fmt.dayName(p.start)), \(p.start.hm) · \(store.channel(p.channelID)?.name ?? "")")
                                .font(.caption).foregroundStyle(Theme.muted)
                        }
                        Spacer()
                        if store.hasReminder(p) { Image(systemName: "bell.fill").foregroundStyle(Theme.amber) }
                    }
                }
            }
            .onDelete { idx in
                for p in idx.map({ store.watchlist[$0] }) { store.toggleWatch(p) }
            }
        }
        .navigationTitle("Merkliste")
        .sheet(item: $detail) { DetailView(programme: $0).environmentObject(store) }
    }
}
