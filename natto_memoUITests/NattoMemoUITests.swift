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
