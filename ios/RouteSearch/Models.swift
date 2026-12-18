import Foundation
import SwiftUI

// MARK: - デザイン（旧アプリの配色）

enum AppPalette {
    /// 文字・アイコンのスレートグレー
    static let slate = Color(red: 0.24, green: 0.30, blue: 0.39)
    /// 日時ピルの紺
    static let navy = Color(red: 0.14, green: 0.17, blue: 0.23)
    /// 検索ボタンの水色
    static let cyan = Color(red: 0.24, green: 0.77, blue: 0.88)
    /// タブ選択時のグラデーション下線（紫→青→水色）
    static let tabGradient = LinearGradient(
        colors: [
            Color(red: 0.48, green: 0.38, blue: 1.0),
            Color(red: 0.29, green: 0.56, blue: 0.85),
            Color(red: 0.16, green: 0.78, blue: 0.90),
        ],
        startPoint: .leading,
        endPoint: .trailing
    )
}

// MARK: - 車種

enum VehicleClass: String, Codable, CaseIterable, Identifiable {
    case light
    case ordinary
    case medium
    case large
    case extraLarge = "extra_large"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .light: return "軽自動車"
        case .ordinary: return "普通車"
        case .medium: return "中型車"
        case .large: return "大型車"
        case .extraLarge: return "特大車"
        }
    }
}

// MARK: - API DTO: /v1/nodes

struct NodeDTO: Codable, Identifiable, Hashable {
    let nodeId: String
    let name: String
    let route: String
    let routeName: String
    let company: String
    let kind: String
    let lat: Double?
    let lon: Double?

    var id: String { nodeId }

    var kindLabel: String {
        switch kind {
        case "ic": return "IC"
        case "jct": return "JCT"
        case "smart_ic", "sic": return "スマートIC"
        case "connection": return "接続"
        case "tollgate_mainline", "mainline_tollgate": return "本線料金所"
        case "pa": return "PA"
        default: return kind.uppercased()
        }
    }

    /// 一般道から出入りできる施設か（最寄りIC候補にできるか）。
    var isEntryExit: Bool { kind == "ic" || kind == "smart_ic" || kind == "sic" }

    enum CodingKeys: String, CodingKey {
        case nodeId = "node_id"
        case name, route
        case routeName = "route_name"
        case company, kind, lat, lon
    }
}

struct NodesResponse: Codable {
    let nodes: [NodeDTO]
}

// MARK: - API DTO: /v1/nearest

struct NearestNodeDTO: Codable {
    let nodeId: String
    let name: String
    let route: String
    let routeName: String
    let company: String
    let kind: String
    let lat: Double?
    let lon: Double?
    let distanceKm: Double

    enum CodingKeys: String, CodingKey {
        case nodeId = "node_id"
        case name, route
        case routeName = "route_name"
        case company, kind, lat, lon
        case distanceKm = "distance_km"
    }

    var node: NodeDTO {
        NodeDTO(
            nodeId: nodeId, name: name, route: route, routeName: routeName,
            company: company, kind: kind, lat: lat, lon: lon
        )
    }
}

struct NearestResponse: Codable {
    let nodes: [NearestNodeDTO]
}

struct HealthResponse: Codable {
    let ok: Bool
    let dataVersion: String

    enum CodingKeys: String, CodingKey {
        case ok
        case dataVersion = "data_version"
    }
}

// MARK: - API DTO: /v1/fare

struct NodeRef: Codable, Hashable {
    let nodeId: String
    let name: String
    let route: String
    let company: String

    enum CodingKeys: String, CodingKey {
        case nodeId = "node_id"
        case name, route, company
    }
}

struct FareSetDTO: Codable, Hashable {
    let normal: Int?
    let etc: Int?
    let midnight: Int?
    let holiday: Int?
}

struct FareConditionsDTO: Codable, Hashable {
    let departure: String?
    let isHoliday: Bool
    let isMidnightWindow: Bool

    enum CodingKeys: String, CodingKey {
        case departure
        case isHoliday = "is_holiday"
        case isMidnightWindow = "is_midnight_window"
    }
}

