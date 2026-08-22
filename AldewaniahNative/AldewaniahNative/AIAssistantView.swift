//  AIAssistantView.swift
//  Native "مساعد الديوانية" — members-only assistant backed by the same Cloudflare
//  AI Worker as the web app. POST /chat { messages:[{role,content}] } -> { reply }.
//  Also lets a member send an improvement suggestion to admins (`suggestions`).

import SwiftUI
import Combine
import FirebaseAuth
import FirebaseFirestore

private struct AIMessage: Identifiable {
    let id = UUID()
    let role: String   // "user" | "assistant"
    let content: String
}

@MainActor
private final class AIService: ObservableObject {
    @Published var messages: [AIMessage] = []
    @Published var thinking = false

    static let worker = "https://aldewaniah-ai.mulhaqdb.workers.dev"
    private let db = Firestore.firestore()

    private func token() async -> String? {
        await withCheckedContinuation { c in
            guard let u = Auth.auth().currentUser else { return c.resume(returning: nil) }
            u.getIDToken { t, _ in c.resume(returning: t) }
        }
    }

    func send(_ text: String, fail: String) {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty, !thinking else { return }
        messages.append(AIMessage(role: "user", content: t))
        thinking = true
        Task {
            defer { thinking = false }
            // Cap history so the request payload can't grow unbounded.
            let payload = messages.suffix(16).map { ["role": $0.role, "content": $0.content] }
            guard let tk = await token(), let url = URL(string: "\(Self.worker)/chat") else {
                messages.append(AIMessage(role: "assistant", content: fail)); return
            }
            var req = URLRequest(url: url); req.httpMethod = "POST"
            req.setValue("Bearer \(tk)", forHTTPHeaderField: "Authorization")
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = try? JSONSerialization.data(withJSONObject: ["messages": payload])
            guard let (data, resp) = try? await URLSession.shared.data(for: req),
                  (resp as? HTTPURLResponse)?.statusCode == 200,
                  let j = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let reply = j["reply"] as? String, !reply.isEmpty else {
                messages.append(AIMessage(role: "assistant", content: fail)); return
            }
            messages.append(AIMessage(role: "assistant", content: reply))
        }
    }

    func sendSuggestion(_ text: String, name: String, phone: String) {
        db.collection("suggestions").addDocument(data: [
            "text": text, "name": name, "phone": phone, "at": FieldValue.serverTimestamp()])
    }
}

struct AIAssistantView: View {
    @EnvironmentObject var session: Session
    @EnvironmentObject var lang: Lang
    @Environment(\.dismiss) private var dismiss
    @StateObject private var svc = AIService()
    @State private var draft = ""
    @State private var showSuggest = false
    @State private var suggestText = ""

    var body: some View {
        VStack(spacing: 0) {
            header
            messages
            suggestButton
            inputBar
        }
        .background(Theme.bg)
        .sheet(isPresented: $showSuggest) { suggestSheet }
    }

    private var header: some View {
        HStack(spacing: 12) {
            // Same mark as the launcher, so the sheet is recognisably the
            // thing that was just tapped.
            AssistantMark().foregroundStyle(Theme.gold).frame(width: 22, height: 22)
            VStack(alignment: .leading, spacing: 1) {
                Text(lang.t2("مساعد الديوانية", "Dewaniah Assistant"))
                    .font(Theme.font(16, weight: .bold)).foregroundStyle(.white)
                Text(lang.t2("اسألني عن التطبيق أو أي شيء", "Ask me about the app or anything"))
                    .font(Theme.font(11)).foregroundStyle(Theme.cream.opacity(0.8))
            }
            Spacer()
            Button { dismiss() } label: {
                Image(systemName: "xmark.circle.fill").font(.system(size: 24)).foregroundStyle(.white.opacity(0.8))
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 14).background(Theme.navy)
    }

    private var messages: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 8) {
                    bubble(role: "assistant", text: lang.t2("حياك الله! كيف أقدر أساعدك؟", "Hi! How can I help you?"))
                    ForEach(svc.messages) { m in bubble(role: m.role, text: m.content).id(m.id) }
                    if svc.thinking {
                        HStack { bubble(role: "assistant", text: lang.t2("يكتب…", "typing…")); Spacer() }
                    }
                    Color.clear.frame(height: 1).id("B")
                }
                .padding(14)
            }
            .onChange(of: svc.messages.count) { _ in withAnimation { proxy.scrollTo("B", anchor: .bottom) } }
        }
    }

    private func bubble(role: String, text: String) -> some View {
        let mine = role == "user"
        return HStack {
            if mine { Spacer(minLength: 40) }
            Text(text).font(Theme.font(15)).foregroundStyle(mine ? .white : Theme.text)
                .padding(.horizontal, 14).padding(.vertical, 10)
                .background(mine ? Theme.navy : Theme.card)
                .clipShape(RoundedRectangle(cornerRadius: 16))
            if !mine { Spacer(minLength: 40) }
        }
    }

    private var suggestButton: some View {
        Button { showSuggest = true } label: {
            Text(lang.t2("💡 اقتراح للمشرف", "💡 Suggest to admin"))
                .font(Theme.font(13, weight: .bold)).foregroundStyle(Theme.navy)
                .frame(maxWidth: .infinity).padding(.vertical, 10)
                .background(Theme.gold.opacity(0.18)).clipShape(Capsule())
        }
        .padding(.horizontal, 14).padding(.bottom, 4)
    }

    private var inputBar: some View {
        HStack(spacing: 8) {
            TextField(lang.t2("اكتب سؤالك…", "Type your question…"), text: $draft, axis: .vertical)
                .font(Theme.font(15)).foregroundStyle(Theme.text)
                .padding(.horizontal, 14).padding(.vertical, 9)
                .background(Theme.card).clipShape(Capsule()).lineLimit(1...4)
            Button {
                svc.send(draft, fail: lang.t2("تعذّر الوصول للمساعد، حاول لاحقًا", "Couldn't reach the assistant, try later"))
                draft = ""; Haptics.tap()
            } label: {
                Image(systemName: "arrow.up").font(.system(size: 18, weight: .bold)).foregroundStyle(.white)
                    .frame(width: 38, height: 38).background(Theme.gold).clipShape(Circle())
            }
            .disabled(draft.trimmingCharacters(in: .whitespaces).isEmpty || svc.thinking)
        }
        .padding(.horizontal, 10).padding(.vertical, 8).background(Theme.bg)
    }

    private var suggestSheet: some View {
        NavigationStack {
            VStack(spacing: 14) {
                TextField(lang.t2("اكتب اقتراحك لتحسين التطبيق…", "Write your improvement idea…"),
                          text: $suggestText, axis: .vertical)
                    .font(Theme.font(15)).padding(12).frame(minHeight: 120, alignment: .top)
                    .background(Theme.card).clipShape(RoundedRectangle(cornerRadius: 12))
                Spacer()
            }
            .padding(16).background(Theme.bg)
            .navigationTitle(lang.t2("اقتراح للمشرف", "Suggest to admin"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(lang.t2("إلغاء", "Cancel")) { showSuggest = false }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(lang.t2("إرسال", "Send")) {
                        svc.sendSuggestion(suggestText.trimmingCharacters(in: .whitespaces),
                                           name: session.myName, phone: session.member?.phone ?? "")
                        suggestText = ""; showSuggest = false; Haptics.success()
                    }
                    .disabled(suggestText.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
    }
}
