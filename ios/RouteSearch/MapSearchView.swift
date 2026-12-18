import CoreLocation
import MapKit
import SwiftUI

/// Mapタブ：Appleマップの型（全画面地図＋右のフローティング操作＋下の公式ハーフモーダル）。
/// このタブで完結する：場所を探す（検索バー／地図上の施設アイコンをタップ）→
/// 場所パネルで条件を決めて「ここに行く」→ 結果もシートに出る。検索タブへは飛ばない。
/// シートは下のタブバーごと覆う（閉じればタブに戻れる。感触は公式の挙動そのまま）。
/// 地点は最寄りICに変換してIC間で料金計算する（解決はAPI側）。
struct MapSearchView: View {
    @ObservedObject var selection: RouteSelection
    @EnvironmentObject private var store: AppStore
    @StateObject private var runner = FareRunner()
    @StateObject private var searcher = PlaceSearcher()
    @StateObject private var location = LocationProvider()
    @StateObject private var placeRecents = PlaceRecentsStore()

    @AppStorage("fuelEconomyKmPerL") private var fuelEconomy: Double = 15.0
    @AppStorage("fuelPriceYenPerL") private var fuelPrice: Int = 170
    @AppStorage("peopleCount") private var people: Int = 1

    private let client = APIClient()

    @State private var camera = MapCameraPosition.region(
        MKCoordinateRegion(
            center: CLLocationCoordinate2D(latitude: 35.6812, longitude: 139.7671),
            span: MKCoordinateSpan(latitudeDelta: 0.12, longitudeDelta: 0.12)
        )
    )
    @State private var didInitialCenter = false
    @State private var visibleRegion = MKCoordinateRegion(
        center: CLLocationCoordinate2D(latitude: 35.6812, longitude: 139.7671),
        span: MKCoordinateSpan(latitudeDelta: 0.5, longitudeDelta: 0.5)
    )
    @State private var userCoordinate: CLLocationCoordinate2D?
    /// 地図で選んだ場所（検索結果 or 施設アイコンのタップ）。
    @State private var pin: CLLocationCoordinate2D?
    @State private var pinName: String?
    @State private var pinCategory: MKPointOfInterestCategory?
    @State private var pinKm: Double?
    @State private var featureSelection: MapFeature?
    @State private var nearestFailed = false
    @State private var outsideJapan = false
    /// 場所パネル（条件＋From/To＋ここに行く）を表示するか。
    @State private var showPanel = false
    @State private var fullResult: LoadedResult?
    @State private var pickerTarget: RouteSelection.Target?
    @State private var showDateSheet = false
    @State private var showVehicleSheet = false
    @State private var query = ""
    /// 公式ハーフモーダル（シート）を開いているか。閉じている間は検索ボタンだけ。
    /// シートの中身は検索／カテゴリ結果／場所／結果の全状態を含む。
    @State private var searchOpen = false
    /// 「周辺を検索」で選んだカテゴリ（結果表示中）。
    @State private var activeCategory: NearbyCategory?
    @State private var sheetDetent: PresentationDetent = .medium
    @FocusState private var searchFocused: Bool

    private var params: SearchParams {
        var p = SearchParams()
        if let n = selection.fromNode {
            p.fromId = n.nodeId
            p.fromName = n.name
            p.fromRouteName = n.routeName
            p.fromPlaceName = selection.fromPlace ?? ""
        }
        if let n = selection.viaNode {
            p.viaId = n.nodeId
            p.viaName = n.name
            p.viaRouteName = n.routeName
            p.viaPlaceName = selection.viaPlace ?? ""
        }
        if let n = selection.toNode {
            p.toId = n.nodeId
            p.toName = n.name
            p.toRouteName = n.routeName
            p.toPlaceName = selection.toPlace ?? ""
        }
        p.vehicleClass = selection.vehicleClass
        p.useDeparture = selection.useDeparture
        p.departure = selection.departure
        p.fuelEconomyKmPerL = fuelEconomy
        p.fuelPriceYenPerL = fuelPrice
        p.people = people
        return p
    }