struct AppliedFareDTO: Codable, Hashable {
    let etc: Int?
    let basis: String

    var basisLabel: String {
        switch basis {
        case "midnight": return "深夜割引"
        case "holiday": return "休日割引"
        default: return "ETC通常"
        }
    }
}

struct BreakdownRowDTO: Codable, Hashable, Identifiable {
    let routeId: String
    let routeName: String
    let companyId: String
    let km: Double
    let fareShare: Int

    var id: String { routeId }

    enum CodingKeys: String, CodingKey {
        case routeId = "route_id"
        case routeName = "route_name"
        case companyId = "company_id"
        case km
        case fareShare = "fare_share"
    }
}

struct PassedNodeDTO: Codable, Hashable, Identifiable {
    let nodeId: String
    let name: String

    var id: String { nodeId }

    enum CodingKeys: String, CodingKey {
        case nodeId = "node_id"
        case name
    }
}

struct FareResponse: Codable, Hashable {
    let from: NodeRef
    let to: NodeRef
    let vehicleClass: VehicleClass
    let source: String
    let distanceKm: Double?
    let fares: FareSetDTO
    let conditions: FareConditionsDTO
    let applied: AppliedFareDTO
    let breakdown: [BreakdownRowDTO]
    let passed: [PassedNodeDTO]
    let dataVersion: String

    enum CodingKeys: String, CodingKey {
        case from, to
        case vehicleClass = "class"
        case source
        case distanceKm = "distance_km"
        case fares, conditions, applied, breakdown, passed
        case dataVersion = "data_version"
    }
}

/// 選んだ地点そのものの座標（最寄りICの座標ではない）。
/// 最寄りICが同じ近距離区間の下道距離を出すために持つ。
struct PlaceCoordinate: Codable, Hashable {
    let lat: Double
    let lon: Double
}

// MARK: - 検索条件（履歴・Myコースにも保存する）

struct SearchParams: Codable, Hashable {
    var fromId: String = ""
    var fromName: String = ""
    var fromRouteName: String = ""
    var viaId: String = ""
    var viaName: String = ""
    var viaRouteName: String = ""
    var toId: String = ""
    var toName: String = ""
    var toRouteName: String = ""
    /// 場所（地名・現在地）で選んだ場合の表示名。空なら IC 名を表示する。
    var fromPlaceName: String = ""
    var viaPlaceName: String = ""
    var toPlaceName: String = ""
    /// 地点そのものの座標。ICを直接選んだ場合はICの座標。
    var fromCoordinate: PlaceCoordinate?
    var viaCoordinate: PlaceCoordinate?
    var toCoordinate: PlaceCoordinate?""
    var vehicleClass: VehicleClass = .ordinary
    var useDeparture: Bool = true
    var departure: Date = Date()
    var fuelEconomyKmPerL: Double = 15.0
    var fuelPriceYenPerL: Int = 170
    var people: Int = 1

    var hasVia: Bool { !viaId.isEmpty }

    var isReady: Bool {
        // 最寄りICが同じ近距離でも検索できる（高速料金0円・下道だけ）。
        !fromId.isEmpty && !toId.isEmpty
    }

    var displayFrom: String { fromPlaceName.isEmpty ? fromName : fromPlaceName }
    var displayVia: String { viaPlaceName.isEmpty ? viaName : viaPlaceName }
    var displayTo: String { toPlaceName.isEmpty ? toName : toPlaceName }

    var hasPlaceNames: Bool {
        !fromPlaceName.isEmpty || !viaPlaceName.isEmpty || !toPlaceName.isEmpty
    }

    /// 表示名（場所で選んだ地点は場所名、ICで選んだ地点はIC名）。
    var routeTitle: String {
        hasVia
            ? "\(displayFrom) → \(displayVia) → \(displayTo)"
            : "\(displayFrom) → \(displayTo)"
    }

    /// IC名だけのタイトル（実際に使ったICの確認用）。
    var icRouteTitle: String {
        hasVia ? "\(fromName) → \(viaName) → \(toName)" : "\(fromName) → \(toName)"
    }
}

