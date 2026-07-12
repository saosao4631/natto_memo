# SwiftData 移行ノート — なぜ JSON から乗り換えたか

対象読者: 新卒〜若手のITエンジニア(TECH_SUMMARY.md と同じトーン)。
natto_memo の保存層を「JSONファイル1枚」から SwiftData へ移行した(2026-07-13)。
その背景、両者の利点欠点、SwiftData 自体の解説をまとめる。

---

## 1. SwiftData とは何か

Apple 純正の**データ永続化フレームワーク**(WWDC 2023 発表、iOS 17+ / macOS 14+)。
長年使われてきた Core Data の後継的な位置づけで、内部では Core Data と同じ
**SQLite** をストレージとして使いつつ、API を Swift らしく全面的に作り直したもの。

### 中核となる部品

| 部品 | 役割 |
|---|---|
| `@Model` | クラスに付けるマクロ。これだけで保存可能なエンティティになる |
| `ModelContainer` | データベース本体。保存先や設定(インメモリ、CloudKit等)を管理 |
| `ModelContext` | 読み書きの作業場。insert / delete / fetch / save はここに対して行う |
| `FetchDescriptor` | 取得条件(述語 `#Predicate`・ソート)を表す |
| `@Query` | SwiftUI ビューにクエリ結果を直接バインドするプロパティラッパー |

### 最小の使用例

```swift
@Model
final class Memo {
    var title: String
    var createdAt: Date
    init(title: String) { self.title = title; createdAt = .now }
}

// アプリ起動時
let container = try ModelContainer(for: Memo.self)
let context = ModelContext(container)

// 書き込み
context.insert(Memo(title: "買い物"))
try context.save()

// 読み出し(タイトルで絞り込み+新しい順)
var descriptor = FetchDescriptor<Memo>(
    predicate: #Predicate { $0.title.contains("買") },
    sortBy: [SortDescriptor(\.createdAt, order: .reverse)]
)
let memos = try context.fetch(descriptor)
```

SwiftUI と密結合させる書き方もできる(こちらが Apple の推す標準形):

```swift
struct MemoList: View {
    @Query(sort: \Memo.createdAt, order: .reverse) private var memos: [Memo]
    var body: some View { List(memos) { Text($0.title) } }
}
```

### どんな役割を担えるか

- 単純なローカル保存(本アプリはこれ)
- 条件付きの部分取得(数万件から今日の分だけ、など)
- エンティティ間のリレーション(`@Relationship`)と削除の連鎖
- スキーマの版管理と移行(`VersionedSchema` / `SchemaMigrationPlan`)
- CloudKit を有効にすれば **iCloud 同期**(オプトイン。設定しなければ完全ローカル)

---

## 2. なぜ移行したか(このプロジェクトの経緯)

初期実装は「Codable + JSONファイル1枚」だった。理由は TECH_SUMMARY.md §4 の通り:
**全ノードを起動時に読み、全体を常に描画するアプリに、部分クエリが強みのDBは不要**だから。
この判断は今でも技術的には妥当で、実際 JSON でも問題は起きていなかった。

移行の直接のきっかけはオーナーの要望だが、将来を見た利点も実在する:

1. **スキーマ移行の正規ルート**が手に入る。JSON では項目追加のたびに
   `decodeIfPresent` などの手書き互換コードが増えていく
2. **iCloud 同期への道**。CloudKit はあえて未設定(=完全ローカル)だが、
   要望が出たときに保存層の再設計なしで足せる
3. OS標準の保存基盤(SQLite + WAL ジャーナル)としての堅牢性・実績

移行しても**設計の芯は変えていない**(§4参照)。だからこそ移行コストが小さく済んだ。

---

## 3. JSON と SwiftData の利点・欠点

### JSONファイル保存(Codable)

