# RouteSearch iOS

高速道路料金検索アプリ「高速料金計算」のiOSクライアント（SwiftUI / iOS 17+）。
料金は公開API（https://routesearch-gateway.musehsh9.workers.dev）から取得する薄いクライアント。

## このリポジトリについて

本体リポジトリ（private）の `ios/` のミラー。**正は本体側**で、ここは
GitHub Actions の macOS ランナー（publicリポジトリは無料枠無制限）で
iOSビルド／TestFlightアップロードを行うための切り出し。

- `ios/RouteSearch.xcodeproj` — Xcodeプロジェクト（共有スキーム RouteSearch）
- `ios/RouteSearch/` — ソース
- `ios/ci_scripts/` — Xcode Cloud用スクリプト（ビルド番号自動更新）
- `.github/workflows/build-ios.yml` — 署名なしシミュレータビルド（ios/** pushで自動）
- `.github/workflows/testflight.yml` — 手動実行でTestFlightアップロード

## 同期方法

本体（private）の `ios/` を変更したら、このリポジトリへ同期する:

```sh
scripts/sync-from-main.sh /path/to/routesearch-checkout
git add -A && git commit -m "sync ios from main repo" && git push
```

本体側のpushで自動同期するには、本体リポジトリのActionsから
このリポジトリへpushできるトークン（fine-grained PAT、対象はこの
リポジトリのみ、Contents: Read and write）が必要。本体側に
`ROUTESEARCH_IOS_SYNC_TOKEN` として登録すれば自動化できる（未登録）。

## TestFlightに必要なSecrets

Settings → Secrets and variables → Actions に登録する:

- `APP_STORE_CONNECT_API_KEY_ID`
- `APP_STORE_CONNECT_API_ISSUER_ID`
- `APP_STORE_CONNECT_API_KEY_CONTENT`（.p8の中身そのまま）
- `APPLE_TEAM_ID`