    /// 検索バーはシートを開いている間だけ出す。場所・結果の表示中は
    /// From/To行から同じことができるので出さない。
    private var showsSearchBar: Bool {
        !showPanel && runner.result == nil
    }

    /// ピンの色：カテゴリが分かればその色、住所などカテゴリなし／未対応は赤。
    private var pinTint: Color {
        let color = PlaceCategoryIcon.color(pinCategory)
        return color == .gray ? .red : color
    }

    var body: some View {
        mapView
            .dismissKeyboardOnBackgroundTap()
            .onAppear {
                Task { await centerOnUserInitially() }
            }
            .sheet(isPresented: $searchOpen, onDismiss: { searchFocused = false }) {
                sheetContent
                    .presentationDetents([.medium, .large], selection: $sheetDetent)
                    .presentationDragIndicator(.visible)
                    .presentationCornerRadius(20)
                    .presentationBackground(Color(.systemBackground))
                    .presentationBackgroundInteraction(.enabled(upThrough: .medium))
            }
    }

    /// 左下の検索ボタン（虫眼鏡）。押すと検索パネルがせり上がる。
    /// キーボードは自動で出さない（検索欄をタップした時だけ出す）。
    private var searchButton: some View {
        Button {
            sheetDetent = .medium
            searchOpen = true
        } label: {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(.blue)
                .frame(width: 52, height: 52)
                .background(Color(.systemBackground), in: RoundedRectangle(cornerRadius: 14))
                .shadow(color: .black.opacity(0.18), radius: 6, y: 2)
        }
    }

    private var mapView: some View {
        Map(position: $camera, selection: $featureSelection) {
            // 現在地はMapKit標準の青ドット。
            UserAnnotation()
            // 選んだ場所のピン。検索結果（住所など地図上の施設でないもの）は
            // MapKitの選択ハイライトが出ないので、自前でMarkerを立てる。
            // Appleマップの選択中スポット風に、カテゴリのアイコン＋色＋場所名ラベル。
            if let pin {
                Marker(
                    pinName ?? "選択した場所",
                    systemImage: PlaceCategoryIcon.symbol(pinCategory),
                    coordinate: pin
                )
                .tint(pinTint)
            }
        }
        .overlay(alignment: .topTrailing) {
            floatingControls
                .padding(.trailing, 12)
                .padding(.top, 100)
        }
        .overlay(alignment: .bottomLeading) {
            if !searchOpen {
                searchButton
                    .padding(.leading, 16)
                    .padding(.bottom, 16)
            }
        }
        .onMapCameraChange(frequency: .onEnd) { context in
            visibleRegion = context.region
        }
        .onChange(of: featureSelection) { _, feature in
            guard let feature else { return }
            Task { await pickPlace(coordinate: feature.coordinate, name: feature.title, movesCamera: false) }
        }
    }

    /// 初回表示時は現在地を中心にする（Appleマップ同様）。2回目以降は触らない。
    private func centerOnUserInitially() async {
        guard !didInitialCenter else { return }
        didInitialCenter = true
        await centerOnUser()
    }

    // MARK: 右側のフローティング操作（Appleマップ風の縦ピル）

    private var floatingControls: some View {
        Button {
            Task { await centerOnUser() }
        } label: {
            Image(systemName: "location.fill")
                .font(.system(size: 19))
                .foregroundStyle(AppPalette.slate)
                .frame(width: 48, height: 48)
        }
        .background(Color(.systemBackground), in: RoundedRectangle(cornerRadius: 12))
        .shadow(color: .black.opacity(0.18), radius: 6, y: 2)
    }

    // MARK: 下部シート（Apple公式ハーフモーダル。下のタブバーごと覆う）

