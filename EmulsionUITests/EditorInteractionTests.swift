import XCTest

final class EditorInteractionTests: XCTestCase {
    #if CI_PHOTOS
    // Only on the fresh hosted iPad. A normal launch must not create any
    // projects, even after the synthetic suite used its own temporary store.
    @MainActor func testEmptyFirstLaunch() {
        let app = XCUIApplication()
        app.launch()
        defer { app.terminate() }
        XCTAssertTrue(app.buttons["projects.files"].waitForExistence(timeout: 15))
        XCTAssertTrue(app.buttons["projects.photos"].exists)
        XCTAssertFalse(app.buttons["project.open"].exists)
        XCTAssertFalse(app.buttons["editor.back"].exists)
        let capture = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        capture.name = "normal-launch"
        capture.lifetime = .keepAlways
        add(capture)
    }
    #endif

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
        func shot(_ name: String, of element: XCUIElement? = nil) {
            let capture = XCTAttachment(screenshot: element?.screenshot() ?? XCUIScreen.main.screenshot())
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
        func checkPrivacy(_ prefix: String, _ name: String) {
            tap("settings.privacy")
            let disclosure = control("privacy.summary")
            XCTAssertTrue(disclosure.waitForExistence(timeout: 8))
            XCTAssertTrue(disclosure.label.hasPrefix(prefix), disclosure.label)
            shot(name)
            tap("privacy.back")
            XCTAssertTrue(app.buttons["English"].waitForExistence(timeout: 6))
        }
        let en = app.buttons["English"]
        XCTAssertTrue(en.waitForExistence(timeout: 6))
        en.tap()
        XCTAssertTrue(app.buttons["Done"].waitForExistence(timeout: 6))
        checkPrivacy("Emulsion processes photos", "privacy-en")
        app.buttons["简体中文"].tap()
        XCTAssertTrue(app.buttons["完成"].waitForExistence(timeout: 6))
        checkPrivacy("Emulsion 在这台", "privacy-zh")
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
        func waitEnabled(_ id: String) {
            let element = control(id)
            XCTAssertTrue(element.waitForExistence(timeout: 12), "Missing \(id)")
            let condition = XCTNSPredicateExpectation(predicate: NSPredicate(format: "enabled == true"), object: element)
            XCTAssertEqual(XCTWaiter.wait(for: [condition], timeout: 15), .completed, id)
        }
        if part == "framing" {
            tap("editor.grid")
            waitEnabled("compare.kodak_gold_200")
            shot("gold-comparison")
            tap("compare.kodak_gold_200")
            XCTAssertTrue(control("stock.kodak_gold_200").waitForExistence(timeout: 8))
            XCTAssertTrue(control("stock.kodak_gold_200").isSelected)
            tap("editor.crop")
            tap("crop.cw")
            XCTAssertEqual(control("crop.size").label, "432 × 768")
            tap("crop.ccw")
            waitEnabled("crop.done")
            XCTAssertEqual(control("crop.size").label, "768 × 432")
            let box = control("crop.guides")
            XCTAssertTrue(box.waitForExistence(timeout: 8))
            let full = box.value as? String
            let corner = box.coordinate(withNormalizedOffset: CGVector(dx: 0.02, dy: 0.03))
            corner.press(forDuration: 0.1, thenDragTo: corner.withOffset(CGVector(dx: 92, dy: 58)))
            XCTAssertNotEqual(box.value as? String, full)
            XCTAssertNotEqual(control("crop.size").label, "768 × 432")
            tap("crop.full")
            XCTAssertEqual(box.value as? String, full)
            tap("crop.ratio.32")
            XCTAssertEqual(control("crop.size").label, "648 × 432")
            tap("crop.cw")
            XCTAssertEqual(control("crop.size").label, "432 × 648")
            tap("crop.ccw")
            XCTAssertEqual(control("crop.size").label, "648 × 432")
            let level = app.sliders["crop.angle"]
            XCTAssertTrue(level.waitForExistence(timeout: 6))
            let zero = level.value as? String
            level.adjust(toNormalizedSliderPosition: 0.57)
            waitEnabled("crop.done")
            XCTAssertNotEqual(zero, level.value as? String)
            shot("straighten")
            tap("crop.angle.reset")
            XCTAssertEqual(level.value as? String, zero)
            tap("crop.cancel")
            XCTAssertTrue(control("editor.crop").waitForExistence(timeout: 6))
            XCTAssertEqual(control("editor.crop").value as? String, "0")
            waitEnabled("editor.export")
            shot("gold-editor")
            tap("editor.crop")
            tap("crop.ratio.square")
            waitEnabled("crop.done")
            XCTAssertEqual(control("crop.size").label, "432 × 432")
            let guides = control("crop.guides")
            XCTAssertTrue(guides.waitForExistence(timeout: 8))
            let prior = guides.value as? String
            let centre = guides.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            centre.press(forDuration: 0.08, thenDragTo: centre.withOffset(CGVector(dx: 46, dy: 0)))
            XCTAssertNotEqual(guides.value as? String, prior)
            let moved = guides.value as? String
            shot("square-crop")
            XCUIDevice.shared.orientation = .landscapeLeft
            waitEnabled("crop.done")
            tap("crop.done")
            waitEnabled("editor.export")
            XCTAssertEqual(control("editor.crop").value as? String, "1")
            tap("editor.undo")
            waitEnabled("editor.export")
            XCTAssertEqual(control("editor.crop").value as? String, "0")
            XCTAssertTrue(control("stock.kodak_gold_200").isSelected)
            tap("editor.redo")
            waitEnabled("editor.export")
            tap("editor.lens")
            XCTAssertFalse(control("crop.done").exists)
            XCTAssertTrue(control("lens.grid").waitForExistence(timeout: 6))
            let lens = app.sliders["lens.distortion"]
            XCTAssertTrue(lens.waitForExistence(timeout: 6))
            let base = lens.value as? String
            lens.adjust(toNormalizedSliderPosition: 0.72)
            XCTAssertNotEqual(base, lens.value as? String)
            let chosen = lens.value as? String
            app.sliders["lens.falloff"].adjust(toNormalizedSliderPosition: 0.64)
            let lifted = app.sliders["lens.falloff"].value as? String
            waitEnabled("editor.export")
            shot("lens-and-grid")
            tap("lens.before")
            XCTAssertFalse(control("editor.export").isEnabled)
            XCTAssertFalse(lens.isEnabled)
            tap("lens.before")
            waitEnabled("editor.export")
            tap("lens.distortion.reset")
            XCTAssertEqual(lens.value as? String, base)
            XCTAssertEqual(app.sliders["lens.falloff"].value as? String, lifted)
            tap("editor.undo")
            waitEnabled("editor.export")
            XCTAssertEqual(lens.value as? String, chosen)
            tap("editor.tone")
            tap("editor.split")
            XCTAssertTrue(control("photo.divider").waitForExistence(timeout: 8))
            shot("cropped-gold")
            tap("editor.back")
            tap("project.open")
            waitEnabled("editor.export")
            tap("editor.crop")
            waitEnabled("crop.done")
            XCTAssertEqual(control("crop.size").label, "432 × 432")
            XCTAssertEqual(control("crop.guides").value as? String, moved)
            tap("crop.cancel")
            tap("editor.lens")
            XCTAssertTrue(lens.waitForExistence(timeout: 8))
            XCTAssertEqual(lens.value as? String, chosen)
            XCTAssertEqual(app.sliders["lens.falloff"].value as? String, lifted)
            tap("lens.reset")
            waitEnabled("editor.export")
            XCTAssertEqual(lens.value as? String, base)
            XCTAssertEqual(control("editor.crop").value as? String, "1")
            tap("editor.crop")
            waitEnabled("crop.done")
            XCTAssertEqual(control("crop.size").label, "432 × 432")
            XCTAssertEqual(control("crop.guides").value as? String, moved)
            tap("crop.cancel")
            return
        }
        if part == "balance" {
            let temperature = app.sliders["editor.temperature"]
            let tint = app.sliders["editor.tint"]
            XCUIDevice.shared.orientation = .portrait
            waitEnabled("editor.export")
            XCTAssertTrue(tint.waitForExistence(timeout: 8))
            let viewport = app.scrollViews.containing(.slider, identifier: "editor.temperature").firstMatch
            XCTAssertTrue(viewport.waitForExistence(timeout: 8))
            if app.frame.width > 570 && app.frame.height >= 1050 {
                XCTAssertLessThanOrEqual(tint.frame.maxY, viewport.frame.maxY + 1)
                XCTAssertEqual(temperature.frame.midY, app.sliders["editor.exposure"].frame.midY, accuracy: 2)
                XCTAssertEqual(tint.frame.midY, app.sliders["editor.contrast"].frame.midY, accuracy: 2)
            }
            shot("balance-portrait")
            XCUIDevice.shared.orientation = .landscapeLeft
            waitEnabled("editor.export")
            XCTAssertTrue(temperature.waitForExistence(timeout: 12))
            XCTAssertTrue(tint.waitForExistence(timeout: 8))
            let balance = control("editor.whiteBalance")
            XCTAssertTrue(balance.waitForExistence(timeout: 8))
            XCTAssertGreaterThanOrEqual(temperature.frame.height, 44)
            XCTAssertGreaterThanOrEqual(tint.frame.height, 44)
            XCTAssertEqual(temperature.frame.width, tint.frame.width, accuracy: 1)
            shot("balance-neutral", of: balance)
            let original = temperature.value as? String
            let startTint = tint.value as? String
            let before = control("photo.viewport").screenshot().pngRepresentation
            temperature.adjust(toNormalizedSliderPosition: 0.71)
            let warm = temperature.value as? String
            XCTAssertNotEqual(original, warm)
            tint.adjust(toNormalizedSliderPosition: 0.36)
            let green = tint.value as? String
            XCTAssertNotEqual(green, startTint)
            waitEnabled("editor.export")
            XCTAssertNotEqual(control("photo.viewport").screenshot().pngRepresentation, before)
            shot("white-balance")
            shot("balance-tracks", of: balance)
            // A continuous drag is one history entry, regardless of the number of preview frames.
            tap("editor.undo")
            XCTAssertEqual(tint.value as? String, startTint)
            XCTAssertEqual(temperature.value as? String, warm)
            tap("editor.redo")
            XCTAssertEqual(tint.value as? String, green)
            tap("editor.temperature.reset")
            XCTAssertEqual(temperature.value as? String, original)
            XCTAssertEqual(tint.value as? String, green)
            tap("editor.undo")
            XCTAssertEqual(temperature.value as? String, warm)
            tap("editor.redo")
            tap("editor.tint.reset")
            waitEnabled("editor.export")
            XCTAssertEqual(tint.value as? String, startTint)
            tap("editor.undo")
            tap("editor.undo")
            XCTAssertEqual(temperature.value as? String, warm)
            XCTAssertEqual(tint.value as? String, green)
            tap("editor.back")
            tap("project.open")
            XCTAssertTrue(temperature.waitForExistence(timeout: 12))
            XCTAssertEqual(temperature.value as? String, warm)
            XCTAssertEqual(tint.value as? String, green)
            #if CI_PHOTOS
            // Save in the isolated hosted simulator. Never touch a local user's preferences.
            XCTAssertTrue(viewport.waitForExistence(timeout: 8))
            viewport.swipeUp()
            tap("recipe.save")
            waitEnabled("recipe.apply")
            shot("recipe-saved")
            tap("editor.lens")
            app.sliders["lens.distortion"].adjust(toNormalizedSliderPosition: 0.65)
            let correction = app.sliders["lens.distortion"].value as? String
            waitEnabled("editor.export")
            tap("editor.tone")
            tap("editor.temperature.reset")
            viewport.swipeUp()
            tap("recipe.save")
            let cancel = app.alerts.buttons["取消"]
            XCTAssertTrue(cancel.waitForExistence(timeout: 6))
            cancel.tap()
            tap("recipe.apply")
            waitEnabled("editor.export")
            tap("editor.lens")
            XCTAssertEqual(app.sliders["lens.distortion"].value as? String, correction)
            tap("editor.tone")
            XCTAssertEqual(temperature.value as? String, warm)
            #endif
            return
        }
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
        let beforePan = view.screenshot().pngRepresentation
        let pan = view.coordinate(withNormalizedOffset: CGVector(dx: 0.65, dy: 0.5))
        pan.press(forDuration: 0.03, thenDragTo: pan.withOffset(CGVector(dx: -90, dy: 0)))
        XCTAssertTrue(beforePan != view.screenshot().pngRepresentation, "Pan must move the visible image")
        tap("editor.split")
        XCTAssertTrue(divider.waitForExistence(timeout: 5))
        XCTAssertEqual(divider.frame.midX, view.frame.midX, accuracy: 3)
        shot("zoom")
        // Both layers must still zoom and pan while the separator is visible.
        view.pinch(withScale: 1.5, velocity: 2.0)
        let afterPinch = (view.value as? String) ?? ""
        XCTAssertGreaterThan(Int(afterPinch.dropLast()) ?? 0, Int(zoom.dropLast()) ?? 0)
        XCTAssertEqual(divider.frame.midX, view.frame.midX, accuracy: 3)
        touch.doubleTap()
        XCTAssertEqual(view.value as? String, "100%")
        XCTAssertTrue(divider.exists)
        tap("editor.split")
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
        tap("editor.exposure.reset")
        XCTAssertEqual(slider.value as? String, original)
        tap("editor.undo")
        XCTAssertEqual(slider.value as? String, edited)
        tap("editor.split")
        XCTAssertGreaterThan(app.frame.width, app.frame.height)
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

    @MainActor func testWhiteBalanceAndRecipe() throws { try exercise("balance") }
    @MainActor func testGoldFramingAndLens() throws { try exercise("framing") }
    @MainActor func testLanguageAndImport() throws { try exercise("library") }
    @MainActor func testSplitAndZoom() throws { try exercise("canvas") }
    @MainActor func testSliderAndRelaunch() throws { try exercise("edit") }
}
