import SwiftUI

/// 結果画面：ETC/通常タブ、合計・1人あたり・ガソリン代、路線別内訳、通過IC。
struct ResultView: View {
    let loaded: LoadedResult

    @EnvironmentObject private var store: AppStore
    @State private var mode: FareMode = .etc
    @State private var showSaveCourse = false
    @State private var courseName = ""

    private var response: FareResponse { loaded.response }
    private var params: SearchParams { loaded.params }

    private enum FareMode: String, CaseIterable {
        case etc = "ETC"
        case normal = "通常"
    }

    private var tollYen: Int? {
        switch mode {
        case .etc: return response.applied.etc ?? response.fares.etc
        case .normal: return response.fares.normal
        }
    }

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

    var body: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 4) {
                    Text(params.routeTitle)
                        .font(.headline)
                    if params.hasPlaceNames {
                        Text("IC区間：\(params.icRouteTitle)")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    Text("\(params.vehicleClass.label) ・ \(FareMath.kmText(response.distanceKm))")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    if params.useDeparture {
                        Text("出発：\(params.departure.formatted(date: .abbreviated, time: .shortened))")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    if params.hasVia {
                        Text("経由地ありの料金は、区間ごとの料金の合計です。通算料金と異なる場合があります。")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }

            Section {
                Picker("料金種別", selection: $mode) {
                    ForEach(FareMode.allCases, id: \.self) { m in
                        Text(m.rawValue).tag(m)
                    }
                }
                .pickerStyle(.segmented)

                HStack {
                    Text(mode == .etc ? "高速料金（\(response.applied.basisLabel)）" : "高速料金（通常）")
                    Spacer()
                    Text(FareMath.yenText(tollYen)).bold()
                }
                if mode == .etc {
                    fareRow("ETC通常", response.fares.etc)
                    fareRow("深夜割引", response.fares.midnight)
                    fareRow("休日割引", response.fares.holiday)
                }
            }

            Section("ガソリン代・合計") {
                HStack {
                    Text("ガソリン代")
                    Spacer()
                    Text(FareMath.yenText(gasolineYen))
                }
                Text("距離 \(FareMath.kmText(response.distanceKm)) ÷ 燃費 \(params.fuelEconomyKmPerL.formatted(.number.precision(.fractionLength(1)))) km/L × \(params.fuelPriceYenPerL)円/L")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                HStack {
                    Text("合計")
                    Spacer()
                    Text(FareMath.yenText(totalYen)).bold()
                }
                if params.people > 1, let totalYen {
                    HStack {
                        Text("1人あたり（\(params.people)人）")
                        Spacer()
                        Text(FareMath.yenText(FareMath.perPersonYen(total: totalYen, people: params.people))).bold()
                    }
                }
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

            Section {
                Button {
                    courseName = params.routeTitle
                    showSaveCourse = true
                } label: {
                    Label("Myコースに保存", systemImage: "star")
                }
                Text("データ版：\(response.dataVersion)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .navigationTitle("検索結果")
        .navigationBarTitleDisplayMode(.inline)
        .alert("Myコースに保存", isPresented: $showSaveCourse) {
            TextField("コース名", text: $courseName)
            Button("保存") {
                let name = courseName.trimmingCharacters(in: .whitespaces)
                store.addCourse(name: name.isEmpty ? params.routeTitle : name, params: params)
            }
            Button("キャンセル", role: .cancel) {}
        }
    }

    @ViewBuilder
    private func fareRow(_ label: String, _ value: Int?) -> some View {
        if let value {
            HStack {
                Text(label).foregroundStyle(.secondary)
                Spacer()
                Text(FareMath.yenText(value)).foregroundStyle(.secondary)
            }
            .font(.subheadline)
        }
    }
}
