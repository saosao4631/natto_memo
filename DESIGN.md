# natto_memo 設計書

対象読者: 本アプリの開発を引き継ぐ開発者(AIエージェント含む)。
「どう実装されているか」「どこを触ればいいか」「何を壊してはいけないか」を記す。
機能仕様は SPEC.md、技術選定の理由は TECH_SUMMARY.md を参照。

最終更新: 2026-07-08

---

## 1. 全体アーキテクチャ

```
┌────────────────────────────────────────────────────┐
│ Views (SwiftUI)                                     │
│   RootView ──── GraphCanvasView ─── NodeDetailSheet │
│   (画面構成)     (描画+ジェスチャ)    SettingsSheet   │
│      │               │              GestureGuideSheet│
│      ▼               ▼                              │
│  GraphStore     ForceLayoutEngine                   │
│  AppSettings    (物理シミュレーション)                │
│  (状態+永続化)    GraphGeometry(幾何計算)             │
│      ▼                                              │
│  JSONファイル / UserDefaults / 画像ファイル            │
└────────────────────────────────────────────────────┘
```

原則: **真実はデータ(Store/Settings)だけ**。View は状態を表示し操作を Store へ流すだけ。
Engine/Geometry は UI 非依存の純粋な計算層で、ユニットテスト可能。

## 2. ファイル構成と責務

```
natto_memo/
├── NattoMemoApp.swift            # エントリポイント(RootViewを出すだけ)
├── Models/
│   └── FolderNode.swift          # FolderNode / FolderLink / GraphDocument(全てstruct+Codable)
├── Store/
│   ├── GraphStore.swift          # グラフ状態管理・Undo・検索・SwiftData永続化(@MainActor ObservableObject)
│   ├── PersistentModels.swift    # SwiftData @Model レコード(FolderNode/FolderLink との相互変換のみ)
│   └── AppSettings.swift         # 外観設定(背景/ノード形状/ラベル位置/発光/糸)+ UserDefaults・画像永続化
├── Engine/
│   ├── ForceLayoutEngine.swift   # 力学レイアウト(反発/バネ/中心重力/減衰/settle判定)
│   └── GraphGeometry.swift       # 線分交差・点と線分の距離(スワイプ切断用)
├── Views/
│   ├── RootView.swift            # 画面構成・トップバー・検索・Undoトースト・選択カード・カメラ制御
│   ├── GraphCanvasView.swift     # キャンバス本体: 状態・シミュレーション・座標変換(最重要)
│   ├── GraphCanvasView+Gestures.swift # ジェスチャと当たり判定(状態機械は§7)
│   ├── GraphCanvasView+Drawing.swift  # Canvas描画(グリッド/エッジ/ノード/ラベル/演出、§5)
│   ├── NodeDetailSheet.swift     # フォルダ詳細編集シート
│   ├── SettingsSheet.swift       # 外観設定シート(PhotosPicker・引き合う力スライダー含む)
│   ├── SideListView.swift        # サイドリスト(全メモ一覧・絞り込み・並び替え・Markdown共有)
│   ├── GestureGuideSheet.swift   # 操作ガイドシート
│   └── Theme.swift               # 色定数・パレット・Haptics
└── Resources/                    # Assets / Info.plist
natto_memoTests/                  # ユニットテスト(Engine/Geometry/Store/Model)
natto_memoUITests/                # UIテスト(実ジェスチャのスモークテスト)
project.yml                       # XcodeGen 定義(.xcodeproj は生成物)
```

## 3. ビルド・テスト手順

```bash
# ファイルを追加・削除したら必ずプロジェクト再生成(これを忘れるとビルドに含まれない)
xcodegen generate

# ビルド
xcodebuild -project natto_memo.xcodeproj -scheme natto_memo \
  -destination 'platform=iOS Simulator,name=iPhone 17' build

# 全テスト(ユニット+UI)
xcodebuild -project natto_memo.xcodeproj -scheme natto_memo \
  -destination 'platform=iOS Simulator,name=iPhone 17' test

# ユニットテストのみ(高速)
... test -only-testing:natto_memoTests
```

