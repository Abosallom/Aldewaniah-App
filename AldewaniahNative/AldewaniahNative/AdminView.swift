//  AdminView.swift
//  Native admin panel: approve join requests, manage members. Admins only.

import SwiftUI
import UIKit

struct AdminView: View {
    @EnvironmentObject var lang: Lang
    @EnvironmentObject var session: Session
    @StateObject private var svc = AdminService()

    @State private var editing: AdminMember?
    @State private var showAdd = false

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(lang.t2("لوحة المشرف", "Admin")).font(Theme.font(17, weight: .bold))
                    .foregroundStyle(.white)
                Spacer()
                Button { showAdd = true } label: {
                    Image(systemName: "person.badge.plus").font(.system(size: 18))
                        .foregroundStyle(.white)
                }
            }
            .padding(.horizontal, 16).padding(.vertical, 12).background(Theme.navy)

            ScrollView {
                VStack(spacing: 16) {
                    if svc.loading {
                        ProgressView().padding(.top, 40)
                    } else if let e = svc.error {
                        Text(e).font(Theme.font(13)).foregroundStyle(Theme.maroon).padding(.top, 30)
                    } else {
                        MaintenanceSection(svc: svc, lang: lang)
                        GeofenceSection(svc: svc, lang: lang)
                        requestsSection
                        membersSection
                        ReportsSection(svc: svc, lang: lang)
                        GiftCodesSection(lang: lang, myUid: session.uid, myName: session.myName)
                        AttendanceLogSection(lang: lang)
                    }
                }
                .padding(16)
            }
        }
        .background(Theme.bg)
        .onAppear { svc.load(); svc.loadMaintenance(); svc.loadGeo(); svc.loadReports() }
        .sheet(item: $editing) { m in
            MemberEditSheet(member: m, lang: lang) { newName, isAdmin in
                if newName != m.name { svc.rename(m, to: newName) }
                if isAdmin != m.admin { svc.setAdmin(m, isAdmin: isAdmin) }
                editing = nil
            } onCancel: { editing = nil }
        }
        .sheet(isPresented: $showAdd) {
            MemberAddSheet(lang: lang) { phone, name, isAdmin in
                svc.add(localPhone: phone, name: name, isAdmin: isAdmin); showAdd = false
            } onCancel: { showAdd = false }
        }
    }

    private var requestsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionTitle(lang.t2("طلبات الانضمام", "Join requests"), count: svc.pending.count)
            if svc.pending.isEmpty {
                Text(lang.t2("لا توجد طلبات جديدة", "No pending requests"))
                    .font(Theme.font(13)).foregroundStyle(Theme.muted)
            }
            ForEach(svc.pending) { m in
                Card {
                    HStack {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(m.name).font(Theme.font(16, weight: .bold)).foregroundStyle(Theme.navy)
                            Text(m.phone).font(Theme.font(12)).foregroundStyle(Theme.muted)
                        }
                        Spacer()
                        Button(lang.t2("قبول", "Approve")) { svc.approve(m) }
                            .font(Theme.font(13, weight: .bold)).foregroundStyle(.white)
                            .padding(.horizontal, 14).padding(.vertical, 8)
                            .background(Theme.gold).clipShape(Capsule())
                        Button { svc.delete(m) } label: {
                            Image(systemName: "xmark").font(.system(size: 13, weight: .bold))
                                .foregroundStyle(Theme.maroon).frame(width: 32, height: 32)
                                .background(Theme.maroon.opacity(0.12)).clipShape(Circle())
                        }
                    }
                }
            }
        }
    }

    private var membersSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionTitle(lang.t2("الأعضاء", "Members"), count: svc.approved.count)
            ForEach(svc.approved) { m in
                Card {
                    HStack {
                        Text(initials(m.name)).font(Theme.font(15, weight: .bold)).foregroundStyle(.white)
                            .frame(width: 40, height: 40).background(Theme.gold).clipShape(Circle())
                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: 6) {
                                Text(m.name).font(Theme.font(15, weight: .bold)).foregroundStyle(Theme.navy)
                                if m.admin {
                                    Text(lang.t2("مشرف", "Admin")).font(Theme.font(10, weight: .bold))
                                        .foregroundStyle(Theme.gold).padding(.horizontal, 7).padding(.vertical, 2)
                                        .background(Theme.gold.opacity(0.15)).clipShape(Capsule())
                                }
                            }
                            Text(m.phone).font(Theme.font(12)).foregroundStyle(Theme.muted)
                        }
                        Spacer()
                        Button { editing = m } label: {
                            Image(systemName: "square.and.pencil").font(.system(size: 16))
                                .foregroundStyle(Theme.navy)
                        }
                    }
                }
            }
        }
    }

    private func sectionTitle(_ t: String, count: Int) -> some View {
        HStack {
            Text(t).font(Theme.font(15, weight: .bold)).foregroundStyle(Theme.text)
            Text("\(count)").font(Theme.font(12, weight: .bold)).foregroundStyle(Theme.muted)
                .padding(.horizontal, 8).padding(.vertical, 2)
                .background(Theme.muted.opacity(0.12)).clipShape(Capsule())
            Spacer()
        }
    }

    private func initials(_ name: String) -> String {
        let p = name.split(separator: " ")
        return ((p.first.map { String($0.prefix(1)) } ?? "") +
                (p.dropFirst().first.map { String($0.prefix(1)) } ?? "")).uppercased()
    }
}

