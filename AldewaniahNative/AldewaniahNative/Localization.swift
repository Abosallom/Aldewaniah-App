//  Localization.swift
//  Minimal bilingual (Arabic default / English) string table + language toggle.
//  Mirrors the web app's I18n. Arabic is the default; layout is RTL app-wide.

import SwiftUI
import Combine

final class Lang: ObservableObject {
    static let shared = Lang()
    @Published var code: String = "ar"   // "ar" | "en"

    var isRTL: Bool { code == "ar" }

    func t(_ key: String) -> String {
        (Self.table[key]?[code]) ?? key
    }

    /// Inline bilingual helper for screen-specific strings not in the table.
    func t2(_ ar: String, _ en: String) -> String { code == "ar" ? ar : en }

    func toggle() { code = (code == "ar") ? "en" : "ar" }

    // Only the strings Phase 1 needs. Grows as we migrate screens.
    static let table: [String: [String: String]] = [
        "appName":            ["ar": "الديوانية",            "en": "Al Dewaniah"],
        "tab_home":           ["ar": "الرئيسية",             "en": "Home"],
        "tab_chat":           ["ar": "المحادثة",            "en": "Chat"],
        "tab_sections":       ["ar": "الأقسام",             "en": "Sections"],
        "tab_members":        ["ar": "الأعضاء",             "en": "Members"],
        "tab_more":           ["ar": "المزيد",              "en": "More"],

        "login_title":        ["ar": "دخول الأعضاء",         "en": "Member sign in"],
        "login_email":        ["ar": "البريد الإلكتروني",   "en": "Email"],
        "login_password":     ["ar": "كلمة المرور",          "en": "Password"],
        "login_btn":          ["ar": "دخول",                "en": "Sign in"],
        "login_err":          ["ar": "تعذّر تسجيل الدخول، تحقق من البيانات", "en": "Sign-in failed, check your details"],
        "phone_err":          ["ar": "تعذّر إرسال الرمز، تحقق من الرقم", "en": "Couldn't send the code, check the number"],
        "code_err":           ["ar": "الرمز غير صحيح، حاول مرة أخرى",   "en": "Wrong code, try again"],
        "phone_sim":          ["ar": "الدخول بالجوال يعمل على جهاز حقيقي فقط. في المحاكي استخدم البريد.", "en": "Phone login works on a real device only. In the Simulator, use email."],
        "phone_prep":         ["ar": "جارٍ تجهيز التحقق… انتظر ثوانٍ ثم أعد المحاولة.", "en": "Setting up verification… wait a few seconds and try again."],
        "login_note":         ["ar": "الدخول بالهاتف متاح على الموقع؛ داخل التطبيق استخدم البريد مؤقتًا.", "en": "Phone login is on the website; inside the app use email for now."],
        "signout":            ["ar": "تسجيل الخروج",         "en": "Sign out"],

        "pending_title":      ["ar": "طلبك قيد المراجعة",    "en": "Awaiting approval"],
        "pending_sub":        ["ar": "طلب انضمامك بانتظار موافقة المشرف", "en": "Your join request is awaiting admin approval"],

        "home_hi":            ["ar": "أهلاً",               "en": "Hi"],
        "home_checkin_title": ["ar": "تسجيل الحضور",         "en": "Check in"],
        "home_checkin_sub":   ["ar": "سجّل حضورك في الديوانية اليوم", "en": "Mark your attendance at the Dewaniah today"],
        "home_checkin_btn":   ["ar": "سجّل حضوري",           "en": "Check me in"],
        "home_checked":       ["ar": "حاضر ✓",              "en": "Checked in ✓"],
        "home_undo":          ["ar": "إلغاء الحضور",         "en": "Undo check-in"],
        "home_today":         ["ar": "الحاضرون اليوم",       "en": "Here today"],
        "home_nobody":        ["ar": "لا أحد سجّل حضوره بعد — كن أول الحاضرين", "en": "No one has checked in yet — be the first"],
        "home_err":           ["ar": "تعذّر الحفظ، حاول مرة أخرى", "en": "Could not save, please try again"],
        "home_loc_req":       ["ar": "يلزم وجودك في الموقع لتسجيل الحضور", "en": "You must be at the location to check in"],
        "home_loc_check":     ["ar": "جارٍ تحديد موقعك…",    "en": "Getting your location…"],
        "home_loc_denied":    ["ar": "تعذّر تحديد موقعك — فعّل خدمة الموقع وحاول مجددًا", "en": "Could not get your location — enable location and try again"],
        "home_loc_far":       ["ar": "أنت خارج نطاق الديوانية، اقترب من الموقع لتسجيل الحضور", "en": "You're outside the Dewaniah area — get closer to check in"],

        "loading":            ["ar": "جارٍ التحميل…",        "en": "Loading…"]
    ]
}
