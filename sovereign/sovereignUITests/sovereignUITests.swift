//
//  sovereignUITests.swift
//  sovereignUITests
//
//  Created by OpenAI Codex.
//

import XCTest

final class sovereignUITests: XCTestCase {

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    func testFreshLaunchOpensCreationFlow() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--reset-local-store", "--disable-cloud-sync"]
        app.launch()

        XCTAssertTrue(app.staticTexts["Choose a starting point"].waitForExistence(timeout: 2))
        XCTAssertTrue(app.buttons["group-mode-newGroup"].exists)
        XCTAssertFalse(app.buttons["group-mode-existingGroup"].exists)
    }

    @MainActor
    func testCreateInternalWalletFlow() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--reset-local-store", "--disable-cloud-sync"]
        app.launch()

        XCTAssertTrue(app.buttons["group-mode-newGroup"].waitForExistence(timeout: 2))
        app.buttons["group-mode-newGroup"].tap()
        app.buttons["creation-continue"].tap()

        XCTAssertTrue(app.buttons["action-newInternal"].waitForExistence(timeout: 2))
        app.buttons["action-newInternal"].tap()
        app.buttons["creation-continue"].tap()

        let groupNameField = app.textFields["group-name-field"]
        XCTAssertTrue(groupNameField.waitForExistence(timeout: 2))
        groupNameField.typeText("Primary")

        app.buttons["creation-continue"].tap()

        let walletNameField = app.textFields["wallet-name-field"]
        XCTAssertTrue(walletNameField.waitForExistence(timeout: 2))
        walletNameField.typeText("Main BTC")

        app.buttons["creation-continue"].tap()

        XCTAssertTrue(app.staticTexts["Main BTC"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.staticTexts["Primary"].exists)
    }

}
