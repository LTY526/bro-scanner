import XCTest

final class BroScannerUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    private func launchApp(seeded: Bool, appearance: String = "dark") -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment["BRO_SCANNER_TEST_STORE"] = "uitest-\(UUID().uuidString)"
        app.launchEnvironment["BRO_SCANNER_APPEARANCE"] = appearance
        if seeded {
            app.launchEnvironment["BRO_SCANNER_UI_TEST_SEED"] = "seeded"
        }
        app.launch()
        return app
    }

    @MainActor
    func testEmptyStateAndCaptureMenuParity() {
        let app = launchApp(seeded: false)

        let emptyAdd = app.buttons["home.emptyAdd"]
        XCTAssertTrue(emptyAdd.waitForExistence(timeout: 5))
        XCTAssertTrue(app.tabBars.buttons["Documents"].exists)
        XCTAssertTrue(app.tabBars.buttons["Settings"].exists)

        XCTAssertFalse(app.buttons["home.heroScan"].exists)
        XCTAssertFalse(app.staticTexts["0 pages"].exists)
        XCTAssertFalse(app.staticTexts["0 formats"].exists)

        emptyAdd.tap()
        XCTAssertTrue(app.buttons["Choose from Photos"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.buttons["Import from Files"].exists)
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.2)).tap()

        let floatingAdd = app.buttons["home.add"]
        XCTAssertTrue(floatingAdd.waitForExistence(timeout: 3))
        floatingAdd.tap()
        XCTAssertTrue(app.buttons["Choose from Photos"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.buttons["Import from Files"].exists)
    }

    @MainActor
    func testDocumentsListGridSortAndCollapsibleSearch() {
        let app = launchApp(seeded: true)

        XCTAssertTrue(app.buttons["Studio Equipment Invoice"].firstMatch.waitForExistence(timeout: 5)
                      || app.staticTexts["Studio Equipment Invoice"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Accreditation Certificate"].exists)
        XCTAssertTrue(app.staticTexts["Lease Agreement"].exists)

        XCTAssertFalse(app.textFields["home.searchField"].exists)

        let searchToggle = app.buttons["home.searchToggle"]
        XCTAssertTrue(searchToggle.exists)
        searchToggle.tap()

        let searchField = app.textFields["home.searchField"]
        XCTAssertTrue(searchField.waitForExistence(timeout: 3))
        searchField.typeText("Accreditation")
        XCTAssertTrue(app.staticTexts["Accreditation Certificate"].waitForExistence(timeout: 3))
        XCTAssertFalse(app.staticTexts["Studio Equipment Invoice"].exists)

        searchToggle.tap()
        XCTAssertTrue(app.staticTexts["Studio Equipment Invoice"].waitForExistence(timeout: 3))

        let sortButton = app.buttons["home.sort"]
        XCTAssertTrue(sortButton.exists)
        sortButton.tap()
        XCTAssertTrue(app.buttons["Name"].waitForExistence(timeout: 3))
        app.buttons["Name"].tap()

        let gridButton = app.segmentedControls["home.viewMode"].buttons["Grid"]
        XCTAssertTrue(gridButton.waitForExistence(timeout: 3))
        gridButton.tap()

        let certText = app.staticTexts["Accreditation Certificate"]
        XCTAssertTrue(certText.waitForExistence(timeout: 3))
        XCTAssertLessThanOrEqual(certText.frame.maxX, app.frame.maxX + 1)
    }

    @MainActor
    func testDocumentDetailFormatsEditorQuickLookAndDelete() {
        let app = launchApp(seeded: true)

        let target = app.staticTexts["Accreditation Certificate"]
        XCTAssertTrue(target.waitForExistence(timeout: 5))
        target.tap()

        let editButton = app.buttons["detail.editButton"]
        let addButton = app.buttons["detail.addPages"]
        let deleteButton = app.buttons["detail.deleteDocument"]

        XCTAssertTrue(editButton.waitForExistence(timeout: 5))
        XCTAssertTrue(addButton.exists)
        XCTAssertTrue(deleteButton.exists)
        XCTAssertFalse(app.buttons["detail.markupButton"].exists)
        XCTAssertEqual(editButton.frame.height, addButton.frame.height, accuracy: 2.0)

        editButton.tap()
        let markupInEditor = app.buttons["editor.markupButton"]
        XCTAssertTrue(markupInEditor.waitForExistence(timeout: 5))
        app.buttons["Cancel"].tap()
        XCTAssertTrue(editButton.waitForExistence(timeout: 5))

        let preview = app.buttons["detail.previewPage"].firstMatch
        XCTAssertTrue(preview.waitForExistence(timeout: 3))
        preview.tap()
        let doneButton = app.navigationBars.buttons["Done"]
        XCTAssertTrue(doneButton.waitForExistence(timeout: 5))
        doneButton.tap()
        XCTAssertTrue(editButton.waitForExistence(timeout: 5))

        let scrollView = app.scrollViews.firstMatch
        scrollView.swipeUp()

        let convertPDF = app.buttons["detail.convert.pdf"]
        if !convertPDF.waitForExistence(timeout: 3) {
            scrollView.swipeUp()
        }
        XCTAssertTrue(convertPDF.waitForExistence(timeout: 5))
        convertPDF.tap()

        let qualityPicker = app.segmentedControls["detail.qualityPicker"]
        XCTAssertTrue(qualityPicker.waitForExistence(timeout: 3))
        qualityPicker.buttons["High"].tap()
        XCTAssertTrue(app.buttons["detail.convert.jpeg"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["detail.convert.pdf"].exists)

        deleteButton.tap()
        let confirmDelete = app.alerts["Delete document?"].buttons["Delete"]
        XCTAssertTrue(confirmDelete.waitForExistence(timeout: 3))
        confirmDelete.tap()

        XCTAssertTrue(app.staticTexts["Studio Equipment Invoice"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["Accreditation Certificate"].exists)
    }

    @MainActor
    func testSettingsAppearanceAndNoManualVerifyButton() {
        let app = launchApp(seeded: true)

        app.tabBars.buttons["Settings"].tap()
        XCTAssertTrue(app.buttons["settings.appearance.light"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["settings.appearance.dark"].exists)
        XCTAssertTrue(app.buttons["settings.appearance.system"].exists)
        XCTAssertFalse(app.buttons["Verify Files on Disk"].exists)
        XCTAssertFalse(app.buttons["settings.verifyFiles"].exists)

        app.buttons["settings.appearance.light"].tap()
        XCTAssertTrue(app.buttons["settings.appearance.light"].isSelected)
    }

    @MainActor
    func testFoldersMultiSelectMoveAndCrossFolderSearch() {
        let app = launchApp(seeded: true)

        XCTAssertTrue(app.staticTexts["Studio Equipment Invoice"].waitForExistence(timeout: 5))

        // Create a folder from the floating + menu
        let floatingAdd = app.buttons["home.add"]
        XCTAssertTrue(floatingAdd.waitForExistence(timeout: 3))
        floatingAdd.tap()

        let newFolderButton = app.buttons["New Folder"]
        XCTAssertTrue(newFolderButton.waitForExistence(timeout: 3))
        newFolderButton.tap()

        let folderField = app.alerts["New Folder"].textFields["Folder name"]
        XCTAssertTrue(folderField.waitForExistence(timeout: 3))
        folderField.typeText("Receipts")
        app.alerts["New Folder"].buttons["Create"].tap()

        XCTAssertTrue(app.staticTexts["Receipts"].waitForExistence(timeout: 3))

        // Move one document into Receipts from Document Detail
        app.staticTexts["Studio Equipment Invoice"].tap()
        let detailFolderButton = app.buttons["detail.folderButton"]
        XCTAssertTrue(detailFolderButton.waitForExistence(timeout: 5))
        detailFolderButton.tap()

        let receiptsOption = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Receipts'")).firstMatch
        XCTAssertTrue(receiptsOption.waitForExistence(timeout: 3))
        receiptsOption.tap()
        XCTAssertTrue(app.staticTexts["Receipts"].waitForExistence(timeout: 3))

        // Navigate back to Documents root — Studio Equipment Invoice should now live inside Receipts
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(app.staticTexts["Receipts"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["Studio Equipment Invoice"].exists)

        // Multi-select remaining ungrouped docs and batch move into Receipts
        let selectToggle = app.buttons["home.selectToggle"]
        XCTAssertTrue(selectToggle.waitForExistence(timeout: 3))
        selectToggle.tap()

        let selectAll = app.buttons["home.selectAll"]
        XCTAssertTrue(selectAll.waitForExistence(timeout: 3))
        selectAll.tap()

        let moveButton = app.buttons["home.selectionMove"]
        XCTAssertTrue(moveButton.waitForExistence(timeout: 3))
        moveButton.tap()

        let moveTarget = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Receipts'")).firstMatch
        XCTAssertTrue(moveTarget.waitForExistence(timeout: 3))
        moveTarget.tap()

        // Cross-folder search at root finds documents inside Receipts
        let searchToggle = app.buttons["home.searchToggle"]
        XCTAssertTrue(searchToggle.waitForExistence(timeout: 3))
        searchToggle.tap()

        let searchField = app.textFields["home.searchField"]
        XCTAssertTrue(searchField.waitForExistence(timeout: 3))
        searchField.typeText("Accreditation")
        XCTAssertTrue(app.staticTexts["Accreditation Certificate"].waitForExistence(timeout: 3))
        searchToggle.tap()

        // Open Receipts folder and verify documents are inside
        app.staticTexts["Receipts"].tap()
        XCTAssertTrue(app.staticTexts["Studio Equipment Invoice"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Accreditation Certificate"].exists)
    }

    @MainActor
    func testCaptureReadmeScreenshots() throws {
        guard ProcessInfo.processInfo.environment["BRO_SCANNER_CAPTURE_SCREENSHOTS"] == "1" else {
            throw XCTSkip("Set BRO_SCANNER_CAPTURE_SCREENSHOTS=1 to capture README screenshots.")
        }

        let outputDir = URL(fileURLWithPath: "/tmp/bro-scanner-readme-screenshots", isDirectory: true)
        try FileManager.default.createDirectory(at: outputDir, withIntermediateDirectories: true)

        func snap(_ name: String) throws {
            let png = XCUIScreen.main.screenshot().pngRepresentation
            try png.write(to: outputDir.appending(path: "\(name).png"), options: [.atomic])
        }

        for mode in ["dark", "light"] {
            let app = launchApp(seeded: true, appearance: mode)
            XCTAssertTrue(app.staticTexts["Studio Equipment Invoice"].waitForExistence(timeout: 5))
            sleep(1)
            try snap("\(mode)-documents-list")

            app.segmentedControls["home.viewMode"].buttons["Grid"].tap()
            sleep(1)
            try snap("\(mode)-documents-grid")

            app.segmentedControls["home.viewMode"].buttons["List"].tap()
            XCTAssertTrue(app.staticTexts["Studio Equipment Invoice"].waitForExistence(timeout: 3))
            app.staticTexts["Studio Equipment Invoice"].tap()
            XCTAssertTrue(app.buttons["detail.editButton"].waitForExistence(timeout: 5))
            sleep(1)
            try snap("\(mode)-document-detail")

            app.buttons["detail.editButton"].tap()
            XCTAssertTrue(app.buttons["editor.markupButton"].waitForExistence(timeout: 5))
            sleep(1)
            try snap("\(mode)-editor")

            app.buttons["Cancel"].tap()
            XCTAssertTrue(app.buttons["detail.editButton"].waitForExistence(timeout: 5))
            app.navigationBars.buttons.element(boundBy: 0).tap()

            app.tabBars.buttons["Settings"].tap()
            XCTAssertTrue(app.buttons["settings.appearance.light"].waitForExistence(timeout: 5))
            sleep(1)
            try snap("\(mode)-settings")
        }
    }
}
