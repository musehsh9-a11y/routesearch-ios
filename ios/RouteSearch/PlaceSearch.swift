import Combine
import CoreLocation
import Foundation
import MapKit
import SwiftUI

// MARK: - 出発／経由／到着の選択状態（入力タブとMapタブで共有）

/// 結果画面の料金タブ。
enum FareMode: String, CaseIterable {
    case etc = "ETC"
    case etc2 = "ETC2.0"
    case normal = "通常"
}

/// 選択中の地点。ICを直接選んだ場合は node のみ、場所（地名・現在地）で
/// 選んだ場合は place に表示名が入り、node は最寄りICになる。
final class RouteSelection: ObservableObject {
    @Published var fromNode: NodeDTO?
    @Published var viaNode: NodeDTO?
    @Published var toNode: NodeDTO?
    @Published var fromPlace: String?
    @Published var viaPlace: String?
    @Published var toPlace: String?
    @Published var fromCoordinate: PlaceCoordinate?
    @Published var viaCoordinate: PlaceCoordinate?
    @Published var toCoordinate: PlaceCoordinate?

    /// 検索条件（入力タブとMapタブで共有する）。
    @Published var vehicleClass: VehicleClass = .ordinary
    /// false = 現在時刻で検索。
    @Published var useDeparture = false
    @Published var departure = Date()

    /// 結果画面を表示中か（表示中は上部タブ行が料金タブに切り替わる）。
    @Published var showingResult = false
    /// 結果画面の出発日時表示（上部ヘッダーのResult見出し右側に出す）。
    @Published var resultDepartureText: String?
    /// 結果画面の料金タブ（ETC／ETC2.0／通常）。上部タブ行と結果画面で共有。
    @Published var fareMode: FareMode = .etc
    /// 結果画面の料金タブに表示する金額（モード別）。取れないモードは入らない。
    @Published var resultFareYen: [FareMode: Int] = [:]
    /// ホーム（入力画面ルート）へ戻す信号。下タブ「検索」を押すたびに増え、
    /// 各画面がこれを見て結果画面を閉じる（NavigationStackをルートまで戻す）。
    @Published var homeResetCount = 0
    /// 結果画面から戻る信号。戻るボタンはNavigationStackの外のヘッダーに
    /// あるため、押すたびに増え、各画面がこれを見て結果画面を閉じる。
    @Published var backRequestCount = 0

    func goHome() {
        homeResetCount += 1
    }

    func requestBack() {
        backRequestCount += 1
    }

    enum Target: String, Identifiable {
        case from, via, to
        var id: String { rawValue }
        var title: String {
            switch self {
            case .from: return "出発地"
            case .via: return "経由地"
            case .to: return "到着地"
            }
        }
    }

    func set(
        _ target: Target, node: NodeDTO, place: String?,
        coordinate: PlaceCoordinate? = nil
    ) {
        // 座標が渡されなければIC自体の座標を使う（IC直接選択時）。
        let coord = coordinate ?? node.lat.flatMap { lat in
            node.lon.map { PlaceCoordinate(lat: lat, lon: $0) }
        }
        switch target {
        case .from: fromNode = node; fromPlace = place; fromCoordinate = coord
        case .via: viaNode = node; viaPlace = place; viaCoordinate = coord
        case .to:
            toNode = node; toPlace = place; toCoordinate = coord
            // 新しい行き先を選んだら、前の検索の経由地は引き継がない。
            clearVia()
        }
    }

    func node(for target: Target) -> NodeDTO? {
        switch target {
        case .from: return fromNode
        case .via: return viaNode
        case .to: return toNode
        }
    }

    func place(for target: Target) -> String? {
        switch target {
        case .from: return fromPlace
        case .via: return viaPlace
        case .to: return toPlace
        }
    }

    /// 表示名（場所で選んだ場合は場所名、ICで選んだ場合はIC名）。
    func displayName(for target: Target) -> String? {
        place(for: target) ?? node(for: target)?.name
    }

    func clear(_ target: Target) {
        switch target {
        case .from: fromNode = nil; fromPlace = nil; fromCoordinate = nil
        case .via: clearVia()
        case .to: toNode = nil; toPlace = nil; toCoordinate = nil
        }
    }

    func clearVia() {
        viaNode = nil
        viaPlace = nil
        viaCoordinate = nil
    }

