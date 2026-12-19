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
                        // シート類も枠の中に出すため、枠サイズと座標空間を渡す。
                        .environment(\.sizeFrameSize, CGSize(width: preset.width, height: preset.height))
                        .coordinateSpace(name: SizeFrameCoordinateSpace.name)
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

// MARK: - サイズ確認モード用の枠内シート
//
// 標準の .sheet / .fullScreenCover は画面全体に提示されるため、
// サイズ確認モードの赤枠の外に出てしまう。枠内モードのときだけ
// 同じ中身を枠内のオーバーレイ（下からせり上がるシート風）で表示し、
// 通常モードでは標準シートをそのまま使う（挙動は変えない）。

enum SizeFrameCoordinateSpace {
    static let name = "sizeFrame"
}

private struct SizeFrameSizeKey: EnvironmentKey {
    static let defaultValue: CGSize? = nil
}

/// 枠内シートを閉じるためのコールバック（標準の dismiss の代わり）。
/// 枠内シートの中身にだけ注入され、通常モードでは nil。
private struct FramedSheetDismissKey: EnvironmentKey {
    static let defaultValue: (() -> Void)? = nil
}

extension EnvironmentValues {
    /// サイズ確認モードの枠サイズ（通常モードでは nil）。
    var sizeFrameSize: CGSize? {
        get { self[SizeFrameSizeKey.self] }
        set { self[SizeFrameSizeKey.self] = newValue }
    }
    var framedSheetDismiss: (() -> Void)? {
        get { self[FramedSheetDismissKey.self] }
        set { self[FramedSheetDismissKey.self] = newValue }
    }
}

/// 枠内シートの高さ段階（標準シートの detent 相当）。
enum FramedSheetDetent {
    case medium
    case large
    case height(CGFloat)

    func height(in total: CGFloat) -> CGFloat {
        switch self {
        case .medium: return total * 0.5
        case .large: return total * 0.92
        case .height(let h): return min(h, total * 0.92)
        }
    }
}

/// 枠内オーバーレイの配置：提示元ビューの位置・大きさに関係なく、
/// 枠（赤枠）の左上にぴったり合わせて中身を置く。
private struct FramedOverlayHost<Content: View>: View {
    let frameSize: CGSize
    @ViewBuilder var content: () -> Content

    var body: some View {
        GeometryReader { geo in
            let rect = geo.frame(in: .named(SizeFrameCoordinateSpace.name))
            content()
                .frame(width: frameSize.width, height: frameSize.height)
                .offset(x: -rect.minX, y: -rect.minY)
        }
    }
}

/// 枠内シート本体：下からせり上がり、つまみドラッグで高さ段階の
/// 切り替えと、下へ大きく引いたときのクローズができる。
private struct FramedSheetContainer<Content: View>: View {
    let frameSize: CGSize
    let detents: [FramedSheetDetent]
    let background: Color
    /// true のとき medium 高さでは背景を暗くせず、背後（地図）を操作できる。
    let backgroundInteraction: Bool
    let onClose: () -> Void
    @ViewBuilder var content: () -> Content

    @State private var detentIndex = 0
    @State private var dragOffset: CGFloat = 0

    private var baseHeight: CGFloat {
        detents[min(detentIndex, detents.count - 1)].height(in: frameSize.height)
    }

    private var sheetHeight: CGFloat {
        min(max(baseHeight - dragOffset, 0), frameSize.height * 0.96)
    }

    private var showsDim: Bool {
        !backgroundInteraction || sheetHeight > frameSize.height * 0.55
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            if showsDim {
                Color.black.opacity(0.3)
                    .onTapGesture { onClose() }
                    .transition(.opacity)
            }
            VStack(spacing: 0) {
                Capsule()
                    .fill(Color.secondary.opacity(0.5))
                    .frame(width: 36, height: 5)
                    .padding(.top, 6)
                    .padding(.bottom, 2)
                    .frame(maxWidth: .infinity)
                    .contentShape(Rectangle())
                    .gesture(dragGesture)
                content()
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            }
            .frame(width: frameSize.width, height: sheetHeight)
            .background(background)
            .clipShape(UnevenRoundedRectangle(topLeadingRadius: 20, topTrailingRadius: 20))
            .shadow(color: .black.opacity(0.2), radius: 12, y: -2)
            .transition(.move(edge: .bottom))
        }
        .frame(width: frameSize.width, height: frameSize.height)
        // キーボードでシート自体の大きさが変わらないようにする
        // （枠サイズでの見え方確認が目的のため）。
        .ignoresSafeArea(.keyboard, edges: .bottom)
    }

    private var dragGesture: some Gesture {
        DragGesture()
            .onChanged { value in
                dragOffset = value.translation.height
            }
            .onEnded { value in
                let target = baseHeight - value.translation.height
                let smallest = detents.map { $0.height(in: frameSize.height) }.min() ?? baseHeight
                withAnimation(.easeInOut(duration: 0.25)) {
                    dragOffset = 0
                    if target < smallest * 0.6 {
                        onClose()
                    } else if let nearest = detents.indices.min(by: {
                        abs(detents[$0].height(in: frameSize.height) - target)
                            < abs(detents[$1].height(in: frameSize.height) - target)
                    }) {
                        detentIndex = nearest
                    }
                }
            }
    }
}

