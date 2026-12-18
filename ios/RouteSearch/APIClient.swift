import Combine
import CoreLocation
import Foundation
import MapKit

enum APIError: LocalizedError {
    case httpStatus(Int, String?)
    case network(String)
    case decoding

    var errorDescription: String? {
        switch self {
        case .httpStatus(404, _):
            return "料金データが見つかりませんでした。区間を変えてお試しください。"
        case .httpStatus(let code, let reason):
            if let reason, !reason.isEmpty {
                return "サーバーエラー（\(code)）: \(reason)"
            }
            return "サーバーエラー（\(code)）"
        case .network(let message):
            return "通信に失敗しました: \(message)"
        case .decoding:
            return "サーバーの応答を読み取れませんでした。"
        }
    }
}

private struct APIErrorBody: Decodable {
    let error: String?
    let reason: String?
}

/// 公開ゲートウェイ（キーレス）への薄いクライアント。
struct APIClient {
    static let baseURL = URL(string: "https://routesearch-gateway.musehsh9.workers.dev")!

    private let session: URLSession
    private let decoder = JSONDecoder()

    init(session: URLSession = .shared) {
        self.session = session
    }

    func health() async throws -> HealthResponse {
        try await get(path: "v1/health", query: [])
    }

    func searchNodes(query: String) async throws -> [NodeDTO] {
        let response: NodesResponse = try await get(
            path: "v1/nodes",
            query: [URLQueryItem(name: "q", value: query)]
        )
        return response.nodes
    }

    /// 座標から一番近い出入り可能ICを API に引かせる（最寄り解決はサーバー側）。
    func nearestNode(latitude: Double, longitude: Double) async throws -> (node: NodeDTO, km: Double)? {
        let response: NearestResponse = try await get(
            path: "v1/nearest",
            query: [
                URLQueryItem(name: "lat", value: String(latitude)),
                URLQueryItem(name: "lon", value: String(longitude)),
                URLQueryItem(name: "limit", value: "1"),
            ]
        )
        guard let first = response.nodes.first else { return nil }
        return (first.node, first.distanceKm)
    }

    func fetchFare(params: SearchParams) async throws -> FareResponse {
        var query = [
            URLQueryItem(name: "from", value: params.fromId),
            URLQueryItem(name: "to", value: params.toId),
            URLQueryItem(name: "class", value: params.vehicleClass.rawValue),
        ]
        // 出発日時は常時送る。「現在時刻」モード（useDeparture=false）で
        // 省略すると、APIは割引なし（etc_normal）で判定してしまい、
        // 深夜・休日割引が結果に反映されない。
        query.append(URLQueryItem(
            name: "departure",
            value: Self.isoString(params.useDeparture ? params.departure : Date())
        ))
        return try await get(path: "v1/fare", query: query)
    }

    /// サーバーは絶対時刻として解釈し JST に変換して割引判定する。
    static func isoString(_ date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        formatter.timeZone = TimeZone.current
        return formatter.string(from: date)
    }

    private func get<T: Decodable>(path: String, query: [URLQueryItem]) async throws -> T {
        var components = URLComponents(url: Self.baseURL.appendingPathComponent(path), resolvingAgainstBaseURL: false)!
        if !query.isEmpty {
            // queryItems は "+" をエンコードせず、サーバー側で空白に化ける
            // （departure の "+09:00" が 400 になる）。予約文字を明示的に
            // percent-encode してから渡す。
            let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-._~"))
            components.percentEncodedQueryItems = query.map {
                URLQueryItem(
                    name: $0.name.addingPercentEncoding(withAllowedCharacters: allowed) ?? $0.name,
                    value: $0.value?.addingPercentEncoding(withAllowedCharacters: allowed)
                )
            }
        }
        guard let url = components.url else {
            throw APIError.network("URLを組み立てられませんでした")
        }
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(from: url)
        } catch {
            throw APIError.network(error.localizedDescription)
        }
        guard let http = response as? HTTPURLResponse else {
            throw APIError.network("応答がありません")
        }
        guard (200..<300).contains(http.statusCode) else {
            let reason = (try? decoder.decode(APIErrorBody.self, from: data))?.reason
            throw APIError.httpStatus(http.statusCode, reason)
        }
        do {
            return try decoder.decode(T.self, from: data)
        } catch {
            throw APIError.decoding
        }
    }
}

/// 検索実行の状態を持つランナー（各タブのルートが1つずつ持つ）。
@MainActor
final class FareRunner: ObservableObject {
    @Published var isLoading = false
    @Published var result: LoadedResult?
    @Published var errorMessage: String?

    private let client = APIClient()