シミュレータ名は環境の Xcode に合わせること(`xcrun simctl list devices available`)。

## 4. 座標系(重要)

- **ワールド座標**: ノードの論理位置。FolderNode.x/y と ForceLayoutEngine が持つ
- **スクリーン座標**: 画面ピクセル。変換は GraphCanvasView に集約:
  - `screen = (world + pan) * scale + 画面中心`
  - `world = (screen - 画面中心) / scale - pan`
- `pan` は **ワールド単位**(RootView が @State で保持、キャンバスへ Binding)。scale は 0.25〜3.0
- カメラを特定ノードに向ける: `pan = (-node.x, -node.y)`(検索ジャンプ・全体表示が使用)

## 5. 描画パイプライン(GraphCanvasView+Drawing.swift の draw)

毎フレーム Canvas に以下の順で描く(即時モード。差分管理はしない)。
レイヤーごとに drawDotGrid / drawEdges / drawLinkingPreview / drawNodes / drawNodeLabel /
drawSnapHighlight / drawSliceTrail / drawCutSparks に分割されており、
減光計算は DimInfo 構造体(検索・選択状態から alpha を返す)に集約されている:

1. ドットグリッド(ワールド追従。step = 30 * scale、6px未満なら省略)
2. エッジ(from=親)。糸設定ONなら `viscousEdgePath`(親側が太く中央がくびれた曲線輪郭)を fill、OFFなら stroke
   - 選択ノードに接続するエッジはアクセント色+親→子へ流れる光点
3. リンクモードのプレビュー破線(起点ノード→指先、dashPhase をアニメーション)
4. ノード: 外側グロー(blur大・薄い)→ 内側グロー(いずれも nodeGlow 設定OFFなら省略)→ 本体
   → 選択パルスリング(sin波)→ リンク起点破線リング → 検索ヒットリング
   → ラベル(labelStyle=below: ノード下・scale>0.45で表示 / inside: ノード内に resolve+measure して流し込み。
     inside時は insideBoost=1.3 でノード半径が拡大され、文字色は Theme.labelOnNode で白/黒を自動選択)
5. 吸着予告(破線+相手リング)、スワイプ切断の軌跡、切断スパーク

**ノード形状**: `nodePath(center:radius:)` が設定(丸/四角/横長)に応じたPathを返す。
本体・グロー・全リングがこれを使うので、形状追加はこの関数と当たり判定・ラベル位置(`labelOffset`)・
inside ラベルの流し込み矩形(box)の対応だけでよい。

**描画色**: `ink`(ライト背景なら黒、それ以外は白)を線・ラベル・グリッドの基調に使う。
Theme の固定色を Canvas 内で直接使うのは accent とノードカラーのみにすること。

## 6. シミュレーションループ

- 60fps の Timer で `advanceSimulation()`:
  - engine が未静止なら `step()` して `tick += 1`(tick を body が読むことで再描画がかかる)
  - 静止したら `store.commitPositions()` で座標を書き戻し(→デバウンス保存)
  - 選択中・リンクモード中は `animPhase` を進め続ける(パルス・光点・破線用)。
    **それ以外のときは進めない**(静止時にCPUを使わない設計を守ること)
- エンジンは `wake()` されるまで計算しない。リンク変更(onChange)・ノード追加・インパルスで起こす

主要パラメータ(ForceLayoutEngine.Parameters):
repulsion 16000 / maxRepulsion 1600 / springStiffness 2.6 / restLength 110 /
centerPull 0.5 / damping 0.82 / maxSpeed 700 / settleThreshold 3。
バネ系3つは設定「ノードの引き合う力」(attraction 0.4〜2.0)から GraphCanvasView.applyAttraction() が上書きする:
stiffness = 2.6*a / restLength = max(50, 170-60a) / centerPull = 0.5*a。onChange で即反映+wake。
反発は全ペア O(n²)。数百ノードまでが設計範囲(限界は TECH_SUMMARY.md 参照)。