| | 内容 |
|---|---|
| 利点 | 実装が最小(structに`Codable`を付けるだけ)。保存内容がただのテキストで**目視デバッグできる**。依存ゼロ。`.atomic`書き込みで途中クラッシュに強い。「全部読んで全部表示する」アプリには必要十分 |
| 欠点 | 保存は毎回**全量書き出し**(データが増えるほど保存コスト増)。部分取得・条件検索ができない(常に全読み)。スキーマ変更の互換処理が手書き。リレーションや一意制約などの概念がない。同期機構がない |

### SwiftData

| | 内容 |
|---|---|
| 利点 | **差分だけ保存**できる。述語による部分取得・ソート。`VersionedSchema`による段階的マイグレーション。`@Attribute(.unique)`などの制約。リレーションと削除連鎖。`@Query`でSwiftUIに直結。CloudKit同期がオプションで足せる。SQLite(WAL)の堅牢性 |
| 欠点 | **iOS 17+ 限定**。学習コスト(コンテキストの扱い、スレッド規則)。`@Model`は**参照型(class)**で、SwiftUIの値型中心の設計と摩擦が起きやすい。保存内容の目視確認にはSQLiteを覗く必要がある。Core Data由来の「ブラックボックスな癖」が残る(エラーの分かりにくさ等)。テストにはインメモリ設定の知識が要る。CloudKitを有効にする場合は追加制約(全プロパティにデフォルト値、uniqueが使えない等) |

### 選び方の指針

- **数百件・全読み全表示・端末内だけ** → JSON で十分。むしろシンプルさが勝つ
- **件数が伸びる / 部分取得したい / 同期の可能性 / スキーマが育つ** → SwiftData
- 本アプリは前者の規模だが、後者の「将来の選択肢」を買って移行した。
  どちらも正解になり得る規模だからこそ、**移行コストを小さく保つ設計**(次章)が本体

---

## 4. 本プロジェクトでの使い方(設計上の工夫)

教科書通りの「View に `@Query`」は**採用していない**。理由は、`@Model` が参照型で
あることと、View・物理エンジン・Undo が値型の `FolderNode` / `FolderLink`(struct)を
前提に組まれているため。SwiftData はあくまで**保存層**に閉じ込めた。

```
View / Engine / Undo / 検索 / エクスポート
        │  値型 struct (FolderNode / FolderLink) ← アプリ内の「真実」
        ▼
GraphStore ── saveNow()/load() でのみ相互変換 ──▶ @Model レコード(PersistentModels.swift)
        ▼
SwiftData (ModelContainer / ModelContext) → 端末内 SQLite
```

- **差分同期**: `saveNow()` が既存レコードの更新・新規挿入・消えた分の削除をまとめて行い
  `context.save()`。0.8秒デバウンス+バックグラウンド移行時の即時保存は JSON 時代のまま
- **完全ローカル**: `ModelConfiguration` に CloudKit を設定していないので、
  データが端末外へ出ることは一切ない(プライバシー説明にもそのまま使える)
- **旧データの自動移行**: 初回起動時に旧 `natto_graph_v2.json` があれば取り込み、
  `.imported` へリネームして二重取り込みを防ぐ。壊れたJSONは無視して空で起動
- **テスト容易性**: `ModelContainer` をコンストラクタ注入し、テストは
  `isStoredInMemoryOnly: true` で高速に回す。`legacyFileURL` も注入可能
  (デフォルトのままだとテストホストの実データを移行として食ってしまうため)
- **フォールバック**: コンテナ生成に失敗したらインメモリで起動。
  クラッシュより「保存されない」を選ぶ

この構成の利点: SwiftData の癖(参照型・スレッド規則)がアプリ全体に漏れない。
仮に将来 GRDB や SQLite 直に替えたくなっても、書き換えるのは GraphStore の
永続化部分と PersistentModels.swift だけで済む。

---

## 5. 関連ドキュメント

- TECH_SUMMARY.md §4 — JSON を選んだ当初の判断(履歴として保存)
- DESIGN.md §9 — 永続化の設計詳細(差分同期・注入・移行)
- SPEC.md §9 — 永続化の仕様(ユーザー視点)
