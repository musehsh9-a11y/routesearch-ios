# RouteSearch iOS アプリ

高速道路料金検索アプリ（SwiftUI / iOS 17+）。料金は公開API
（https://routesearch-gateway.musehsh9.workers.dev）から取得する薄いクライアント。
履歴とMyコースは端末内（UserDefaults）にのみ保存する。

## 構成
- `RouteSearch.xcodeproj` — Xcode プロジェクト（共有スキーム RouteSearch）
- `RouteSearch/` — ソース
  - `SearchViews.swift` 入力画面＋ICピッカー
  - `ResultViews.swift` 結果（ETC/通常タブ・合計・ガソリン代・路線別内訳・通過IC）
  - `HistoryViews.swift` 履歴・Myコース
  - `APIClient.swift` / `Models.swift` / `Store.swift`

## ビルド確認
GitHub Actions の `Build iOS`（.github/workflows/build-ios.yml）が
macOS ランナーで署名なしコンパイルを行う（ios/** の push で自動実行）。

Bundle ID は `com.routesearch.app`（仮置き）。App Store Connect の
アプリレコード作成と TestFlight 用 Secrets 登録はユーザー側作業。
