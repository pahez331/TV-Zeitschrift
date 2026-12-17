import SwiftUI
import UserNotifications

/// Erinnerungen auch zeigen, wenn die App offen ist
final class NotificationDelegate: NSObject, UNUserNotificationCenterDelegate {
    static let shared = NotificationDelegate()
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .sound, .list])
    }
}

@main
struct TVZeitschriftApp: App {
    @StateObject private var store = EPGStore()
    @Environment(\.scenePhase) private var phase

    init() {
        // Größerer Bild-Zwischenspeicher für Sendungsbilder und Logos
        URLCache.shared = URLCache(memoryCapacity: 60 * 1024 * 1024, diskCapacity: 300 * 1024 * 1024)
        UNUserNotificationCenter.current().delegate = NotificationDelegate.shared
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(store)
                .preferredColorScheme(.dark)
                .task {
                    await store.refreshIfNeeded()
                    await store.afterDataChange()
                    while !Task.isCancelled {
                        try? await Task.sleep(for: .seconds(30))
                        store.tick()
                    }
                }
                .onChange(of: phase) { _, p in
                    if p == .active {
                        store.tick()
                        Task { await store.refreshIfNeeded() }
                    }
                }
        }
    }
}

struct RootView: View {
    @EnvironmentObject var store: EPGStore
    @State private var detail: Programme?

    var body: some View {
        TabView {
            ProgrammView(detail: $detail)
                .tabItem { Label("Programm", systemImage: "list.bullet.rectangle.portrait.fill") }
            GridView(detail: $detail)
                .tabItem { Label("Übersicht", systemImage: "square.grid.3x3.fill") }
            SearchView(detail: $detail)
                .tabItem { Label("Suche", systemImage: "magnifyingglass") }
            StreamingView()
                .tabItem { Label("Streaming", systemImage: "play.rectangle.on.rectangle.fill") }
            GenreView(detail: $detail)
                .tabItem { Label("Genre", systemImage: "film.stack.fill") }
        }
        .tint(Theme.pink)
        .sheet(item: $detail) { p in
            DetailView(programme: p)
                .environmentObject(store)
                .presentationDragIndicator(.visible)
        }
    }
}

/// Lade-/Fehlerhinweis, der über jeder Liste liegt
struct StatusBanner: View {
    @EnvironmentObject var store: EPGStore
    var body: some View {
        switch store.state {
        case .idle:
            EmptyView()
        case .loading(let msg):
            HStack(spacing: 10) {
                ProgressView().tint(.white)
                Text(msg).font(.subheadline.weight(.medium))
            }
            .padding(.horizontal, 16).padding(.vertical, 10)
            .glass(16)
        case .failed(let msg):
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Theme.amber)
                VStack(alignment: .leading, spacing: 6) {
                    Text(msg).font(.subheadline)
                    HStack {
                        Button("Erneut versuchen") { Task { await store.refresh() } }
                        Button("Schließen") { store.state = .idle }.foregroundStyle(Theme.muted)
                    }
                    .font(.subheadline.weight(.semibold))
                }
            }
            .padding(14)
            .glass(16)
        }
    }
}

/// Wird gezeigt, solange noch keine Daten da sind
struct EmptyEPG: View {
    @EnvironmentObject var store: EPGStore
    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: "tv.and.mediabox")
                .font(.system(size: 48, weight: .light))
                .foregroundStyle(Theme.accent)
            Text("Noch kein Programm geladen").font(Theme.display(20))
            Text("Das TV-Programm wird beim ersten Start heruntergeladen. Das kann einen Moment dauern.")
                .font(.subheadline).foregroundStyle(Theme.muted).multilineTextAlignment(.center)
            if store.state == .idle {
                Button { Task { await store.refresh() } } label: {
                    Text("Jetzt laden").font(.headline).padding(.horizontal, 22).padding(.vertical, 11)
                        .background(Capsule().fill(Theme.accent))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(30)
        .frame(maxWidth: .infinity)
    }
}
