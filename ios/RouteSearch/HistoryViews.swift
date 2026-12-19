import SwiftUI

/// 履歴・Myコース共通の行：2段表示（1行目＝出発地、2行目＝矢印＋到着地）。
/// 地名が長くても省略せず全文出す。右端にハート（呼び出し側）。
private struct RouteListRow: View {
    let params: SearchParams

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "clock.arrow.circlepath")
                .font(.title3)
                .foregroundStyle(.blue)
            VStack(alignment: .leading, spacing: 3) {
                Text(params.displayFrom)
                    .font(.body.weight(.bold))
                    .foregroundStyle(AppPalette.slate)
                    .lineLimit(2)
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Image(systemName: "arrow.right")
                        .font(.body.weight(.bold))
                        .foregroundStyle(.blue)
                    Text(params.displayTo)
                        .font(.body.weight(.bold))
                        .foregroundStyle(AppPalette.slate)
                        .lineLimit(2)
                    if params.hasVia {
                        Text("経由")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, 6)
        .contentShape(Rectangle())
    }
}

/// ハートボタン（お気に入り登録／解除）。
private struct FavoriteHeart: View {
    let isFavorite: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: isFavorite ? "heart.fill" : "heart")
                .font(.title3)
                .foregroundStyle(.red)
                .frame(width: 36, height: 36)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// 条件バー（履歴・Myコース共通）：表示だけでなく、その場で値を変えられる。
/// 条件は入力タブ・Mapタブと共有（RouteSelection＋AppStorage）。
private struct EditableConditionsBar: View {
    @ObservedObject var selection: RouteSelection
    @AppStorage("fuelEconomyKmPerL") private var fuelEconomy: Double = 15.0
    @AppStorage("fuelPriceYenPerL") private var fuelPrice: Int = 170
    @AppStorage("peopleCount") private var people: Int = 1

    @State private var showDateSheet = false
    @State private var showVehicleSheet = false

    private static let dateTimeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "ja_JP")
        f.dateFormat = "yyyy年M月d日 HH:mm"
        return f
    }()

    var body: some View {
        HStack(alignment: .bottom, spacing: 14) {
            VStack(spacing: 3) {
                Button {
                    showVehicleSheet = true
                } label: {
                    VStack(spacing: 3) {
                        Image(systemName: "car")
                            .font(.system(size: 26, weight: .light))
                        Text(selection.vehicleClass.label)
                            .font(.caption)
                            .bold()
                    }
                    .foregroundStyle(AppPalette.slate)
                }
                .buttonStyle(.plain)
                valueField {
                    TextField("15.0", value: $fuelEconomy, format: .number)
                        .keyboardType(.decimalPad)
                }
            }
            VStack(spacing: 3) {
                Image(systemName: "fuelpump")
                    .font(.system(size: 26, weight: .light))
                    .foregroundStyle(AppPalette.slate)
                Text("ガソリン代")
                    .font(.caption)
                    .bold()
                    .foregroundStyle(AppPalette.slate)
                valueField {
                    TextField("170", value: $fuelPrice, format: .number)
                        .keyboardType(.numberPad)
                }
            }
            Spacer()
            if selection.useDeparture {
                chip(Self.dateTimeFormatter.string(from: selection.departure))
            } else {
                chip("現在時刻")
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(Color(.systemBackground))
        .framedSheet(isPresented: $showVehicleSheet, detents: [.medium, .large]) {
            VehicleSheet(
                vehicleClass: $selection.vehicleClass,
                people: $people
            )
        }
        .framedSheet(isPresented: $showDateSheet, detents: [.height(430)]) {
            DepartureSheet(
                useDeparture: $selection.useDeparture,
                departure: $selection.departure,
                isReady: false,
                onSearch: nil
            )
        }
    }

    private func valueField<Field: View>(@ViewBuilder field: () -> Field) -> some View {
        field()
            .font(.subheadline.weight(.semibold))
            .multilineTextAlignment(.center)
            .frame(width: 78, height: 30)
            .background(Color(.systemBackground), in: RoundedRectangle(cornerRadius: 7))
            .overlay {
                RoundedRectangle(cornerRadius: 7)
                    .stroke(Color(.separator), lineWidth: 0.5)
            }
    }

    private func chip(_ text: String) -> some View {
        Button {
            showDateSheet = true
        } label: {
            Text(text)
                .font(.subheadline)
                .foregroundStyle(.primary)
                .padding(.horizontal, 12)
                .frame(height: 34)
                .background(Color(.systemGray5), in: RoundedRectangle(cornerRadius: 9))
        }
        .buttonStyle(.plain)
    }
}

/// 履歴・Myコースの再検索用：区間は保存値のまま、条件（車種・日時・燃費・
/// ガソリン単価・人数）は今の条件バーの値に差し替える。
private func applyCurrentConditions(
    to base: SearchParams,
    selection: RouteSelection,
    fuelEconomy: Double,
    fuelPrice: Int,
    people: Int
) -> SearchParams {
    var p = base
    p.vehicleClass = selection.vehicleClass
    p.useDeparture = selection.useDeparture
    p.departure = selection.departure
    p.fuelEconomyKmPerL = fuelEconomy
    p.fuelPriceYenPerL = fuelPrice
    p.people = people
    return p
}

/// 検索履歴（端末内保存）。タップで再検索（区間は保存値、条件は今のバーの値）。
/// 上部に編集できる条件バーを出す。タブと重複するので画面タイトルは出さない。
struct HistoryView: View {
    @ObservedObject var selection: RouteSelection
    @EnvironmentObject private var store: AppStore
    @StateObject private var runner = FareRunner()
    @AppStorage("fuelEconomyKmPerL") private var fuelEconomy: Double = 15.0
    @AppStorage("fuelPriceYenPerL") private var fuelPrice: Int = 170
    @AppStorage("peopleCount") private var people: Int = 1

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                EditableConditionsBar(selection: selection)
                Divider()
                Group {
                    if store.history.isEmpty {
                        ContentUnavailableView(
                            "履歴がありません",
                            systemImage: "clock",
                            description: Text("検索した区間がここに残ります")
                        )
                    } else {
                        List {
                            ForEach(store.history) { entry in
                                HStack(spacing: 4) {
                                    Button {
                                        Task {
                                            await runner.run(params: applyCurrentConditions(
                                                to: entry.params,
                                                selection: selection,
                                                fuelEconomy: fuelEconomy,
                                                fuelPrice: fuelPrice,
                                                people: people
                                            ))
                                        }
                                    } label: {
                                        RouteListRow(params: entry.params)
                                    }
                                    .buttonStyle(.plain)
                                    FavoriteHeart(isFavorite: store.isFavorite(entry.params)) {
                                        store.toggleFavorite(params: entry.params)
                                    }
                                }
                                .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                                    Button(role: .destructive) {
                                        store.deleteHistory(entry: entry)
                                    } label: {
                                        Label("削除", systemImage: "trash")
                                    }
                                    Button {
                                        store.toggleFavorite(params: entry.params)
                                    } label: {
                                        Label(
                                            store.isFavorite(entry.params) ? "お気に入りから外す" : "お気に入り登録",
                                            systemImage: store.isFavorite(entry.params) ? "heart.slash" : "heart"
                                        )
                                    }
                                    .tint(.pink)
                                }
                            }
                        }
                        .listStyle(.plain)
                    }
                }
            }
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
            .overlay {
                if runner.isLoading { ProgressView() }
            }
            .alert("再検索できませんでした", isPresented: Binding(
                get: { runner.errorMessage != nil },
                set: { if !$0 { runner.errorMessage = nil } }
            )) {
                Button("OK", role: .cancel) { runner.errorMessage = nil }
            } message: {
                Text(runner.errorMessage ?? "")
            }
            .dismissKeyboardOnBackgroundTap()
        }
    }
}