// MARK: - Edit / Add sheets

private struct MemberEditSheet: View {
    let member: AdminMember
    let lang: Lang
    let onSave: (String, Bool) -> Void
    let onCancel: () -> Void
    @State private var name: String
    @State private var isAdmin: Bool

    init(member: AdminMember, lang: Lang, onSave: @escaping (String, Bool) -> Void, onCancel: @escaping () -> Void) {
        self.member = member; self.lang = lang; self.onSave = onSave; self.onCancel = onCancel
        _name = State(initialValue: member.name); _isAdmin = State(initialValue: member.admin)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section(lang.t2("الاسم", "Name")) {
                    TextField(lang.t2("الاسم", "Name"), text: $name)
                }
                Section {
                    Toggle(lang.t2("مشرف", "Admin"), isOn: $isAdmin)
                }
                Section {
                    Text(member.phone).foregroundStyle(Theme.muted)
                }
            }
            .navigationTitle(lang.t2("تعديل العضو", "Edit member"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(lang.t2("إلغاء", "Cancel"), action: onCancel)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(lang.t2("حفظ", "Save")) { onSave(name.trimmingCharacters(in: .whitespaces), isAdmin) }
                        .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
    }
}

// MARK: - Maintenance

private struct MaintenanceSection: View {
    @ObservedObject var svc: AdminService
    let lang: Lang
    @State private var message = ""
    @State private var minutes = ""
    @State private var loadedOnce = false
    @State private var saved = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(lang.t2("الصيانة / الإيقاف المؤقت", "Maintenance / pause"))
                .font(Theme.font(15, weight: .bold)).foregroundStyle(Theme.text)
            Card {
                HStack {
                    Circle().fill(svc.paused ? Theme.maroon : Color.green).frame(width: 10, height: 10)
                    Text(svc.paused ? lang.t2("التطبيق متوقف ⛔", "App is paused ⛔")
                                    : lang.t2("التطبيق يعمل ✓", "App is running ✓"))
                        .font(Theme.font(15, weight: .bold))
                        .foregroundStyle(svc.paused ? Theme.maroon : Theme.navy)
                    Spacer()
                }
                TextField(lang.t2("رسالة تظهر للأعضاء", "Message shown to members"), text: $message)
                    .font(Theme.font(14)).padding(12).background(Theme.bg)
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                TextField(lang.t2("المدة بالدقائق (اختياري)", "Duration in minutes (optional)"), text: $minutes)
                    .keyboardType(.numberPad)
                    .font(Theme.font(14)).padding(12).background(Theme.bg)
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                HStack(spacing: 10) {
                    Button(lang.t2("إيقاف مؤقت", "Pause")) {
                        svc.saveMaintenance(paused: true, message: message, minutes: Int(minutes) ?? 0)
                        saved = true
                    }
                    .buttonStyle(PrimaryButtonStyle(fill: Theme.maroon))
                    Button(lang.t2("تشغيل", "Resume")) {
                        svc.saveMaintenance(paused: false, message: message, minutes: 0)
                        saved = true
                    }
                    .buttonStyle(PrimaryButtonStyle(fill: Theme.navy))
                }
                if saved {
                    Text(lang.t2("تم الحفظ ✓", "Saved ✓")).font(Theme.font(12)).foregroundStyle(Theme.gold)
                }
            }
        }
        .onChange(of: svc.pauseMessage) { m in if !loadedOnce { message = m; loadedOnce = true } }
    }
}