    func swapFromTo() {
        Swift.swap(&fromNode, &toNode)
        Swift.swap(&fromPlace, &toPlace)
        Swift.swap(&fromCoordinate, &toCoordinate)
    }
}

// MARK: - Mapの場所履歴

/// Mapで選んだ場所の履歴。打ち込んだ語句ではなく「結果として選んだ場所の名前」を
/// 座標つきで残す（Appleマップの検索履歴と同じ考え方）。新しい順、同名は先頭へ。
struct PlaceRecent: Codable, Identifiable, Hashable {
    let name: String
    let lat: Double
    let lon: Double
    var id: String { name }
}

final class PlaceRecentsStore: ObservableObject {
    @Published private(set) var recents: [PlaceRecent] = []

    // v2：旧候補方式の頃に記録された地名だけの履歴は引き継がない。
    private let key = "mapPlaceRecents.v2"
    private let limit = 15

    init() {
        if let data = UserDefaults.standard.data(forKey: key),
           let decoded = try? JSONDecoder().decode([PlaceRecent].self, from: data) {
            // 海外の履歴は残さない（過去に記録された分も読み込み時に落とす）。
            // 既存の同名の重複も読み込み時にまとめる（新しい方を残す）。
            var seen: Set<String> = []
            recents = decoded.filter {
                JapanBounds.contains(latitude: $0.lat, longitude: $0.lon)
                    && seen.insert($0.name).inserted
            }
        }
    }

    func add(name: String, coordinate: CLLocationCoordinate2D) {
        guard JapanBounds.contains(coordinate) else { return }
        recents.removeAll { $0.name == name }
        recents.insert(
            PlaceRecent(name: name, lat: coordinate.latitude, lon: coordinate.longitude),
            at: 0
        )
        recents = Array(recents.prefix(limit))
        save()
    }

    func remove(_ recent: PlaceRecent) {
        recents.removeAll { $0.id == recent.id }
        save()
    }

    private func save() {
        if let data = try? JSONEncoder().encode(recents) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }
}

/// 日本国内の座標かどうか（検索結果・履歴を国内だけに絞るため）。
enum JapanBounds {
    static func contains(_ coordinate: CLLocationCoordinate2D) -> Bool {
        contains(latitude: coordinate.latitude, longitude: coordinate.longitude)
    }

    static func contains(latitude: Double, longitude: Double) -> Bool {
        (20.0...46.0).contains(latitude) && (122.0...154.0).contains(longitude)
    }
}

// MARK: - 現在地

final class LocationProvider: NSObject, ObservableObject, CLLocationManagerDelegate {
    private let manager = CLLocationManager()
    private var continuation: CheckedContinuation<CLLocationCoordinate2D?, Never>?
    private var waitingForAuthorization = false

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyHundredMeters
    }

    var isDenied: Bool {
        manager.authorizationStatus == .denied || manager.authorizationStatus == .restricted
    }

    /// 現在地の座標を取る。許可ダイアログが必要なら出して待つ。取れなければ nil。
    func currentCoordinate() async -> CLLocationCoordinate2D? {
        if isDenied { return nil }
        if let location = manager.location,
           Date().timeIntervalSince(location.timestamp) < 300 {
            return location.coordinate
        }
        return await withCheckedContinuation { continuation in
            self.continuation = continuation
            switch manager.authorizationStatus {
            case .notDetermined:
                waitingForAuthorization = true
                manager.requestWhenInUseAuthorization()
            default:
                manager.requestLocation()
            }
        }
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        guard waitingForAuthorization else { return }
        waitingForAuthorization = false
        if isDenied {
            continuation?.resume(returning: nil)
            continuation = nil
        } else if manager.authorizationStatus != .notDetermined {
            manager.requestLocation()
        }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        continuation?.resume(returning: locations.last?.coordinate)
        continuation = nil
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        continuation?.resume(returning: nil)
        continuation = nil
    }
}

// MARK: - 場所検索（MapKit）

/// 地名・施設名の入力候補（MKLocalSearchCompleter）と座標への解決。
final class PlaceCompleter: NSObject, ObservableObject, MKLocalSearchCompleterDelegate {
    @Published var completions: [MKLocalSearchCompletion] = []
    private let completer = MKLocalSearchCompleter()