extension SearchParams {
    /// 旧バージョンで保存した履歴・Myコース（経由地フィールドなし）も読めるよう、
    /// 欠けたキーは既定値で補う。
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        fromId = try c.decodeIfPresent(String.self, forKey: .fromId) ?? ""
        fromName = try c.decodeIfPresent(String.self, forKey: .fromName) ?? ""
        fromRouteName = try c.decodeIfPresent(String.self, forKey: .fromRouteName) ?? ""
        viaId = try c.decodeIfPresent(String.self, forKey: .viaId) ?? ""
        viaName = try c.decodeIfPresent(String.self, forKey: .viaName) ?? ""
        viaRouteName = try c.decodeIfPresent(String.self, forKey: .viaRouteName) ?? ""
        toId = try c.decodeIfPresent(String.self, forKey: .toId) ?? ""
        toName = try c.decodeIfPresent(String.self, forKey: .toName) ?? ""
        toRouteName = try c.decodeIfPresent(String.self, forKey: .toRouteName) ?? ""
        fromPlaceName = try c.decodeIfPresent(String.self, forKey: .fromPlaceName) ?? ""
        viaPlaceName = try c.decodeIfPresent(String.self, forKey: .viaPlaceName) ?? ""
        toPlaceName = try c.decodeIfPresent(String.self, forKey: .toPlaceName) ?? ""
        fromCoordinate = try c.decodeIfPresent(PlaceCoordinate.self, forKey: .fromCoordinate)
        viaCoordinate = try c.decodeIfPresent(PlaceCoordinate.self, forKey: .viaCoordinate)
        toCoordinate = try c.decodeIfPresent(PlaceCoordinate.self, forKey: .toCoordinate)""
        vehicleClass = try c.decodeIfPresent(VehicleClass.self, forKey: .vehicleClass) ?? .ordinary
        useDeparture = try c.decodeIfPresent(Bool.self, forKey: .useDeparture) ?? true
        departure = try c.decodeIfPresent(Date.self, forKey: .departure) ?? Date()
        fuelEconomyKmPerL = try c.decodeIfPresent(Double.self, forKey: .fuelEconomyKmPerL) ?? 15.0
        fuelPriceYenPerL = try c.decodeIfPresent(Int.self, forKey: .fuelPriceYenPerL) ?? 170
        people = try c.decodeIfPresent(Int.self, forKey: .people) ?? 1
    }
}

// MARK: - 履歴・Myコース

struct HistoryEntry: Codable, Identifiable, Hashable {
    var id: UUID = UUID()
    var searchedAt: Date = Date()
    var params: SearchParams
    var normalFare: Int?
    var etcFare: Int?
    var distanceKm: Double?
}

struct MyCourse: Codable, Identifiable, Hashable {
    var id: UUID = UUID()
    var name: String
    var params: SearchParams
    var createdAt: Date = Date()
}

// MARK: - 結果画面へ渡す単位

struct LoadedResult: Identifiable, Hashable {
    let id: UUID
    let response: FareResponse
    let params: SearchParams

    init(response: FareResponse, params: SearchParams) {
        self.id = UUID()
        self.response = response
        self.params = params
    }

    static func == (lhs: LoadedResult, rhs: LoadedResult) -> Bool { lhs.id == rhs.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }
}

// MARK: - 金額計算

enum FareMath {
    /// ガソリン代（円）。距離 ÷ 燃費 × 単価、四捨五入。
    static func gasolineCostYen(distanceKm: Double?, economyKmPerL: Double, priceYenPerL: Int) -> Int? {
        guard let distanceKm, economyKmPerL > 0 else { return nil }
        let liters = distanceKm / economyKmPerL
        return Int((liters * Double(priceYenPerL)).rounded())
    }

    /// 1人あたり（円）。割り勘で不足が出ないよう切り上げ。
    static func perPersonYen(total: Int, people: Int) -> Int {
        guard people > 1 else { return total }
        return (total + people - 1) / people
    }

    static func yenText(_ value: Int?) -> String {
        guard let value else { return "—" }
        return value.formatted(.number) + "円"
    }

    static func kmText(_ value: Double?) -> String {
        guard let value else { return "—" }
        return String(format: "%.1f km", value)
    }
}
