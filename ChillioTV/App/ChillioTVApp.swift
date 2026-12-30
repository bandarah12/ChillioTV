import SwiftUI

// MARK: - ChillioTV App Entry Point & Main tvOS Tab Navigation

@main
struct ChillioTVApp: App {
    @StateObject private var repository = LibraryRepository()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(repository)
                .environment(\.layoutDirection, repository.language.layoutDirection)
                .preferredColorScheme(.dark)
        }
    }
}

struct RootView: View {
    @EnvironmentObject private var repo: LibraryRepository

    var body: some View {
        Group {
            if repo.activeProfile == nil {
                ProfilePickerView()
            } else {
                mainTabExperience
            }
        }
        .fullScreenCover(item: $repo.activePlayback) { session in
            DualVideoPlayerView(session: session) {
                repo.activePlayback = nil
            }
            .environmentObject(repo)
            .environment(\.layoutDirection, repo.language.layoutDirection)
        }
    }

    private var mainTabExperience: some View {
        TabView {
            HomeDiscoveryView()
                .tabItem {
                    Label(L10n.tabHome(repo.language), systemImage: "sparkles.tv")
                }

            LiveTVView()
                .tabItem {
                    Label(L10n.tabLive(repo.language), systemImage: "dot.radiowaves.left.and.right")
                }

            EPGGuideView()
                .tabItem {
                    Label(L10n.tabGuide(repo.language), systemImage: "calendar.day.timeline.leading")
                }

            CatalogGridView(kind: .movie)
                .tabItem {
                    Label(L10n.tabMovies(repo.language), systemImage: "film.stack")
                }

            CatalogGridView(kind: .series)
                .tabItem {
                    Label(L10n.tabSeries(repo.language), systemImage: "tv.inset.filled")
                }

            MultiViewScreen()
                .tabItem {
                    Label(L10n.tabMultiView(repo.language), systemImage: "square.grid.2x2.fill")
                }

            SmartSearchView()
                .tabItem {
                    Label(L10n.tabSearch(repo.language), systemImage: "magnifyingglass")
                }

            SourcesAndQRView(server: repo.pairingServer)
                .tabItem {
                    Label(L10n.tabSources(repo.language), systemImage: "qrcode")
                }

            SettingsView()
                .tabItem {
                    Label(L10n.tabSettings(repo.language), systemImage: "gearshape.fill")
                }
        }
        .tint(repo.theme.accentColor)
    }
}
