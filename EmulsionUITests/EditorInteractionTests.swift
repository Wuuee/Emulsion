import XCTest

final class EditorInteractionTests: XCTestCase {
    @MainActor
    private func exercise(_ part: String) throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        let flags = ["--smoke-test", "--interaction-test"]
        defer { app.terminate(); XCUIDevice.shared.orientation = .portrait }
        func control(_ id: String) -> XCUIElement {
            app.descendants(matching: .any).matching(identifier: id).firstMatch
        }
        func tap(_ id: String) {
            let element = control(id)
            XCTAssertTrue(element.waitForExistence(timeout: 12), "Missing \(id)")
            element.tap()
        }
        func shot(_ name: String) {
            let capture = XCTAttachment(screenshot: app.screenshot())
            capture.name = name
            capture.lifetime = .keepAlways
            add(capture)
        }

        if part == "library" {
        app.launchArguments = flags + ["--empty-test"]
        app.launch()
        XCTAssertTrue(control("projects.photos").waitForExistence(timeout: 15))
        XCTAssertFalse(control("project.open").exists)
        tap("projects.settings")
        let en = app.buttons["English"]
        XCTAssertTrue(en.waitForExistence(timeout: 6))
        en.tap()
        XCTAssertTrue(app.buttons["Done"].waitForExistence(timeout: 6))
        app.buttons["简体中文"].tap()
        XCTAssertTrue(app.buttons["完成"].waitForExistence(timeout: 6))
        tap("settings.done")
        XCTAssertTrue(app.staticTexts["项目"].waitForExistence(timeout: 6))
        tap("projects.photos")
        XCTAssertTrue(control("photos.cancel").waitForExistence(timeout: 8))
        #if CI_PHOTOS
        XCTAssertTrue(app.images.matching(identifier: "PXGGridLayout-Info").firstMatch.waitForExistence(timeout: 12))
        #endif
        shot("import")
        tap("photos.cancel")
        XCTAssertTrue(control("projects.photos").waitForExistence(timeout: 6))
        #if CI_PHOTOS
        // Only the isolated GitHub-hosted simulator may choose a system asset.
        tap("projects.photos")
        let photo = app.images.matching(identifier: "PXGGridLayout-Info").firstMatch
        XCTAssertTrue(photo.waitForExistence(timeout: 12))
        photo.tap()
        XCTAssertTrue(control("editor.back").waitForExistence(timeout: 30))
        tap("editor.back")
        XCTAssertTrue(control("project.open").waitForExistence(timeout: 10))
        #endif
        return
        }

        app.launchArguments = flags + ["-preferences.interfaceLanguage", "simplified"]
        app.launch()
        XCTAssertTrue(app.staticTexts["项目"].waitForExistence(timeout: 10))
        tap("project.open")
        if part == "canvas" {
        tap("editor.split")
        let divider = control("photo.divider")
        XCTAssertTrue(divider.waitForExistence(timeout: 6))
        let first = divider.frame.midX
        let start = divider.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        start.press(forDuration: 0.1, thenDragTo: start.withOffset(CGVector(dx: 82, dy: 0)))
        XCTAssertGreaterThan(divider.frame.midX, first + 30)
        let moved = divider.frame.midX
        let view = control("photo.viewport")
        XCTAssertTrue(view.waitForExistence(timeout: 5))
        let touch = view.coordinate(withNormalizedOffset: CGVector(dx: 0.32, dy: 0.5))
        touch.press(forDuration: 0.55)
        XCTAssertTrue(divider.exists)
        XCTAssertEqual(divider.frame.midX, moved, accuracy: 3)
        tap("editor.split")
        XCTAssertFalse(divider.exists)
        view.pinch(withScale: 4.5, velocity: 3.4)
        let zoom = (view.value as? String) ?? "unknown"
        print("Pinch zoom: \(zoom)")
        XCTAssertNotEqual(zoom, "100%")
        XCTAssertNotEqual(zoom, "unknown")
        XCTAssertGreaterThan(Int(zoom.dropLast()) ?? 0, 110)
        let pan = view.coordinate(withNormalizedOffset: CGVector(dx: 0.65, dy: 0.5))
        pan.press(forDuration: 0.03, thenDragTo: pan.withOffset(CGVector(dx: -90, dy: 0)))
        tap("editor.split")
        XCTAssertTrue(divider.waitForExistence(timeout: 5))
        shot("zoom")
        tap("editor.split")
        view.doubleTap()
        XCTAssertEqual(view.value as? String, "100%")
        return
        }

        XCUIDevice.shared.orientation = .landscapeLeft
        let slider = app.sliders["editor.exposure"]
        XCTAssertTrue(slider.waitForExistence(timeout: 10))
        let original = slider.value as? String
        slider.adjust(toNormalizedSliderPosition: 0.72)
        let edited = slider.value as? String
        XCTAssertNotEqual(original, edited)
        tap("editor.undo")
        XCTAssertEqual(slider.value as? String, original)
        tap("editor.redo")
        XCTAssertEqual(slider.value as? String, edited)
        tap("editor.split")
        shot("landscape-split")
        tap("editor.back")
        tap("project.open")
        XCTAssertTrue(slider.waitForExistence(timeout: 7))
        XCTAssertEqual(slider.value as? String, edited)
        tap("editor.grid")
        XCTAssertTrue(app.buttons["取消"].waitForExistence(timeout: 8))
        app.buttons["取消"].tap()
        tap("editor.settings")
        tap("settings.done")
        tap("editor.back")
        app.terminate()
        app.launchArguments = flags + ["--reopen-test","-preferences.interfaceLanguage","simplified"]
        app.launch()
        tap("project.open")
        XCTAssertTrue(slider.waitForExistence(timeout: 8))
        XCTAssertEqual(slider.value as? String, edited)
    }

    @MainActor func testLanguageAndImport() throws { try exercise("library") }
    @MainActor func testSplitAndZoom() throws { try exercise("canvas") }
    @MainActor func testSliderAndRelaunch() throws { try exercise("edit") }
}
