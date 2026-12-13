import SwiftUI
import HebrewCore

struct RootView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        Group {
            if model.needsOnboarding {
                OnboardingView()
            } else {
                TabView(selection: $model.selectedTab) {
                    TodayView()
                        .tabItem { Label("Today", systemImage: "sun.horizon.fill") }
                        .tag(AppModel.Tab.today)
                    WordsView()
                        .tabItem { Label("Words", systemImage: "character.book.closed.fill") }
                        .tag(AppModel.Tab.words)
                        .badge(model.stats.dueNow)
                    StatsView()
                        .tabItem { Label("Progress", systemImage: "chart.line.uptrend.xyaxis") }
                        .tag(AppModel.Tab.progress)
                    SettingsView()
                        .tabItem { Label("Settings", systemImage: "gearshape.fill") }
                        .tag(AppModel.Tab.settings)
                }
                .fullScreenCover(isPresented: $model.showSort) {
                    SortView()
                }
            }
        }
        .fullScreenCover(item: $model.activeSession) { request in
            SessionView(request: request)
        }
        .overlay(alignment: .top) {
            if let banner = model.banner {
                BannerView(text: banner).padding(.top, 8)
            }
        }
        .animation(.spring(duration: 0.35), value: model.banner)
    }
}
