//  TimesView.swift
//  Native Times — live clock, Umm al-Qura (Hijri) + Gregorian date, prayer times
//  (Aladhan API, method 4 = Umm Al-Qura, cached), and a dynamic Qibla compass.
//  Mirrors js/modules/times.js.

import SwiftUI
import Combine
import CoreLocation

struct PrayerCity: Identifiable, Hashable {
    let id: String, ar: String, en: String, city: String, country: String
    let lat: Double, lon: Double
}

enum Prayers {
    static let cities: [PrayerCity] = [
        .init(id: "makkah", ar: "مكة المكرمة", en: "Makkah", city: "Makkah", country: "Saudi Arabia", lat: 21.3891, lon: 39.8579),
        .init(id: "madinah", ar: "المدينة المنورة", en: "Madinah", city: "Medina", country: "Saudi Arabia", lat: 24.4686, lon: 39.6142),
        .init(id: "riyadh", ar: "الرياض", en: "Riyadh", city: "Riyadh", country: "Saudi Arabia", lat: 24.7136, lon: 46.6753),
        .init(id: "jeddah", ar: "جدة", en: "Jeddah", city: "Jeddah", country: "Saudi Arabia", lat: 21.4858, lon: 39.1925),
        .init(id: "dammam", ar: "الدمام", en: "Dammam", city: "Dammam", country: "Saudi Arabia", lat: 26.4207, lon: 50.0888),
        .init(id: "khobar", ar: "الخبر", en: "Khobar", city: "Khobar", country: "Saudi Arabia", lat: 26.2794, lon: 50.2083),
        .init(id: "buraidah", ar: "بريدة", en: "Buraidah", city: "Buraidah", country: "Saudi Arabia", lat: 26.3260, lon: 43.9750),
        .init(id: "taif", ar: "الطائف", en: "Taif", city: "Taif", country: "Saudi Arabia", lat: 21.2854, lon: 40.4243),
        .init(id: "abha", ar: "أبها", en: "Abha", city: "Abha", country: "Saudi Arabia", lat: 18.2169, lon: 42.5053),
        .init(id: "tabuk", ar: "تبوك", en: "Tabuk", city: "Tabuk", country: "Saudi Arabia", lat: 28.3838, lon: 36.5550),
        .init(id: "hail", ar: "حائل", en: "Hail", city: "Hail", country: "Saudi Arabia", lat: 27.5114, lon: 41.7208),
        .init(id: "kuwait", ar: "الكويت", en: "Kuwait City", city: "Kuwait City", country: "Kuwait", lat: 29.3759, lon: 47.9774),
        .init(id: "doha", ar: "الدوحة", en: "Doha", city: "Doha", country: "Qatar", lat: 25.2854, lon: 51.5310),
        .init(id: "manama", ar: "المنامة", en: "Manama", city: "Manama", country: "Bahrain", lat: 26.2285, lon: 50.5860),
        .init(id: "dubai", ar: "دبي", en: "Dubai", city: "Dubai", country: "United Arab Emirates", lat: 25.2048, lon: 55.2708)
    ]
    static let order = ["Fajr", "Sunrise", "Dhuhr", "Asr", "Maghrib", "Isha"]
    static let nextOrder = ["Fajr", "Dhuhr", "Asr", "Maghrib", "Isha"]
    static func label(_ k: String, ar: Bool) -> String {
        let m: [String: (String, String)] = [
            "Fajr": ("الفجر", "Fajr"), "Sunrise": ("الشروق", "Sunrise"), "Dhuhr": ("الظهر", "Dhuhr"),
            "Asr": ("العصر", "Asr"), "Maghrib": ("المغرب", "Maghrib"), "Isha": ("العشاء", "Isha")]
        let v = m[k] ?? (k, k); return ar ? v.0 : v.1
    }
    static let kaaba = (lat: 21.4225, lon: 39.8262)
    static func qibla(_ lat: Double, _ lon: Double) -> Double {
        let f1 = lat * .pi/180, f2 = kaaba.lat * .pi/180, dL = (kaaba.lon - lon) * .pi/180
        let y = sin(dL), x = cos(f1)*tan(f2) - sin(f1)*cos(dL)
        return (atan2(y, x) * 180 / .pi + 360).truncatingRemainder(dividingBy: 360)
    }
}

/// Live device heading for the compass (works on a real device; static in sim).
final class HeadingVM: NSObject, ObservableObject, CLLocationManagerDelegate {
    private let mgr = CLLocationManager()
    @Published var heading: Double?
    @Published var active = false

