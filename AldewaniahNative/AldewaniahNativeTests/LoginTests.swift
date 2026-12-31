//  LoginTests.swift — what members type, and what they are told when a code can't be sent.

import FirebaseAuth
import Foundation
import Testing
@testable import AldewaniahNative

@MainActor struct LoginTests {
    @Test(arguments: ["0501234567", "501234567", "٠٥٠١٢٣٤٥٦٧", "۰۵۰۱۲۳۴۵۶۷", "+966 50 123 4567", "00966501234567", "٩٦٦٥٠١٢٣٤٥٦٧"])
    func everyWayOfTypingANumberGivesTheSameOne(typed: String) {
        #expect(Session.e164(typed) == "+966501234567")
    }

    @Test func codesTypedInArabicDigitsWork() {
        #expect(Session.latinDigits("١٢٣ ٤٥٦") == "123456")
    }

    @Test func onlyABadNumberBlamesTheNumber() {
        func said(_ code: AuthErrorCode, _ info: [String: Any] = [:]) -> String {
            Session.sendCodeMessage(NSError(domain: AuthErrorDomain, code: code.rawValue, userInfo: info))
        }
        let badNumber = Lang.shared.t("phone_err")
        #expect(said(.invalidPhoneNumber) == badNumber)
        #expect(said(.quotaExceeded) != badNumber)
        #expect(said(.internalError).contains("17999"))
        // Shaped like the SDK's own report of a server error it doesn't know.
        let server = NSError(domain: "FIRAuthInternalErrorDomain", code: 3,
                             userInfo: ["FIRAuthErrorUserInfoDeserializedResponseKey": ["message": "BILLING_NOT_ENABLED", "code": 400] as [String: Any]])
        let billing = said(.internalError, [NSUnderlyingErrorKey: server])
        #expect(billing != badNumber && !billing.contains("17999"))
    }
}
