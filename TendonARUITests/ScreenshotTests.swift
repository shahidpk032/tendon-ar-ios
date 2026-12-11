import XCTest

final class ScreenshotTests: XCTestCase {
    func testCaptureScreens() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-ta-screenshots"]
        app.launch()
        sleep(3)
        shot("01_drawings")

        app.buttons["Plan overlay"].firstMatch.tap()
        sleep(2)
        shot("02_plan_overlay")

        app.buttons["Layers"].firstMatch.tap()
        sleep(1)
        let pick = app.buttons["X : Sample_X_tendons.dxf"].firstMatch
        if pick.waitForExistence(timeout: 5) { pick.tap() }
        sleep(2)
        shot("03_layers_sheet")
    }

    private func shot(_ name: String) {
        let s = XCUIScreen.main.screenshot()
        let a = XCTAttachment(screenshot: s)
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }
}
