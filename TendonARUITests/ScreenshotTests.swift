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

        app.buttons["Info"].firstMatch.tap()
        sleep(1)
        shot("03_info")
        let ok = app.alerts.buttons.firstMatch
        if ok.exists { ok.tap() }
        sleep(1)

        app.buttons["Layers"].firstMatch.tap()
        sleep(1)
        shot("04_layers_picker")
    }

    private func shot(_ name: String) {
        let s = XCUIScreen.main.screenshot()
        let a = XCTAttachment(screenshot: s)
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }
}