    override init() {
        super.init()
        completer.delegate = self
        completer.resultTypes = [.pointOfInterest, .address]
    }

    var query: String = "" {
        didSet { completer.queryFragment = query }
    }

    func completerDidUpdateResults(_ completer: MKLocalSearchCompleter) {
        completions = completer.results
    }

    func completer(_ completer: MKLocalSearchCompleter, didFailWithError error: Error) {
        completions = []
    }

    /// 候補を実際の場所（名前＋座標）に解決する。
    func resolve(_ completion: MKLocalSearchCompletion) async -> (name: String, coordinate: CLLocationCoordinate2D)? {
        let search = MKLocalSearch(request: MKLocalSearch.Request(completion: completion))
        guard let response = try? await search.start(),
              let item = response.mapItems.first else { return nil }
        let name = item.name ?? completion.title
        return (name, item.placemark.coordinate)
    }
}

/// 座標の逆ジオコーディング（地図タップ時の地点名表示用）。
func placeName(for coordinate: CLLocationCoordinate2D) async -> String {
    let geocoder = CLGeocoder()
    let location = CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude)
    guard let placemark = try? await geocoder.reverseGeocodeLocation(location).first else {
        return "指定した地点"
    }
    if let name = placemark.name, !name.isEmpty { return name }
    let parts = [placemark.locality, placemark.subLocality].compactMap { $0 }
    return parts.isEmpty ? "指定した地点" : parts.joined()
}

// MARK: - 場所の実検索（MKLocalSearch）

/// Mapタブの検索結果1件（施設の実データ：名前・住所・カテゴリ・座標）。
struct PlaceResult: Identifiable {
    let id = UUID()
    let name: String
    let address: String
    let category: MKPointOfInterestCategory?
    let coordinate: CLLocationCoordinate2D
    let distanceKm: Double?
}

/// サジェストではなく施設の実結果を返す検索（Appleマップの検索結果と同じ方式）。
/// 表示中エリアを優先し、結果は日本国内だけに絞る。
final class PlaceSearcher: ObservableObject {
    @Published var results: [PlaceResult] = []
    @Published var isSearching = false

    private var task: Task<Void, Never>?

    func search(query: String, region: MKCoordinateRegion, reference: CLLocationCoordinate2D?) {
        task?.cancel()
        let trimmed = query.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else {
            results = []
            isSearching = false
            return
        }
        isSearching = true
        task = Task {
            try? await Task.sleep(nanoseconds: 350_000_000)
            if Task.isCancelled { return }
            await self.performSearch(text: trimmed, region: region, reference: reference)
        }
    }

    /// 「周辺を検索」カテゴリ用：デバウンスなしで即検索する。
    func searchNearby(term: String, region: MKCoordinateRegion, reference: CLLocationCoordinate2D?) {
        task?.cancel()
        isSearching = true
        task = Task {
            await self.performSearch(text: term, region: region, reference: reference)
        }
    }

    private func performSearch(text: String, region: MKCoordinateRegion, reference: CLLocationCoordinate2D?) async {
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = text
        request.region = region
        request.resultTypes = [.pointOfInterest, .address]
        let response = try? await MKLocalSearch(request: request).start()
        if Task.isCancelled { return }
        let mapped = (response?.mapItems ?? [])
            .filter { JapanBounds.contains($0.placemark.coordinate) }
            .map { item -> PlaceResult in
                let coordinate = item.placemark.coordinate
                let distance = reference.map { ref in
                    CLLocation(latitude: ref.latitude, longitude: ref.longitude)
                        .distance(from: CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude)) / 1000
                }
                return PlaceResult(
                    name: item.name ?? "名称不明",
                    address: Self.address(of: item.placemark),
                    category: item.pointOfInterestCategory,
                    coordinate: coordinate,
                    distanceKm: distance
                )
            }
        await MainActor.run {
            self.results = mapped
            self.isSearching = false
        }
    }

    func clear() {
        task?.cancel()
        results = []
        isSearching = false
    }

    private static func address(of placemark: MKPlacemark) -> String {
        let parts = [
            placemark.administrativeArea,
            placemark.locality,
            placemark.subLocality,
            placemark.thoroughfare,
            placemark.subThoroughfare,
        ].compactMap { $0 }
        return parts.joined()
    }
}

// MARK: - カテゴリアイコン（Appleマップ風）

