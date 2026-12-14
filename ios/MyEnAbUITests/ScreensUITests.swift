import XCTest

/// Runs the app on offline sample data ("-demo"), checks the main screens, runs Apple's
/// accessibility audit and saves screenshots (exported by the CI workflow).
final class ScreensUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    private func launch(_ args: [String]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = args
        app.launch()
        return app
    }

    private func shot(_ app: XCUIApplication, _ name: String) {
        let a = XCTAttachment(screenshot: app.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }

    func testLoginScreen() {
        let app = launch(["-demoLoggedOut"])
        XCTAssertTrue(app.textFields["login.email"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["Create an account"].exists)
        XCTAssertFalse(app.buttons["Continue with Google"].exists, "Google sign-in is not offered on iOS (App Store guideline 4.8)")
        shot(app, "01-login")
    }

    func testSignInWithDemoAccount() {
        let app = launch(["-demoLoggedOut"])
        let email = app.textFields["login.email"]
        XCTAssertTrue(email.waitForExistence(timeout: 10))
        email.tap(); email.typeText("asha@example.com")
        let password = app.secureTextFields["login.password"]
        password.tap(); password.typeText("demo-password")
        app.buttons["login.submit"].tap()
        XCTAssertTrue(app.tabBars.buttons["Home"].waitForExistence(timeout: 10))
    }

    func testMainScreens() {
        let app = launch(["-demo"])
        let tabs = app.tabBars
        XCTAssertTrue(tabs.buttons["Home"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Priya Das"].firstMatch.waitForExistence(timeout: 10) || app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Priya Das'")).firstMatch.waitForExistence(timeout: 5))
        shot(app, "02-home")

        tabs.buttons["Messages"].tap()
        let chatRow = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Priya Das'")).firstMatch
        XCTAssertTrue(chatRow.waitForExistence(timeout: 10))
        shot(app, "03-messages")
        chatRow.tap()
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'captions'")).firstMatch.waitForExistence(timeout: 10)
                      || app.otherElements.matching(NSPredicate(format: "label CONTAINS 'captions'")).firstMatch.waitForExistence(timeout: 5))
        shot(app, "04-chat")

        tabs.buttons["Network"].tap()
        shot(app, "05-network")

        tabs.buttons["Alerts"].tap()
        shot(app, "06-alerts")

        tabs.buttons["Menu"].tap()
        let admin = app.buttons["menu.admin"]
        XCTAssertTrue(admin.waitForExistence(timeout: 10), "the demo account is the administrator")
        shot(app, "07-menu")
        admin.tap()
        XCTAssertTrue(app.staticTexts["Total users"].waitForExistence(timeout: 10))
        shot(app, "08-admin")
        app.navigationBars.buttons.element(boundBy: 0).tap()

        app.buttons["menu.settings"].tap()
        XCTAssertTrue(app.staticTexts["App icon number"].waitForExistence(timeout: 10))
        shot(app, "09-settings")
    }

    func testLargestTextSizes() {
        let app = launch(["-demo", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"])
        XCTAssertTrue(app.tabBars.buttons["Home"].waitForExistence(timeout: 10))
        shot(app, "10-home-largest-text")
        app.tabBars.buttons["Menu"].tap()
        shot(app, "11-menu-largest-text")
    }

    /// Apple's automated accessibility checks (contrast, labels, touch target size, Dynamic Type…).
    /// Every issue on a screen is collected and described (element, type, label) before the test
    /// fails, so one run shows everything that needs fixing. Nothing is ignored.
    func testAccessibilityAudit() throws {
        var problems: [String] = []
        func audit(_ app: XCUIApplication, _ screen: String) throws {
            try app.performAccessibilityAudit { issue in
                let e = issue.element
                problems.append("[\(screen)] \(issue.compactDescription) | \(issue.detailedDescription) | element: \(e.map { "type=\($0.elementType.rawValue) label='\($0.label)' id='\($0.identifier)' frame=\($0.frame)" } ?? "none")")
                // Not handled: XCTest also records each issue itself, with a picture of the element.
                return false
            }
        }
        let app = launch(["-demoLoggedOut"])
        XCTAssertTrue(app.textFields["login.email"].waitForExistence(timeout: 10))
        continueAfterFailure = true
        try audit(app, "login")

        let app2 = launch(["-demo"])
        XCTAssertTrue(app2.tabBars.buttons["Home"].waitForExistence(timeout: 10))
        try audit(app2, "home")

        for p in problems { print("ACCESSIBILITY ISSUE: \(p)") }
        let report = XCTAttachment(string: problems.joined(separator: "\n"))
        report.name = "accessibility-audit"; report.lifetime = .keepAlways; add(report)
        XCTAssertTrue(problems.isEmpty, "\(problems.count) accessibility issue(s):\n" + problems.joined(separator: "\n"))
    }
}