    func enable() {
        mgr.delegate = self
        mgr.requestWhenInUseAuthorization()
        if CLLocationManager.headingAvailable() { mgr.startUpdatingHeading(); active = true }
    }
    func locationManager(_ m: CLLocationManager, didUpdateHeading h: CLHeading) {
        let v = h.trueHeading >= 0 ? h.trueHeading : h.magneticHeading
        DispatchQueue.main.async { self.heading = v }
    }
    deinit { mgr.stopUpdatingHeading() }
}

final class TimesVM: ObservableObject {
    @Published var cityId: String { didSet { UserDefaults.standard.set(cityId, forKey: "aldewaniah.prayerCity"); load() } }
    @Published var timings: [String: String] = [:]
    @Published var loadError = false

    init() {
        cityId = UserDefaults.standard.string(forKey: "aldewaniah.prayerCity") ?? "riyadh"
    }
    var city: PrayerCity { Prayers.cities.first { $0.id == cityId } ?? Prayers.cities[2] }

    func load() {
        loadError = false
        // cached first
        if let data = UserDefaults.standard.dictionary(forKey: "aldewaniah.prayer." + cityId) as? [String: String] {
            timings = data
        }
        let c = city
        let s = "https://api.aladhan.com/v1/timingsByCity?city=\(c.city)&country=\(c.country)&method=4"
        guard let url = URL(string: s.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? s) else { return }
        URLSession.shared.dataTask(with: url) { [weak self] data, _, _ in
            guard let self else { return }
            guard let data,
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let d = json["data"] as? [String: Any],
                  let t = d["timings"] as? [String: String] else {
                DispatchQueue.main.async { if self.timings.isEmpty { self.loadError = true } }
                return
            }
            UserDefaults.standard.set(t, forKey: "aldewaniah.prayer." + self.cityId)
            DispatchQueue.main.async { self.timings = t; self.loadError = false }
        }.resume()
    }

    func nextKey() -> String? {
        guard !timings.isEmpty else { return nil }
        let f = DateFormatter(); f.dateFormat = "HH:mm"; f.timeZone = TimeZone(identifier: "Asia/Riyadh")
        let now = Calendar.current.dateComponents([.hour, .minute], from: Date())
        let nowMin = (now.hour ?? 0) * 60 + (now.minute ?? 0)
        func mins(_ s: String) -> Int { let p = s.split(separator: ":"); return (Int(p.first ?? "0") ?? 0)*60 + (Int(p.dropFirst().first ?? "0") ?? 0) }
        return Prayers.nextOrder.first { mins(timings[$0] ?? "0:0") > nowMin } ?? "Fajr"
    }
}