// MARK: - Geofence

private struct GeofenceSection: View {
    @ObservedObject var svc: AdminService
    let lang: Lang
    @State private var enabled = false
    @State private var radius = "100"
    @State private var label = ""
    @State private var lat = ""
    @State private var lng = ""
    @State private var loadedOnce = false
    @State private var saved = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(lang.t2("موقع تسجيل الحضور", "Check-in location"))
                .font(Theme.font(15, weight: .bold)).foregroundStyle(Theme.text)
            Card {
                Toggle(lang.t2("تفعيل النطاق الجغرافي", "Require being at the location"), isOn: $enabled)
                    .font(Theme.font(14)).tint(Theme.gold)
                HStack(spacing: 8) {
                    field("lat", $lat); field("lng", $lng)
                }
                HStack(spacing: 8) {
                    field(lang.t2("النطاق (متر)", "Radius (m)"), $radius, number: true)
                    field(lang.t2("الاسم", "Label"), $label)
                }
                Button(lang.t2("📍 استخدم موقعي الحالي", "📍 Use my current location")) {
                    svc.useCurrentLocation { la, ln in
                        lat = String(format: "%.6f", la); lng = String(format: "%.6f", ln)
                    }
                }
                .font(Theme.font(13, weight: .bold)).foregroundStyle(Theme.navy)
                Button(lang.t2("حفظ", "Save")) {
                    svc.saveGeo(enabled: enabled, radius: Int(radius) ?? 100, label: label,
                                lat: Double(lat), lng: Double(lng))
                    saved = true
                }
                .buttonStyle(PrimaryButtonStyle(fill: Theme.navy))
                if saved {
                    Text(lang.t2("تم الحفظ ✓", "Saved ✓")).font(Theme.font(12)).foregroundStyle(Theme.gold)
                }
            }
        }
        .onChange(of: svc.geoLabel) { _ in syncFromService() }
        .onAppear { syncFromService() }
    }

    private func syncFromService() {
        guard !loadedOnce else { return }
        loadedOnce = true
        enabled = svc.geoEnabled
        radius = String(svc.geoRadius)
        label = svc.geoLabel
        if let la = svc.geoLat { lat = String(la) }
        if let ln = svc.geoLng { lng = String(ln) }
    }

    private func field(_ ph: String, _ text: Binding<String>, number: Bool = false) -> some View {
        TextField(ph, text: text)
            .keyboardType(number ? .numbersAndPunctuation : .default)
            .font(Theme.font(14)).padding(12).background(Theme.bg)
            .clipShape(RoundedRectangle(cornerRadius: 10))
    }
}

// MARK: - Reports

