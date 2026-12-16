import XCTest

/// Drives the app with sample data (`-demo`), so nothing is saved and no API key is needed.
final class AsideUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    @MainActor
    private func launch(_ arguments: String...) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-demo"] + arguments
        app.launch()
        return app
    }

    /// Use TEST_RUNNER_SCREENSHOT_DIR=attachments for devices without access to the Mac's filesystem.
    @MainActor
    private func snapshot(_ name: String) {
        guard let folder = ProcessInfo.processInfo.environment["SCREENSHOT_DIR"] else { return }
        if folder == "attachments" {
            let image = XCTAttachment(screenshot: XCUIApplication().screenshot())
            image.name = name
            image.lifetime = .keepAlways
            add(image)
            return
        }
        let image = XCUIScreen.main.screenshot().pngRepresentation
        try? image.write(to: URL(fileURLWithPath: folder).appendingPathComponent("\(name).png"))
    }

    @MainActor
    func testPlanAndPrivacy() {
        let app = launch()
        XCTAssertTrue(app.buttons["Settings"].waitForExistence(timeout: 6))
        app.buttons["Settings"].tap()
        XCTAssertTrue(app.staticTexts["5 free minutes"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.switches["AI processing"].isEnabled)
        XCTAssertFalse(app.secureTextFields.firstMatch.exists)
        snapshot("plan")
        app.swipeUp()
        XCTAssertTrue(app.descendants(matching: .any)["Privacy Policy"].firstMatch.waitForExistence(timeout: 4))
        snapshot("privacy")
        app.buttons["Done"].tap()
    }

    @MainActor
    func testRecordSaveAndPlayBack() {
        let app = launch()
        let record = app.buttons["Record a new entry"]
        XCTAssertTrue(record.waitForExistence(timeout: 5))
        let initialRecordY = record.frame.midY
        record.tap()

        let allow = XCUIApplication(bundleIdentifier: "com.apple.springboard").buttons["Allow"]
        if allow.waitForExistence(timeout: 2) { allow.tap() }

        XCTAssertTrue(app.staticTexts["Recording"].waitForExistence(timeout: 5))
        sleep(3)
        app.buttons["Pause"].tap()
        XCTAssertTrue(app.staticTexts["Paused"].waitForExistence(timeout: 2))
        app.buttons["Resume"].tap()
        XCTAssertTrue(app.staticTexts["Recording"].waitForExistence(timeout: 2))
        sleep(2)
        app.buttons["Finish and save"].tap()

        // The latest recording precedes the untitled sample. Processing errors live in detail.
        let saved = app.staticTexts["Untitled entry"].firstMatch
        XCTAssertTrue(saved.waitForExistence(timeout: 10))
        snapshot("after-recording")
        saved.tap()

        XCTAssertTrue(app.staticTexts["Saved on this iPhone."].waitForExistence(timeout: 5))
        let play = app.buttons["Play"]
        let close = app.buttons["Close player"]
        XCTAssertTrue(play.waitForExistence(timeout: 5))
        app.navigationBars.buttons["Aside"].tap()
        XCTAssertTrue(saved.waitForExistence(timeout: 3))
        XCTAssertFalse(close.exists)

        // Even seeking into a real recording must not start a mini-player session.
        saved.tap()
        app.buttons["Forward 15 seconds"].tap()
        app.navigationBars.buttons["Aside"].tap()
        XCTAssertTrue(saved.waitForExistence(timeout: 3))
        XCTAssertFalse(close.exists)

        saved.tap()
        app.buttons["Back 15 seconds"].tap()
        play.tap()
        XCTAssertTrue(app.buttons["Pause"].waitForExistence(timeout: 3), "playback did not start")
        sleep(2)
        snapshot("playing")
        app.buttons["Pause"].tap()
        XCTAssertTrue(app.buttons["Play"].waitForExistence(timeout: 3))

        // Leaving the entry keeps it loaded in the mini player.
        app.navigationBars.buttons["Aside"].tap()
        XCTAssertTrue(app.buttons["Close player"].waitForExistence(timeout: 3))
        snapshot("mini-player")
        // The mini player, record button and system tabs have separate touch targets.
        XCTAssertTrue(record.isHittable)
        XCTAssertLessThan(record.frame.maxY, close.frame.minY)
        XCTAssertLessThan(close.frame.maxY, app.tabBars.firstMatch.frame.minY)
        close.tap()
        XCTAssertTrue(close.waitForNonExistence(timeout: 2))
        XCTAssertTrue(record.isHittable)
        XCTAssertEqual(record.frame.midY, initialRecordY, accuracy: 1)
    }

    @MainActor
    func testJournalAndThemePreviews() {
        let app = launch()
        XCTAssertTrue(app.staticTexts["Deciding whether to take the Berlin job"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["5:12"].exists)
        XCTAssertFalse(app.staticTexts["Transcribing…"].exists)
        XCTAssertTrue(app.descendants(matching: .any)["Transcribing"].exists, app.debugDescription)
        XCTAssertFalse(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "The offer came through")).firstMatch.exists)
        XCTAssertFalse(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Job Search")).firstMatch.exists)
        snapshot("journal")

        app.tabBars.buttons["Themes"].tap()
        let preview = "Interviews, offers, and deciding whether to leave the current job."
        XCTAssertTrue(app.staticTexts[preview].waitForExistence(timeout: 5))
        let summary = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "You have an offer")).firstMatch
        XCTAssertFalse(summary.exists)
        snapshot("themes")
        app.staticTexts[preview].tap()
        XCTAssertTrue(summary.waitForExistence(timeout: 5))
        snapshot("theme-detail")
    }

    @MainActor
    func testBrowseEntryAndTheme() {
        let app = launch()

        app.staticTexts["Deciding whether to take the Berlin job"].tap()
        XCTAssertTrue(app.staticTexts["Highlights"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Record a new entry"].exists)
        XCTAssertTrue(app.staticTexts["Transcript"].exists)
        snapshot("entry-detail")

        // A theme chip on the entry leads to the theme, which lists the entry.
        app.buttons["Job Search"].tap()
        XCTAssertTrue(app.staticTexts["Where this stands"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Second interview went better than expected"].exists)
        snapshot("theme-detail")

        // The tab bar belongs to top-level screens; pushed screens give the space to their content.
        XCTAssertFalse(app.buttons["Themes"].exists)
        // Exercise interactive back navigation away from the notification banner area.
        // Stay above the rows with their own horizontal swipe actions.
        let edge = app.coordinate(withNormalizedOffset: CGVector(dx: 0.003, dy: 0.20))
        let across = app.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.20))
        edge.press(forDuration: 0.05, thenDragTo: across)
        XCTAssertTrue(app.staticTexts["Highlights"].waitForExistence(timeout: 5))
        // Start the next gesture inside the entry's scroll view, clear of the title.
        let entryEdge = app.coordinate(withNormalizedOffset: CGVector(dx: 0.003, dy: 0.45))
        let entryAcross = app.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.45))
        entryEdge.press(forDuration: 0.05, thenDragTo: entryAcross)
        XCTAssertTrue(app.tabBars.firstMatch.waitForExistence(timeout: 5))
        app.buttons["Themes"].tap()
        XCTAssertTrue(app.staticTexts["Marathon Training"].waitForExistence(timeout: 5))
        snapshot("themes")

    }

    @MainActor
    func testAskingReadsAsAConversation() {
        let app = launch()
        app.buttons["Ask"].tap()
        XCTAssertTrue(app.staticTexts["What do you want to look back on?"].waitForExistence(timeout: 5))
        snapshot("ask")

        // The sample journal answers from a canned reply, written out as a real one would be.
        // The suggestions scroll sideways; the last one starts off the edge of the screen.
        app.buttons["What did I say I wanted to change?"].swipeLeft()
        app.buttons["What have I been putting off?"].tap()
        XCTAssertTrue(app.staticTexts["What have I been putting off?"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.buttons["Stop"].waitForExistence(timeout: 3))
        snapshot("ask-replying")

        // The reply names entries, not moments, and its closing line of numbers is not shown.
        let entry = app.buttons["Long run back to twenty-four kilometres"]
        XCTAssertTrue(entry.waitForExistence(timeout: 15))
        XCTAssertTrue(app.staticTexts["The call with Dana is the one step you did commit to."].exists)
        XCTAssertTrue(app.buttons["Deciding whether to take the Berlin job"].exists)
        XCTAssertFalse(app.staticTexts.containing(NSPredicate(format: "label CONTAINS 'ENTRIES'")).firstMatch.exists)
        XCTAssertTrue(app.buttons["Send"].exists)
        snapshot("ask-replied")

        // A second message goes to the top of the screen, with the reply beneath it.
        let field = app.textFields["Ask about your journal"]
        field.tap()
        field.typeText("And what did I commit to?")
        app.buttons["Send"].tap()
        let followUp = app.staticTexts["And what did I commit to?"]
        XCTAssertTrue(followUp.waitForExistence(timeout: 3))
        sleep(1)
        snapshot("ask-follow-up-replying")
        XCTAssertTrue(app.buttons["Send"].waitForExistence(timeout: 15))
        XCTAssertLessThan(followUp.frame.minY - app.navigationBars["Ask"].frame.maxY, 40)
        snapshot("ask-follow-up")

        // An entry under a reply opens that entry.
        app.buttons["Long run back to twenty-four kilometres"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Transcript"].waitForExistence(timeout: 5))
        app.navigationBars.buttons.firstMatch.tap()

        app.buttons["New Conversation"].tap()
        XCTAssertTrue(app.staticTexts["What do you want to look back on?"].waitForExistence(timeout: 3))
    }

    @MainActor
    func testConversationsAreKeptAndReopened() {
        let app = launch()
        app.buttons["Ask"].tap()
        let greeting = app.staticTexts["What do you want to look back on?"]
        XCTAssertTrue(greeting.waitForExistence(timeout: 5))

        // The sample journal comes with two saved conversations.
        app.buttons["Conversations"].tap()
        let list = app.collectionViews.firstMatch
        XCTAssertTrue(list.staticTexts["How did the interviews go?"].waitForExistence(timeout: 5))
        XCTAssertTrue(list.staticTexts["What worries me about Mum's move?"].exists)
        snapshot("conversations")

        // Opening one brings back its messages, replies, and entries.
        list.staticTexts["What worries me about Mum's move?"].tap()
        XCTAssertTrue(app.buttons["Mum went quiet about the garden"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["What worries me about Mum's move?"].exists)
        XCTAssertFalse(greeting.exists)
        snapshot("conversation-reopened")

        // It can be continued, and a new conversation started after it is saved alongside.
        let field = app.textFields["Ask about your journal"]
        field.tap()
        field.typeText("Anything else?")
        app.buttons["Send"].tap()
        XCTAssertTrue(app.buttons["Long run back to twenty-four kilometres"].waitForExistence(timeout: 15))
        app.buttons["New Conversation"].tap()
        XCTAssertTrue(greeting.waitForExistence(timeout: 3))
        app.buttons["What's been on my mind this month?"].tap()
        XCTAssertTrue(app.buttons["Long run back to twenty-four kilometres"].waitForExistence(timeout: 15))

        app.buttons["Conversations"].tap()
        XCTAssertTrue(list.staticTexts["What's been on my mind this month?"].waitForExistence(timeout: 5))
        XCTAssertTrue(list.staticTexts["What worries me about Mum's move?"].exists)
        snapshot("conversations-after")

        // Search looks inside conversations, not only at their titles.
        let search = app.searchFields["Search"]
        search.tap()
        search.typeText("armchair")
        XCTAssertTrue(list.staticTexts["What worries me about Mum's move?"].waitForExistence(timeout: 3))
        XCTAssertFalse(list.staticTexts["How did the interviews go?"].exists)
        app.buttons["Cancel"].firstMatch.tap()

        // Deleting the conversation on screen leaves Ask on a new one.
        list.staticTexts["What's been on my mind this month?"].swipeLeft()
        app.buttons["Delete"].tap()
        XCTAssertFalse(list.staticTexts["What's been on my mind this month?"].waitForExistence(timeout: 2))
        app.buttons["Done"].tap()
        XCTAssertTrue(greeting.waitForExistence(timeout: 3))
    }

    @MainActor
    func testAConversationComesBackAtItsLastMessage() {
        // `-openConversation` takes the same path at launch as returning to the app does.
        let app = launch("-tab", "ask", "-openConversation")
        let last = app.staticTexts["Did I say what I told them?"]
        XCTAssertTrue(last.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Second interview went better than expected"].exists)
        let atTop = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            last.frame.minY - app.navigationBars["Ask"].frame.maxY < 40
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [atTop], timeout: 3), .completed)
        snapshot("conversation-at-launch")
    }

    @MainActor
    func testNativeTabsAndJournalRecordButton() {
        let app = launch()
        let tabs = app.tabBars.firstMatch
        let record = app.buttons["Record a new entry"]
        XCTAssertTrue(tabs.waitForExistence(timeout: 5))
        XCTAssertTrue(tabs.buttons["Journal"].isSelected)
        XCTAssertTrue(record.isHittable)
        XCTAssertEqual(record.frame.midX, app.frame.midX, accuracy: 1)
        XCTAssertLessThan(record.frame.maxY, tabs.frame.minY)
        snapshot("journal")

        tabs.buttons["Ask"].tap()
        XCTAssertTrue(app.textFields["Ask about your journal"].waitForExistence(timeout: 3))
        XCTAssertFalse(record.exists)
        snapshot("ask")
        tabs.buttons["Themes"].tap()
        XCTAssertTrue(app.navigationBars["Themes"].waitForExistence(timeout: 3))
        XCTAssertFalse(record.exists)

        tabs.buttons["Journal"].tap()
        XCTAssertTrue(record.waitForExistence(timeout: 3))
        XCTAssertTrue(record.isHittable)
    }

    @MainActor
    func testDeletingAnEntryFromItsMenu() {
        let app = launch()
        let title = "Deciding whether to take the Berlin job"
        app.staticTexts[title].tap()
        app.buttons["More"].tap()
        app.buttons["Delete"].tap()
        let confirm = app.buttons["Delete Entry"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 3))
        confirm.tap()
        XCTAssertTrue(app.navigationBars["Aside"].waitForExistence(timeout: 3))
        XCTAssertFalse(app.staticTexts[title].exists)
    }

    @MainActor
    func testSearchFiltersEntries() {
        let app = launch()
        let field = app.searchFields["Search"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText("physio")
        XCTAssertFalse(app.buttons["Record a new entry"].exists)
        snapshot("journal-search")
        XCTAssertTrue(app.staticTexts["Long run back to twenty-four kilometres"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["Mum went quiet about the garden"].exists)
    }

    @MainActor
    func testSwipeToDeleteStackedEntry() {
        let app = launch()
        let row = app.staticTexts["Long run back to twenty-four kilometres"]
        XCTAssertTrue(row.waitForExistence(timeout: 6))
        let start = row.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5))
        let end = start.withOffset(CGVector(dx: -107, dy: 0))
        start.press(forDuration: 0.05, thenDragTo: end, withVelocity: 285, thenHoldForDuration: 0.2)
        snapshot("swipe-revealed")
        let delete = app.buttons["Delete"]
        XCTAssertTrue(delete.waitForExistence(timeout: 3))
        delete.tap()
        XCTAssertTrue(app.buttons["Delete Entry"].waitForExistence(timeout: 3))
        if app.buttons["Cancel"].exists {
            app.buttons["Cancel"].tap()
        } else {
            // On newer iOS versions the confirmation is a popover.
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.25)).tap()
        }
        XCTAssertTrue(app.buttons["Delete Entry"].waitForNonExistence(timeout: 3))
        XCTAssertTrue(row.exists)
        // A full swipe is measured against the row width, independent of title length.
        let rowY = (row.frame.midY - app.frame.minY) / app.frame.height
        let trailing = app.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: rowY))
        let leading = app.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: rowY))
        trailing.press(forDuration: 0.05, thenDragTo: leading)
        XCTAssertTrue(app.buttons["Delete Entry"].waitForExistence(timeout: 4))
        app.buttons["Delete Entry"].tap()
        XCTAssertTrue(row.waitForNonExistence(timeout: 4))
        XCTAssertTrue(app.staticTexts["Mum went quiet about the garden"].exists)
    }
}
