//  MemberTourUITests.swift
//  Uses the real app as a made-up member, against server/test/native-host.js.
//  Needs TEST_RUNNER_HOME_SERVER, TEST_RUNNER_HOME_TOKEN (Sara), TEST_RUNNER_HOME_ADMIN
//  and TEST_RUNNER_HOME_NEW (login tokens printed by that server); skipped otherwise.

import XCTest

final class MemberTourUITests: XCTestCase {
    private let env = ProcessInfo.processInfo.environment
    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
        try XCTSkipIf(env["HOME_SERVER"] == nil, "no test server")
    }

    @MainActor private func open(as key: String) {
        app = XCUIApplication()
        app.launchEnvironment = ["HOME_SERVER": env["HOME_SERVER"]!, "HOME_TOKEN": env[key]!]
        app.launch()
    }
    @MainActor private func shot(_ name: String) {
        let a = XCTAttachment(screenshot: app.screenshot())
        a.name = name; a.lifetime = .keepAlways
        add(a)
    }
    @MainActor private func tap(_ label: String, file: StaticString = #filePath, line: UInt = #line) {
        let b = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", label)).firstMatch
        XCTAssert(b.waitForExistence(timeout: 6), "no button \(label)", file: file, line: line)
        b.tap()
    }
    @MainActor private func see(_ text: String, file: StaticString = #filePath, line: UInt = #line) {
        let t = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
        XCTAssert(t.waitForExistence(timeout: 6), "can't see \(text)", file: file, line: line)
    }
    /// What another person does meanwhile, straight on the server.
    private func write(_ op: [String: Any], as key: String) async throws {
        var req = URLRequest(url: URL(string: env["HOME_SERVER"]! + "/api/write")!)
        req.httpMethod = "POST"
        req.setValue("Bearer " + env[key]!, forHTTPHeaderField: "Authorization")
        req.httpBody = try JSONSerialization.data(withJSONObject: ["writes": [op]])
        let (_, resp) = try await URLSession.shared.data(for: req)
        XCTAssertEqual((resp as? HTTPURLResponse)?.statusCode, 200)
    }

    @MainActor func testMember() async throws {
        open(as: "HOME_TOKEN")
        tap("سجّل حضوري"); see("حاضر ✓"); see("عمر"); shot("1-home")

        app.tabBars.buttons["المحادثة"].tap()
        see("مساء الخير يا جماعة")
        let field = app.textFields["اكتب رسالة…"].exists ? app.textFields["اكتب رسالة…"] : app.textViews.firstMatch
        field.tap(); field.typeText("hello from the iPhone app")
        app.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'arrow' OR label CONTAINS[c] 'up'")).firstMatch.tap()
        see("hello from the iPhone app")
        try await write(["op": "set", "path": "messages/live\(Int.random(in: 0...99999))",
                         "data": ["text": "رسالة وصلت مباشرة", "uid": "A", "name": "عبدالله", "at": ["$op": "now"]]], as: "HOME_ADMIN")
        see("رسالة وصلت مباشرة"); shot("2-chat")
        app.staticTexts["رسالة وصلت مباشرة"].firstMatch.press(forDuration: 0.05, thenDragTo: app.keyboards.firstMatch)
        XCTAssert(app.keyboards.firstMatch.waitForNonExistence(timeout: 4), "the keyboard can't be swiped away")

        app.tabBars.buttons["الأقسام"].tap()
        app.swipeUp()
        tap("التصويت"); see("وين نتعشّى؟"); tap("المزرعة"); shot("3-polls")
        app.navigationBars.buttons.firstMatch.tap()
        tap("قطّة"); see("عشاء الخميس"); shot("4-split")
        app.navigationBars.buttons.firstMatch.tap()
        tap("الأعضاء"); see("عبدالله"); shot("5-members")
        app.navigationBars.buttons.firstMatch.tap()
        tap("البازر"); tap("أنشئ غرفة"); see("رمز الغرفة"); tap("ابدأ الجولة"); tap("اضغـط!"); see("الأول! 🎉"); shot("6-buzzer")
    }

    @MainActor func testApprovalAndPauseArriveLive() async throws {
        open(as: "HOME_NEW")
        see("حيّاك الله في الديوانية")
        XCTAssertFalse(app.tabBars.buttons["المحادثة"].exists)
        try await write(["op": "set", "path": "members/+966500000009", "data": ["name": "ضيف", "status": "approved"]], as: "HOME_ADMIN")
        XCTAssert(app.tabBars.buttons["المحادثة"].waitForExistence(timeout: 6)); shot("7-approved")
        try await write(["op": "set", "path": "config/app", "data": ["paused": true, "message": "ننتقل للسيرفر الجديد"]], as: "HOME_ADMIN")
        see("ننتقل للسيرفر الجديد"); shot("8-paused")
        try await write(["op": "set", "path": "config/app", "data": ["paused": false]], as: "HOME_ADMIN")
        XCTAssert(app.tabBars.buttons["المحادثة"].waitForExistence(timeout: 6))
    }

    @MainActor func testAdmin() async throws {
        try await write(["op": "set", "path": "members/+966500000077", "data": ["name": "طلب جديد", "status": "pending"]], as: "HOME_ADMIN")
        open(as: "HOME_ADMIN")
        XCTAssert(app.tabBars.buttons["المشرف"].waitForExistence(timeout: 6)); app.tabBars.buttons["المشرف"].tap()
        see("طلب جديد"); shot("9-admin")
        tap("قبول"); see("لا توجد طلبات جديدة")
    }
}
