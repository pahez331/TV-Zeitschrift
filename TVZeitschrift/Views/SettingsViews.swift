import SwiftUI

// MARK: - Suche

struct SearchView: View {
    @EnvironmentObject var store: EPGStore
    @Environment(\.dismiss) private var dismiss
    @Binding var detail: Programme?
    @State private var query = ""

    var body: some View {
        NavigationStack {
            ZStack {
                AppBackground()
                let results = store.search(query)
                ScrollView {
                    LazyVStack(spacing: 10) {
                        if query.count >= 2 && results.isEmpty {
                            Text("Nichts gefunden.").foregroundStyle(Theme.muted).padding(.top, 40)
                        }
                        ForEach(results.prefix(150)) { p in
                            ListRow(programme: p, showDay: true)
                                .onTapGesture {
                                    dismiss()
                                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { detail = p }
                                }
                        }
                    }
                    .padding(14)
                }
            }
            .navigationTitle("Suche")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Sendung, Film, Serie …")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) { Button("Fertig") { dismiss() } }
            }
        }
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