struct TimesView: View {
    @EnvironmentObject var lang: Lang
    @StateObject private var vm = TimesVM()
    @StateObject private var head = HeadingVM()

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                cityPicker
                clockCard
                prayerCard
                qiblaCard
            }
            .padding(16)
        }
        .background(Theme.bg)
        .navigationTitle(lang.t2("الأوقات", "Times"))
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { vm.load() }
    }

    private var cityPicker: some View {
        Card {
            HStack {
                Text(lang.t2("المدينة", "City")).font(Theme.font(15, weight: .bold)).foregroundStyle(Theme.navy)
                Spacer()
                Picker("", selection: $vm.cityId) {
                    ForEach(Prayers.cities) { c in
                        Text(lang.code == "ar" ? c.ar : c.en).tag(c.id)
                    }
                }
                .tint(Theme.gold)
            }
        }
    }

    private var clockCard: some View {
        TimelineView(.periodic(from: .now, by: 1)) { ctx in
            Card {
                Text(fmt(ctx.date, style: .time)).font(Theme.font(34, weight: .bold)).foregroundStyle(Theme.navy)
                Text(fmt(ctx.date, style: .hijri)).font(Theme.font(15, weight: .bold)).foregroundStyle(Theme.gold)
                Text(fmt(ctx.date, style: .greg)).font(Theme.font(13)).foregroundStyle(Theme.muted)
            }
        }
    }

    enum FStyle { case time, hijri, greg }
    private static var fmtCache: [String: DateFormatter] = [:]
    private func fmt(_ date: Date, style: FStyle) -> String {
        let ar = lang.code == "ar"
        let key = "\(style)|\(ar)"
        if let cached = Self.fmtCache[key] { return cached.string(from: date) }
        let f = DateFormatter()
        f.timeZone = TimeZone(identifier: "Asia/Riyadh")
        switch style {
        case .time:
            f.locale = Locale(identifier: ar ? "ar-SA" : "en-GB"); f.dateFormat = "hh:mm:ss a"
        case .hijri:
            f.calendar = Calendar(identifier: .islamicUmmAlQura)
            f.locale = Locale(identifier: ar ? "ar-SA" : "en-US")
            f.dateFormat = "EEEE d MMMM yyyy"
        case .greg:
            f.locale = Locale(identifier: ar ? "ar" : "en-GB"); f.dateFormat = "EEEE d MMMM yyyy"
        }
        Self.fmtCache[key] = f
        return f.string(from: date)
    }

    private var prayerCard: some View {
        Card {
            if vm.timings.isEmpty {
                Text(vm.loadError ? lang.t2("تعذّر تحميل مواقيت الصلاة (تحقق من الاتصال)", "Couldn't load prayer times (check connection)")
                                  : lang.t2("جارٍ تحميل المواقيت…", "Loading times…"))
                    .font(Theme.font(13)).foregroundStyle(Theme.muted).padding(.vertical, 6)
            } else {
                let next = vm.nextKey()
                ForEach(Prayers.order, id: \.self) { k in
                    let isNext = k == next
                    HStack {
                        Text(Prayers.label(k, ar: lang.code == "ar"))
                            .font(Theme.font(15, weight: isNext ? .bold : .regular))
                            .foregroundStyle(isNext ? Theme.gold : Theme.text)
                        Spacer()
                        Text(to12(vm.timings[k] ?? ""))
                            .font(Theme.font(15, weight: isNext ? .bold : .regular))
                            .foregroundStyle(isNext ? Theme.gold : Theme.navy)
                    }
                    .padding(.vertical, 7)
                    .padding(.horizontal, 10)
                    .background(isNext ? Theme.gold.opacity(0.12) : Color.clear)
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                }
            }
        }
    }

    private func to12(_ hhmm: String) -> String {
        let p = hhmm.split(separator: ":"); guard let h = Int(p.first ?? "0") else { return hhmm }
        let m = p.dropFirst().first.map(String.init) ?? "00"
        let ar = lang.code == "ar"
        let ap = h < 12 ? (ar ? "ص" : "AM") : (ar ? "م" : "PM")
        var hh = h % 12; if hh == 0 { hh = 12 }
        return "\(hh):\(m) \(ap)"
    }

    private var qiblaCard: some View {
        let q = Prayers.qibla(vm.city.lat, vm.city.lon)
        let heading = head.heading
        let rel = heading == nil ? q : q - heading!
        let aligned = heading != nil && abs(norm180(rel)) <= 7
        return Card {
            Text(lang.t2("القبلة", "Qibla")).font(Theme.font(16, weight: .bold)).foregroundStyle(Theme.navy)
            ZStack {
                Circle().fill(Theme.bg).overlay(Circle().stroke(Theme.navy.opacity(0.15), lineWidth: 2))
                // N/E/S/W rose (counter-rotates with heading)
                ForEach(Array(["N": 0.0, "E": 90.0, "S": 180.0, "W": 270.0].sorted(by: { $0.value < $1.value })), id: \.key) { pair in
                    Text(pair.key).font(Theme.font(12, weight: .bold)).foregroundStyle(Theme.muted)
                        .offset(y: -95)
                        .rotationEffect(.degrees(pair.value))
                }
                .rotationEffect(.degrees(heading == nil ? 0 : -heading!))
                // Kaaba needle
                Image(systemName: "location.north.fill")
                    .font(.system(size: 40)).foregroundStyle(aligned ? Color(hex: "2e7d5b") : Theme.maroon)
                    .rotationEffect(.degrees(rel))
                Circle().fill(Theme.gold).frame(width: 16, height: 16)
            }
            .frame(width: 220, height: 220)
            .padding(.vertical, 4)

            Text("\(lang.t2("القبلة", "Qibla")) \(Int(q))° \(lang.t2("من الشمال", "from North"))"
                 + (heading != nil ? "  •  \(lang.t2("اتجاهك", "Heading")) \(Int((heading!).truncatingRemainder(dividingBy: 360)))°" : ""))
                .font(Theme.font(12)).foregroundStyle(Theme.muted).multilineTextAlignment(.center)

            if aligned {
                Text("🕋 " + lang.t2("أنت متجه نحو القبلة", "You are facing the Qibla") + " ✓")
                    .font(Theme.font(13, weight: .bold)).foregroundStyle(Color(hex: "2e7d5b"))
            }
            if !head.active {
                Button("🧭 " + lang.t2("تفعيل البوصلة", "Enable compass")) { head.enable() }
                    .buttonStyle(PrimaryButtonStyle(fill: Theme.navy))
            }
        }
    }

    private func norm180(_ a: Double) -> Double {
        var x = a.truncatingRemainder(dividingBy: 360); if x < 0 { x += 360 }
        return x > 180 ? x - 360 : x
    }
}
