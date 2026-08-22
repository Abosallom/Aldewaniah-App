//  LoginView.swift
//  Native sign-in. Email/password works today; a phone tab is shown too.
//  Full in-app phone (SMS) verification needs APNs and ships in a later phase,
//  so the phone tab points members to the website for now.

import SwiftUI
import UIKit

struct LoginView: View {
    @EnvironmentObject var session: Session
    @EnvironmentObject var lang: Lang
    var embedded = false               // true when shown as a dismissable sheet
    @State private var mode: Mode = .phone
    @State private var email = ""
    @State private var password = ""
    @State private var phone = ""
    @State private var code = ""

    enum Mode { case phone, email }

    var body: some View {
        ZStack {
            // Navy fills the whole screen (including behind the Dynamic Island).
            LinearGradient(colors: [Color(hex: "0E1A31"), Theme.navy],
                           startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()

            if embedded {
                VStack {
                    HStack {
                        Spacer()
                        Button { session.showLogin = false } label: {
                            Image(systemName: "xmark.circle.fill").font(.system(size: 28))
                                .foregroundStyle(Theme.cream.opacity(0.7))
                        }
                        .padding(.top, 8).padding(.trailing, 16)
                    }
                    Spacer()
                }
                .zIndex(1)
            }

            VStack(spacing: 0) {
                // FIXED header (does not scroll) — hugs the Dynamic Island.
                VStack(spacing: 12) {
                    islandBadge
                    Image("HeroLockup")
                        .resizable().scaledToFit()
                        .frame(maxWidth: 220)
                    Text(lang.t2("حيّاك الله في الديوانية", "Welcome to Al Dewaniah"))
                        .font(Theme.font(15))
                        .foregroundStyle(Theme.cream.opacity(0.85))
                }
                .padding(.top, 8)
                .padding(.bottom, 16)

                // Only the card area scrolls (so it clears the keyboard when typing).
                ScrollView {
                    VStack(spacing: 16) {
                        card.padding(.horizontal, 20)
                        Button(lang.code == "ar" ? "English" : "العربية") { lang.toggle() }
                            .font(Theme.font(14, weight: .bold))
                            .foregroundStyle(Theme.gold)
                        Spacer(minLength: 16)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 4)
                }
                .scrollBounceBehavior(.basedOnSize)
            }
        }
        .preferredColorScheme(.dark)   // keeps the status bar light on the navy screen
    }

    /// A dark rounded badge that visually extends the Dynamic Island into a
    /// branded pill sitting right beneath it.
    private var islandBadge: some View {
        Text(lang.t("appName"))
            .font(Theme.font(13, weight: .bold))
            .foregroundStyle(Theme.gold)
            .padding(.horizontal, 20).padding(.vertical, 7)
            .background(Capsule().fill(Color.black))
            .overlay(Capsule().stroke(Theme.gold.opacity(0.35), lineWidth: 1))
    }

    private var card: some View {
        VStack(spacing: 16) {
            HStack(spacing: 0) {
                seg(.phone, lang.t2("بالجوال", "Phone"))
                seg(.email, lang.t2("بالبريد", "Email"))
            }
            .padding(4).background(Theme.bg).clipShape(Capsule())

            if mode == .phone { phonePane } else { emailPane }
        }
        .padding(18)
        .background(Theme.card)
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .shadow(color: .black.opacity(0.28), radius: 18, y: 8)
    }

    private func seg(_ m: Mode, _ label: String) -> some View {
        Button { withAnimation(.easeInOut(duration: 0.15)) { mode = m } } label: {
            Text(label)
                .font(Theme.font(15, weight: .bold))
                .foregroundStyle(mode == m ? .white : Theme.muted)
                .frame(maxWidth: .infinity).padding(.vertical, 10)
                .background(mode == m ? Theme.navy : Color.clear)
                .clipShape(Capsule())
        }
    }

    private var emailPane: some View {
        VStack(spacing: 14) {
            field(lang.t2("البريد الإلكتروني", "Email"), text: $email, secure: false, keyboard: .emailAddress)
            field(lang.t2("كلمة المرور", "Password"), text: $password, secure: true, keyboard: .default)
            Button(lang.t2("دخول", "Sign in")) {
                session.signIn(email: email, password: password)
            }
            .buttonStyle(PrimaryButtonStyle(fill: Theme.maroon))
            if let err = session.signInError {
                Text(err).font(Theme.font(13)).foregroundStyle(Theme.maroon)
            }
        }
    }

    @ViewBuilder
    private var phonePane: some View {
        VStack(spacing: 14) {
            if !session.codeSent {
                HStack(spacing: 8) {
                    Text("+966").font(Theme.font(16, weight: .bold)).foregroundStyle(Theme.ink)
                        .padding(.horizontal, 12).padding(.vertical, 14)
                        .background(Theme.bg).clipShape(RoundedRectangle(cornerRadius: 12))
                    field("5XXXXXXXX", text: $phone, secure: false, keyboard: .numberPad)
                }
                Button(session.sendingCode ? lang.t2("جارٍ الإرسال…", "Sending…")
                                           : lang.t2("إرسال رمز التحقق", "Send code")) {
                    session.sendCode(localPhone: phone)
                }
                .buttonStyle(PrimaryButtonStyle(fill: Theme.maroon))
                .disabled(session.sendingCode || phone.filter(\.isNumber).count < 9)
                Text(lang.t2("سيصلك رمز عبر رسالة نصية", "You'll receive a code by SMS"))
                    .font(Theme.font(12)).foregroundStyle(Theme.muted)
                    .multilineTextAlignment(.center)
            } else {
                Text(lang.t2("أدخل الرمز المُرسل إلى", "Enter the code sent to") + "\n" + Session.e164(phone))
                    .font(Theme.font(13)).foregroundStyle(Theme.muted)
                    .multilineTextAlignment(.center)
                field(lang.t2("رمز التحقق", "Verification code"), text: $code, secure: false, keyboard: .numberPad)
                Button(lang.t2("تحقّق ودخول", "Verify & sign in")) { session.confirmCode(code) }
                    .buttonStyle(PrimaryButtonStyle(fill: Theme.maroon))
                    .disabled(code.filter(\.isNumber).count < 6)
                Button(lang.t2("تغيير الرقم", "Change number")) {
                    session.resetPhoneFlow(); code = ""
                }
                .font(Theme.font(13, weight: .bold)).foregroundStyle(Theme.gold)
            }
            if let err = session.signInError {
                Text(err).font(Theme.font(13)).foregroundStyle(Theme.maroon)
            }
        }
    }

    private func field(_ placeholder: String, text: Binding<String>, secure: Bool, keyboard: UIKeyboardType) -> some View {
        Group {
            if secure { SecureField(placeholder, text: text) }
            else { TextField(placeholder, text: text) }
        }
        .textInputAutocapitalization(.never)
        .autocorrectionDisabled()
        .keyboardType(keyboard)
        .foregroundStyle(Theme.ink)                 // dark text — fixes invisible white text
        .tint(Theme.navy)
        .padding(14)
        .background(Theme.bg)
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Theme.navy.opacity(0.12), lineWidth: 1))
    }
}