## 7. ジェスチャの状態機械(GraphCanvasView+Gestures.swift の dragState)

```
idle ─ ドラッグ開始位置で分岐:
  ├─ ノード上 → draggingNode(id)   : engine.pin で指に固定。吸着候補を毎回計算
  ├─ 線の上   → slicing(lastWorld) : 移動区間ごとに cutEdges(近接距離 10/scale で切断)
  └─ 空白     → panning(last)      : translation の差分を pan に加算
onEnded:
  draggingNode → 吸着候補あり: linkNodes(相手が親) / なし: predictedEnd から初速を計算して release
```

注意点(過去バグの教訓):
- 高速ドラッグは onChanged が数回しか来ない → slicing 開始時に最初の移動区間も切断判定する
- 「線の上から」始まるスワイプは軌跡が線を横切らないことがある → 交差判定でなく線分間距離で切る
- タップは `doubleTap.exclusively(before: tap)`。リンクモード中の指先追跡は simultaneousGesture の DragGesture(minimumDistance:0) で行う(linkingFrom != nil のときだけ反応)

## 8. Undo の設計(GraphStore)

- `PendingUndo { id, label, nodes, links }` を @Published で1件だけ保持
- `unlink()`: 消したリンクを退避。既存の pendingUndo がリンク切断(nodes が空)なら合流し、id を更新(→トーストのタイマーがリセットされる)
- `deleteNode()`: ノード+関連リンクを退避(上書き)
- `undo()`: ノード→リンクの順に復元。端点消失・重複リンクはスキップ
- トーストの自動消滅は **RootView 側**の `.task(id: undo.id)` + 4秒スリープで実装。
  スリープがキャンセルされた場合に clearUndo しないよう `Task.isCancelled` を必ず確認すること

## 8.5 Store のパフォーマンス

- `degree(of:)` は描画で毎フレーム・全ノード分呼ばれるため辞書キャッシュしている。
  links の didSet で無効化されるので、リンクを変更する新APIを足しても自動で追従する
- `exportMarkdown()` は共有シートを開く際に評価される。数百ノード規模なら問題ない

## 9. 永続化の設計(SwiftData)

- SwiftData を使うが、**@Model を View に露出させない**。アプリ内の真実は値型の nodes/links 配列のままで、
  FolderNodeRecord / FolderLinkRecord(PersistentModels.swift)とは saveNow() / load() でのみ相互変換する
- `saveNow()` は差分同期: 既存レコードを更新、新規を挿入、配列から消えた分を削除して context.save()
- GraphStore: 変更APIは全て `scheduleSave()`(0.8秒デバウンス)を呼ぶ
- RootView が scenePhase を監視し、background/inactive で `saveNow()`(デバウンス中のデータ消失防止。消すな)
- ModelContainer はコンストラクタ注入(テストは isStoredInMemoryOnly: true)。コンテナ生成に失敗したら
  インメモリへフォールバックし、クラッシュより「保存されない」を選ぶ。`seedIfEmpty` も注入可能
- **完全ローカル**: ModelConfiguration に CloudKit を設定していないため iCloud には一切送られない。
  将来同期を足す場合は全プロパティへのデフォルト値付与など CloudKit 制約への対応が必要
- 旧JSON移行: レコードが空のとき `Documents/natto_graph_v2.json` を取り込み `.imported` へリネーム。
  `legacyFileURL` も注入可能(テストでは実在しないパスを渡す。デフォルトのままだと
  テストホストアプリの実データを取り込んで消してしまうため)
- AppSettings: プロパティの didSet で UserDefaults へ即書き込み。背景画像は Documents に生データ保存し、初期化時に「画像設定なのに画像がない」ならダークへフォールバック。
  デフォルトが true のトグル(nodeGlow)は `bool(forKey:)` だと未設定が false になるため `object(forKey:) as? Bool ?? true` で読むこと

## 10. テスト戦略

