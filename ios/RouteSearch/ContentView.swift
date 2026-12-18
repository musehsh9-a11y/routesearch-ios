import SwiftUI

/// 画面上部のタブ（旧アプリ同様、タイトル直下のセグメント＋グラデーション下線）。
enum TopTab: String, CaseIterable {
    case input = "入力"
    case history = "検索履歴"
    case courses = "Myコース"
}

/// 下タブ（旧アプリ同様：検索／Map）。
enum MainTab {
    case search
    case map
}

struct ContentView: View {
    @StateObject private var selection = RouteSelection()
    @State private var mainTab: MainTab = .search
    @State private var topTab: TopTab = .input

    var body: some View {
        VStack(spacing: 0) {
            // 状態を保持するため、両タブを載せたまま切り替える。
            ZStack {
                searchTab
                    .opacity(mainTab == .search ? 1 : 0)
                    .allowsHitTesting(mainTab == .search)
                MapSearchView(selection: selection)
                    .opacity(mainTab == .map ? 1 : 0)
                    .allowsHitTesting(mainTab == .map)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            bottomBar
        }
    }

    /// 下タブ：Apple標準の浮いたピルは使わず、画面幅いっぱいのバーにする
    /// （アイコン大きめ＋ラベル、選択中は青）。
    private var bottomBar: some View {
        HStack(spacing: 0) {
            tabButton(tab: .search, title: "検索", icon: "location.north.fill")
            tabButton(tab: .map, title: "Map", icon: "map.fill")
        }
        .padding(.top, 8)
        .padding(.bottom, 6)
        .background {
            Color(.systemBackground)
                .ignoresSafeArea(edges: .bottom)
        }
        .overlay(alignment: .top) {
            Rectangle()
                .fill(Color(.separator))
                .frame(height: 0.5)
        }
    }

    private func tabButton(tab: MainTab, title: String, icon: String) -> some View {
        Button {
            mainTab = tab
        } label: {
            VStack(spacing: 3) {
                Image(systemName: icon)
                    .font(.system(size: 24))
                Text(title)
                    .font(.caption)
            }
            .foregroundStyle(mainTab == tab ? Color.blue : AppPalette.slate)
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var searchTab: some View {
        VStack(spacing: 0) {
            header
            // 状態（入力途中のIC選択など）を保持するため、全タブを載せたまま切り替える。
            ZStack {
                SearchView(selection: selection)
                    .opacity(topTab == .input ? 1 : 0)
                    .allowsHitTesting(topTab == .input)
                HistoryView(selection: selection)
                    .opacity(topTab == .history ? 1 : 0)
                    .allowsHitTesting(topTab == .history)
                MyCoursesView(selection: selection)
                    .opacity(topTab == .courses ? 1 : 0)
                    .allowsHitTesting(topTab == .courses)
            }
        }
        .background(Color(.systemGroupedBackground))
    }

    private var header: some View {
        Group {
            if selection.showingResult {
                // 結果画面のときだけ、タイトル＋タブの代わりに「高速料金」。
                Text("高速料金")
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(AppPalette.slate)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 10)
                    .padding(.bottom, 12)
                    .overlay(alignment: .bottom) {
                        Rectangle()
                            .fill(Color(.separator))
                            .frame(height: 0.5)
                    }
            } else {
                VStack(spacing: 12) {
                    Text("RouteSearch")
                        .font(.system(size: 20, weight: .bold))
                        .foregroundStyle(AppPalette.slate)

                    HStack(spacing: 0) {
                        ForEach(TopTab.allCases, id: \.self) { t in
                            segment(t)
                        }
                    }
                    .overlay(alignment: .bottom) {
                        Rectangle()
                            .fill(Color(.separator))
                            .frame(height: 0.5)
                    }
                }
                .padding(.top, 10)
            }
        }
        .background(Color(.systemBackground))
    }

    private func segment(_ t: TopTab) -> some View {
        Button {
            topTab = t
        } label: {
            VStack(spacing: 9) {
                Text(t.rawValue)
                    .font(.subheadline)
                    .bold()
                    .foregroundStyle(topTab == t ? AppPalette.slate : .gray)
                ZStack {
                    if topTab == t {
                        Rectangle()
                            .fill(AppPalette.tabGradient)
                            .frame(height: 4)
                    }
                }
                .frame(height: 4)
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
