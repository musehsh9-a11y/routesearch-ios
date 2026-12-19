import Combine
import Foundation
import StoreKit
import UIKit

/// 履歴とMyコースの端末内保存（UserDefaults に JSON で保存。サーバーには送らない）。
@MainActor
final class AppStore: ObservableObject {
    @Published private(set) var history: [HistoryEntry] = []
    @Published private(set) var courses: [MyCourse] = []

    private let defaults: UserDefaults
    private let historyKey = "history.v1"
    private let coursesKey = "courses.v1"
    private let historyLimit = 100
    private let searchCountKey = "review.searchCount.v1"
    private let reviewRequestedAtKey = "review.requestedAt.v1"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        history = Self.load([HistoryEntry].self, key: historyKey, defaults: defaults) ?? []
        courses = Self.load([MyCourse].self, key: coursesKey, defaults: defaults) ?? []
    }

    // MARK: 履歴

    func recordSearch(params: SearchParams, response: FareResponse) {
        let entry = HistoryEntry(
            params: params,
            normalFare: response.fares.normal,
            etcFare: response.applied.etc ?? response.fares.etc,
            distanceKm: response.distanceKm
        )
        history.insert(entry, at: 0)
        if history.count > historyLimit {
            history = Array(history.prefix(historyLimit))
        }
        save(history, key: historyKey)
        countSearchForReview()
    }

    // MARK: 評価依頼

    /// 検索が5回成功したらApp Storeの評価依頼を出す。
    /// 以後は120日に1回まで（Apple側の上限は年3回）。
    private func countSearchForReview() {
        let count = defaults.integer(forKey: searchCountKey) + 1
        defaults.set(count, forKey: searchCountKey)
        guard count >= 5 else { return }
        if let last = defaults.object(forKey: reviewRequestedAtKey) as? Date,
           Date().timeIntervalSince(last) < 120 * 24 * 60 * 60 {
            return
        }
        defaults.set(Date(), forKey: reviewRequestedAtKey)
        // 結果画面が出てから出す（recordSearchは結果表示の直前に呼ばれる）。
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(2))
            guard let scene = UIApplication.shared.connectedScenes
                .compactMap({ $0 as? UIWindowScene })
                .first(where: { $0.activationState == .foregroundActive })
            else { return }
            // 自前のAppStoreクラスと名前が被るのでモジュール名で指定する。
            StoreKit.AppStore.requestReview(in: scene)
        }
    }

    func deleteHistory(at offsets: IndexSet) {
        history.remove(atOffsets: offsets)
        save(history, key: historyKey)
    }

    func deleteHistory(entry: HistoryEntry) {
        history.removeAll { $0.id == entry.id }
        save(history, key: historyKey)
    }

    func clearHistory() {
        history = []
        save(history, key: historyKey)
    }

    // MARK: Myコース

    func addCourse(name: String, params: SearchParams) {
        courses.insert(MyCourse(name: name, params: params), at: 0)
        save(courses, key: coursesKey)
    }

    func deleteCourses(at offsets: IndexSet) {
        courses.remove(atOffsets: offsets)
        save(courses, key: coursesKey)
    }

    func deleteCourse(_ course: MyCourse) {
        courses.removeAll { $0.id == course.id }
        save(courses, key: coursesKey)
    }

    // MARK: お気に入り（Myコースと同一データ）

    /// 同じ出発・経由・到着の組み合わせが登録済みか。
    func isFavorite(_ params: SearchParams) -> Bool {
        courses.contains {
            $0.params.fromId == params.fromId
                && $0.params.viaId == params.viaId
                && $0.params.toId == params.toId
        }
    }

    /// お気に入り登録／解除を切り替える。
    func toggleFavorite(params: SearchParams) {
        if isFavorite(params) {
            courses.removeAll {
                $0.params.fromId == params.fromId
                    && $0.params.viaId == params.viaId
                    && $0.params.toId == params.toId
            }
            save(courses, key: coursesKey)
        } else {
            addCourse(name: params.routeTitle, params: params)
        }
    }

    // MARK: 永続化

    private static func load<T: Decodable>(_ type: T.Type, key: String, defaults: UserDefaults) -> T? {
        guard let data = defaults.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(T.self, from: data)
    }

    private func save<T: Encodable>(_ value: T, key: String) {
        guard let data = try? JSONEncoder().encode(value) else { return }
        defaults.set(data, forKey: key)
    }
}