private struct ReportsSection: View {
    @ObservedObject var svc: AdminService
    let lang: Lang

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(lang.t2("البلاغات", "Reports")).font(Theme.font(15, weight: .bold)).foregroundStyle(Theme.text)
                Text("\(svc.reports.count)").font(Theme.font(12, weight: .bold)).foregroundStyle(Theme.muted)
                    .padding(.horizontal, 8).padding(.vertical, 2)
                    .background(Theme.muted.opacity(0.12)).clipShape(Capsule())
                Spacer()
            }
            if svc.reports.isEmpty {
                Text(lang.t2("لا توجد بلاغات", "No reports")).font(Theme.font(13)).foregroundStyle(Theme.muted)
            }
            ForEach(svc.reports) { r in
                Card {
                    HStack(alignment: .top) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text((r.kind == "profile" ? "👤 " : "💬 ") + r.targetName)
                                .font(Theme.font(15, weight: .bold)).foregroundStyle(Theme.navy)
                            Text(lang.t2("من", "by") + " \(r.by)" + (r.at.map { " · " + fmt($0) } ?? ""))
                                .font(Theme.font(12)).foregroundStyle(Theme.muted)
                            if !r.reason.isEmpty {
                                Text(r.reason).font(Theme.font(13)).foregroundStyle(Theme.text)
                            }
                        }
                        Spacer()
                        Button { svc.deleteReport(r) } label: {
                            Image(systemName: "xmark").font(.system(size: 13, weight: .bold))
                                .foregroundStyle(Theme.maroon).frame(width: 30, height: 30)
                                .background(Theme.maroon.opacity(0.12)).clipShape(Circle())
                        }
                    }
                }
            }
        }
    }

    private func fmt(_ d: Date) -> String { Fmt.dMonthHM.string(from: d) }
}

// MARK: - Gift codes

private struct GiftCodesSection: View {
    let lang: Lang
    let myUid: String
    let myName: String
    @StateObject private var svc = GiftService()
    @State private var templateDraft = ""
    @State private var importDraft = ""
    @State private var loadedTemplate = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(lang.t2("أكواد الهدايا", "Gift codes")).font(Theme.font(15, weight: .bold)).foregroundStyle(Theme.text)

            // Editable message template
            Card {
                Text(lang.t2("الرسالة المرفقة مع الكود", "Message sent with the code"))
                    .font(Theme.font(13, weight: .bold)).foregroundStyle(Theme.navy)
                    .frame(maxWidth: .infinity, alignment: .leading)
                TextField("", text: $templateDraft, axis: .vertical)
                    .font(Theme.font(13)).padding(10).frame(minHeight: 70, alignment: .top)
                    .background(Theme.bg).clipShape(RoundedRectangle(cornerRadius: 10))
                Button(lang.t2("حفظ الرسالة", "Save message")) { svc.saveTemplate(templateDraft); Haptics.success() }
                    .font(Theme.font(13, weight: .bold)).foregroundStyle(.white)
                    .padding(.horizontal, 16).padding(.vertical, 8).background(Theme.navy).clipShape(Capsule())
            }

            // Import codes
            Card {
                Text(lang.t2("استيراد أكواد (سطر لكل كود)", "Import codes (one per line)"))
                    .font(Theme.font(13, weight: .bold)).foregroundStyle(Theme.navy)
                    .frame(maxWidth: .infinity, alignment: .leading)
                TextField("CODE1\nCODE2…", text: $importDraft, axis: .vertical)
                    .font(Theme.font(13, weight: .bold)).padding(10).frame(minHeight: 60, alignment: .top)
                    .background(Theme.bg).clipShape(RoundedRectangle(cornerRadius: 10))
                    .autocorrectionDisabled().textInputAutocapitalization(.characters)
                Button(lang.t2("استيراد", "Import")) { svc.importCodes(importDraft); importDraft = ""; Haptics.success() }
                    .font(Theme.font(13, weight: .bold)).foregroundStyle(.white)
                    .padding(.horizontal, 16).padding(.vertical, 8).background(Theme.gold).clipShape(Capsule())
            }