    /// シートの中身：検索バー（必要な時だけ）＋状態ごとのコンテンツ。
    /// つまみ・ドラッグの感触・高さの段階は全部公式シートの挙動に任せる。
    private var sheetContent: some View {
        VStack(spacing: 10) {
            if showsSearchBar {
                searchHeader
            }
            panelContent
        }
        .padding(.top, 22)
        .sheet(item: $pickerTarget) { target in
            NodePickerView(title: target.title) { node, place in
                selection.set(target, node: node, place: place)
                showPanel = true
            }
        }
        .sheet(isPresented: $showDateSheet) {
            DepartureSheet(
                useDeparture: $selection.useDeparture,
                departure: $selection.departure,
                isReady: params.isReady,
                onSearch: { runSearch() }
            )
        }
        .sheet(isPresented: $showVehicleSheet) {
            VehicleSheet(
                vehicleClass: $selection.vehicleClass,
                people: $people
            )
        }
        .sheet(item: $fullResult) { loaded in
            NavigationStack {
                ResultView(loaded: loaded)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("閉じる") { fullResult = nil }
                        }
                    }
            }
        }
        .alert("検索できませんでした", isPresented: Binding(
            get: { runner.errorMessage != nil },
            set: { if !$0 { runner.errorMessage = nil } }
        )) {
            Button("OK", role: .cancel) { runner.errorMessage = nil }
        } message: {
            Text(runner.errorMessage ?? "")
        }
    }

    @ViewBuilder
    private var panelContent: some View {
        if !query.isEmpty {
            resultsScroll
        } else if activeCategory != nil {
            VStack(spacing: 0) {
                categoryHeader
                resultsScroll
            }
        } else if runner.isLoading {
            HStack(spacing: 10) {
                ProgressView()
                Text("検索中…").foregroundStyle(.secondary)
            }
            .padding(.vertical, 24)
            Spacer()
        } else if let result = runner.result {
            ScrollView { resultCard(result) }
        } else if showPanel {
            ScrollView { placePanel }
        } else if searchFocused {
            historyList
        } else {
            categoriesList
        }
    }

    private var categoryHeader: some View {
        HStack {
            Text("\(activeCategory?.title ?? "")（周辺）")
                .font(.subheadline)
                .bold()
                .foregroundStyle(AppPalette.slate)
            Spacer()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 6)
    }

    /// 検索まわり（入力・カテゴリ・結果）だけを初期状態に戻す。
    /// 場所・料金結果の状態は保持する（シートを閉じても続きから開ける）。
    private func resetSearchState() {
        query = ""
        searcher.clear()
        activeCategory = nil
        searchFocused = false
    }

    // MARK: 検索ヘッダー（Appleマップ式：検索欄＋横の丸×ボタン）

    /// 丸×ボタンを出す条件：検索欄にフォーカス中／入力あり／カテゴリ結果表示中。
    private var showRoundX: Bool {
        searchFocused || !query.isEmpty || activeCategory != nil
    }

    private var searchHeader: some View {
        HStack(spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.gray)
                TextField("場所を検索", text: $query)
                    .focused($searchFocused)
                    .submitLabel(.search)
                    .onSubmit {
                        if let first = searcher.results.first {
                            pickFromResult(first)
                        }
                    }
                    .onChange(of: query) { _, newValue in
                        if newValue.isEmpty {
                            searcher.clear()
                        } else {
                            // 打ち始めたら履歴・カテゴリは消えて結果だけになる。
                            activeCategory = nil
                            searcher.search(
                                query: newValue,
                                region: visibleRegion,
                                reference: userCoordinate ?? visibleRegion.center
                            )
                        }
                    }
                if !query.isEmpty {
                    Button {
                        query = ""
                        searcher.clear()
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.gray)
                    }
                }
            }
            .padding(.horizontal, 12)
            .frame(height: 50)
            .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 12))

            if showRoundX {
                // Appleマップの丸×：検索をやめて最初の画面（周辺を検索）に戻る。
                // シート自体を閉じるボタンではない（閉じるのはドラッグだけ）。
                Button {
                    resetSearchState()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 17, weight: .bold))
                        .foregroundStyle(.primary)
                        .frame(width: 50, height: 50)
                        .background(Color(.systemBackground), in: Circle())
                        .shadow(color: .black.opacity(0.15), radius: 5, y: 2)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 16)
    }

    // MARK: 検索結果（施設の実結果）

    // Listだと行が余白ぶん引き伸ばされるので、結果はScrollViewで自然な行高にする。
    private var resultsScroll: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                if searcher.isSearching && searcher.results.isEmpty {
                    HStack(spacing: 10) {
                        ProgressView()
                        Text("検索中…").foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 14)
                } else if searcher.results.isEmpty {
                    Text("見つかりませんでした")
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 14)
                } else {
                    ForEach(searcher.results) { result in
                        Button {
                            pickFromResult(result)
                        } label: {
                            resultRow(result)
                        }
                        .buttonStyle(.plain)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        Divider()
                            .padding(.leading, 66)
                    }
                }
            }
        }
    }

    private func resultRow(_ result: PlaceResult) -> some View {
        HStack(spacing: 12) {
            ZStack {
                Circle()
                    .fill(PlaceCategoryIcon.color(result.category))
                    .frame(width: 38, height: 38)
                Image(systemName: PlaceCategoryIcon.symbol(result.category))
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(.white)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(result.name)
                    .font(.body)
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                let subtitle = [
                    result.distanceKm.map(distanceText),
                    result.address.isEmpty ? nil : result.address,
                ].compactMap { $0 }.joined(separator: " ・ ")
                if !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            Spacer()
        }
        .contentShape(Rectangle())
    }

    private func distanceText(_ km: Double) -> String {
        km >= 1 ? String(format: "%.1f km", km) : String(format: "%.0f m", km * 1000)
    }

    private func pickFromResult(_ result: PlaceResult) {
        query = ""
        searcher.clear()
        activeCategory = nil
        searchFocused = false
        Task {
            await pickPlace(
                coordinate: result.coordinate,
                name: result.name,
                category: result.category,
                movesCamera: true
            )
        }
    }

    // MARK: 検索前の状態（場所の検索履歴）

    // シートの初期表示は「周辺を検索」だけ。検索欄をタップすると
    // 周辺は消えて「検索履歴」に切り替わる（Appleマップの流れ）。
    // どちらも白いシートの上に薄グレーの角丸カードでまとめる
    // （行背景をグレーにしてカードとして読めるようにする）。
    // 行の上下余白は詰める（insetGrouped標準のままだと間延びする）。
    private static let cardRowInsets = EdgeInsets(top: 0, leading: 16, bottom: 0, trailing: 16)

    private var categoriesList: some View {
        List {
            Section {
                ForEach(NearbyCategory.all) { category in
                    categoryRow(category)
                        .listRowBackground(Color(.secondarySystemBackground))
                        .listRowInsets(Self.cardRowInsets)
                }
            } header: {
                Text("周辺を検索")
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(Color(.systemBackground))
    }

    private var historyList: some View {
        List {
            Section {
                if placeRecents.recents.isEmpty {
                    Text("まだ履歴がありません")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .frame(height: 54)
                        .listRowBackground(Color(.secondarySystemBackground))
                        .listRowInsets(Self.cardRowInsets)
                } else {
                    ForEach(placeRecents.recents) { recent in
                        placeRecentRow(recent)
                            .listRowBackground(Color(.secondarySystemBackground))
                            .listRowInsets(Self.cardRowInsets)
                            .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                                Button(role: .destructive) {
                                    placeRecents.remove(recent)
                                } label: {
                                    Label("削除", systemImage: "trash")
                                }
                            }
                    }
                }
            } header: {
                Text("検索履歴")
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(Color(.systemBackground))
    }

    private func categoryRow(_ category: NearbyCategory) -> some View {
        Button {
            activeCategory = category
            searchFocused = false
            searcher.searchNearby(
                term: category.term,
                region: visibleRegion,
                reference: userCoordinate ?? visibleRegion.center
            )
        } label: {
            HStack(spacing: 12) {
                Image(systemName: category.icon)
                    .font(.title3)
                    .foregroundStyle(.gray)
                    .frame(width: 28)
                Text(category.title)
                    .font(.body)
                    .foregroundStyle(AppPalette.slate)
                Spacer()
            }
            .frame(maxWidth: .infinity)
            .frame(height: 52)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func placeRecentRow(_ recent: PlaceRecent) -> some View {
        Button {
            Task {
                await pickPlace(
                    coordinate: CLLocationCoordinate2D(latitude: recent.lat, longitude: recent.lon),
                    name: recent.name,
                    movesCamera: true
                )
            }
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "clock.arrow.circlepath")
                    .font(.title3)
                    .foregroundStyle(.gray)
                Text(recent.name)
                    .font(.body)
                    .foregroundStyle(AppPalette.slate)
                    .lineLimit(1)
                Spacer()
            }
            .frame(maxWidth: .infinity)
            .frame(height: 54)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: 場所パネル（条件＋From/To＋ここに行く）

    private var placePanel: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(pinName ?? params.displayTo)
                        .font(.headline)
                        .foregroundStyle(AppPalette.slate)
                    if pin != nil {
                        if outsideJapan {
                            Text("日本国内の場所を選んでください")
                                .font(.caption)
                                .foregroundStyle(.red)
                        } else if let to = selection.toNode {
                            Text(pinKm.map { "最寄りIC：\(to.name)（約 \(String(format: "%.1f", $0)) km）" } ?? "最寄りIC：\(to.name)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        } else if nearestFailed {
                            Text("最寄りICを取得できませんでした")
                                .font(.caption)
                                .foregroundStyle(.red)
                        } else {
                            Text("最寄りICを取得中…")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                Spacer()
            }

            conditionsRow
            routeCard

            Button {
                runSearch()
            } label: {
                Text("ここに行く")
                    .font(.body)
                    .bold()
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .frame(height: 54)
                    .background(AppPalette.cyan, in: RoundedRectangle(cornerRadius: 14))
            }
            .disabled(!params.isReady || runner.isLoading)

            if !params.isReady {
                Text("出発地と到着地をセットしてください")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 16)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var conditionsRow: some View {
        VStack(spacing: 10) {
            HStack(spacing: 10) {
                Button {
                    showVehicleSheet = true
                } label: {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("車種")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        HStack(spacing: 4) {
                            Image(systemName: "car.fill")
                            Text(selection.vehicleClass.label)
                                .bold()
                        }
                        .font(.subheadline)
                        .foregroundStyle(AppPalette.slate)
                    }
                    .padding(.horizontal, 10)
                    .frame(height: 52)
                    .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 10))
                }
                .buttonStyle(.plain)

                miniField(label: "燃費 km/L") {
                    TextField("15.0", value: $fuelEconomy, format: .number)
                        .keyboardType(.decimalPad)
                }
                miniField(label: "ガソリン 円/L") {
                    TextField("170", value: $fuelPrice, format: .number)
                        .keyboardType(.numberPad)
                }
            }

            Button {
                showDateSheet = true
            } label: {
                HStack {
                    Image(systemName: "clock")
                    Text(selection.useDeparture
                        ? Self.pillDateFormatter.string(from: selection.departure)
                        : "現在時刻")
                        .bold()
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .font(.subheadline)
                .foregroundStyle(AppPalette.slate)
                .padding(.horizontal, 12)
                .frame(height: 44)
                .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 10))
            }
            .buttonStyle(.plain)
        }
    }

    private func miniField<Field: View>(label: String, @ViewBuilder field: () -> Field) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label)
                .font(.caption2)
                .foregroundStyle(.secondary)
            field()
                .font(.subheadline)
                .bold()
                .foregroundStyle(AppPalette.slate)
        }
        .padding(.horizontal, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(height: 52)
        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 10))
    }

    private static let pillDateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "ja_JP")
        f.dateFormat = "yyyy年M月d日 HH:mm"
        return f
    }()

    // From/Toは「入力欄」として見える形に：白い欄＋影＋シェブロンで、
    // タップして変更できることが見た目で分かるようにする。
    private var routeCard: some View {
        VStack(spacing: 0) {
            fieldRow(target: .from, label: "From")
            connectorRow(showSwap: selection.viaNode == nil)
            if selection.viaNode != nil {
                fieldRow(target: .via, label: "Via")
                connectorRow(showSwap: true)
            }
            fieldRow(target: .to, label: "To")
        }
    }

    private func fieldRow(target: RouteSelection.Target, label: String) -> some View {
        Button {
            pickerTarget = target
        } label: {
            HStack(spacing: 12) {
                Circle()
                    .fill(AppPalette.slate)
                    .frame(width: 10, height: 10)
                VStack(alignment: .leading, spacing: 2) {
                    Text(label)
                        .font(.caption)
                        .foregroundStyle(.gray)
                    if let name = selection.displayName(for: target) {
                        Text(name)
                            .font(.body)
                            .bold()
                            .foregroundStyle(AppPalette.slate)
                            .lineLimit(1)
                        if selection.place(for: target) != nil, let node = selection.node(for: target) {
                            Text("最寄りIC：\(node.name)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    } else {
                        Text(target == .to ? "到着地を選択" : "出発地を選択")
                            .font(.body)
                            .foregroundStyle(.gray)
                    }
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.gray)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(Color(.systemBackground), in: RoundedRectangle(cornerRadius: 14))
            .shadow(color: .black.opacity(0.07), radius: 6, y: 2)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func connectorRow(showSwap: Bool) -> some View {
        HStack {
            VStack(spacing: 3) {
                ForEach(0..<3, id: \.self) { _ in
                    Circle()
                        .fill(Color.gray)
                        .frame(width: 3, height: 3)
                }
            }
            .padding(.leading, 17.5)
            Spacer()
            if showSwap {
                Button {
                    selection.swapFromTo()
                } label: {
                    Image(systemName: "arrow.up.arrow.down")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 30, height: 30)
                        .background(AppPalette.slate, in: Circle())
                        .shadow(color: .black.opacity(0.15), radius: 4, y: 2)
                }
                .padding(.trailing, 6)
            }
        }
        .frame(height: 30)
    }

    // MARK: 結果カード（パネル内）

    private func resultCard(_ loaded: LoadedResult) -> some View {
        let p = loaded.params
        let r = loaded.response
        let etcYen = r.applied.etc ?? r.fares.etc
        let gasoline = FareMath.gasolineCostYen(
            distanceKm: r.distanceKm,
            economyKmPerL: p.fuelEconomyKmPerL,
            priceYenPerL: p.fuelPriceYenPerL
        )
        let total: Int? = etcYen.map { $0 + (gasoline ?? 0) }
        return VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(p.routeTitle)
                    .font(.headline)
                    .foregroundStyle(AppPalette.slate)
                if p.hasPlaceNames {
                    Text("IC区間：\(p.icRouteTitle)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            VStack(spacing: 7) {
                resultRow("距離", FareMath.kmText(r.distanceKm))
                resultRow("高速料金（ETC・\(r.applied.basisLabel)）", FareMath.yenText(etcYen))
                if let normal = r.fares.normal, normal != etcYen {
                    resultRow("通常料金", FareMath.yenText(normal))
                }
                resultRow("ガソリン代", FareMath.yenText(gasoline))
                Divider()
                HStack {
                    Text("合計").bold()
                    Spacer()
                    Text(FareMath.yenText(total))
                        .font(.title3)
                        .bold()
                        .foregroundStyle(AppPalette.slate)
                }
                if p.people > 1, let total {
                    resultRow("1人あたり（\(p.people)人）", FareMath.yenText(FareMath.perPersonYen(total: total, people: p.people)))
                }
            }

            if p.hasVia {
                Text("経由地ありの料金は、区間ごとの料金の合計です。通算料金と異なる場合があります。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            HStack(spacing: 12) {
                Button {
                    fullResult = loaded
                } label: {
                    Text("詳細を見る")
                        .font(.subheadline.bold())
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .frame(height: 44)
                        .background(AppPalette.slate, in: RoundedRectangle(cornerRadius: 12))
                }
                Button {
                    runner.result = nil
                } label: {
                    Text("条件を変える")
                        .font(.subheadline.bold())
                        .foregroundStyle(AppPalette.slate)
                        .frame(maxWidth: .infinity)
                        .frame(height: 44)
                        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 12))
                }
            }
        }
        .padding(.horizontal, 16)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func resultRow(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label).foregroundStyle(.secondary)
            Spacer()
            Text(value)
                .bold()
                .foregroundStyle(AppPalette.slate)
        }
        .font(.subheadline)
    }

    // MARK: 操作

    private func runSearch() {
        let p = params
        searchFocused = false
        Task {
            await runner.run(params: p) { response in
                store.recordSearch(params: p, response: response)
            }
        }
    }

    /// 場所を選んだ（検索結果 or 施設アイコン）→ Toにセットし、パネルを開く。
    /// Fromが空なら現在地を入れる（旧アプリ同様）。海外の場所は受け付けない。
    private func pickPlace(
        coordinate: CLLocationCoordinate2D,
        name: String?,
        category: MKPointOfInterestCategory? = nil,
        movesCamera: Bool
    ) async {
        runner.result = nil
        sheetDetent = .medium
        searchOpen = true
        searchFocused = false
        activeCategory = nil
        nearestFailed = false
        pinKm = nil
        pin = coordinate
        pinCategory = category
        // 施設アイコンのタップでも自前のMarkerで示すので、MapKit側の
        // 選択ハイライトは消して二重表示にしない。
        featureSelection = nil
        pinName = name
        if name == nil {
            pinName = await placeName(for: coordinate)
        }
        showPanel = true
        // ピンが下シート（画面下半分）に隠れないよう、カメラ中心をピンの
        // 南へずらしてピンを画面上側（見えている範囲の中央あたり）に置く。
        let span = movesCamera
            ? MKCoordinateSpan(latitudeDelta: 0.06, longitudeDelta: 0.06)
            : MKCoordinateSpan(
                latitudeDelta: min(visibleRegion.span.latitudeDelta, 0.12),
                longitudeDelta: min(visibleRegion.span.longitudeDelta, 0.12)
            )
        let center = CLLocationCoordinate2D(
            latitude: coordinate.latitude - span.latitudeDelta * 0.25,
            longitude: coordinate.longitude
        )
        withAnimation(.easeInOut(duration: 0.35)) {
            camera = .region(MKCoordinateRegion(center: center, span: span))
        }
        guard JapanBounds.contains(coordinate) else {
            outsideJapan = true
            return
        }
        outsideJapan = false
        if let pinName {
            placeRecents.add(name: pinName, coordinate: coordinate)
        }
        guard let nearest = try? await client.nearestNode(
            latitude: coordinate.latitude,
            longitude: coordinate.longitude
        ) else {
            nearestFailed = true
            return
        }
        pinKm = nearest.km
        selection.set(.to, node: nearest.node, place: pinName)
        if selection.fromNode == nil {
            await setFromCurrentLocation()
        }
    }

    private func setFromCurrentLocation() async {
        guard let coordinate = await location.currentCoordinate() else { return }
        userCoordinate = coordinate
        guard let nearest = try? await client.nearestNode(
            latitude: coordinate.latitude,
            longitude: coordinate.longitude
        ) else { return }
        selection.set(.from, node: nearest.node, place: "現在地")
        if selection.toNode != nil {
            showPanel = true
        }
    }

    private func centerOnUser() async {
        guard let coordinate = await location.currentCoordinate() else { return }
        userCoordinate = coordinate
        camera = .region(
            MKCoordinateRegion(
                center: coordinate,
                span: MKCoordinateSpan(latitudeDelta: 0.06, longitudeDelta: 0.06)
            )
        )
    }
}

// MARK: - 「周辺を検索」カテゴリ

struct NearbyCategory: Identifiable, Equatable {
    let title: String
    /// MKLocalSearch に渡す検索語。
    let term: String
    let icon: String

    var id: String { title }

    static let all: [NearbyCategory] = [
        NearbyCategory(title: "駅", term: "駅", icon: "tram.fill"),
        NearbyCategory(title: "バス停", term: "バス停", icon: "bus.fill"),
        NearbyCategory(title: "駐車場", term: "駐車場", icon: "parkingsign.circle.fill"),
        NearbyCategory(title: "コンビニ", term: "コンビニ", icon: "storefront.fill"),
        NearbyCategory(title: "ガソスタ", term: "ガソリンスタンド", icon: "fuelpump.fill"),
        NearbyCategory(title: "スーパー", term: "スーパー", icon: "cart.fill"),
    ]
}