/// isPresented 版：枠内モードでは枠内シート、通常は標準シート。
private struct FramedSheetModifier<SheetContent: View>: ViewModifier {
    @Binding var isPresented: Bool
    let detents: [FramedSheetDetent]
    let background: Color
    let backgroundInteraction: Bool
    let onDismiss: (() -> Void)?
    @ViewBuilder var sheetContent: () -> SheetContent

    @Environment(\.sizeFrameSize) private var frameSize

    func body(content: Content) -> some View {
        if let frameSize {
            let presentedBinding = $isPresented
            content
                .overlay {
                    if isPresented {
                        FramedOverlayHost(frameSize: frameSize) {
                            FramedSheetContainer(
                                frameSize: frameSize,
                                detents: detents,
                                background: background,
                                backgroundInteraction: backgroundInteraction,
                                onClose: { presentedBinding.wrappedValue = false }
                            ) {
                                sheetContent()
                                    .environment(\.framedSheetDismiss, { presentedBinding.wrappedValue = false })
                            }
                        }
                    }
                }
                .animation(.easeInOut(duration: 0.25), value: isPresented)
                .onChange(of: isPresented) { _, newValue in
                    if !newValue { onDismiss?() }
                }
        } else {
            content.sheet(isPresented: $isPresented, onDismiss: onDismiss) {
                sheetContent()
            }
        }
    }
}

/// item 版：枠内モードでは枠内シート、通常は標準シート。
private struct FramedSheetItemModifier<Item: Identifiable, SheetContent: View>: ViewModifier {
    @Binding var item: Item?
    let detents: [FramedSheetDetent]
    let background: Color
    @ViewBuilder var sheetContent: (Item) -> SheetContent

    @Environment(\.sizeFrameSize) private var frameSize

    func body(content: Content) -> some View {
        if let frameSize {
            let itemBinding = $item
            content
                .overlay {
                    if let item {
                        FramedOverlayHost(frameSize: frameSize) {
                            FramedSheetContainer(
                                frameSize: frameSize,
                                detents: detents,
                                background: background,
                                backgroundInteraction: false,
                                onClose: { itemBinding.wrappedValue = nil }
                            ) {
                                sheetContent(item)
                                    .environment(\.framedSheetDismiss, { itemBinding.wrappedValue = nil })
                            }
                        }
                    }
                }
                .animation(.easeInOut(duration: 0.25), value: item?.id)
        } else {
            content.sheet(item: $item) { item in
                sheetContent(item)
            }
        }
    }
}

/// item 版フルスクリーン：枠内モードでは枠いっぱいのオーバーレイ、
/// 通常は標準の fullScreenCover。
private struct FramedFullScreenCoverModifier<Item: Identifiable, CoverContent: View>: ViewModifier {
    @Binding var item: Item?
    @ViewBuilder var coverContent: (Item) -> CoverContent

    @Environment(\.sizeFrameSize) private var frameSize

    func body(content: Content) -> some View {
        if let frameSize {
            let itemBinding = $item
            content
                .overlay {
                    if let item {
                        FramedOverlayHost(frameSize: frameSize) {
                            coverContent(item)
                                .frame(width: frameSize.width, height: frameSize.height)
                                .background(Color(.systemBackground))
                                .environment(\.framedSheetDismiss, { itemBinding.wrappedValue = nil })
                                .transition(.move(edge: .bottom))
                        }
                    }
                }
                .animation(.easeInOut(duration: 0.25), value: item?.id)
        } else {
            content.fullScreenCover(item: $item) { item in
                coverContent(item)
            }
        }
    }
}

extension View {
    /// サイズ確認モードでは枠内シートとして表示する .sheet 代替。
    func framedSheet<SheetContent: View>(
        isPresented: Binding<Bool>,
        detents: [FramedSheetDetent] = [.large],
        background: Color = Color(.systemBackground),
        backgroundInteraction: Bool = false,
        onDismiss: (() -> Void)? = nil,
        @ViewBuilder content: @escaping () -> SheetContent
    ) -> some View {
        modifier(FramedSheetModifier(
            isPresented: isPresented,
            detents: detents,
            background: background,
            backgroundInteraction: backgroundInteraction,
            onDismiss: onDismiss,
            sheetContent: content
        ))
    }

    /// サイズ確認モードでは枠内シートとして表示する .sheet(item:) 代替。
    func framedSheet<Item: Identifiable, SheetContent: View>(
        item: Binding<Item?>,
        detents: [FramedSheetDetent] = [.large],
        background: Color = Color(.systemBackground),
        @ViewBuilder content: @escaping (Item) -> SheetContent
    ) -> some View {
        modifier(FramedSheetItemModifier(
            item: item,
            detents: detents,
            background: background,
            sheetContent: content
        ))
    }

    /// サイズ確認モードでは枠内表示になる .fullScreenCover(item:) 代替。
    func framedFullScreenCover<Item: Identifiable, CoverContent: View>(
        item: Binding<Item?>,
        @ViewBuilder content: @escaping (Item) -> CoverContent
    ) -> some View {
        modifier(FramedFullScreenCoverModifier(item: item, coverContent: content))
    }
}
