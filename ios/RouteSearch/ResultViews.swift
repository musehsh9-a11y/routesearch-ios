import SwiftUI

/// 結果画面：旧アプリの Result デザイン。
/// ETC／ETC2.0／通常タブ、Myコース・料金内訳・シェア、From/Toカード、
/// 紺バー（時刻・所要・距離）、合計・一人あたり・内訳カード。
/// ETC2.0 の料金は API に無いため ETC と同額を表示する。
struct ResultView: View {
    let loaded: LoadedResult

    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @State private var mode: FareMode = .etc
    @State private var people: Int
    @State private var showBreakdown = false
    @State private var searchedAt = Date()

    init(loaded: LoadedResult) {
        self.loaded = loaded
        _people = State(initialValue: max(1, loaded.params.people))
    }

    private var response: FareResponse { loaded.response }
    private var params: SearchParams { loaded.params }

    private enum FareMode: String, CaseIterable {
        case etc = "ETC"
        case etc2 = "ETC2.0"
        case normal = "通常"
    }

    private func tollYen(for mode: FareMode) -> Int? {
        switch mode {
        case .etc, .etc2: return response.applied.etc ?? response.fares.etc
        case .normal: return response.fares.normal
        }
    }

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
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                header
                fareTabs
                actionRow
                routeCard
                navyBar
                totalCard
                perPersonCard
                breakdownCard
                if params.hasVia {
                    Text("経由地ありの料金は、区間ごとの料金の合計です。通算料金と異なる場合があります。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Text("データ版：\(response.dataVersion)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 28)
        }
        .background(Color(.systemGroupedBackground))
        .toolbar(.hidden, for: .navigationBar)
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
    }

    // MARK: - ヘッダー（Back／Result／出発日時）

    private var header: some View {
        VStack(alignment: .leading, spacing: 2) {
            Button {
                dismiss()
            } label: {
                HStack(spacing: 2) {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 20, weight: .semibold))
                    Text("Back")
                        .font(.body)
                }
                .foregroundStyle(.blue)
            }
            .buttonStyle(.plain)
            .padding(.top, 8)

            HStack(alignment: .firstTextBaseline) {
                Text("Result")
                    .font(.system(size: 36, weight: .bold))
                Spacer()
                Text("\(Self.dateTimeText(departureDate))-発")
                    .font(.headline)
                    .foregroundStyle(AppPalette.slate)
            }
        }
    }

    // MARK: - 料金タブ（ETC／ETC2.0／通常）

    private var fareTabs: some View {
        HStack(spacing: 0) {
            ForEach(FareMode.allCases, id: \.self) { m in
                Button {
                    mode = m
                } label: {
                    VStack(spacing: 4) {
                        Text(m.rawValue)
                            .font(.subheadline)
                            .bold()
                        Text(FareMath.yenText(tollYen(for: m)))
                            .font(.headline)
                        ZStack {
                            if mode == m {
                                Rectangle()
                                    .fill(AppPalette.tabGradient)
                                    .frame(height: 4)
                            }
                        }
                        .frame(height: 4)
                    }
                    .foregroundStyle(AppPalette.slate)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 10)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .background(Color(.systemBackground), in: RoundedRectangle(cornerRadius: 12))
        .shadow(color: .black.opacity(0.06), radius: 8, y: 2)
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

            ShareLink(item: shareText) {
                actionLabel(icon: "camera.fill", title: "シェア", color: .blue)
            }
            Spacer()
        }
        .padding(.leading, 8)
    }

    private func actionLabel(icon: String, title: String, color: Color) -> some View {
        VStack(spacing: 3) {
            Image(systemName: icon)
                .font(.system(size: 24))
            Text(title)
                .font(.subheadline)
                .bold()
        }
        .foregroundStyle(color)
    }

    private var shareText: String {
        var lines = [params.routeTitle]
        lines.append("高速料金（\(mode.rawValue)）：\(FareMath.yenText(tollYen))")
        lines.append("ガソリン代：\(FareMath.yenText(gasolineYen))")
        lines.append("合計：\(FareMath.yenText(totalYen))")
        lines.append("距離：\(FareMath.kmText(response.distanceKm))")
        return lines.joined(separator: "\n")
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
        .padding(.vertical, 10)
        .background(Color(.systemBackground), in: RoundedRectangle(cornerRadius: 16))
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
                    .lineLimit(1)
            }
            Spacer()
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 6)
    }

    private var connector: some View {
        HStack(spacing: 12) {
            ZStack {
                Path { path in
                    path.move(to: CGPoint(x: 5, y: 0))
                    path.addLine(to: CGPoint(x: 5, y: 16))
                }
                .stroke(
                    Color.gray,
                    style: StrokeStyle(lineWidth: 2.5, lineCap: .round, dash: [0.1, 5])
                )
            }
            .frame(width: 10, height: 16)
            Spacer()
        }
        .padding(.leading, 18)
    }

    // MARK: - 紺バー（出発 ▶ 到着・所要・距離）

    private var navyBar: some View {
        HStack(spacing: 8) {
            Text(Self.timeText(departureDate))
            Image(systemName: "play.fill")
                .font(.caption2)
            if let arrivalDate {
                Text("(約)\(Self.timeText(arrivalDate))")
            }
            if let durationMinutes {
                Text("((約)\(Self.durationText(minutes: durationMinutes)))")
            }
            Spacer()
            if let km = response.distanceKm {
                Text("\(Int(km.rounded()))km")
            }
        }
        .font(.subheadline)
        .bold()
        .foregroundStyle(.white)
        .padding(.horizontal, 16)
        .frame(height: 52)
        .background(AppPalette.navy, in: RoundedRectangle(cornerRadius: 14))
    }

    // MARK: - 合計・一人あたり・内訳

    private var totalCard: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 2) {
                Text(totalYen?.formatted(.number) ?? "—")
                    .font(.system(size: 36, weight: .bold))
                    .foregroundStyle(AppPalette.slate)
                Text("合計金額")
                    .font(.subheadline)
                    .bold()
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Text("÷")
                .foregroundStyle(.secondary)
            TextField("人数", value: $people, format: .number)
                .keyboardType(.numberPad)
                .multilineTextAlignment(.center)
                .font(.headline)
                .frame(width: 56, height: 44)
                .background(
                    RoundedRectangle(cornerRadius: 8)
                        .stroke(Color(.separator), lineWidth: 1)
                )
                .onChange(of: people) { _, newValue in
                    if newValue < 1 { people = 1 }
                    if newValue > 99 { people = 99 }
                }
        }
        .padding(18)
        .background(Color(.systemBackground), in: RoundedRectangle(cornerRadius: 16))
        .shadow(color: .black.opacity(0.06), radius: 10, y: 3)
    }

    private var perPersonCard: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(
                totalYen.map {
                    FareMath.perPersonYen(total: $0, people: people).formatted(.number)
                } ?? "—"
            )
            .font(.system(size: 36, weight: .bold))
            .foregroundStyle(AppPalette.slate)
            Text("一人あたり")
                .font(.subheadline)
                .bold()
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(18)
        .background(Color(.systemBackground), in: RoundedRectangle(cornerRadius: 16))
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
        .padding(.horizontal, 18)
        .padding(.vertical, 6)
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
        .padding(.vertical, 12)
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

    private static func durationText(minutes: Int) -> String {
        let h = minutes / 60
        let m = minutes % 60
        return h > 0 ? "\(h)時間\(m)分" : "\(m)分"
    }
}
