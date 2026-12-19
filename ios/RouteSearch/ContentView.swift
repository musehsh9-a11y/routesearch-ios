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
    case settings
}

struct ContentView: View {
    @StateObject private var selection = RouteSelection()
    @State private var mainTab: MainTab = .search
    @State private var topTab: TopTab = .input
    /// TestFlight確認モードで選択中の画面サイズ（nil = 元のサイズ）。
    @State private var sizePreset: ScreenSizePreset?

    var body: some View {
        // TestFlight確認モード：選択サイズの枠の中にアプリ全体を表示する。
        if TestFlightCheck.isTestFlight, let preset = sizePreset {
            GeometryReader { geo in
                let scale = min(1, geo.size.width / preset.width, geo.size.height / preset.height)
                ZStack {
                    Color(white: 0.15).ignoresSafeArea()
                    appBody
                        .frame(width: preset.width, height: preset.height)
                        .background(Color(.systemBackground))
                        .clipped()
                        .overlay(Rectangle().stroke(Color.red, lineWidth: 2))
                        .scaleEffect(scale)
                    VStack {
                        Spacer()
                        Text("\(preset.name) \(Int(preset.width))×\(Int(preset.height))pt"
                             + (scale < 1 ? "（\(Int(scale * 100))%に縮小表示）" : ""))
                            .font(.caption).bold()
                            .foregroundStyle(.white)
                            .padding(.horizontal, 10).padding(.vertical, 4)
                            .background(Color.black.opacity(0.6), in: Capsule())
                            .padding(.bottom, 8)
                    }
                }
                .frame(width: geo.size.width, height: geo.size.height)
            }
        } else {
            appBody
        }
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
                if TestFlightCheck.isTestFlight {
                    DebugSettingsView(sizePreset: $sizePreset)
                        .opacity(mainTab == .settings ? 1 : 0)
                        .allowsHitTesting(mainTab == .settings)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            bottomBar
        }
        // キーボードで下タブバーが押し上げられないよう固定する。
        .ignoresSafeArea(.keyboard, edges: .bottom)
        // 入力欄以外のところをタップしたらキーボードを閉じる（アプリ全体）。
        .dismissKeyboardOnBackgroundTap()
    }

    /// 下タブ：Apple標準の浮いたピルは使わず、画面幅いっぱいのバーにする
    /// （アイコン大きめ＋ラベル、選択中は青）。
    private var bottomBar: some View {
        HStack(spacing: 0) {
            tabButton(tab: .search, title: "検索", icon: "location.north.fill")
            tabButton(tab: .map, title: "Map", icon: "map.fill")
            if TestFlightCheck.isTestFlight {
                tabButton(tab: .settings, title: "設定", icon: "gearshape.fill")
            }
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

    private var header: some View {
        VStack(spacing: 12) {
            if selection.showingResult {
                // 結果画面では、Result見出しと同じ行の左に戻るボタン、
                // 右に出発日時。戻るボタンは青い「‹」だけの自作。
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Button {
                        selection.requestBack()
                    } label: {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 20, weight: .semibold))
                            .foregroundStyle(Color.blue)
                            .frame(width: 28, height: 28)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    Text("Result")
                        .font(.system(size: 34, weight: .bold))
                    Spacer()
                    if let text = selection.resultDepartureText {
                        Text(text)
                            .font(.subheadline)
                            .bold()
                            .foregroundStyle(AppPalette.slate)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                }
                .padding(.horizontal, 16)
            } else {
                Text("RouteSearch")
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(AppPalette.slate)
            }

            // 結果画面のときだけ、タブ行をそのまま料金タブ（ETC／ETC2.0／通常）に置き換える。
            HStack(spacing: 0) {
                if selection.showingResult {
                    ForEach(FareMode.allCases, id: \.self) { m in
                        segment(
                            title: m.rawValue,
                            subtitle: FareMath.yenText(selection.resultFareYen[m]),
                            selected: selection.fareMode == m
                        ) {
                            selection.fareMode = m
                        }
                    }
                } else {
                    ForEach(TopTab.allCases, id: \.self) { t in
                        segment(title: t.rawValue, selected: topTab == t) {
                            topTab = t
                        }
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

    private func segment(
        title: String, subtitle: String? = nil, selected: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            VStack(spacing: subtitle == nil ? 9 : 2) {
                Text(title)
                    .font(subtitle == nil ? .subheadline : .footnote)
                    .bold()
                    .foregroundStyle(selected ? AppPalette.slate : .gray)
                if let subtitle {
                    Text(subtitle)
                        .font(.subheadline)
                        .bold()
                        .foregroundStyle(AppPalette.slate)
                        .padding(.bottom, 4)
                }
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


/// TestFlight判定。Apple公式の専用APIは無いため、標準的な方法を使う：
/// レシートが sandboxReceipt（TestFlightはサンドボックス環境）で、
/// かつ embedded.mobileprovision が無い（開発/アドホック配布ではない）場合にTestFlight。
/// App Store版は本番レシート（receipt）なので false になる。
enum TestFlightCheck {
    static var isTestFlight: Bool {
        #if DEBUG
        return true
        #else
        guard Bundle.main.appStoreReceiptURL?.lastPathComponent == "sandboxReceipt" else {
            return false
        }
        return Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision") == nil
        #endif
    }
}

/// 主要iPhoneの画面サイズ（pt、縦向き）。
/// 出典：Apple Human Interface Guidelines「Layout」の機種別寸法表。
struct ScreenSizePreset: Identifiable, Equatable {
    let name: String
    let width: CGFloat
    let height: CGFloat
    var id: String { "\(Int(width))x\(Int(height))" }

    static let all: [ScreenSizePreset] = [
        .init(name: "iPhone SE（第2/3世代）", width: 375, height: 667),
        .init(name: "iPhone 12/13 mini・X系", width: 375, height: 812),
        .init(name: "iPhone 12/13/14・16e", width: 390, height: 844),
        .init(name: "iPhone 15/16系", width: 393, height: 852),
        .init(name: "iPhone 16 Pro系", width: 402, height: 874),
        .init(name: "iPhone 11/XR", width: 414, height: 896),
        .init(name: "iPhone 12/13 Pro Max・14 Plus", width: 428, height: 926),
        .init(name: "iPhone 15/16 Plus系", width: 430, height: 932),
        .init(name: "iPhone 16 Pro Max系", width: 440, height: 956),
    ]
}

/// TestFlightだけに出る設定タブ：画面サイズ確認モード。
struct DebugSettingsView: View {
    @Binding var sizePreset: ScreenSizePreset?

    var body: some View {
        NavigationStack {
            List {
                Section("画面サイズ確認（TestFlightのみ）") {
                    row(title: "元のサイズ", subtitle: "この端末のサイズで表示", selected: sizePreset == nil) {
                        sizePreset = nil
                    }
                    ForEach(ScreenSizePreset.all) { preset in
                        row(
                            title: preset.name,
                            subtitle: "\(Int(preset.width)) × \(Int(preset.height)) pt",
                            selected: sizePreset == preset
                        ) {
                            sizePreset = preset
                        }
                    }
                }
                Section {
                    Text("選ぶとアプリ全体がそのサイズの枠（赤枠）の中に表示されます。端末より大きいサイズは縮小表示になります。戻すときは「元のサイズ」を選んでください。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("設定")
        }
    }

    private func row(title: String, subtitle: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).foregroundStyle(.primary)
                    Text(subtitle).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                if selected {
                    Image(systemName: "checkmark").foregroundStyle(Color.blue)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