- **ユニットテスト(40件)**: Engine(物理挙動)・Geometry(幾何)・Store(CRUD/リンク/Undo/検索/エクスポート/永続化)・Model(Codable/旧JSON移行/壊れたファイル)。SwiftDataはインメモリで回すので一瞬
- **UIテスト(5件)**: 実ジェスチャで選択カード/詳細シート/新規作成/検索/スワイプ切断/ドラッグリンクを検証
- Canvas は1枚絵で UIテストから要素が見えないため、`-uitest-reset` 起動時のみ
  ノード座標マーカー(`node-<タイトル>`)とリンク本数(`link-count`)を不可視のアクセシビリティ要素で公開している
- **UIテストが依存している識別子・文言(変更時はテストも直すこと)**:
  - accessibilityIdentifier: `add-button` `search-button` `fit-button` `settings-button` `list-button` `link-count` `node-*`
  - ボタン文言: 「開く」「子フォルダを追加」「完了」「キャンセル」、TextField「フォルダを検索」
  - シードデータのノード名とリンク数(7本)
- 教訓: 「テストが通る」ことと「機能が動く」ことは別(TEST_ITEMS.txt §7 参照)。
  機能を触ったら対応するテストを必ず実行し、件数が変わったら TEST_ITEMS.txt を更新する

## 11. コーディング規約(このリポジトリの流儀)

- コメント・UI文言は日本語。「なぜそうするか」を書く(何をするかの逐語コメントは書かない)
- GraphCanvasView は3ファイル(本体/Gestures/Drawing)の extension 構成。ファイルをまたいで参照する
  メンバーは private にできない(internal のまま)。新メンバーを足すときは置き場所と可視性に注意
- 外部ライブラリを追加しない(依存ゼロ方針)
- フォントは `.system(..., design: .rounded)` で統一
- UI背景の薄い塗り/枠線は `Color.primary.opacity(...)` を使う(ライトモード対応のため。`.white.opacity` は不可)
- シートは presentationDetents([.medium, .large]) + ultraThinMaterial + preferredColorScheme(settings.colorScheme) を呈示側で付与
- 破壊的操作には必ず取り消し手段(Undoトースト)か確認ダイアログを付ける
- `UIScreen.main` は使わない(GeometryReader のサイズを渡す)
- iOS 17 スタイルの `onChange(of:)`(クロージャ引数なし/2引数)を使う

## 12. よくある落とし穴

| 症状 | 原因と対処 |
|---|---|
| 新規ファイルがビルドされない | `xcodegen generate` を忘れている |
| シートのTextFieldにフォーカスが当たらない | シート表示アニメーション完了前に focused を立てている → 0.5秒程度遅らせる(NodeDetailSheet 参照) |
| 描画が更新されない | Canvas は tick を body が読むことで再評価される。状態を変えたら `tick &+= 1` するか @Published を経由する |
| 静止中もCPUを食う | animPhase の更新条件(選択中/リンクモード中のみ)を壊していないか確認 |
| UIテストが不安定 | レイアウト静止待ちの sleep が足りない/識別子を変えた(§10の一覧を確認) |
| ライトモードで要素が見えない | 白固定色を使っている → ink(Canvas内) / Color.primary(SwiftUI) に置き換える |

## 13. 機能追加のガイド

- **ノードの見た目を増やす**: AppSettings.NodeShape に case 追加 → nodePath / labelOffset / hitTest の shapeFactor / SettingsSheet の選択UIを対応
- **設定項目を増やす**: AppSettings に @Published + didSet 永続化 + Keys 追加 → SettingsSheet にUI追加 → 使用側は settings を参照(GraphCanvasView には既に @ObservedObject で渡っている)
- **Storeに操作を増やす**: 変更APIは scheduleSave() を呼ぶ。破壊的なら pendingUndo を設定。ユニットテストを同時に書く
- **演出を増やす**: draw() 内に追加し、時間経過するものは advanceSimulation() でライフサイクル管理(sliceTrail / cutSparks が手本)
