import CoreLocation
import MapKit
import SwiftUI
import UIKit

/// 入力画面（トップ）：旧アプリのデザイン。
/// From／経由／To の白カード（ドット＋点線レール）、車種・燃費とガソリン代の
/// 2カラム直接入力、紺色の日時ピル、水色の大きな検索ボタン。
/// 地点は IC 名だけでなく、地名・現在地からも選べる（最寄りICに変換）。
struct SearchView: View {
    @EnvironmentObject private var store: AppStore
    @ObservedObject var selection: RouteSelection
    @StateObject private var runner = FareRunner()

    @AppStorage("fuelEconomyKmPerL") private var fuelEconomy: Double = 15.0
    @AppStorage("fuelPriceYenPerL") private var fuelPrice: Int = 170
    @AppStorage("peopleCount") private var people: Int = 1

    @State private var pickerTarget: RouteSelection.Target?
    @State private var showDateSheet = false
    @State private var showVehicleSheet = false

    private var params: SearchParams {
        var p = SearchParams()
        if let n = selection.fromNode {
            p.fromId = n.nodeId
            p.fromName = n.name
            p.fromRouteName = n.routeName
            p.fromPlaceName = selection.fromPlace ?? ""
            p.fromCoordinate = selection.fromCoordinate
        }
        if let n = selection.viaNode {
            p.viaId = n.nodeId
            p.viaName = n.name
            p.viaRouteName = n.routeName
            p.viaPlaceName = selection.viaPlace ?? ""
            p.viaCoordinate = selection.viaCoordinate
        }
        if let n = selection.toNode {
            p.toId = n.nodeId
            p.toName = n.name
            p.toRouteName = n.routeName
            p.toPlaceName = selection.toPlace ?? ""
            p.toCoordinate = selection.toCoordinate
        }
        p.vehicleClass = selection.vehicleClass
        p.useDeparture = selection.useDeparture
        p.departure = selection.departure
        p.fuelEconomyKmPerL = fuelEconomy
        p.fuelPriceYenPerL = fuelPrice
        p.people = people
        return p
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    RouteCardView(selection: selection) { pickerTarget = $0 }
                    vehicleFuelColumns
                    datePill
                    searchButton
                }
                .padding(.horizontal, 36)
                .padding(.top, 18)
                .padding(.bottom, 28)
            }
            .background(Color(.systemGroupedBackground))
            .dismissKeyboardOnBackgroundTap()
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(item: $runner.result) { loaded in
                ResultView(loaded: loaded, selection: selection)
            }
            .onChange(of: selection.homeResetCount) { _, _ in
                runner.result = nil
            }
            .onChange(of: selection.backRequestCount) { _, _ in
                runner.result = nil
            }
            .alert("検索できませんでした", isPresented: Binding(
                get: { runner.errorMessage != nil },
                set: { if !$0 { runner.errorMessage = nil } }
            )) {
                Button("OK", role: .cancel) { runner.errorMessage = nil }
            } message: {
                Text(runner.errorMessage ?? "")
            }
            .sheet(item: $pickerTarget) { target in
                NodePickerView(title: target.title, showCurrentLocation: target == .from) { node, place, coordinate in
                    selection.set(target, node: node, place: place, coordinate: coordinate)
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
        }
    }

    private func runSearch() {
        let p = params
        Task {
            await runner.run(params: p) { response in
                store.recordSearch(params: p, response: response)
            }
        }
    }

    // MARK: - 車種・燃費／ガソリン代の2カラム

    private var vehicleFuelColumns: some View {
        // 左右で各要素の高さを固定し、入力欄の位置がずれないようにする。
        HStack(alignment: .top, spacing: 16) {
            // 左：車アイコン＋車種（タップで変更）＋燃費入力
            VStack(spacing: 6) {
                Image(systemName: "car")
                    .font(.system(size: 36, weight: .light))
                    .foregroundStyle(AppPalette.slate)
                    .frame(height: 44)
                Button {
                    showVehicleSheet = true
                } label: {
                    HStack(spacing: 3) {
                        Text(selection.vehicleClass.label)
                            .font(.subheadline)
                            .bold()
                            .foregroundStyle(AppPalette.slate)
                        Image(systemName: "chevron.down")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(.gray)
                    }
                    .frame(height: 24)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                numberField {
                    TextField("18.3", value: $fuelEconomy, format: .number.precision(.fractionLength(1)))
                        .keyboardType(.decimalPad)
                }
                Text("km/L")
                    .font(.footnote)
                    .bold()
                    .foregroundStyle(AppPalette.slate)
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
            .frame(maxWidth: .infinity)

            // 右：給油アイコン＋ガソリン代＋単価入力
            VStack(spacing: 6) {
                Image(systemName: "fuelpump")
                    .font(.system(size: 36, weight: .light))
                    .foregroundStyle(AppPalette.slate)
                    .frame(height: 44)
                Text("ガソリン代")
                    .font(.subheadline)
                    .bold()
                    .foregroundStyle(AppPalette.slate)
                    .frame(height: 24)
                numberField {
                    TextField("160", value: $fuelPrice, format: .number)
                        .keyboardType(.numberPad)
                }
                Text("円")
                    .font(.footnote)
                    .bold()
                    .foregroundStyle(AppPalette.slate)
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
            .frame(maxWidth: .infinity)
        }
    }

    private func numberField<Field: View>(@ViewBuilder field: () -> Field) -> some View {
        field()
            .font(.body)
            .fontWeight(.semibold)
            .foregroundStyle(.primary)
            .padding(.horizontal, 12)
            .frame(height: 44)
            .background(Color(.systemBackground), in: RoundedRectangle(cornerRadius: 8))
            .overlay {
                RoundedRectangle(cornerRadius: 8)
                    .stroke(Color(.separator), lineWidth: 0.5)
            }
    }

    // MARK: - 日時ピル

    private static let pillDateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "ja_JP")
        f.dateFormat = "yyyy年M月d日 HH:mm"
        return f
    }()

    private var datePill: some View {
        Button {
            showDateSheet = true
        } label: {
            HStack {
                Image(systemName: "clock")
                    .font(.body)
                Spacer()
                Text(selection.useDeparture ? Self.pillDateFormatter.string(from: selection.departure) : "現在時刻")
                    .font(.subheadline)
                    .bold()
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 18)
            .frame(height: 50)
            .background(AppPalette.navy, in: RoundedRectangle(cornerRadius: 16))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: - 検索ボタン

    private var searchButton: some View {
        Button {
            runSearch()
        } label: {
            Group {
                if runner.isLoading {
                    ProgressView()
                        .tint(.white)
                } else {
                    Text("検索する")
                        .font(.title3)
                        .bold()
                }
            }
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity)
            .frame(height: 56)
            .background(
                params.isReady && !runner.isLoading ? AppPalette.cyan : Color(.systemGray3),
                in: RoundedRectangle(cornerRadius: 16)
            )
        }
        .disabled(!params.isReady || runner.isLoading)
    }
}

/// From／経由／To カード（入力画面と地図シートで共通）。
/// 薄グレーの背景の上に白い角丸カード1枚。左にグレーの丸ドットと縦の点線、
/// 入れ替え（↑↓）はカード内右側・経由地の行の高さに素のアイコンで置く。
struct RouteCardView: View {
    @ObservedObject var selection: RouteSelection
    let onPick: (RouteSelection.Target) -> Void

    // MARK: - From／経由／To カード

    var body: some View {
        VStack(spacing: 0) {
            nodeRow(label: "From", node: selection.fromNode, place: selection.fromPlace, placeholder: "出発地を選択") {
                onPick(.from)
            }
            connector
            viaArea
            connector
            nodeRow(label: "To", node: selection.toNode, place: selection.toPlace, placeholder: "到着地を選択") {
                onPick(.to)
            }
        }
        .padding(.vertical, 8)
        .background(Color(.systemBackground), in: RoundedRectangle(cornerRadius: 16))
        .shadow(color: .black.opacity(0.06), radius: 10, y: 3)
        // 入れ替えボタン：カードの右側、FromとToのちょうど真ん中の高さ。
        .overlay(alignment: .trailing) {
            Button {
                selection.swapFromTo()
            } label: {
                Image(systemName: "arrow.up.arrow.down")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(AppPalette.slate)
                    .frame(width: 40, height: 40)
                    .contentShape(Rectangle())
            }
            .padding(.trailing, 52)
            .disabled(selection.fromNode == nil && selection.toNode == nil)
        }
    }

    /// ドットとドットの間をつなぐ点線。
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
        .padding(.leading, 18)
    }

    private func nodeRow(
        label: String,
        node: NodeDTO?,
        place: String?,
        placeholder: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Circle()
                    .fill(Color.gray)
                    .frame(width: 10, height: 10)
                VStack(alignment: .leading, spacing: 2) {
                    Text(label)
                        .font(.caption)
                        .fontWeight(.semibold)
                        .foregroundStyle(.gray)
                    Text(place ?? node?.name ?? placeholder)
                        .font(.system(size: 19, weight: .bold))
                        .foregroundStyle(node == nil ? .gray : AppPalette.slate)
                        .lineLimit(1)
                    if let place, let node {
                        Text("最寄りIC：\(node.name)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.gray)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 7)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    /// 経由地：未設定なら「追加」行、設定済みなら通常の行＋クリアボタン。
    @ViewBuilder
    private var viaArea: some View {
        if let viaNode = selection.viaNode {
            HStack(spacing: 12) {
                Circle()
                    .fill(Color.gray)
                    .frame(width: 10, height: 10)
                Button {
                    onPick(.via)
                } label: {
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Via")
                                .font(.caption)
                                .fontWeight(.semibold)
                                .foregroundStyle(.gray)
                            Text(selection.viaPlace ?? viaNode.name)
                                .font(.system(size: 19, weight: .bold))
                                .foregroundStyle(AppPalette.slate)
                                .lineLimit(1)
                            if selection.viaPlace != nil {
                                Text("最寄りIC：\(viaNode.name)")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        Spacer()
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                Button {
                    selection.clearVia()
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.title3)
                        .foregroundStyle(.gray)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 7)
        } else {
            Button {
                onPick(.via)
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: "plus.circle")
                        .font(.system(size: 12))
                        .foregroundStyle(.gray)
                        .frame(width: 10)
                    Text("経由地を追加")
                        .font(.subheadline)
                        .foregroundStyle(.gray)
                    Spacer()
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 4)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }
}

/// 時刻指定シート：乗換案内風のホイール式。
/// 現在時刻＝今にリセット／×（右上）＝変更せず閉じる／完了＝セットして戻る／
/// この時刻で検索＝セットしてそのまま検索（検索できる文脈でのみ表示する）。
struct DepartureSheet: View {
    @Binding var useDeparture: Bool
    @Binding var departure: Date
    let isReady: Bool
    let onSearch: (() -> Void)?

    @Environment(\.dismiss) private var dismiss

    private func closeSheet() {
        dismiss()
    }
    @State private var draftDate: Date
    @State private var draftUseNow: Bool

    init(
        useDeparture: Binding<Bool>,
        departure: Binding<Date>,
        isReady: Bool,
        onSearch: (() -> Void)? = nil
    ) {
        _useDeparture = useDeparture
        _departure = departure
        self.isReady = isReady
        self.onSearch = onSearch
        _draftDate = State(initialValue: useDeparture.wrappedValue ? departure.wrappedValue : Date())
        _draftUseNow = State(initialValue: !useDeparture.wrappedValue)
    }

    var body: some View {
        VStack(spacing: 8) {
            HStack {
                Button("現在時刻") {
                    draftUseNow = true
                    draftDate = Date()
                }
                .font(.body.weight(draftUseNow ? .bold : .regular))
                Spacer()
                Button {
                    closeSheet()
                } label: {
                    Image(systemName: "xmark")
                        .font(.title3)
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 24)

            DepartureWheelPicker(date: $draftDate)
                .frame(height: 200)
                .onChange(of: draftDate) { _, _ in
                    draftUseNow = false
                }

            Text("深夜（0〜4時）・休日の割引判定に使います")
                .font(.caption)
                .foregroundStyle(.secondary)

            HStack {
                Button("完了") {
                    apply()
                    closeSheet()
                }
                .font(.body)
                Spacer()
                if let onSearch, isReady {
                    Button("この時刻で検索") {
                        apply()
                        closeSheet()
                        onSearch()
                    }
                    .font(.body.bold())
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 12)
        }
        .presentationDetents([.height(430)])
        .presentationDragIndicator(.visible)
    }

    private func apply() {
        if draftUseNow {
            useDeparture = false
        } else {
            useDeparture = true
            departure = draftDate
        }
    }
}

/// 年入りホイール。標準DatePickerのホイール（日時）は年が出ないため、
/// 年・月・日・時・分のホイールを自作する。年は1年〜21000年まで選べる。
/// 行数が多いので、必要な行だけ描画するUIPickerViewを使う。
struct DepartureWheelPicker: UIViewRepresentable {
    @Binding var date: Date

    static let maxYear = 21000
    private let calendar = Calendar.current
    private static let weekdaySymbols = ["日", "月", "火", "水", "木", "金", "土"]
    // 合計を画面幅より十分小さくし、列間隔で圧縮されて省略表示にならないようにする
    private static let widths: [CGFloat] = [86, 52, 82, 40, 40]

    var components: DateComponents {
        calendar.dateComponents([.year, .month, .day, .hour, .minute], from: date)
    }

    var daysInMonth: Int {
        daysIn(year: components.year ?? 2026, month: components.month ?? 1)
    }

    func daysIn(year: Int, month: Int) -> Int {
        guard let first = calendar.date(from: DateComponents(year: year, month: month, day: 1)) else { return 31 }
        return calendar.range(of: .day, in: .month, for: first)?.count ?? 31
    }

    func dayLabel(_ day: Int) -> String {
        let c = DateComponents(year: components.year, month: components.month, day: day)
        guard let d = calendar.date(from: c) else { return "\(day)日" }
        let weekday = calendar.component(.weekday, from: d)
        return "\(day)日(\(Self.weekdaySymbols[weekday - 1]))"
    }

    func setDate(year: Int, month: Int, day: Int, hour: Int, minute: Int) {
        let clampedDay = min(day, daysIn(year: year, month: month))
        let c = DateComponents(year: year, month: month, day: clampedDay,
                               hour: hour, minute: minute, second: 0)
        if let newDate = calendar.date(from: c) {
            date = newDate
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> UIPickerView {
        let picker = UIPickerView()
        picker.dataSource = context.coordinator
        picker.delegate = context.coordinator
        selectRows(in: picker, animated: false)
        return picker
    }

    func updateUIView(_ picker: UIPickerView, context: Context) {
        context.coordinator.parent = self
        if context.coordinator.lastDaysInMonth != daysInMonth {
            context.coordinator.lastDaysInMonth = daysInMonth
            picker.reloadComponent(2)
        }
        selectRows(in: picker, animated: false)
    }

    private func selectRows(in picker: UIPickerView, animated: Bool) {
        let c = components
        let rows = [min(max((c.year ?? 2026) - 1, 0), Self.maxYear - 1),
                    (c.month ?? 1) - 1,
                    (c.day ?? 1) - 1,
                    c.hour ?? 0,
                    c.minute ?? 0]
        for (component, row) in rows.enumerated() where picker.selectedRow(inComponent: component) != row {
            picker.selectRow(row, inComponent: component, animated: animated)
        }
    }

    final class Coordinator: NSObject, UIPickerViewDataSource, UIPickerViewDelegate {
        var parent: DepartureWheelPicker
        var lastDaysInMonth: Int

        init(_ parent: DepartureWheelPicker) {
            self.parent = parent
            self.lastDaysInMonth = parent.daysInMonth
        }

        func numberOfComponents(in pickerView: UIPickerView) -> Int { 5 }

        func pickerView(_ pickerView: UIPickerView, numberOfRowsInComponent component: Int) -> Int {
            switch component {
            case 0: return DepartureWheelPicker.maxYear
            case 1: return 12
            case 2: return parent.daysInMonth
            case 3: return 24
            default: return 60
            }
        }

        func pickerView(_ pickerView: UIPickerView, widthForComponent component: Int) -> CGFloat {
            DepartureWheelPicker.widths[component]
        }

        // 標準のtitleForRowはフォントが大きく「202…」と省略されるため、
        // フォントを小さめにし、収まらない場合は自動縮小するラベルで描画する
        func pickerView(_ pickerView: UIPickerView, viewForRow row: Int, forComponent component: Int, reusing view: UIView?) -> UIView {
            let label = (view as? UILabel) ?? UILabel()
            switch component {
            case 0: label.text = "\(row + 1)年"
            case 1: label.text = "\(row + 1)月"
            case 2: label.text = parent.dayLabel(row + 1)
            case 3: label.text = "\(row)"
            default: label.text = String(format: "%02d", row)
            }
            label.font = .systemFont(ofSize: 20)
            label.textAlignment = .center
            label.adjustsFontSizeToFitWidth = true
            label.minimumScaleFactor = 0.7
            label.lineBreakMode = .byClipping
            return label
        }

        func pickerView(_ pickerView: UIPickerView, didSelectRow row: Int, inComponent component: Int) {
            let year = pickerView.selectedRow(inComponent: 0) + 1
            let month = pickerView.selectedRow(inComponent: 1) + 1
            var day = pickerView.selectedRow(inComponent: 2) + 1
            let hour = pickerView.selectedRow(inComponent: 3)
            let minute = pickerView.selectedRow(inComponent: 4)
            // 年・月が変わったら日の行数と選択を合わせる
            let maxDay = parent.daysIn(year: year, month: month)
            if day > maxDay {
                day = maxDay
            }
            parent.setDate(year: year, month: month, day: day, hour: hour, minute: minute)
            if component == 0 || component == 1 {
                lastDaysInMonth = parent.daysInMonth
                pickerView.reloadComponent(2)
                pickerView.selectRow(day - 1, inComponent: 2, animated: false)
            }
        }
    }
}

/// 車種シート：車種と人数（割り勘用）を選ぶ。
struct VehicleSheet: View {
    @Binding var vehicleClass: VehicleClass
    @Binding var people: Int
    @Environment(\.dismiss) private var dismiss

    private func closeSheet() {
        dismiss()
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("車種") {
                    Picker("車種", selection: $vehicleClass) {
                        ForEach(VehicleClass.allCases) { vc in
                            Text(vc.label).tag(vc)
                        }
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                }
                Section("人数") {
                    Stepper(value: $people, in: 1...20) {
                        HStack {
                            Text("人数")
                            Spacer()
                            Text("\(people)人").foregroundStyle(.secondary)
                        }
                    }
                    Text("結果画面で1人あたりの金額を表示します")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("車種・人数")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完了") { closeSheet() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

/// 地点ピッカー（シート）：現在地・地名（MapKit）・IC名の3通りで選べる。
/// 地名と現在地は最寄りICに変換して返す。
struct NodePickerView: View {
    let title: String
    /// 現在地は出発地の選択でだけ出す（到着地・経由地では不要）。
    var showCurrentLocation = true
    let onSelect: (NodeDTO, String?, PlaceCoordinate?) -> Void

    @Environment(\.dismiss) private var dismiss

    private func closeSheet() {
        dismiss()
    }
    @EnvironmentObject private var store: AppStore
    @StateObject private var completer = PlaceCompleter()
    @StateObject private var location = LocationProvider()

    @State private var query = ""
    @State private var icResults: [NodeDTO] = []
    @State private var isLoading = false
    @State private var isResolving = false
    /// 解決中の行（現在地／場所候補）。タップ直後にスピナーを出して反応を返す。
    @State private var resolvingKey: String?
    @State private var errorMessage: String?

    private let client = APIClient()

    /// 履歴候補はMap検索シートと共有（AppStore.historyPlaces）。
    private var historyPlaces: [HistoryPlace] { store.historyPlaces }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                searchField
                List {
                if let errorMessage {
                    Text(errorMessage).foregroundStyle(.red)
                }

                // 検索中は現在地を出さない。
                if showCurrentLocation && query.isEmpty {
                Section {
                    Button {
                        Task { await pickCurrentLocation() }
                    } label: {
                        HStack {
                            Image(systemName: "location.fill")
                                .foregroundStyle(.blue)
                            Text("現在地")
                                .foregroundStyle(.black)
                            Spacer()
                            if resolvingKey == "currentLocation" { ProgressView() }
                        }
                        .contentShape(Rectangle())
                    }
                    .disabled(isResolving)
                }
                }

                if query.isEmpty && !historyPlaces.isEmpty {
                    Section("履歴") {
                        ForEach(historyPlaces) { place in
                            Button {
                                let node = NodeDTO(
                                    nodeId: place.nodeId, name: place.nodeName, route: "",
                                    routeName: place.routeName, company: "", kind: "ic",
                                    lat: place.coordinate?.lat, lon: place.coordinate?.lon
                                )
                                onSelect(node, place.placeName.isEmpty ? nil : place.placeName, place.coordinate)
                                closeSheet()
                            } label: {
                                HStack(spacing: 10) {
                                    Image(systemName: "clock")
                                        .foregroundStyle(.secondary)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(place.displayName).foregroundStyle(.black)
                                        Text(place.placeName.isEmpty ? place.routeName : "最寄りIC：\(place.nodeName)")
                                            .font(.caption)
                                            .foregroundStyle(.gray)
                                    }
                                    Spacer()
                                }
                                .contentShape(Rectangle())
                            }
                            .disabled(isResolving)
                        }
                    }
                }

                if !query.isEmpty && !completer.completions.isEmpty {
                    Section("場所") {
                        ForEach(completer.completions, id: \.self) { completion in
                            Button {
                                Task { await pickPlace(completion) }
                            } label: {
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(completion.title).foregroundStyle(.black)
                                        if !completion.subtitle.isEmpty {
                                            Text(completion.subtitle)
                                                .font(.caption)
                                                .foregroundStyle(.gray)
                                        }
                                    }
                                    Spacer()
                                    if resolvingKey == completion.title + completion.subtitle {
                                        ProgressView()
                                    }
                                }
                                .contentShape(Rectangle())
                            }
                            .disabled(isResolving)
                        }
                    }
                }

                if !icResults.isEmpty {
                    Section("IC・JCT") {
                        ForEach(icResults) { node in
                            Button {
                                onSelect(node, nil, nil)
                                closeSheet()
                            } label: {
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(node.name).foregroundStyle(.black)
                                        Text(node.routeName)
                                            .font(.caption)
                                            .foregroundStyle(.gray)
                                    }
                                    Spacer()
                                    Text(node.kindLabel)
                                        .font(.caption)
                                        .foregroundStyle(.gray)
                                }
                                .contentShape(Rectangle())
                            }
                            .disabled(isResolving)
                        }
                    }
                }

                if !isLoading && !query.isEmpty && icResults.isEmpty && completer.completions.isEmpty && errorMessage == nil {
                    Text("見つかりませんでした")
                        .foregroundStyle(.secondary)
                }
                }
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("閉じる") { closeSheet() }
                }
            }
            .overlay {
                if isLoading { ProgressView() }
            }
            .task(id: query) {
                completer.query = query
                await searchICs()
            }
        }
        .presentationDetents([.large])
        .dismissKeyboardOnBackgroundTap()
        .keyboardCloseToolbar()
    }

    /// シート上部の自作検索欄（標準.searchableは下に付くため使わない）。
    private var searchField: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
            TextField("地名・IC名で検索", text: $query)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
            if !query.isEmpty {
                Button {
                    query = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                        .frame(width: 32, height: 32)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 12)
        .frame(height: 40)
        .background(Color(.systemGray6), in: RoundedRectangle(cornerRadius: 10))
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    // MARK: 選択処理

    private func pickCurrentLocation() async {
        isResolving = true
        resolvingKey = "currentLocation"
        defer { isResolving = false; resolvingKey = nil }
        if location.isDenied {
            errorMessage = "位置情報が許可されていません。設定アプリで許可してください。"
            return
        }
        guard let coordinate = await location.currentCoordinate() else {
            errorMessage = "現在地を取得できませんでした。"
            return
        }
        await selectNearest(to: coordinate, placeName: "現在地")
    }

    private func pickPlace(_ completion: MKLocalSearchCompletion) async {
        isResolving = true
        resolvingKey = completion.title + completion.subtitle
        defer { isResolving = false; resolvingKey = nil }
        guard let resolved = await completer.resolve(completion) else {
            errorMessage = "場所を取得できませんでした。"
            return
        }
        await selectNearest(to: resolved.coordinate, placeName: resolved.name)
    }

    private func selectNearest(to coordinate: CLLocationCoordinate2D, placeName: String) async {
        do {
            guard let nearest = try await client.nearestNode(
                latitude: coordinate.latitude,
                longitude: coordinate.longitude
            ) else {
                errorMessage = "最寄りのICが見つかりませんでした。"
                return
            }
            errorMessage = nil
            onSelect(nearest.node, placeName, PlaceCoordinate(lat: coordinate.latitude, lon: coordinate.longitude))
            closeSheet()
        } catch {
            errorMessage = "最寄りのICを取得できませんでした。"
        }
    }

    private func searchICs() async {
        let q = query.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else {
            icResults = []
            return
        }
        // 入力のたびに叩かないよう少し待つ（キャンセルされたら中断）。
        try? await Task.sleep(for: .milliseconds(150))
        if Task.isCancelled { return }
        isLoading = true
        defer { isLoading = false }
        do {
            icResults = try await client.searchNodes(query: q)
            errorMessage = nil
        } catch {
            if Task.isCancelled { return }
            icResults = []
            errorMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }
}

// MARK: - キーボードの片付け

extension View {
    /// 余白をタップしたらキーボードを閉じる。
    /// SwiftUIのTapGestureを重ねるとListの行ボタンが押せなくなるため、
    /// タッチを奪わない（cancelsTouchesInView=false）UIKitの認識器を使う。
    func dismissKeyboardOnBackgroundTap() -> some View {
        background(KeyboardDismissTapInstaller())
    }

    /// キーボード上のツールバーに「閉じる」ボタンを付ける。
    /// 画面・シートのルートに付ければ、その中の入力欄全部で出る。
    func keyboardCloseToolbar() -> some View {
        toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("閉じる") {
                    UIApplication.shared.sendAction(
                        #selector(UIResponder.resignFirstResponder),
                        to: nil, from: nil, for: nil
                    )
                }
            }
        }
    }
}

/// 親ビューに「タップでキーボードを閉じる」認識器を取り付ける。
/// ボタン等のタップはそのまま通る。
private struct KeyboardDismissTapInstaller: UIViewRepresentable {
    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        weak var recognizer: UITapGestureRecognizer?
        weak var attachedView: UIView?

        @objc func tapped() {
            UIApplication.shared.sendAction(
                #selector(UIResponder.resignFirstResponder),
                to: nil, from: nil, for: nil
            )
        }

        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
        ) -> Bool {
            true
        }

        /// ボタン・リスト行・入力欄のタップではキーボードを閉じない。
        /// 候補を押すたびにキーボードが閉じてリストが跳ねると、
        /// タップが効いていないように感じるため。余白タップのときだけ閉じる。
        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldReceive touch: UITouch
        ) -> Bool {
            var view = touch.view
            while let current = view {
                if current is UIControl || current is UITextField
                    || current is UITextView || current is UICollectionViewCell
                    || current is UITableViewCell {
                    return false
                }
                view = current.superview
            }
            return true
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.backgroundColor = .clear
        view.isUserInteractionEnabled = false
        return view
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        let coordinator = context.coordinator
        DispatchQueue.main.async {
            // 認識器はウィンドウに付ける。backgroundの親ビューに付けると、
            // そのビューはコンテンツの兄弟（背面）なので、コンテンツ側で
            // ヒットしたタッチが届かず、どこを押しても閉じなかった。
            guard let host = uiView.window else { return }
            Self.disableTouchDelay(in: host)
            guard coordinator.attachedView !== host else { return }
            if let old = coordinator.recognizer {
                coordinator.attachedView?.removeGestureRecognizer(old)
            }
            let recognizer = UITapGestureRecognizer(
                target: coordinator,
                action: #selector(Coordinator.tapped)
            )
            recognizer.cancelsTouchesInView = false
            recognizer.delegate = coordinator
            host.addGestureRecognizer(recognizer)
            coordinator.recognizer = recognizer
            coordinator.attachedView = host
        }
    }

    /// UIScrollViewは既定でタッチを少し遅らせてスクロール判定をするため、
    /// ボタンの押下ハイライトが遅れて反応が悪く感じる。遅延を切る。
    private static func disableTouchDelay(in view: UIView) {
        if let scrollView = view as? UIScrollView {
            scrollView.delaysContentTouches = false
        }
        for subview in view.subviews {
            disableTouchDelay(in: subview)
        }
    }

    static func dismantleUIView(_ uiView: UIView, coordinator: Coordinator) {
        if let recognizer = coordinator.recognizer {
            coordinator.attachedView?.removeGestureRecognizer(recognizer)
        }
        coordinator.recognizer = nil
        coordinator.attachedView = nil
    }
}
