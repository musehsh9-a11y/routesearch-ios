import SwiftUI
import UIKit

/// 結果画面のヘッダー：Result見出しと同じ行の左に戻るボタン（青い「‹」だけ）、
/// 右に出発日時、下に料金タブ（ETC／ETC2.0／通常、金額付き）。
/// 入力・履歴・Myコースからの遷移ではContentViewの上部に、
/// マップからの遷移ではフルスクリーン表示の上部に、同じものを出す。
struct ResultHeaderView: View {
    @ObservedObject var selection: RouteSelection
    var onBack: () -> Void

    var body: some View {
        VStack(spacing: 12) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Button(action: onBack) {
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

            HStack(spacing: 0) {
                ForEach(FareMode.allCases, id: \.self) { m in
                    fareSegment(mode: m)
                }
            }
            .overlay(alignment: .bottom) {
                Rectangle()
                    .fill(Color(.separator))
                    .frame(height: 0.5)
            }

            // ETC2.0はETCと同額表示のため、割引が反映されていないことを注記する。
            if selection.fareMode == .etc2 {
                Text("ETCと同額表示です。圏央道などのETC2.0割引は含みません。")
                    .font(.caption2)
                    .foregroundStyle(.gray)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 16)
            }
        }
        .padding(.top, 10)
        .background(Color(.systemBackground))
    }

    private func fareSegment(mode m: FareMode) -> some View {
        Button {
            selection.fareMode = m
        } label: {
            VStack(spacing: 2) {
                Text(m.rawValue)
                    .font(.footnote)
                    .bold()
                    .foregroundStyle(selection.fareMode == m ? AppPalette.slate : .gray)
                Text(FareMath.yenText(selection.resultFareYen[m]))
                    .font(.subheadline)
                    .bold()
                    .foregroundStyle(AppPalette.slate)
                    .padding(.bottom, 4)
                ZStack {
                    if selection.fareMode == m {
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

/// マップから検索したときの結果画面。入力画面から検索したときと
/// 同じ画面（ヘッダー＋カード類）をフルスクリーンで出す。
/// 戻るボタンでマップに戻る。
struct ResultScreenView: View {
    let loaded: LoadedResult
    @ObservedObject var selection: RouteSelection
    var onBack: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            ResultHeaderView(selection: selection, onBack: onBack)
            ResultView(loaded: loaded, selection: selection)
        }
        .background(Color(.systemBackground))
        .keyboardCloseToolbar()
    }
}

/// 結果画面：旧アプリの Result デザイン。
/// ETC／ETC2.0／通常タブ、From/Toカード、紺バー（時刻・所要・距離）、
/// 合計・一人あたり・内訳。
/// ETC2.0 の料金は API に無いため ETC と同額を表示する。
struct ResultView: View {
    let loaded: LoadedResult
    @ObservedObject var selection: RouteSelection

    @EnvironmentObject private var store: AppStore
    @Environment(\.colorScheme) private var colorScheme
    @State private var people: Int
    @State private var showBreakdown = false
    @State private var searchedAt = Date()
    @State private var shareItem: ShareImageItem?

    init(loaded: LoadedResult, selection: RouteSelection) {
        self.loaded = loaded
        self.selection = selection
        _people = State(initialValue: max(1, loaded.params.people))
    }

    private var response: FareResponse { loaded.response }
    private var params: SearchParams { loaded.params }

    private func tollYen(for mode: FareMode) -> Int? {
        switch mode {
        case .etc, .etc2: return response.applied.etc ?? response.fares.etc
        case .normal: return response.fares.normal
        }
    }

    private var mode: FareMode { selection.fareMode }

    private var tollYen: Int? { tollYen(for: mode) }

    private var gasolineYen: Int? {
        FareMath.gasolineCostYen(
            distanceKm: response.distanceKm,
            economyKmPerL: params.fuelEconomyKmPerL,
            priceYenPerL: params.fuelPriceYenPerL
        )
    }

    private var totalYen: Int? {
        guard let tollYen else { return nil }
        return tollYen + (gasolineYen ?? 0)
    }

    private var departureDate: Date {
        params.useDeparture ? params.departure : searchedAt
    }

    /// 所要時間の目安（APIに所要時間は無いため距離÷平均84km/hで概算）。
    private var durationMinutes: Int? {
        guard let km = response.distanceKm, km > 0 else { return nil }
        return Int((km / 84.0 * 60).rounded())
    }

    private var arrivalDate: Date? {
        guard let durationMinutes else { return nil }
        return departureDate.addingTimeInterval(TimeInterval(durationMinutes * 60))
    }

    var body: some View {
        GeometryReader { geo in
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                // Result見出し・料金タブは上部ヘッダー（ResultHeaderView）側に出す。
                // カードは画面幅いっぱいにせず、左右に余白を取る（旧アプリの見本に合わせる）。
                // カードの高さもカード間の間隔（16pt）も固定。大きい画面で余った縦は
                // 下に置き、小さい画面で収まらなければスクロールする。
                VStack(alignment: .leading, spacing: 16) {
                    actionRow
                    routeCard
                    navyBar
                    totalCard(editable: true)
                    perPersonCard
                    breakdownCard
                }
                .padding(.horizontal, 36)
                // アイコン行がヘッダー（料金タブの下線）にくっつかないよう上にも間隔を取る。
                .padding(.top, 16)
            }
            .padding(.bottom, 16)
            .frame(minHeight: geo.size.height, alignment: .top)
        }
        }
        .background(Color(.systemBackground))
        .dismissKeyboardOnBackgroundTap()
        // 戻るボタンはヘッダー（Result見出しの左）の自作ボタンを使うため、
        // 標準ナビゲーションバーは隠す。バーを隠すと左端フリック
        // （interactive pop）も無効になるので、gesture delegateを差し替えて
        // フリックだけ生かす。マップからのフルスクリーン表示では
        // NavigationStackが無いので何もしない（戻るはヘッダーのボタン）。
        .toolbar(.hidden, for: .navigationBar)
        .background {
            InteractivePopEnabler()
        }
        .sheet(item: $shareItem) { item in
            ActivityView(activityItems: [item.image])
        }
        .sheet(isPresented: $showBreakdown) {
            NavigationStack {
                breakdownDetail
                    .navigationTitle("料金内訳")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("閉じる") { showBreakdown = false }
                        }
                    }
            }
        }
        // 表示中は上部タブ行を料金タブに切り替える（戻れば元に戻る）。
        .onAppear {
            selection.fareMode = .etc
            selection.resultDepartureText = "\(Self.dateTimeText(departureDate))-発"
            selection.resultFareYen = Dictionary(
                uniqueKeysWithValues: FareMode.allCases.compactMap { m in
                    tollYen(for: m).map { (m, $0) }
                }
            )
            selection.showingResult = true
        }
        .onDisappear {
            // 結果画面から戻る時（入力・マップ経由どちらも）5回に1回
            // インタースティシャルを出す。
            AdsManager.shared.noteResultClosed()
            selection.showingResult = false
            selection.resultDepartureText = nil
            selection.resultFareYen = [:]
        }
    }

    // MARK: - アクション（Myコース／料金内訳／シェア）

    private var actionRow: some View {
        HStack(spacing: 28) {
            Button {
                store.toggleFavorite(params: params)
            } label: {
                actionLabel(
                    icon: store.isFavorite(params) ? "heart.fill" : "heart",
                    title: "Myコース",
                    color: .pink
                )
            }
            .buttonStyle(.plain)

            Button {
                showBreakdown = true
            } label: {
                actionLabel(icon: "dollarsign", title: "料金内訳", color: .blue)
            }
            .buttonStyle(.plain)

            Button {
                shareItem = renderShareImage().map { ShareImageItem(image: $0) }
            } label: {
                actionLabel(icon: "camera.fill", title: "シェア", color: .blue)
            }
            .buttonStyle(.plain)
            Spacer()
        }
        .padding(.leading, 8)
    }

    private func actionLabel(icon: String, title: String, color: Color) -> some View {
        VStack(spacing: 3) {
            Image(systemName: icon)
                .font(.system(size: 17))
            Text(title)
                .font(.footnote)
                .bold()
        }
        .foregroundStyle(color)
    }

    /// シェア用画像：画面スクショではなく、結果カードを固定幅で描画して画像化する。
    /// 機種の画面サイズによらず途切れない（高さは内容に合わせて伸びる）。
    private var shareSnapshotView: some View {
        VStack(spacing: 0) {
            ResultHeaderView(selection: selection, onBack: {})
            VStack(alignment: .leading, spacing: 16) {
                routeCard
                navyBar
                totalCard(editable: false)
                perPersonCard
                breakdownCard
            }
            .padding(.horizontal, 36)
            .padding(.top, 16)
            .padding(.bottom, 16)
        }
        .frame(width: 390)
        .background(Color(.systemBackground))
        .environment(\.colorScheme, colorScheme)
    }

    @MainActor
    private func renderShareImage() -> UIImage? {
        let renderer = ImageRenderer(content: shareSnapshotView)
        renderer.scale = 3
        return renderer.uiImage
    }

    // MARK: - From/To カード

    private var routeCard: some View {
        VStack(spacing: 0) {
            routeRow(label: "From", name: params.displayFrom)
            connector
            if params.hasVia {
                routeRow(label: "Via", name: params.displayVia)
                connector
            }
            routeRow(label: "To", name: params.displayTo)
        }
        .padding(.vertical, 14)
        .background(Color(.systemBackground), in: RoundedRectangle(cornerRadius: 14))
        .shadow(color: .black.opacity(0.06), radius: 10, y: 3)
    }

    private func routeRow(label: String, name: String) -> some View {
        HStack(spacing: 12) {
            Circle()
                .fill(Color.gray)
                .frame(width: 10, height: 10)
            VStack(alignment: .leading, spacing: 2) {
                Text(label)
                    .font(.caption)
                    .fontWeight(.semibold)
                    .foregroundStyle(.gray)
                Text(name)
                    .font(.system(size: 19, weight: .bold))
                    .foregroundStyle(AppPalette.slate)
                    // 長い地名はまず文字を少し縮めて1行に収め、
                    // それでも収まらない場合だけ2行まで許す（途切れさせない）。
                    .lineLimit(2)
                    .minimumScaleFactor(0.7)
            }
            Spacer()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 6)
    }

    private var connector: some View {
        HStack(spacing: 12) {
            ZStack {
                Path { path in
                    path.move(to: CGPoint(x: 5, y: 0))
                    path.addLine(to: CGPoint(x: 5, y: 10))
                }
                .stroke(
                    Color.gray,
                    style: StrokeStyle(lineWidth: 2.5, lineCap: .round, dash: [0.1, 5])
                )
            }
            .frame(width: 10, height: 10)
            Spacer()
        }
        .padding(.leading, 16)
    }

    // MARK: - 紺バー（出発 ▶ 到着・所要・距離）

    /// 紺バーの表記: 「0:32 → 5:11頃（約4時間39分）・391km」
    private var navyBarText: String {
        var text = Self.shortTimeText(departureDate)
        if let arrivalDate {
            text += " → \(Self.shortTimeText(arrivalDate))頃"
        }
        if let durationMinutes {
            text += "（約\(Self.durationText(minutes: durationMinutes))）"
        }
        if let km = response.distanceKm {
            text += "・\(Int(km.rounded()))km"
        }
        return text
    }

    private var navyBar: some View {
        Text(navyBarText)
            .frame(maxWidth: .infinity, alignment: .leading)
        // 時刻・所要・距離を改行させず1行に収める。
        .font(.footnote)
        .bold()
        .lineLimit(1)
        .minimumScaleFactor(0.8)
        .foregroundStyle(.white)
        .padding(.horizontal, 14)
        .frame(height: 52)
        .background(AppPalette.navy, in: RoundedRectangle(cornerRadius: 14))
    }

    // MARK: - 合計・一人あたり・内訳

    /// editable=false はシェア画像用（人数入力欄をテキスト表示にする）。
    private func totalCard(editable: Bool) -> some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 2) {
                Text(totalYen?.formatted(.number) ?? "—")
                    .font(.system(size: 34, weight: .bold))
                    .foregroundStyle(AppPalette.slate)
                Text("合計金額")
                    .font(.footnote)
                    .bold()
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Text("÷")
                .foregroundStyle(.secondary)
            if editable {
                TextField("人数", value: $people, format: .number)
                    .keyboardType(.numberPad)
                    .multilineTextAlignment(.center)
                    .font(.headline)
                    .frame(width: 48, height: 36)
                    .background(
                        RoundedRectangle(cornerRadius: 8)
                            .stroke(Color(.separator), lineWidth: 1)
                    )
                    .onChange(of: people) { _, newValue in
                        if newValue < 1 { people = 1 }
                        if newValue > 99 { people = 99 }
                    }
            } else {
                Text("\(people)")
                    .multilineTextAlignment(.center)
                    .font(.headline)
                    .frame(width: 48, height: 36)
                    .background(
                        RoundedRectangle(cornerRadius: 8)
                            .stroke(Color(.separator), lineWidth: 1)
                    )
            }
        }
        .padding(18)
        .background(Color(.systemBackground), in: RoundedRectangle(cornerRadius: 14))
        .shadow(color: .black.opacity(0.06), radius: 10, y: 3)
    }

    private var perPersonCard: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(
                totalYen.map {
                    FareMath.perPersonYen(total: $0, people: people).formatted(.number)
                } ?? "—"
            )
            .font(.system(size: 34, weight: .bold))
            .foregroundStyle(AppPalette.slate)
            Text("一人あたり")
                .font(.footnote)
                .bold()
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(18)
        .background(Color(.systemBackground), in: RoundedRectangle(cornerRadius: 14))
        .shadow(color: .black.opacity(0.06), radius: 10, y: 3)
    }

    private var breakdownCard: some View {
        VStack(spacing: 0) {
            breakdownRow(
                color: .blue,
                label: "高速料金(\(mode.rawValue))",
                value: tollYen
            )
            Divider()
                .padding(.leading, 34)
            breakdownRow(color: AppPalette.cyan, label: "ガソリン代", value: gasolineYen)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 2)
        .background(Color(.systemBackground), in: RoundedRectangle(cornerRadius: 16))
        .shadow(color: .black.opacity(0.06), radius: 10, y: 3)
    }

    private func breakdownRow(color: Color, label: String, value: Int?) -> some View {
        HStack(spacing: 12) {
            RoundedRectangle(cornerRadius: 3)
                .fill(color)
                .frame(width: 14, height: 14)
            Text(label)
                .bold()
                .foregroundStyle(AppPalette.slate)
            Spacer()
            Text(FareMath.yenText(value))
                .bold()
                .foregroundStyle(AppPalette.slate)
        }
        .padding(.vertical, 14)
    }

    // MARK: - 料金内訳シート（路線別・通過IC・割引の詳細）

    private var breakdownDetail: some View {
        List {
            Section("高速料金") {
                HStack {
                    Text("適用（\(response.applied.basisLabel)）")
                    Spacer()
                    Text(FareMath.yenText(response.applied.etc ?? response.fares.etc)).bold()
                }
                detailRow("ETC通常", response.fares.etc)
                detailRow("深夜割引", response.fares.midnight)
                detailRow("休日割引", response.fares.holiday)
                detailRow("通常料金", response.fares.normal)
            }

            Section("ガソリン代") {
                HStack {
                    Text("ガソリン代")
                    Spacer()
                    Text(FareMath.yenText(gasolineYen))
                }
                Text("距離 \(FareMath.kmText(response.distanceKm)) ÷ 燃費 \(params.fuelEconomyKmPerL.formatted(.number.precision(.fractionLength(1)))) km/L × \(params.fuelPriceYenPerL)円/L")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            if !response.breakdown.isEmpty {
                Section("路線別の内訳（通常料金の按分）") {
                    ForEach(response.breakdown) { row in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(row.routeName)
                                Text(FareMath.kmText(row.km))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text(FareMath.yenText(row.fareShare))
                        }
                    }
                }
            } else if response.source == "published" {
                Section("路線別の内訳") {
                    Text("この区間は公表料金表のデータのため、路線別の内訳はありません。")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }

            if response.passed.count > 2 {
                Section("通過IC（\(response.passed.count)）") {
                    ForEach(Array(response.passed.enumerated()), id: \.element.id) { index, node in
                        HStack {
                            Text("\(index + 1)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .frame(width: 28, alignment: .trailing)
                            Text(node.name)
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func detailRow(_ label: String, _ value: Int?) -> some View {
        if let value {
            HStack {
                Text(label).foregroundStyle(.secondary)
                Spacer()
                Text(FareMath.yenText(value)).foregroundStyle(.secondary)
            }
            .font(.subheadline)
        }
    }

    // MARK: - 日時フォーマット

    private static let dateTimeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "ja_JP")
        f.dateFormat = "yyyy年M月d日 HH:mm"
        return f
    }()

    private static let timeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "ja_JP")
        f.dateFormat = "HH:mm"
        return f
    }()

    private static func dateTimeText(_ date: Date) -> String {
        dateTimeFormatter.string(from: date)
    }

    private static func timeText(_ date: Date) -> String {
        timeFormatter.string(from: date)
    }

    private static let shortTimeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "ja_JP")
        f.dateFormat = "H:mm"
        return f
    }()

    private static func shortTimeText(_ date: Date) -> String {
        shortTimeFormatter.string(from: date)
    }

    private static func durationText(minutes: Int) -> String {
        let h = minutes / 60
        let m = minutes % 60
        return h > 0 ? "\(h)時間\(m)分" : "\(m)分"
    }
}

/// ナビゲーションバーを隠した画面でも左端フリック（interactive pop）を
/// 有効にする。バーを隠すと標準のgesture delegateがフリックを止めるため、
/// delegateを差し替えて「戻る先があるときだけ開始可」にする。
private struct InteractivePopEnabler: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> EnablerViewController {
        EnablerViewController()
    }

    func updateUIViewController(_ viewController: EnablerViewController, context: Context) {
        viewController.enableInteractivePop()
    }

    final class EnablerViewController: UIViewController, UIGestureRecognizerDelegate {
        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            enableInteractivePop()
        }

        func enableInteractivePop() {
            guard let recognizer = navigationController?.interactivePopGestureRecognizer
            else { return }
            recognizer.delegate = self
            recognizer.isEnabled = true
        }

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            (navigationController?.viewControllers.count ?? 0) > 1
        }
    }
}

/// シェア画像をシートで出すためのラッパー。
private struct ShareImageItem: Identifiable {
    let id = UUID()
    let image: UIImage
}

/// 標準の共有シート（画像共有用）。
private struct ActivityView: UIViewControllerRepresentable {
    let activityItems: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: activityItems, applicationActivities: nil)
    }

    func updateUIViewController(
        _ uiViewController: UIActivityViewController, context: Context
    ) {}
}
