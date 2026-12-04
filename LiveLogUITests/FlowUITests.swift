
import XCTest

final class FlowUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
        executionTimeAllowance = 900
    }

    func testSeedFlow() {
        let app = launch("en", extra: ["-fixture-pro", "-fixture-media"])
        tap(app, "home-recent")
        let count = app.staticTexts["detail-photo-count"].firstMatch
        XCTAssertTrue(count.waitForExistence(timeout: 5))
        let before = count.label
        tap(app, "detail-add-photo")
        let added = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label != %@", before), object: count)
        if XCTWaiter.wait(for: [added], timeout: 5) != .completed {
            print(app.debugDescription)
            XCTFail("Photo count did not change")
        }
        tap(app, "detail-pin")
        let map = app.descendants(matching: .any)["pin-map"].firstMatch
        wait(app, map, "pin-map")
        map.coordinate(withNormalizedOffset: CGVector(dx: 0.62, dy: 0.70)).tap()
        tap(app, "pin-save")
        tap(app, "tab-lottery")
        tap(app, "mark-paid")
        let paid = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "entry-paid-"))
        if XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in paid.count == 2 }, object: nil)],
                          timeout: 5) != .completed {
            print(app.debugDescription)
            XCTFail("Paid status did not update")
        }
        tap(app, "tab-recap")
        tap(app, "recap-share")
        let share = app.buttons["panel-close"].firstMatch
        wait(app, share, "panel-close")
        share.tap()
        tap(app, "tab-home")
        tap(app, "home-settings")
        tap(app, "settings-upgrade")
        wait(app, app.buttons["paywall-close"].firstMatch, "paywall-close")
    }

    func testFreePhotoLimitShowsPaywall() {
        let app = launch("en", extra: ["-fixture-media"])
        tap(app, "home-recent")
        tap(app, "detail-add-photo")
        wait(app, app.buttons["paywall-close"].firstMatch, "paywall-close")
    }

    func testStateScreens() {
        let empty = launch("ja", extra: ["-state", "empty"])
        wait(empty, empty.buttons["state-empty"].firstMatch, "state-empty")
        shot("paid-01-state-empty", empty)
        empty.terminate()

        let planned = launch("ja", extra: ["-state", "planned"])
        wait(planned, planned.buttons["state-planned"].firstMatch, "state-planned")
        shot("paid-02-state-planned", planned)
        planned.terminate()

        let normal = launch("ja", extra: ["-state", "normal"])
        wait(normal, normal.buttons["home-next"].firstMatch, "home-next")
        shot("paid-03-state-normal", normal)
        normal.terminate()

        let overdue = launch("ja", extra: ["-state", "overdue"])
        tap(overdue, "home-payment")
        let alert = overdue.descendants(matching: .any)["state-overdue"].firstMatch
        wait(overdue, alert, "state-overdue")
        shot("paid-04-state-overdue", overdue)
        overdue.terminate()

        let lost = launch("ja", extra: ["-state", "lost"])
        wait(lost, lost.buttons["state-lost"].firstMatch, "state-lost")
        shot("paid-05-state-lost", lost)
        lost.terminate()

        let denied = launch("ja", extra: ["-state", "denied"])
        reveal(denied, denied.buttons["state-denied"].firstMatch)
        shot("paid-06-state-denied", denied)
        denied.terminate()

        let year = launch("ja", extra: ["-state", "year"])
        wait(year, year.buttons["state-year"].firstMatch, "state-year")
        shot("paid-07-state-year", year)
        year.terminate()

        let noNext = launch("ja", extra: ["-state", "no-next"])
        wait(noNext, noNext.buttons["state-no-next"].firstMatch, "state-no-next")
        shot("paid-08-state-no-next", noNext)
        noNext.terminate()

        let unknown = launch("ja", extra: ["-state", "unknown"])
        reveal(unknown, unknown.buttons["state-unknown"].firstMatch)
        shot("paid-09-state-unknown", unknown)
        unknown.terminate()
    }

    func testStoreScreenshots() {
        for language in ["ja", "en", "zh-Hans", "zh-Hant"] {
            let evidence = launch(language, extra: ["-state", "store-evidence"])
            showTripTotals(evidence)
            shot("store-\(language)-01-trip", evidence)
            tap(evidence, "tab-record")
            let records = evidence.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "record-result-"))
            let matinee = records.element(boundBy: 1)
            reveal(evidence, matinee)
            XCTAssertEqual(records.count, 2)
            matinee.tap()
            wait(evidence, tripCost(in: evidence), "matinee trip cost")
            tap(evidence, "tab-home")
            tap(evidence, "home-recent")
            wait(evidence, tripCost(in: evidence), "evening show trip cost")
            pinSeat(evidence, diagram: venueName(language) + " · A/B/C")
            shot("store-\(language)-02-seat-pin", evidence)
            tap(evidence, "panel-close")
            previewFriendCode(evidence)
            shot("store-\(language)-03-import", evidence)
            mergeFriendCode(evidence, language: language)
            evidence.terminate()

            let app = launch(language)
            wait(app, app.buttons["home-recent"].firstMatch, "home-recent")
            shot("store-\(language)-04-home", app)
            tap(app, "tab-recap")
            wait(app, app.buttons["recap-fields"].firstMatch, "recap-fields")
            shot("store-\(language)-05-recap", app)
            app.terminate()
        }
        let paid = launch("en", extra: ["-paywall"])
        wait(paid, paid.buttons["paywall-close"].firstMatch, "paywall-close")
        shot("paid-10-paywall", paid)
        paid.terminate()
    }

    func testReviewDemo() {
        let app = launch("en", extra: ["-state", "review-demo"])
        wait(app, app.buttons["home-recent"].firstMatch, "home-recent")
        Thread.sleep(forTimeInterval: 2)

        tap(app, "home-add")
        let title = "Night of Waves - Second Show"
        let field = app.textFields["field-title"].firstMatch
        reveal(app, field)
        field.tap()
        field.typeText(title + "\n")
        let venue = app.textFields["field-venue"].firstMatch
        reveal(app, venue)
        venue.tap()
        venue.typeText(venueName("en") + "\n")
        tap(app, "show-save")
        wait(app, app.staticTexts[title].firstMatch, title)
        Thread.sleep(forTimeInterval: 2)

        tap(app, "detail-edit")
        choose(app, picker: "show-trip", option: "Tokyo ↔ Osaka")
        tap(app, "show-save")
        wait(app, tripCost(in: app), "linked trip cost")
        Thread.sleep(forTimeInterval: 2)

        pinSeat(app, diagram: venueName("en") + " · A/B/C")
        Thread.sleep(forTimeInterval: 2)
        tap(app, "panel-close")

        previewFriendCode(app)
        Thread.sleep(forTimeInterval: 2)
        mergeFriendCode(app, language: "en")
        Thread.sleep(forTimeInterval: 2)

        showTripTotals(app)
        Thread.sleep(forTimeInterval: 2)
    }

    private func showTripTotals(_ app: XCUIApplication) {
        tap(app, "tab-recap")
        tap(app, "recap-fields")
        let fees = app.switches["share-fees"].firstMatch
        reveal(app, fees)
        fees.tap()
        tap(app, "panel-close")
        let count = app.staticTexts["2"].firstMatch
        let distance = app.staticTexts["1,104 km"].firstMatch
        for element in [count, distance, tripCost(in: app)] {
            wait(app, element, "recap total")
            XCTAssertTrue(app.frame.contains(element.frame), "Recap total is outside the screen: \(element.label)")
        }
    }

    private func tripCost(in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@", "38,240", "JPY")).firstMatch
    }

    private func pinSeat(_ app: XCUIApplication, diagram: String) {
        tap(app, "detail-pin")
        choose(app, picker: "pin-diagram", option: diagram)
        let map = largest(app.descendants(matching: .any).matching(identifier: "pin-map"))
        reveal(app, map)
        map.coordinate(withNormalizedOffset: CGVector(dx: 0.53, dy: 0.73)).tap()
        wait(app, app.sliders["pin-horizontal"].firstMatch, "seat position")
        tap(app, "pin-save")
        tap(app, "detail-pin")
        wait(app, app.sliders["pin-horizontal"].firstMatch, "saved seat position")
        XCTAssertTrue(app.frame.contains(map.frame), "Seat diagram is outside the screen")
    }

    private func largest(_ query: XCUIElementQuery) -> XCUIElement {
        let all = query.allElementsBoundByIndex
        return all.max { $0.frame.width * $0.frame.height < $1.frame.width * $1.frame.height } ?? query.firstMatch
    }

    private func choose(_ app: XCUIApplication, picker id: String, option: String) {
        let picker = app.buttons[id].firstMatch
        reveal(app, picker)
        picker.tap()
        let item = app.buttons[option].firstMatch
        wait(app, item, option)
        item.tap()
    }

    private func previewFriendCode(_ app: XCUIApplication) {
        tap(app, "tab-home")
        tap(app, "home-settings")
        tap(app, "settings-import")
        let code = app.textViews["import-text"].firstMatch
        wait(app, code, "import code field")
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value BEGINSWITH %@", "LL|1|show|"), object: code)
        XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 8), .completed)
        tap(app, "import-preview")
        let merge = app.buttons["import-merge"].firstMatch
        reveal(app, merge)
        let preview = app.staticTexts["import-show-summary"].firstMatch
        wait(app, preview, "imported show preview")
        XCTAssertTrue(app.frame.contains(preview.frame), "The preview and merge action should be visible together")
    }

    private func mergeFriendCode(_ app: XCUIApplication, language: String) {
        tap(app, "import-merge")
        tap(app, "show-save")
        tap(app, "detail-setlist")
        let songs = ["ja": "余韻", "en": "Aftertone", "zh-Hans": "余韵", "zh-Hant": "餘韻"]
        let title = songs[language] ?? "Aftertone"
        let song = app.staticTexts.matching(NSPredicate(format: "label == %@ OR label BEGINSWITH %@", title, title + " ·")).firstMatch
        wait(app, song, "merged encore")
        tap(app, "panel-close")
    }

    private func venueName(_ language: String) -> String {
        ["ja": "月波ホール", "en": "Moonwave Hall", "zh-Hans": "月波剧场", "zh-Hant": "月波劇場"][language] ?? "Moonwave Hall"
    }

    private func launch(_ language: String, extra: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        let locales = ["ja": "ja_JP", "en": "en_US", "zh-Hans": "zh_CN", "zh-Hant": "zh_TW"]
        app.launchArguments = ["-seed", "-skip-intro", "-AppleLanguages", "(\(language))",
                               "-AppleLocale", locales[language] ?? "en_US"] + extra
        app.launch()
        return app
    }

    private func tap(_ app: XCUIApplication, _ id: String) {
        let target = app.buttons[id].firstMatch
        reveal(app, target)
        target.tap()
    }

    private func wait(_ app: XCUIApplication, _ element: XCUIElement, _ name: String) {
        guard element.waitForExistence(timeout: 8) else {
            print(app.debugDescription)
            XCTFail("Missing \(name)")
            return
        }
    }

    private func reveal(_ app: XCUIApplication, _ target: XCUIElement) {
        for attempt in 0..<22 {
            if target.exists && target.isHittable { return }
            let form = app.collectionViews.firstMatch
            let scroll = app.scrollViews.firstMatch
            let canvas = form.exists ? form : (scroll.exists ? scroll : app)
            let down = attempt < 10
            let start = canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.54, dy: down ? 0.76 : 0.53))
            let end = canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.54, dy: down ? 0.54 : 0.75))
            start.press(forDuration: 0.07, thenDragTo: end)
        }
        print(app.debugDescription)
        XCTFail("Could not reveal \(target.identifier)")
    }

    private func shot(_ name: String, _ app: XCUIApplication) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