enum PlaceCategoryIcon {
    static func symbol(_ category: MKPointOfInterestCategory?) -> String {
        guard let category else { return "mappin" }
        switch category {
        case .restaurant: return "fork.knife"
        case .cafe: return "cup.and.saucer.fill"
        case .bakery: return "croissant.fill"
        case .brewery, .winery: return "wineglass.fill"
        case .hotel: return "bed.double.fill"
        case .gasStation: return "fuelpump.fill"
        case .evCharger: return "bolt.fill"
        case .parking: return "parkingsign.circle.fill"
        case .publicTransport: return "tram.fill"
        case .airport: return "airplane"
        case .park, .nationalPark: return "tree.fill"
        case .beach: return "sun.max.fill"
        case .museum: return "building.columns.fill"
        case .library: return "books.vertical.fill"
        case .movieTheater: return "film.fill"
        case .theater: return "theatermasks.fill"
        case .school, .university: return "graduationcap.fill"
        case .hospital: return "cross.case.fill"
        case .pharmacy: return "pills.fill"
        case .bank: return "banknote.fill"
        case .atm: return "creditcard.fill"
        case .postOffice: return "envelope.fill"
        case .police: return "shield.fill"
        case .fireStation: return "flame.fill"
        case .foodMarket: return "cart.fill"
        case .store: return "storefront.fill"
        case .fitnessCenter: return "figure.run"
        case .carRental: return "car.fill"
        case .zoo: return "pawprint.fill"
        case .aquarium: return "fish.fill"
        case .stadium: return "sportscourt.fill"
        case .marina: return "sailboat.fill"
        case .campground: return "tent.fill"
        case .amusementPark: return "ticket.fill"
        default: return "mappin"
        }
    }

    static func color(_ category: MKPointOfInterestCategory?) -> Color {
        guard let category else { return .gray }
        switch category {
        case .restaurant, .cafe, .bakery, .foodMarket: return .orange
        case .brewery, .winery, .hotel, .movieTheater, .theater: return .purple
        case .gasStation, .hospital, .postOffice, .fireStation: return .red
        case .evCharger, .park, .nationalPark, .campground, .stadium: return .green
        case .publicTransport, .airport, .police, .aquarium, .marina, .carRental: return .blue
        case .store, .pharmacy, .amusementPark: return .pink
        case .museum, .library, .school, .university, .zoo: return .brown
        default: return .gray
        }
    }
}

// MARK: - 履歴の地点候補（地点選択シートとMap検索シートで共有）

/// 検索履歴・Myコースから拾った選択候補（地名またはIC名＋最寄りIC）。
struct HistoryPlace: Identifiable, Hashable {
    let nodeId: String
    let nodeName: String
    let routeName: String
    let placeName: String
    let coordinate: PlaceCoordinate?
    var id: String { nodeId + "|" + displayName }
    var displayName: String { placeName.isEmpty ? nodeName : placeName }
}

extension AppStore {
    /// 検索履歴とMyコースに出てきた地点を新しい順に、重複を除いて並べる。
    var historyPlaces: [HistoryPlace] {
        var seen: Set<String> = []
        var places: [HistoryPlace] = []
        func add(nodeId: String, nodeName: String, routeName: String, placeName: String, coordinate: PlaceCoordinate?) {
            guard !nodeId.isEmpty, placeName != "現在地" else { return }
            let place = HistoryPlace(nodeId: nodeId, nodeName: nodeName, routeName: routeName, placeName: placeName, coordinate: coordinate)
            // 最寄りICが違っても同じ表示名の場所は1件にまとめる。
            guard seen.insert(place.displayName).inserted else { return }
            places.append(place)
        }
        func addAll(_ params: SearchParams) {
            add(nodeId: params.fromId, nodeName: params.fromName, routeName: params.fromRouteName, placeName: params.fromPlaceName, coordinate: params.fromCoordinate)
            add(nodeId: params.viaId, nodeName: params.viaName, routeName: params.viaRouteName, placeName: params.viaPlaceName, coordinate: params.viaCoordinate)
            add(nodeId: params.toId, nodeName: params.toName, routeName: params.toRouteName, placeName: params.toPlaceName, coordinate: params.toCoordinate)
        }
        for entry in history { addAll(entry.params) }
        for course in courses { addAll(course.params) }
        return Array(places.prefix(20))
    }
}
