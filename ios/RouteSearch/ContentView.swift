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
        appBody
    }

    private var appBody: some View {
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

            AdBannerView()
            bottomBar
        }
        // キーボードで下タブバーが押し上げられないよう固定する。
        .ignoresSafeArea(.keyboard, edges: .bottom)
        // 入力欄以外のところをタップしたらキーボードを閉じる（アプリ全体）。
        .dismissKeyboardOnBackgroundTap()
        .keyboardCloseToolbar()
        .task {
            // Ads: UMP consent -> ATT -> SDK start (see AdsManager).
            AdsManager.shared.start()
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
            if tab == .search {
                // ホームを押したらホーム（入力画面ルート）に戻る。
                // 結果画面表示中でも、Mapから切り替えた場合でも同じ。
                topTab = .input
                selection.goHome()
            }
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
                // スクリーンショット撮影用フック：起動引数があるときだけ
                // ダミーデータの結果画面を直接表示する（通常起動では無効）。
                if ProcessInfo.processInfo.arguments.contains("-ScreenshotResult") {
                    ResultView(loaded: ScreenshotDummy.result, selection: selection)
                } else {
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
        }
        .background(Color(.systemGroupedBackground))
    }

    @ViewBuilder
    private var header: some View {
        // 結果画面では、タイトル＋タブ行をそのまま結果画面のヘッダー
        // （Result見出し・戻るボタン・出発日時・料金タブ）に置き換える。
        // マップからのフルスクリーン表示と共通（ResultHeaderView）。
        if selection.showingResult {
            ResultHeaderView(selection: selection) {
                selection.requestBack()
            }
        } else {
            VStack(spacing: 12) {
                Text("RouteSearch")
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(AppPalette.slate)

                HStack(spacing: 0) {
                    ForEach(TopTab.allCases, id: \.self) { t in
                        segment(title: t.rawValue, selected: topTab == t) {
                            topTab = t
                        }
                    }
                }
                .overlay(alignment: .bottom) {
                    Rectangle()
                        .fill(Color(.separator))
                        .frame(height: 0.5)
                }
            }
            .padding(.top, 10)
            .background(Color(.systemBackground))
        }
    }

    private func segment(
        title: String, selected: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            VStack(spacing: 9) {
                Text(title)
                    .font(.subheadline)
                    .bold()
                    .foregroundStyle(selected ? AppPalette.slate : .gray)
                ZStack {
                    if selected {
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

/// スクリーンショット撮影用のダミー結果（-ScreenshotResult 起動時のみ使用）。
enum ScreenshotDummy {
    static var result: LoadedResult {
        var params = SearchParams()
        params.fromId = "KANETSU-01"
        params.fromName = "前橋"
        params.fromPlaceName = "現在地"
        params.toId = "TOMEI-01"
        params.toName = "東京"
        params.toPlaceName = "名古屋駅"
        params.useDeparture = false
        params.fuelEconomyKmPerL = 15.1
        params.fuelPriceYenPerL = 170
        let response = FareResponse(
            from: NodeRef(nodeId: "KANETSU-01", name: "前橋", route: "KANETSU", company: "NEXCO_EAST"),
            to: NodeRef(nodeId: "TOMEI-01", name: "東京", route: "TOMEI", company: "NEXCO_CENTRAL"),
            vehicleClass: .ordinary,
            source: "published",
            distanceKm: 404.0,
            fares: FareSetDTO(normal: 10110, etc: 9250, midnight: 6480, holiday: 6480),
            conditions: FareConditionsDTO(departure: nil, isHoliday: false, isMidnightWindow: false),
            applied: AppliedFareDTO(etc: 9250, basis: "etc_normal"),
            breakdown: [],
            passed: [],
            dataVersion: "screenshot"
        )
        return LoadedResult(response: response, params: params)
    }
}
