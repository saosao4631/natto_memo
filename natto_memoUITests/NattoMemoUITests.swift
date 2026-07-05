import XCTest

/// グラフ操作のスモークテスト。
/// 初期データのハブノード「natto memo」は中心重力で画面中央付近に落ち着く前提。
final class NattoMemoUITests: XCTestCase {
    override func setUp() {
        super.setUp()
        continueAfterFailure = false
    }

    private func launch() -> XCUIApplication {
        let app = XCUIApplication()
        // 毎回シードデータから始める(前のテストの残骸を持ち越さない)
        app.launchArguments = ["-uitest-reset"]
        app.launch()
        // 力学レイアウトが落ち着くまで少し待つ
        sleep(2)
        return app
    }

    private func attachScreenshot(_ app: XCUIApplication, name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    func testTapCenterNodeShowsCardAndOpensDetail() {
        let app = launch()
        attachScreenshot(app, name: "01-initial-graph")

        // 画面中央のハブノードをタップ → 選択カードが出る
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        let openButton = app.buttons["開く"]
        XCTAssertTrue(openButton.waitForExistence(timeout: 5), "ノード選択で下部カードが表示される")
        attachScreenshot(app, name: "02-selection-card")

        // 「開く」で詳細シートが出る
        openButton.tap()
        XCTAssertTrue(app.buttons["子フォルダを追加"].waitForExistence(timeout: 5), "詳細シートが開く")
        attachScreenshot(app, name: "03-detail-sheet")

        app.buttons["完了"].tap()
        XCTAssertTrue(openButton.waitForExistence(timeout: 5), "シートを閉じても選択は残る")
    }

    func testPlusButtonCreatesFolderAndOpensDetail() {
        let app = launch()

        app.buttons["add-button"].tap()
        let addChildButton = app.buttons["子フォルダを追加"]
        XCTAssertTrue(addChildButton.waitForExistence(timeout: 5), "+ ボタンで新規フォルダの詳細が開く")

        app.buttons["完了"].tap()
        XCTAssertTrue(app.buttons["開く"].waitForExistence(timeout: 5), "作成したフォルダが選択状態になっている")
    }

    /// アプリ内座標系の点を画面全体の XCUICoordinate に変換する
    private func coordinate(in app: XCUIApplication, at point: CGPoint) -> XCUICoordinate {
        let frame = app.frame
        return app.coordinate(withNormalizedOffset: CGVector(
            dx: point.x / frame.width,
            dy: point.y / frame.height
        ))
    }

    func testSliceGestureCutsEdge() {
        let app = launch()
        // レイアウトが完全に落ち着くまで追加で待つ
        sleep(3)

        let linkCount = app.staticTexts["link-count"]
        XCTAssertEqual(linkCount.label, "7", "シード直後のリンクは7本")

        // ノードマーカーから実座標を取得し、ハブ-趣味の線の中点から垂直方向へスワイプ
        let hub = app.otherElements["node-natto memo"]
        let hobby = app.otherElements["node-趣味"]
        XCTAssertTrue(hub.waitForExistence(timeout: 5), "ハブのマーカーが見つかる")
        XCTAssertTrue(hobby.waitForExistence(timeout: 5), "趣味のマーカーが見つかる")

        let h = CGPoint(x: hub.frame.midX, y: hub.frame.midY)
        let b = CGPoint(x: hobby.frame.midX, y: hobby.frame.midY)
        let mid = CGPoint(x: (h.x + b.x) / 2, y: (h.y + b.y) / 2)
        let length = max(hypot(b.x - h.x, b.y - h.y), 1)
        let perpendicular = CGVector(dx: -(b.y - h.y) / length, dy: (b.x - h.x) / length)
        let end = CGPoint(x: mid.x + perpendicular.dx * 120, y: mid.y + perpendicular.dy * 120)

        coordinate(in: app, at: mid).press(
            forDuration: 0.1,
            thenDragTo: coordinate(in: app, at: end),
            withVelocity: .slow,
            thenHoldForDuration: 0.1
        )

        // 切断後のレイアウト変化を待って記録
        sleep(3)
        attachScreenshot(app, name: "05-after-slice")

        XCTAssertEqual(linkCount.label, "6", "スワイプでリンクが1本切断される")
    }

    func testDragNodeOntoAnotherCreatesLink() {
        let app = launch()
        sleep(3)

        let linkCount = app.staticTexts["link-count"]
        XCTAssertEqual(linkCount.label, "7", "シード直後のリンクは7本")

        // 「音楽」を「読みたい本」まで引きずって重ねて離す → リンクが張られる
        let source = app.otherElements["node-音楽"]
        let target = app.otherElements["node-読みたい本"]
        XCTAssertTrue(source.waitForExistence(timeout: 5))
        XCTAssertTrue(target.waitForExistence(timeout: 5))

        source.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).press(
            forDuration: 0.2,
            thenDragTo: target.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)),
            withVelocity: .slow,
            thenHoldForDuration: 0.4
        )

        sleep(3)
        attachScreenshot(app, name: "07-after-drag-link")

        XCTAssertEqual(linkCount.label, "8", "重ねて離すとリンクが1本増える")
    }

    func testSearchFieldAppears() {
        let app = launch()

        app.buttons["search-button"].tap()
        let field = app.textFields["フォルダを検索"]
        XCTAssertTrue(field.waitForExistence(timeout: 5), "検索フィールドが表示される")

        field.typeText("natto")
        attachScreenshot(app, name: "04-search")

        app.buttons["キャンセル"].tap()
        XCTAssertTrue(app.buttons["search-button"].waitForExistence(timeout: 5), "キャンセルで通常表示に戻る")
    }
}
