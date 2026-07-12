# natto_memo

フォルダのつながりをObsidianのグラフビュー風に表示・直接操作するiOSメモアプリ(Swift/SwiftUI、外部依存ゼロ)。

## 必読ドキュメント

- **SPEC.md** — 機能仕様(何をするアプリか。ジェスチャ・画面・設定・永続化の仕様)
- **DESIGN.md** — 設計書(アーキテクチャ、座標系、描画パイプライン、Undo設計、落とし穴、機能追加ガイド)
- TECH_SUMMARY.md — 技術選定の理由
- TEST_ITEMS.txt — テスト項目一覧と過去バグの教訓(テスト件数を変えたら更新)
- SWIFTDATA_NOTES.md — 保存層をJSON→SwiftDataへ移行した理由と両者の比較

## コマンド

```bash
xcodegen generate   # ファイル追加・削除後は必須(.xcodeproj は生成物)
xcodebuild -project natto_memo.xcodeproj -scheme natto_memo \
  -destination 'platform=iOS Simulator,name=iPhone 17' build   # ビルド
xcodebuild ... test                                # 全テスト(ユニット40+UI5)
xcodebuild ... test -only-testing:natto_memoTests  # ユニットのみ(高速)
```

シミュレータ名は `xcrun simctl list devices available` で確認して合わせる。

## 絶対に守ること

- 外部ライブラリを追加しない
- 変更したら必ずビルド+テストを通す。UIテストが依存する識別子・文言・シードデータは DESIGN.md §10 の一覧を確認してから触る
- 破壊的操作(削除・切断系)には Undo トーストか確認ダイアログを付ける
- UI の薄い塗り/枠は `Color.primary.opacity(...)`(ライトモード対応)。Canvas 内は `ink` を使う
- コメント・UI文言は日本語で「なぜ」を書く
- 静止時にCPUを使わない設計(engine の settle / animPhase の更新条件)を壊さない
