import SwiftUI

struct MainTabView: View {
    @EnvironmentObject private var store: AppStore
    @State private var selectedTab = 0

    var body: some View {
        TabView(selection: $selectedTab) {
            NoteFeedView(kind: .blinko)
                .tabItem {
                    Label("闪念", systemImage: "bolt")
                }
                .tag(0)

            NoteFeedView(kind: .note)
                .tabItem {
                    Label("日记", systemImage: "book.closed")
                }
                .tag(1)

            ExploreView()
                .tabItem {
                    Label("发现", systemImage: "magnifyingglass")
                }
                .tag(2)
        }
        .task {
            await store.refreshAll()
        }
    }
}