            // Distribute
            if !svc.available.isEmpty {
                Button {
                    svc.distribute(myUid: myUid, myName: myName); Haptics.medium()
                } label: {
                    Text((svc.working ? "… " : "🎁 ") + lang.t2("توزيع على الأعضاء", "Distribute to members")
                         + " (\(svc.available.count))")
                }
                .buttonStyle(BouncyButtonStyle(fill: Theme.maroon))
                .disabled(svc.working)
            }
            if let s = svc.status { Text(s).font(Theme.font(12)).foregroundStyle(Theme.gold) }

            // Counts
            HStack(spacing: 10) {
                pill(lang.t2("متاح", "Available"), svc.available.count, Theme.gold)
                pill(lang.t2("موزّع", "Assigned"), svc.assigned.count, Theme.navy)
            }

            // Assigned list (withdraw)
            ForEach(svc.assigned) { c in
                Card {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(c.toName ?? "—").font(Theme.font(14, weight: .bold)).foregroundStyle(Theme.navy)
                            Text(c.code).font(Theme.font(12)).foregroundStyle(Theme.muted)
                        }
                        Spacer()
                        Button(lang.t2("سحب", "Withdraw")) { svc.withdraw(c, myUid: myUid); Haptics.warning() }
                            .font(Theme.font(12, weight: .bold)).foregroundStyle(Theme.maroon)
                            .padding(.horizontal, 12).padding(.vertical, 6)
                            .background(Theme.maroon.opacity(0.12)).clipShape(Capsule())
                    }
                }
            }

            // Available list (copy / delete)
            ForEach(svc.available) { c in
                Card {
                    HStack {
                        Text(c.code).font(Theme.font(14, weight: .bold)).foregroundStyle(Theme.navy)
                        Spacer()
                        Button { UIPasteboard.general.string = c.code; Haptics.tap() } label: {
                            Image(systemName: "doc.on.doc").foregroundStyle(Theme.navy)
                        }
                        Button { svc.delete(c.id); Haptics.warning() } label: {
                            Image(systemName: "trash").foregroundStyle(Theme.maroon)
                        }
                    }
                }
            }
        }
        .onAppear {
            svc.load()
        }
        .onChange(of: svc.template) { t in if !loadedTemplate { templateDraft = t; loadedTemplate = true } }
    }

    private func pill(_ label: String, _ n: Int, _ color: Color) -> some View {
        HStack(spacing: 6) {
            Text("\(n)").font(Theme.font(15, weight: .bold)).foregroundStyle(color)
            Text(label).font(Theme.font(12)).foregroundStyle(Theme.muted)
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
        .background(color.opacity(0.1)).clipShape(Capsule())
    }
}

private struct MemberAddSheet: View {
    let lang: Lang
    let onAdd: (String, String, Bool) -> Void
    let onCancel: () -> Void
    @State private var phone = ""
    @State private var name = ""
    @State private var isAdmin = false

    var body: some View {
        NavigationStack {
            Form {
                Section(lang.t2("رقم الجوال", "Mobile number")) {
                    TextField("05XXXXXXXX", text: $phone).keyboardType(.phonePad)
                }
                Section(lang.t2("الاسم", "Name")) {
                    TextField(lang.t2("الاسم", "Name"), text: $name)
                }
                Section { Toggle(lang.t2("مشرف", "Admin"), isOn: $isAdmin) }
            }
            .navigationTitle(lang.t2("إضافة عضو", "Add member"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(lang.t2("إلغاء", "Cancel"), action: onCancel)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(lang.t2("إضافة", "Add")) {
                        onAdd(phone.trimmingCharacters(in: .whitespaces), name.trimmingCharacters(in: .whitespaces), isAdmin)
                    }
                    .disabled(phone.filter(\.isNumber).count < 9 || name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
    }
}