    func run(params: SearchParams, onSuccess: (@MainActor (FareResponse) -> Void)? = nil) async {
        guard !isLoading else { return }
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        do {
            let response: FareResponse
            if params.hasVia {
                // 経由地あり：2区間を引いて合算する（APIは単区間のみ対応）。
                // 区間合算は通算料金と異なる場合があるため、結果画面で注記する。
                var leg1 = params
                leg1.toId = params.viaId
                leg1.toName = params.viaName
                leg1.toRouteName = params.viaRouteName
                leg1.toPlaceName = params.viaPlaceName
                leg1.toCoordinate = params.viaCoordinate
                leg1.viaId = ""
                leg1.viaName = ""
                leg1.viaRouteName = ""
                leg1.viaPlaceName = ""
                leg1.viaCoordinate = nil
                var leg2 = params
                leg2.fromId = params.viaId
                leg2.fromName = params.viaName
                leg2.fromRouteName = params.viaRouteName
                leg2.fromPlaceName = params.viaPlaceName
                leg2.fromCoordinate = params.viaCoordinate
                leg2.viaId = ""
                leg2.viaName = ""
                leg2.viaRouteName = ""
                leg2.viaPlaceName = ""
                leg2.viaCoordinate = nil
                let r1 = try await fetchLeg(params: leg1)
                let r2 = try await fetchLeg(params: leg2)
                response = Self.combine(r1, r2, params: params)
            } else {
                response = try await fetchLeg(params: params)
            }
            onSuccess?(response)
            result = LoadedResult(response: response, params: params)
        } catch {
            errorMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }

    /// 1区間を引く。最寄りICが同じ近距離区間は高速に乗らないので、
    /// 料金0円（APIが同ICで0円を返す）に、2地点間の下道距離を付ける。
    /// ガソリン代はこの距離から通常どおり計算される。
    private func fetchLeg(params: SearchParams) async throws -> FareResponse {
        let response = try await client.fetchFare(params: params)
        guard params.fromId == params.toId,
              let from = params.fromCoordinate,
              let to = params.toCoordinate
        else { return response }
        let km = await Self.localDistanceKm(from: from, to: to)
        return FareResponse(
            from: response.from,
            to: response.to,
            vehicleClass: response.vehicleClass,
            source: response.source,
            distanceKm: km,
            fares: response.fares,
            conditions: response.conditions,
            applied: response.applied,
            breakdown: response.breakdown,
            passed: response.passed,
            dataVersion: response.dataVersion
        )
    }

    /// 下道の距離。MapKitの自動車経路が取れればその距離、
    /// 取れなければ直線距離。
    private static func localDistanceKm(
        from: PlaceCoordinate, to: PlaceCoordinate
    ) async -> Double {
        let straight = CLLocation(latitude: from.lat, longitude: from.lon)
            .distance(from: CLLocation(latitude: to.lat, longitude: to.lon)) / 1000
        guard straight > 0.01 else { return 0 }
        let request = MKDirections.Request()
        request.source = MKMapItem(
            placemark: MKPlacemark(
                coordinate: CLLocationCoordinate2D(latitude: from.lat, longitude: from.lon)
            )
        )
        request.destination = MKMapItem(
            placemark: MKPlacemark(
                coordinate: CLLocationCoordinate2D(latitude: to.lat, longitude: to.lon)
            )
        )
        request.transportType = .automobile
        if let route = try? await MKDirections(request: request).calculate().routes.first {
            return route.distance / 1000
        }
        return straight
    }

    /// 2区間の応答を1つに合算する。内訳は同一路線をマージし、
    /// 通過ICは接続点の重複を取り除いて連結する。
    private static func combine(_ a: FareResponse, _ b: FareResponse, params: SearchParams) -> FareResponse {
        func sum(_ x: Int?, _ y: Int?) -> Int? {
            guard let x, let y else { return nil }
            return x + y
        }
        let distance: Double?
        if let da = a.distanceKm, let db = b.distanceKm {
            distance = da + db
        } else {
            distance = nil
        }

        var breakdown: [BreakdownRowDTO] = []
        for row in a.breakdown + b.breakdown {
            if let i = breakdown.firstIndex(where: { $0.routeId == row.routeId }) {
                let old = breakdown[i]
                breakdown[i] = BreakdownRowDTO(
                    routeId: old.routeId,
                    routeName: old.routeName,
                    companyId: old.companyId,
                    km: old.km + row.km,
                    fareShare: old.fareShare + row.fareShare
                )
            } else {
                breakdown.append(row)
            }
        }

        var passed = a.passed
        var rest = b.passed
        if let last = passed.last, let first = rest.first, last.nodeId == first.nodeId {
            rest.removeFirst()
        }
        passed += rest

        return FareResponse(
            from: a.from,
            to: b.to,
            vehicleClass: params.vehicleClass,
            source: (a.source == "published" && b.source == "published") ? "published" : "combined",
            distanceKm: distance,
            fares: FareSetDTO(
                normal: sum(a.fares.normal, b.fares.normal),
                etc: sum(a.fares.etc, b.fares.etc),
                midnight: sum(a.fares.midnight, b.fares.midnight),
                holiday: sum(a.fares.holiday, b.fares.holiday)
            ),
            conditions: a.conditions,
            applied: AppliedFareDTO(
                etc: sum(a.applied.etc, b.applied.etc),
                basis: a.applied.basis == b.applied.basis ? a.applied.basis : "etc"
            ),
            breakdown: breakdown,
            passed: passed,
            dataVersion: a.dataVersion
        )
    }
}
