import XCTest

/// Drives the app with sample data (`-demo`), so nothing is saved and no API key is needed.
final class JournalUITests: XCTestCase {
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

    /// Saves a screenshot when `TEST_RUNNER_SCREENSHOT_DIR` is set on the xcodebuild command line.
    @MainActor
    private func snapshot(_ name: String) {
        guard let folder = ProcessInfo.processInfo.environment["SCREENSHOT_DIR"] else { return }
        let image = XCUIScreen.main.screenshot().pngRepresentation
        try? image.write(to: URL(fileURLWithPath: folder).appendingPathComponent("\(name).png"))
    }

    @MainActor
    func testRecordSaveAndPlayBack() {
        let app = launch()
        // Tap near the bottom edge: the bar sits partly inside the home-indicator area and must
        // still respond there.
        app.buttons["Record a new entry"].coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.9)).tap()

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

        // With no API key, the entry is kept and says why it could not be processed.
        let saved = app.staticTexts["Add your OpenAI API key in Settings."].firstMatch
        XCTAssertTrue(saved.waitForExistence(timeout: 10))
        snapshot("after-recording")
        saved.tap()

        let play = app.buttons["Play"]
        XCTAssertTrue(play.waitForExistence(timeout: 5))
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
        // The mini player sits above the tab bar, not on top of it.
        let record = app.buttons["Record a new entry"]
        XCTAssertTrue(record.isHittable)
        XCTAssertLessThan(app.buttons["Close player"].frame.maxY, record.frame.minY)
        app.buttons["Close player"].tap()
        XCTAssertFalse(app.buttons["Close player"].waitForExistence(timeout: 1))
    }

    @MainActor
    func testBrowseEntryAndTheme() {
        let app = launch()

        app.staticTexts["Deciding whether to take the Berlin job"].tap()
        XCTAssertTrue(app.staticTexts["Highlights"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Transcript"].exists)
        snapshot("entry-detail")

        // A theme chip on the entry leads to the theme, which lists the entry.
        app.buttons["Job Search"].tap()
        XCTAssertTrue(app.staticTexts["Where this stands"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Second interview went better than expected"].exists)

        // The tab bar belongs to top-level screens; pushed screens give the space to their content.
        XCTAssertFalse(app.buttons["Themes"].exists)
        app.navigationBars.buttons.firstMatch.tap()
        app.navigationBars.buttons.firstMatch.tap()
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
    func testDraggingAcrossTheTabBarSwitchesTabs() {
        let app = launch()
        let journal = app.buttons["Journal"]
        let themes = app.buttons["Themes"]
        let ask = app.buttons["Ask"]
        XCTAssertTrue(journal.waitForExistence(timeout: 5))
        XCTAssertTrue(journal.isSelected)

        // Drag from the first tab to the last: the tab under the finger on release is selected.
        journal.press(forDuration: 0.2, thenDragTo: ask)
        XCTAssertTrue(app.textFields["Ask about your journal"].waitForExistence(timeout: 3))
        XCTAssertTrue(ask.isSelected)

        // And back one, ending in the middle.
        ask.press(forDuration: 0.2, thenDragTo: themes)
        XCTAssertTrue(app.navigationBars["Themes"].waitForExistence(timeout: 3))
        XCTAssertTrue(themes.isSelected)
        snapshot("after-drag")

        // A plain tap still works.
        journal.tap()
        XCTAssertTrue(app.navigationBars["Aside"].waitForExistence(timeout: 3))
        XCTAssertTrue(journal.isSelected)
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
        XCTAssertTrue(app.staticTexts["Long run back to twenty-four kilometres"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["Mum went quiet about the garden"].exists)
    }
}