/// Myコース（端末内保存）。履歴と同じ行デザイン・同じ条件バー。タップで再検索。
struct MyCoursesView: View {
    @ObservedObject var selection: RouteSelection
    @EnvironmentObject private var store: AppStore
    @StateObject private var runner = FareRunner()
    @AppStorage("fuelEconomyKmPerL") private var fuelEconomy: Double = 15.0
    @AppStorage("fuelPriceYenPerL") private var fuelPrice: Int = 170
    @AppStorage("peopleCount") private var people: Int = 1

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                EditableConditionsBar(selection: selection)
                Divider()
                Group {
                    if store.courses.isEmpty {
                        ContentUnavailableView(
                            "Myコースがありません",
                            systemImage: "heart",
                            description: Text("履歴のハートから登録できます")
                        )
                    } else {
                        List {
                            ForEach(store.courses) { course in
                                HStack(spacing: 4) {
                                    Button {
                                        Task {
                                            await runner.run(params: applyCurrentConditions(
                                                to: course.params,
                                                selection: selection,
                                                fuelEconomy: fuelEconomy,
                                                fuelPrice: fuelPrice,
                                                people: people
                                            ))
                                        }
                                    } label: {
                                        VStack(alignment: .leading, spacing: 2) {
                                            if course.name != course.params.routeTitle {
                                                Text(course.name)
                                                    .font(.caption)
                                                    .foregroundStyle(.secondary)
                                            }
                                            RouteListRow(params: course.params)
                                        }
                                    }
                                    .buttonStyle(.plain)
                                    FavoriteHeart(isFavorite: true) {
                                        store.deleteCourse(course)
                                    }
                                }
                                .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                                    Button(role: .destructive) {
                                        store.deleteCourse(course)
                                    } label: {
                                        Label("削除", systemImage: "trash")
                                    }
                                    Button {
                                        store.deleteCourse(course)
                                    } label: {
                                        Label("お気に入りから外す", systemImage: "heart.slash")
                                    }
                                    .tint(.pink)
                                }
                            }
                        }
                        .listStyle(.plain)
                    }
                }
            }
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
            .overlay {
                if runner.isLoading { ProgressView() }
            }
            .alert("検索できませんでした", isPresented: Binding(
                get: { runner.errorMessage != nil },
                set: { if !$0 { runner.errorMessage = nil } }
            )) {
                Button("OK", role: .cancel) { runner.errorMessage = nil }
            } message: {
                Text(runner.errorMessage ?? "")
            }
            .dismissKeyboardOnBackgroundTap()
        }
    }
}
