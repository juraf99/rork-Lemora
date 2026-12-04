import StoreKit
import SwiftUI

// Onboarding v3 (spec: claude/lemora-onboarding-v3-spec.md, mockup artifact Q1EwFw2UrkvdBLqL6nhg6F).
// ZIP → finding stores → your stores → cooking for → kitchen → budget → goals → diet → allergies → dislikes →
// referral code → thanks → notifications → building → savings → plan → locked app (hard paywall gate).

// MARK: - Brand bar (waving Zesty + wordmark, never the app icon)

struct OB3BrandBar: View {
    @Environment(OnboardingModel.self) private var m

    var body: some View {
        if OB3AdBadge.visible(m) {
            OB3AdBrand()
        } else {
            HStack(spacing: 8) {
                OBArt.image("ob3_wave").resizable().scaledToFit().frame(width: 34, height: 34)
                LemoraWordmark(size: 22, color: OB.ink)
                Spacer(minLength: 0)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(verbatim: "Lemora"))
        }
    }
}

// MARK: - Model helpers

struct OB3StoreChoice: Hashable { let name: String; let logo: String? }

extension OnboardingModel {
    var pantrySavings: Double {
        let picked = a.pantry ?? []
        return OB3Kitchen.items.filter { picked.contains($0.id) }.reduce(0) { $0 + $1.price }
    }

    func togglePantry(_ id: String) {
        var picked = a.pantry ?? []
        if picked.contains(id) { picked.removeAll { $0 == id } } else { picked.append(id) }
        a.pantry = picked
        react()
    }

    /// The stores found at this ZIP / postal code, the ones Lemora reads flyers for first.
    var storeChoices: [OB3StoreChoice] {
        var seen = Set<String>()
        var out: [OB3StoreChoice] = []
        func add(_ name: String, _ logo: String?) {
            let id = Self.storeId(name)
            guard !seen.contains(id) else { return }
            seen.insert(id)
            out.append(OB3StoreChoice(name: name, logo: logo))
        }
        if !nearbyStores.isEmpty {
            for s in nearbyStores where s.covered { add(s.name, s.logo) }
            for s in nearbyStores where !s.covered { add(s.name, s.logo) }
        } else if let loc = currentLocation {
            for name in loc.chains { add(name, nil) }
            for name in OBData.storesMore[a.country]?[loc.key] ?? [] { add(name, nil) }
        }
        return out
    }

    /// Preselects the main stores near the code, so most people just tap Continue. If the live lookup was not back
    /// yet, the regional list is used and replaced once, when the real stores arrive.
    func preselectNearbyStores() {
        let code = currentLocation?.postal ?? a.postal
        if !a.stores.isEmpty {
            if a.locMode == "v3:\(code)" { return }
            if a.locMode == "v3f:\(code)" && nearbyStores.isEmpty { return }
        }
        let covered = nearbyStores.filter(\.covered).map(\.name)
        let names: [String]
        if !covered.isEmpty {
            names = Array(covered.prefix(8))
        } else if !nearbyStores.isEmpty {
            names = Array(nearbyStores.prefix(7).map(\.name))
        } else {
            names = Array((currentLocation?.chains ?? []).prefix(7))
        }
        if !names.isEmpty { a.stores = names }
        a.locMode = nearbyStores.isEmpty ? "v3f:\(code)" : "v3:\(code)"
    }

    /// ZIP field: digits only for the US (5), letters and digits for Canada, written "A1A 1A1".
    func setZipText(_ v: String) {
        let raw = String(v.uppercased().filter { $0.isASCII && ($0.isLetter || $0.isNumber) })
        let cleaned: String
        if a.country == "CA" {
            let six = String(raw.prefix(6))
            cleaned = six.count > 3 ? String(six.prefix(3)) + " " + String(six.dropFirst(3)) : six
        } else {
            cleaned = String(raw.filter(\.isNumber).prefix(5))
        }
        guard cleaned != a.postal else { return }
        a.postal = cleaned
        a.locMode = "manual"
    }

    #if DEBUG
    /// CI screenshots: launch with `-LemoraOBScreen <name>` to open one onboarding screen with sample answers.
    func applyScreenshotPreset(_ raw: String) {
        var ans = OnboardingAnswers()
        ans.household = 2
        switch raw {
        case "zip_us": ans.country = "US"; screen = .zip
        case "zip_ca": ans.country = "CA"; screen = .zip
        case "zip_ca_typed": ans.country = "CA"; ans.postal = "M4C 1B5"; screen = .zip
        case "zip_ca_1": ans.country = "CA"; ans.postal = "M"; screen = .zip
        case "zip_ca_2": ans.country = "CA"; ans.postal = "M4"; screen = .zip
        case "stores_qc": ans.country = "CA"; ans.postal = "H2X1Y4"; screen = .finding
        case "stores_us": ans.country = "US"; ans.postal = "10001"; screen = .finding
        case "finding": ans.country = "CA"; ans.postal = "M4C1B5"; screen = .finding
        case "kitchen": ans.pantry = ["olive_oil", "egg", "garlic", "rice"]; screen = .kitchen
        case "kitchen_empty": screen = .kitchen
        case "allergies": screen = .allergies
        case "allergies_picked": ans.allergies = ["peanut"]; screen = .allergies
        default: return
        }
        a = ans
        zipKeyboard = screen == .zip && raw != "zip_ca_typed"
    }
    #endif
}

// MARK: - ZIP / postal code

struct OB3ZipStep: View {
    @Environment(OnboardingModel.self) private var m
    /// A different example each time, never a real person's code we used in testing.
    @State private var usSample = ["94110", "60614", "30309", "78701", "98103", "02139"].randomElement() ?? "94110"
    @State private var caSample = ["M4C 1B5", "T2P 3G4", "V5K 0A1", "K2P 1L4", "R3C 4T3", "E1C 2Y7"].randomElement() ?? "M4C 1B5"

    var body: some View {
        let us = m.a.country != "CA"
        VStack(spacing: 16) {
            HStack(spacing: 4) {
                countryButton("🇺🇸 USA", on: us) { m.setCountry("US"); openKeyboard() }
                countryButton("🇨🇦 Canada", on: !us) { m.setCountry("CA"); openKeyboard() }
            }
            .padding(4)
            .background(OB.pill, in: .capsule)

            OB3CodeBoxes(sample: us ? usSample : caSample)
                .onTapGesture { openKeyboard() }

            if let loc = m.currentLocation {
                Label {
                    Text(verbatim: m.placeName(loc))
                } icon: {
                    Image(systemName: "mappin.circle.fill")
                }
                .font(OB.font(14, 700))
                .foregroundStyle(OB.green)
                .transition(.opacity)
                .task(id: loc.postal) { await m.lookupCity() }
            }
        }
        .padding(.top, 4)
        .animation(.easeInOut(duration: 0.2), value: m.currentLocation?.postal)
        .onAppear {
            if m.a.country != "CA" && m.a.country != "US" { m.setCountry("US") }
            if m.currentLocation == nil {
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(350))
                    openKeyboard()
                }
            }
            prefetch()
        }
        .onChange(of: m.currentLocation?.postal) { _, postal in
            prefetch()
            // Code complete: the keyboard slides away and "Find my stores" is right there.
            guard postal != nil else { return }
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(250))
                withAnimation(.spring(response: 0.32, dampingFraction: 0.9)) { m.zipKeyboard = false }
            }
        }
    }

    private func openKeyboard() {
        withAnimation(.spring(response: 0.32, dampingFraction: 0.9)) { m.zipKeyboard = true }
    }

    private func prefetch() {
        guard m.currentLocation != nil else { return }
        let model = m
        Task { @MainActor in await model.loadNearbyStores() }
    }

    private func countryButton(_ title: String, on: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(verbatim: title)
                .font(OB.font(15, 800))
                .foregroundStyle(on ? .white : OB.ink)
                .frame(maxWidth: .infinity)
                .frame(height: 44)
                .background(on ? OB.ink : .clear, in: .capsule)
        }
        .buttonStyle(OBPress())
        .animation(.easeInOut(duration: 0.2), value: on)
    }
}

/// The code in boxes: 5 for a US ZIP, 6 for a Canadian postal code (A1A 1A1). Tapping opens the keyboard.
struct OB3CodeBoxes: View {
    @Environment(OnboardingModel.self) private var m
    let sample: String

    var body: some View {
        let ca = m.a.country == "CA"
        let count = ca ? 6 : 5
        let chars = Array(m.a.postal.filter { !$0.isWhitespace })
        let hint = Array(sample.filter { !$0.isWhitespace })
        let done = chars.count >= count
        HStack(spacing: 6) {
            ForEach(0..<count, id: \.self) { i in
                let filled = i < chars.count
                let active = m.zipKeyboard && i == chars.count
                Text(verbatim: filled ? String(chars[i]) : (i < hint.count ? String(hint[i]) : ""))
                    .font(OB.font(30, 800))
                    .foregroundStyle(filled ? OB.ink : OB.ink.opacity(0.15))
                    .frame(maxWidth: .infinity)
                    .frame(height: 62)
                    .background(.white, in: .rect(cornerRadius: 16))
                    .overlay(RoundedRectangle(cornerRadius: 16)
                        .strokeBorder(active ? OB.lemon : (done ? OB.green : OB.inputBorder), lineWidth: active ? 2.5 : 1.5))
                    .overlay(alignment: .bottom) {
                        if active { Capsule().fill(OB.ink).frame(width: 16, height: 3).padding(.bottom, 10) }
                    }
                    .shadow(color: OB.ink.opacity(0.05), radius: 4, x: 0, y: 2)
                if ca && i == 2 { Color.clear.frame(width: 8, height: 1) }
            }
        }
        .contentShape(Rectangle())
        .animation(.easeInOut(duration: 0.15), value: chars.count)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(ca ? "Postal code" : "ZIP code"))
        .accessibilityValue(Text(verbatim: m.a.postal))
        .accessibilityAddTraits(.isButton)
    }
}

/// Lemora's own keyboard for the code, laid out like the iPhone's (QWERTY, then the number pad).
/// It switches by itself to what the next box needs, so nothing wrong can be typed:
/// - Canada (A1A 1A1): a letter, then a number, and so on. Letters Canada Post never uses (D F I O Q U, and
///   W or Z first) stay visible but greyed out, so the layout is the familiar one.
/// - USA: numbers only, 5 of them.
struct OB3CodeKeyboard: View {
    @Environment(OnboardingModel.self) private var m

    private static let rows: [[Character]] = [Array("QWERTYUIOP"), Array("ASDFGHJKL"), Array("ZXCVBNM")]
    private static let letters = Set("ABCEGHJKLMNPRSTVWXYZ")
    private static let firstLetters = Set("ABCEGHJKLMNPRSTVXY")
    private static let padLetters = ["", "ABC", "DEF", "GHI", "JKL", "MNO", "PQRS", "TUV", "WXYZ"]
    private static let keyboardGray = Color(red: 0.82, green: 0.83, blue: 0.86)
    private static let keyShadow = Color(red: 0.53, green: 0.54, blue: 0.56)

    private var ca: Bool { m.a.country == "CA" }
    private var raw: [Character] { Array(m.a.postal.filter { !$0.isWhitespace }) }
    private var full: Bool { raw.count >= (ca ? 6 : 5) }
    private var wantsLetter: Bool { ca && !full && raw.count % 2 == 0 }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(full ? "All set" : (wantsLetter ? "Next: a letter" : "Next: a number"))
                    .font(OB.font(13, 700))
                    .foregroundStyle(full ? OB.green : OB.sub)
                Spacer()
                Button("Done") {
                    withAnimation(.spring(response: 0.32, dampingFraction: 0.9)) { m.zipKeyboard = false }
                }
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(Color(red: 0, green: 0.48, blue: 1))
            }
            .padding(.horizontal, 16)
            .frame(height: 42)
            .background(Color(red: 0.97, green: 0.97, blue: 0.97))

            Group {
                if wantsLetter { letterPad } else { numberPad }
            }
            .frame(height: 214)
            .padding(.top, 8)
        }
        .background(Self.keyboardGray.ignoresSafeArea(edges: .bottom))
        .sensoryFeedback(.selection, trigger: m.a.postal)
    }

    // MARK: Letters (iPhone QWERTY)

    private var letterPad: some View {
        GeometryReader { geo in
            let gap: CGFloat = 6
            let keyW = (geo.size.width - 6 - gap * 9) / 10
            VStack(spacing: 11) {
                HStack(spacing: gap) { ForEach(Self.rows[0], id: \.self) { letterKey($0, width: keyW) } }
                HStack(spacing: gap) { ForEach(Self.rows[1], id: \.self) { letterKey($0, width: keyW) } }
                HStack(spacing: gap) {
                    Color.clear.frame(width: keyW * 1.35 + 6, height: 44)
                    ForEach(Self.rows[2], id: \.self) { letterKey($0, width: keyW) }
                    deleteKey(width: keyW * 1.35 + 6, height: 44, filled: true)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.top, 2)
        }
        .padding(.horizontal, 3)
    }

    private func letterKey(_ c: Character, width: CGFloat) -> some View {
        let ok = raw.isEmpty ? Self.firstLetters.contains(c) : Self.letters.contains(c)
        return Button { type(c) } label: {
            Text(verbatim: String(c))
                .font(.system(size: 23))
                .foregroundStyle(ok ? Color.black : Color.black.opacity(0.18))
                .frame(width: width, height: 44)
                .background(Color.white.opacity(ok ? 1 : 0.5), in: .rect(cornerRadius: 5))
                .shadow(color: Self.keyShadow.opacity(ok ? 1 : 0), radius: 0, x: 0, y: 1)
        }
        .buttonStyle(OBKeyPress())
        .disabled(!ok)
    }

    // MARK: Numbers (iPhone number pad)

    private var numberPad: some View {
        VStack(spacing: 7) {
            ForEach(0..<3, id: \.self) { row in
                HStack(spacing: 6) {
                    ForEach(1...3, id: \.self) { col in
                        let d = row * 3 + col
                        digitKey(Character(String(d)), letters: Self.padLetters[d - 1])
                    }
                }
            }
            HStack(spacing: 6) {
                Color.clear.frame(maxWidth: .infinity).frame(height: 46)
                digitKey("0", letters: "")
                deleteKey(width: nil, height: 46, filled: false)
            }
        }
        .padding(.horizontal, 6)
    }

    private func digitKey(_ d: Character, letters: String) -> some View {
        Button { type(d) } label: {
            VStack(spacing: -2) {
                Text(verbatim: String(d)).font(.system(size: 25))
                if !letters.isEmpty {
                    Text(verbatim: letters).font(.system(size: 10, weight: .semibold)).tracking(2)
                }
            }
            .foregroundStyle(Color.black.opacity(full ? 0.25 : 1))
            .frame(maxWidth: .infinity)
            .frame(height: 46)
            .background(Color.white.opacity(full ? 0.5 : 1), in: .rect(cornerRadius: 6))
            .shadow(color: Self.keyShadow.opacity(full ? 0 : 1), radius: 0, x: 0, y: 1)
        }
        .buttonStyle(OBKeyPress())
        .disabled(full)
    }

    private func deleteKey(width: CGFloat?, height: CGFloat, filled: Bool) -> some View {
        Button { erase() } label: {
            Image(systemName: "delete.left")
                .font(.system(size: 20, weight: .regular))
                .foregroundStyle(Color.black)
                .frame(maxWidth: width == nil ? .infinity : nil)
                .frame(width: width, height: height)
                .background(filled ? Color(red: 0.67, green: 0.69, blue: 0.73) : Color.clear, in: .rect(cornerRadius: 5))
                .shadow(color: filled ? Self.keyShadow : .clear, radius: 0, x: 0, y: 1)
        }
        .buttonStyle(OBKeyPress())
        .disabled(raw.isEmpty)
        .accessibilityLabel(Text("Delete"))
    }

    private func type(_ c: Character) {
        guard !full else { return }
        m.setZipText(String(raw) + String(c))
    }

    private func erase() {
        m.setZipText(String(raw.dropLast()))
    }
}

/// Key press like the iPhone's: the key darkens a little while held.
struct OBKeyPress: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .brightness(configuration.isPressed ? -0.12 : 0)
    }
}

// MARK: - Finding stores

struct OB3FindingScreen: View {
    @Environment(OnboardingModel.self) private var m
    @State private var pins = 0
    @State private var done = false
    private let spots: [(CGFloat, CGFloat)] = [(0.30, 0.30), (0.70, 0.27), (0.54, 0.56), (0.24, 0.64),
                                                 (0.76, 0.62), (0.46, 0.20), (0.60, 0.80)]
    private let side: CGFloat = 270

    var body: some View {
        let postal = m.currentLocation?.postal ?? m.a.postal
        let found = max(m.storeChoices.count, 0)
        let shown = done ? found : min(found, pins)
        VStack(spacing: 0) {
            OB3BrandBar()
            Spacer(minLength: 0)
            map
            OBText(lemoraFormat("Finding grocery stores near %@", postal), 26, 800, tracking: -0.02, align: .center)
                .padding(.top, 30)
            HStack(spacing: 8) {
                if done {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(OB.green)
                } else {
                    ProgressView().controlSize(.small).tint(OB.sub)
                }
                Text(verbatim: shown == 1 ? lemoraLocalized("1 store found") : lemoraFormat("%@ stores found", "\(shown)"))
                    .font(OB.font(14, 700))
                    .foregroundStyle(OB.sub)
                    .contentTransition(.numericText())
                    .monospacedDigit()
            }
            .padding(.top, 12)
            .animation(.easeInOut(duration: 0.2), value: shown)
            Spacer(minLength: 0)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 24)
        .padding(.top, 8)
        .padding(.bottom, 8)
        .background(OB.cream.ignoresSafeArea())
        .task { await run() }
    }

    private var map: some View {
        ZStack {
            Circle().fill(Color(hex: 0xE7F0DA))
            Canvas { ctx, size in
                var p = Path()
                for f in [0.22, 0.5, 0.78] as [CGFloat] {
                    p.move(to: CGPoint(x: 0, y: size.height * f))
                    p.addLine(to: CGPoint(x: size.width, y: size.height * f + 16))
                    p.move(to: CGPoint(x: size.width * f, y: 0))
                    p.addLine(to: CGPoint(x: size.width * f - 12, y: size.height))
                }
                ctx.stroke(p, with: .color(.white), lineWidth: 7)
                var park = Path()
                park.addEllipse(in: CGRect(x: size.width * 0.58, y: size.height * 0.34, width: 46, height: 32))
                ctx.fill(park, with: .color(Color(hex: 0xC9E2B3)))
            }
            .clipShape(Circle())
            Circle().strokeBorder(.white, lineWidth: 6)
            Circle().fill(OB.ink).frame(width: 18, height: 18)
                .overlay(Circle().strokeBorder(.white, lineWidth: 3))
            ForEach(0..<min(pins, spots.count), id: \.self) { i in
                Image(systemName: "cart.fill")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(OB.ink)
                    .frame(width: 34, height: 34)
                    .background(OB.lemon, in: .circle)
                    .overlay(Circle().strokeBorder(.white, lineWidth: 2))
                    .shadow(color: OB.ink.opacity(0.18), radius: 4, x: 0, y: 2)
                    .position(x: spots[i].0 * side, y: spots[i].1 * side)
                    .transition(.scale(scale: 0.3).combined(with: .opacity))
            }
        }
        .frame(width: side, height: side)
        .shadow(color: OB.ink.opacity(0.08), radius: 14, x: 0, y: 8)
        .accessibilityHidden(true)
    }

    /// Under 5 seconds: the lookup already started on the ZIP screen. Pins pop for ~1.5 s, then it waits for the
    /// stores at most until 3.8 s, then moves on (the regional list fills in if the lookup is still running).
    private func run() async {
        let model = m
        let start = Date()
        Task { @MainActor in await model.loadNearbyStores() }
        for i in 1...spots.count {
            try? await Task.sleep(for: .milliseconds(210))
            if Task.isCancelled { return }
            withAnimation(.spring(response: 0.35, dampingFraction: 0.6)) { pins = i }
        }
        while model.nearbyLoading && Date().timeIntervalSince(start) < 3.8 {
            try? await Task.sleep(for: .milliseconds(100))
            if Task.isCancelled { return }
        }
        withAnimation(.easeInOut(duration: 0.2)) { done = true }
        model.preselectNearbyStores()
        try? await Task.sleep(for: .milliseconds(450))
        if model.screen == .finding { model.go(.stores) }
    }
}

// MARK: - Your stores near you

struct OB3StoreLogo: View {
    let name: String
    var apiLogo: String? = nil

    /// The six logos picked by hand for the mockup.
    static func localLogo(_ name: String) -> String? {
        let n = name.lowercased().folding(options: .diacriticInsensitive, locale: nil)
        if n.contains("walmart") { return "ob3_logo_walmart" }
        if n.contains("super c") || n == "superc" { return "ob3_logo_superc" }
        if n == "iga" || n.hasPrefix("iga ") || n.hasSuffix(" iga") { return "ob3_logo_iga" }
        if n == "maxi" || n.hasPrefix("maxi ") { return "ob3_logo_maxi" }
        if n == "metro" || n.hasPrefix("metro ") { return "ob3_logo_metro" }
        if n.contains("adonis") { return "ob3_logo_adonis" }
        return nil
    }

    /// The store's real logo when it ships with the app (hand-picked first, then the bundled brand logos).
    static func logo(_ name: String) -> UIImage? {
        if let local = localLogo(name), let image = UIImage(named: local) { return image }
        if let key = OB3Logos.key(for: name), let image = UIImage(named: "ob3_brand_\(key)") { return image }
        return nil
    }

    var body: some View {
        if let image = Self.logo(name) {
            Image(uiImage: image).resizable().scaledToFit()
        } else if let apiLogo, let url = URL(string: apiLogo) {
            // Not bundled yet: the logo the stores service sends, as a rounded icon.
            AsyncImage(url: url) { phase in
                if let image = phase.image {
                    image.resizable().scaledToFit().clipShape(.rect(cornerRadius: 12))
                } else {
                    initials
                }
            }
        } else {
            initials
        }
    }

    private var initials: some View {
        let b = OBData.brand[name]
        return Text(verbatim: OBCatalog.initials(name))
            .font(OB.font(18, 800))
            .foregroundStyle(Color(hex: b?.1 ?? 0xFFFFFF))
            .lineLimit(1).minimumScaleFactor(0.7)
            .frame(width: 52, height: 52)
            .background(Color(hex: b?.0 ?? 0x2F9E4F), in: .circle)
    }
}

/// Store names as the stores API writes them -> the bundled logo `ob3_brand_<key>.png`.
enum OB3Logos {
    private static let aliases: [String: String] = [
        "walmart": "walmart", "walmartsupercentre": "walmart", "walmartsupercenter": "walmart",
        "costco": "costco", "costcowholesale": "costco", "loblaws": "loblaws", "loblawsgreatfood": "loblaws",
        "nofrills": "nofrills", "metro": "metro", "metroplus": "metro", "superc": "superc", "iga": "iga", "igaextra": "iga",
        "maxi": "maxi", "maxicie": "maxi", "provigo": "provigo", "provigoledepot": "provigo", "freshco": "freshco",
        "foodbasics": "foodbasics", "sobeys": "sobeys", "tt": "tt", "ttsupermarket": "tt", "saveonfoods": "saveonfoods",
        "safeway": "safeway", "realcanadiansuperstore": "realcanadiansuperstore", "superstore": "realcanadiansuperstore",
        "fortinos": "fortinos", "zehrs": "zehrs", "valumart": "valumart", "yourindependentgrocer": "yourindependentgrocer",
        "independentcitymarket": "yourindependentgrocer", "farmboy": "farmboy", "longos": "longos", "gianttiger": "gianttiger",
        "bulkbarn": "bulkbarn", "hmart": "hmart", "avril": "avril", "intermarche": "intermarche", "adonis": "adonis",
        "coop": "coop", "thriftyfoods": "thriftyfoods", "heb": "heb", "hebplus": "heb", "kroger": "kroger", "target": "target",
        "aldi": "aldi", "wholefoods": "wholefoods", "wholefoodsmarket": "wholefoods", "samsclub": "samsclub",
        "traderjoes": "traderjoes", "publix": "publix", "foodlion": "foodlion", "shoprite": "shoprite", "wegmans": "wegmans",
        "stopshop": "stopandshop", "stopandshop": "stopandshop", "meijer": "meijer", "albertsons": "albertsons",
        "sprouts": "sprouts", "sproutsfarmersmarket": "sprouts", "lidl": "lidl", "harristeeter": "harristeeter",
        "winndixie": "winndixie", "hyvee": "hyvee", "jewelosco": "jewelosco", "jewel": "jewelosco",
        "marketbasket": "marketbasket", "hannaford": "hannaford", "giant": "giant", "giantfood": "giant",
        "pricechopper": "pricechopper", "winco": "wincofoods", "wincofoods": "wincofoods", "fredmeyer": "fredmeyer",
        "smartfinal": "smartfinal", "groceryoutlet": "groceryoutlet", "groceryoutletbargainmarket": "groceryoutlet",
        "99ranch": "ranch99", "99ranchmarket": "ranch99", "staterbros": "staterbros", "staterbrosmarkets": "staterbros",
        "centralmarket": "centralmarket", "fiestamart": "fiesta", "ralphs": "ralphs", "vons": "vons", "foodmaxx": "foodmaxx",
        "raleys": "raleys", "marianos": "marianos", "schnucks": "schnucks", "ingles": "ingles", "inglesmarkets": "ingles",
        "thefreshmarket": "freshmarket", "freshmarket": "freshmarket", "dollargeneral": "dollargeneral", "cvs": "cvs",
        "cvspharmacy": "cvs", "shoppersdrugmart": "shoppersdrugmart", "pharmaprix": "pharmaprix",
        "woolworths": "woolworths", "coles": "coles", "kingsoopers": "kingsoopers", "frys": "frys", "frysfood": "frys",
        "smiths": "smiths", "qfc": "qfc", "dillons": "dillons", "foodsco": "foodsco", "acme": "acme", "acmemarkets": "acme",
        "tomthumb": "tomthumb", "randalls": "randalls", "shaws": "shaws", "pavilions": "pavilions",
        "wholesaleclub": "wholesaleclub", "nationsfreshfoods": "nationsfresh", "pasupermarche": "pa", "marchetau": "marchetau",
        "rachelleberry": "rachelleberry",
    ]
    /// Names that may carry a suffix ("Costco Business Centre", "Provigo Le Marché").
    private static let prefixes = ["walmart", "costco", "loblaws", "nofrills", "sobeys", "provigo", "kroger", "publix",
                                   "meijer", "wegmans", "safeway", "foodbasics", "freshco", "realcanadiansuperstore"]

    static func key(for name: String) -> String? {
        let n = String(name.lowercased().folding(options: .diacriticInsensitive, locale: nil).filter { $0.isLetter || $0.isNumber })
        if let k = aliases[n] { return k }
        if let p = prefixes.first(where: { n.hasPrefix($0) }) { return aliases[p] }
        return nil
    }
}

struct OB3StoresStep: View {
    @Environment(OnboardingModel.self) private var m
    @State private var showOther = false
    private let cols = [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)]

    var body: some View {
        let all = m.storeChoices
        let mainCount = max(7, all.prefix(9).filter { m.isStorePicked($0.name) }.count)
        let main = Array(all.prefix(mainCount))
        let rest = Array(all.dropFirst(mainCount))
        VStack(alignment: .leading, spacing: 12) {
            if let loc = m.currentLocation {
                HStack(spacing: 6) {
                    Image(systemName: "mappin.circle.fill").foregroundStyle(OB.green)
                    Text(verbatim: "\(loc.postal) · \(m.placeName(loc))").font(OB.font(13, 700)).foregroundStyle(OB.ink)
                    if m.nearbyLoading { ProgressView().controlSize(.mini) }
                    Spacer()
                    Button("Change") { m.go(.zip) }.font(OB.font(13, 700)).foregroundStyle(OB.green).buttonStyle(.plain)
                }
            }
            LazyVGrid(columns: cols, spacing: 12) {
                ForEach(main, id: \.name) { s in tile(s.name, s.logo) }
                if showOther {
                    ForEach(rest, id: \.name) { s in tile(s.name, s.logo) }
                } else {
                    otherTile(count: rest.count)
                }
            }
        }
        .task(id: m.currentLocation?.postal) {
            await m.loadNearbyStores()
            m.preselectNearbyStores()
        }
    }

    private func tile(_ name: String, _ logo: String?) -> some View {
        let on = m.isStorePicked(name)
        return Button { m.toggleStore(name) } label: {
            VStack(spacing: 8) {
                // The store's logo, big and centred, with its name smaller underneath.
                OB3StoreLogo(name: name, apiLogo: logo)
                    .frame(maxWidth: 124, maxHeight: 58)
                    .frame(height: 62)
                Text(verbatim: name).font(OB.font(12.5, 700)).foregroundStyle(OB.ink)
                    .lineLimit(1).minimumScaleFactor(0.75)
            }
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity)
            .frame(height: 118)
            .overlay(alignment: .topTrailing) { OBCheck(on: on, size: 22).padding(8) }
            .obCard(on)
        }
        .buttonStyle(.plain)
    }

    private func otherTile(count: Int) -> some View {
        Button { withAnimation(.easeInOut(duration: 0.25)) { showOther = true } } label: {
            VStack(spacing: 6) {
                Text(verbatim: "+").font(OB.font(30, 800)).foregroundStyle(OB.green)
                Text("Other").font(OB.font(14, 800)).foregroundStyle(OB.ink)
                if count > 0 {
                    Text(verbatim: lemoraFormat("%@ more", "\(count)")).font(OB.font(11.5, 600)).foregroundStyle(OB.sub)
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: 118)
            .background(Color.white.opacity(0.6), in: .rect(cornerRadius: 22))
            .overlay(RoundedRectangle(cornerRadius: 22).strokeBorder(OB.border, style: StrokeStyle(lineWidth: 1.5, dash: [5, 4])))
        }
        .buttonStyle(.plain)
    }
}

// MARK: - How many are you cooking for?

struct OB3PeopleStep: View {
    @Environment(OnboardingModel.self) private var m

    var body: some View {
        let n = max(1, m.a.household)
        VStack(spacing: 16) {
            VStack(spacing: 2) {
                HStack(spacing: 14) {
                    stepper("−", enabled: n > 1) { m.setHousehold(n - 1) }
                    Text(verbatim: "\(n)")
                        .font(OB.font(112, 800))
                        .tracking(-4)
                        .monospacedDigit()
                        .foregroundStyle(OB.ink)
                        .contentTransition(.numericText())
                        .frame(minWidth: 140)
                    stepper("+", enabled: n < 10) { m.setHousehold(n + 1) }
                }
                Text(n == 1 ? "person" : "people").font(OB.font(17, 700)).foregroundStyle(OB.sub)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 26)
            .background(.white, in: .rect(cornerRadius: 28))
            .shadow(color: OB.ink.opacity(0.06), radius: 8, x: 0, y: 4)
            .animation(.snappy(duration: 0.25), value: n)

            Toggle(isOn: Binding(get: { m.a.kidFriendly == true }, set: { m.a.kidFriendly = $0; m.react() })) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Kid-friendly meals").font(OB.font(15.5, 800)).foregroundStyle(OB.ink)
                    Text("Simple flavours the whole table will eat.").font(OB.font(12.5, 500)).foregroundStyle(OB.sub)
                }
            }
            .tint(OB.green)
            .padding(.horizontal, 18).padding(.vertical, 14)
            .background(.white, in: .rect(cornerRadius: 22))
            .shadow(color: OB.ink.opacity(0.05), radius: 5, x: 0, y: 2)
        }
    }

    private func stepper(_ t: String, enabled: Bool, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(verbatim: t).font(OB.font(28, 800)).foregroundStyle(enabled ? OB.ink : OB.disabledText)
                .frame(width: 56, height: 56).background(OB.pill, in: .circle)
        }
        .buttonStyle(OBPress())
        .disabled(!enabled)
    }
}

// MARK: - What's already in your kitchen?

enum OB3Kitchen {
    struct Item: Identifiable { let id: String; let name: String; let emoji: String; let price: Double }

    /// Typical shelf prices, only used for the "you save by already having these" line.
    static let items: [Item] = [
        .init(id: "olive_oil", name: "Olive oil", emoji: "🫒", price: 8.99),
        .init(id: "rice", name: "Rice", emoji: "🍚", price: 4.49),
        .init(id: "spaghetti", name: "Pasta", emoji: "🍝", price: 2.29),
        .init(id: "egg", name: "Eggs", emoji: "🥚", price: 4.79),
        .init(id: "butter", name: "Butter", emoji: "🧈", price: 6.49),
        .init(id: "flour", name: "Flour", emoji: "🌾", price: 4.99),
        .init(id: "milk", name: "Milk", emoji: "🥛", price: 5.29),
        .init(id: "garlic", name: "Garlic", emoji: "🧄", price: 1.49),
        .init(id: "onion", name: "Onions", emoji: "🧅", price: 3.49),
        .init(id: "soy_sauce", name: "Soy sauce", emoji: "🥢", price: 3.99),
        .init(id: "salt", name: "Salt", emoji: "🧂", price: 4.00),
        .init(id: "crushed_tomato", name: "Crushed tomatoes", emoji: "🥫", price: 1.99),
    ]
}

struct OB3KitchenStep: View {
    @Environment(OnboardingModel.self) private var m
    private let cols = Array(repeating: GridItem(.flexible(), spacing: 10), count: 3)

    var body: some View {
        let picked = m.a.pantry ?? []
        LazyVGrid(columns: cols, spacing: 10) {
            ForEach(OB3Kitchen.items) { item in
                let on = picked.contains(item.id)
                Button { m.togglePantry(item.id) } label: {
                    VStack(spacing: 6) {
                        Text(verbatim: item.emoji)
                            .font(.system(size: 38))
                            .frame(width: 64, height: 64)
                            .background(on ? OB.sunSoft : OB.tileIcon, in: .circle)
                        Text(item.name).font(OB.font(12.5, 700)).foregroundStyle(OB.ink)
                            .lineLimit(1).minimumScaleFactor(0.75)
                    }
                    .padding(.horizontal, 8).padding(.top, 12).padding(.bottom, 10)
                    .frame(maxWidth: .infinity)
                    .overlay(alignment: .topTrailing) { OBCheck(on: on, size: 20).padding(6) }
                    .obCard(on, radius: 20)
                }
                .buttonStyle(.plain)
            }
        }
    }
}

// MARK: - What do you want to spend?

struct OB3BudgetStep: View {
    @Environment(OnboardingModel.self) private var m

    var body: some View {
        let cheapest = m.a.cheapest == true
        VStack(spacing: 16) {
            VStack(spacing: 2) {
                Text(verbatim: cheapest ? lemoraLocalized("Cheapest") : OnboardingModel.money(Double(min(400, m.a.budget))))
                    .font(OB.font(cheapest ? 62 : 84, 800))
                    .tracking(-3)
                    .monospacedDigit()
                    .foregroundStyle(OB.ink)
                    .contentTransition(.numericText())
                    .lineLimit(1).minimumScaleFactor(0.6)
                Text(cheapest ? "I’ll find the lowest-cost week near you" : "per week")
                    .font(OB.font(14, 600)).foregroundStyle(OB.sub)
                Slider(value: Binding(get: { Double(min(400, max(30, m.a.budget))) }, set: { m.setBudget(Int($0)) }),
                       in: 30...400, step: 5,
                       onEditingChanged: { editing in if !editing { m.react() } })
                    .tint(OB.green)
                    .padding(.top, 20)
                    .disabled(cheapest)
                    .opacity(cheapest ? 0.35 : 1)
                HStack {
                    Text(verbatim: OnboardingModel.money(30)); Spacer(); Text(verbatim: OnboardingModel.money(400))
                }
                .font(OB.font(11.5, 500)).foregroundStyle(OB.faint)
            }
            .padding(20)
            .background(.white, in: .rect(cornerRadius: 28))
            .shadow(color: OB.ink.opacity(0.06), radius: 8, x: 0, y: 4)
            .animation(.easeInOut(duration: 0.2), value: cheapest)

            Toggle(isOn: Binding(get: { m.a.cheapest == true }, set: { on in
                m.a.cheapest = on
                m.a.strategy = on ? "max" : "balanced"
                m.react()
            })) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Build the cheapest week possible").font(OB.font(15.5, 800)).foregroundStyle(OB.ink)
                    Text("I’ll pick the lowest-priced recipes from this week’s deals.").font(OB.font(12.5, 500)).foregroundStyle(OB.sub)
                }
            }
            .tint(OB.green)
            .padding(.horizontal, 18).padding(.vertical, 14)
            .background(.white, in: .rect(cornerRadius: 22))
            .shadow(color: OB.ink.opacity(0.05), radius: 5, x: 0, y: 2)
        }
    }
}

// MARK: - Your Lemora plan (no brand bar)

struct OB3PlanScreen: View {
    @Environment(OnboardingModel.self) private var m
    @Environment(AppStore.self) private var store
    @State private var selected: ScoredRecipe?
    @State private var showAll = false

    var body: some View {
        let est = m.estimate
        // The 15 recipes that fit this person best (goals, diet, allergies, dislikes, stores, budget).
        let picks = Array(store.planPreview(for: m.makeProfile(base: store.data.profile)).matches.prefix(15))
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    Text("Your Lemora plan").font(OB.font(30, 800)).tracking(-0.9).foregroundStyle(OB.ink)
                    OBText("Built from your answers. You can change anything later.", 14, 500, color: OB.sub)
                        .padding(.top, 4)

                    VStack(alignment: .leading, spacing: 2) {
                        Text("You could save").font(OB.font(13, 700)).foregroundStyle(.white.opacity(0.7))
                        (Text(verbatim: OnboardingModel.money(Double(est.annual))).font(OB.font(46, 800)).foregroundColor(OB.lemon)
                         + Text(verbatim: lemoraLocalized(" / year")).font(OB.font(18, 800)).foregroundColor(.white.opacity(0.8)))
                            .tracking(-1.2)
                        Text(verbatim: lemoraFormat("≈ %@ every week", OnboardingModel.money(Double(est.weekly))))
                            .font(OB.font(13, 700)).foregroundStyle(.white.opacity(0.7))
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 20).padding(.vertical, 20)
                    .background(OB.ink, in: .rect(cornerRadius: 26))
                    .padding(.top, 18)

                    if !picks.isEmpty {
                        HStack(alignment: .firstTextBaseline) {
                            Text("Your recipes this week").font(OB.font(18, 800)).foregroundStyle(OB.ink)
                            Spacer()
                            Button { showAll = true } label: {
                                Text(verbatim: lemoraFormat("See all %@ →", "\(picks.count)")).font(OB.font(14, 800)).foregroundStyle(OB.green)
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(.top, 24)
                        ScrollView(.horizontal) {
                            LazyHStack(spacing: 12) {
                                ForEach(picks, id: \.id) { p in
                                    VStack(alignment: .leading, spacing: 0) {
                                        Color(hex: 0xEFE6D2)
                                            .frame(height: 150)
                                            .overlay { FoodImage(name: p.recipe.imageName, height: 150, radius: 0).allowsHitTesting(false) }
                                            .clipped()
                                        Text(p.recipe.title).font(OB.font(14, 800)).foregroundStyle(OB.ink)
                                            .lineLimit(2)
                                            .frame(maxWidth: .infinity, minHeight: 40, alignment: .topLeading)
                                            .padding(.horizontal, 12).padding(.top, 10).padding(.bottom, 12)
                                    }
                                    .frame(width: 220)
                                    .background(.white)
                                    .clipShape(.rect(cornerRadius: 22))
                                    .shadow(color: OB.ink.opacity(0.07), radius: 6, x: 0, y: 3)
                                    .contentShape(.rect(cornerRadius: 22))
                                    .onTapGesture { selected = p }
                                }
                            }
                            .scrollTargetLayout()
                            .padding(.vertical, 8)
                        }
                        .scrollTargetBehavior(.viewAligned)
                        .scrollIndicators(.hidden)
                        .contentMargins(.horizontal, 24, for: .scrollContent)
                        .padding(.horizontal, -24)
                        .padding(.top, 4)
                    }

                    Text("Your choices").font(OB.font(18, 800)).foregroundStyle(OB.ink).padding(.top, 20)
                    OBFlow(spacing: 8) {
                        ForEach(choices, id: \.self) { c in
                            Text(verbatim: c)
                                .font(OB.font(13, 700)).foregroundStyle(OB.ink)
                                .padding(.horizontal, 12).padding(.vertical, 8)
                                .background(.white, in: .capsule)
                                .shadow(color: OB.ink.opacity(0.05), radius: 3, x: 0, y: 1)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, 10)
                }
                .padding(.horizontal, 24)
                .padding(.top, 16)
                .padding(.bottom, 12)
            }
            .scrollIndicators(.hidden)

            OBPrimaryButton(title: "CONTINUE") {
                if store.isPremium {
                    m.go(store.data.account?.userId != nil ? .done : .account)
                } else {
                    // Referral code, Thanks, Notifications, then the blurred "Try for Free" screen.
                    m.go(.referral)
                }
            }
            .padding(.horizontal, 24)
            .padding(.top, 8)
        }
        .padding(.bottom, 8)
        .background(OB.cream.ignoresSafeArea())
        .sheet(item: $selected) { OB3RecipeDetail(pick: $0) }
        .sheet(isPresented: $showAll) { OB3AllRecipes(picks: picks) }
    }

    private var choices: [String] {
        let a = m.a
        var out: [String] = []
        for id in m.selectedGoals {
            if let g = OBCatalog.goals.first(where: { $0.id == id }) { out.append("🎯 " + lemoraLocalized(g.label)) }
        }
        out.append(a.diets.contains("none") ? "🍽️ " + lemoraLocalized("I eat everything") : "🥗 " + m.dietList.joined(separator: " + "))
        out.append(a.noAllergy || a.allergies.isEmpty ? "✅ " + lemoraLocalized("No allergies") : "🚫 " + a.allergies.map { m.allergenName($0) }.joined(separator: ", "))
        if !a.dislikes.isEmpty { out.append("👎 " + a.dislikes.map { lemoraLocalized($0.name) }.joined(separator: ", ")) }
        let n = max(1, a.household)
        out.append(n == 1 ? "👤 " + lemoraLocalized("Cooking for 1") : "👥 " + lemoraFormat("Cooking for %@", "\(n)"))
        if a.kidFriendly == true { out.append("🧒 " + lemoraLocalized("Kid-friendly")) }
        out.append(a.cheapest == true ? "💸 " + lemoraLocalized("Cheapest week") : "💵 " + lemoraFormat("%@ / week", OnboardingModel.money(Double(a.budget))))
        if let loc = m.currentLocation {
            out.append("🛒 " + (a.stores.count == 1 ? lemoraFormat("1 store near %@", loc.postal) : lemoraFormat("%@ stores near %@", "\(a.stores.count)", loc.postal)))
        }
        if let pantry = a.pantry, !pantry.isEmpty { out.append("🧂 " + lemoraFormat("%@ already at home", "\(pantry.count)")) }
        return out
    }
}

// MARK: - Locked app (hard paywall gate)

struct OB3LockedScreen: View {
    @Environment(OnboardingModel.self) private var m
    @Environment(AppStore.self) private var store
    @State private var showPrivacy = false
    @State private var restoring = false
    @State private var message: String?
    @State private var showCode = false
    @State private var codeInput = ""

    var body: some View {
        let first = store.planPreview(for: m.makeProfile(base: store.data.profile)).matches.first
        ZStack(alignment: .bottom) {
            fakeHome(title: first?.recipe.title, image: first?.recipe.imageName)
                .blur(radius: 10)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            Color.black.opacity(0.10).ignoresSafeArea().allowsHitTesting(false)
            sheet
        }
        .background(OB.cream.ignoresSafeArea())
        .onAppear {
            m.a.reachedPlan = true
            if store.isPremium { m.go(store.data.account?.userId != nil ? .done : .account) }
            store.track("locked_gate_viewed", ["stores": String(m.a.stores.count)])
        }
        .sheet(isPresented: $showPrivacy) { NavigationStack { PrivacyView() } }
        .alert("Enter a code", isPresented: $showCode) {
            TextField("CODE", text: $codeInput)
                .textInputAutocapitalization(.characters)
                .autocorrectionDisabled()
            Button("Apply") { applyCode() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Creator or partner code.")
        }
    }

    private func fakeHome(title: String?, image: String?) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                LemoraWordmark(size: 26, color: OB.ink)
                Spacer()
                Text(verbatim: "🔥 1").font(OB.font(14, 800)).foregroundStyle(OB.ink)
                    .padding(.horizontal, 12).padding(.vertical, 6).background(.white, in: .capsule)
            }
            Text("Good evening").font(OB.font(28, 800)).foregroundStyle(OB.ink).padding(.top, 8)
            Text("Swipe to build your week").font(OB.font(14, 600)).foregroundStyle(OB.sub)
            ZStack(alignment: .bottomLeading) {
                Color(hex: 0xEFE6D2)
                    .frame(height: 380)
                    .overlay {
                        if let image { FoodImage(name: image, height: 380, radius: 0) }
                    }
                    .clipShape(.rect(cornerRadius: 28))
                Text(verbatim: title ?? lemoraLocalized("Your first recipe"))
                    .font(OB.font(22, 800)).foregroundStyle(.white)
                    .shadow(color: .black.opacity(0.3), radius: 6)
                    .padding(20)
            }
            .padding(.top, 6)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 24)
        .padding(.top, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private var storeLine: String {
        let stores = m.a.stores
        let weekly = OnboardingModel.money(Double(m.estimate.weekly))
        guard let first = stores.first else { return lemoraFormat("Built from this week’s deals near you · save ≈ %@/week", weekly) }
        return stores.count > 1
            ? lemoraFormat("%@ + %@ more · save ≈ %@/week", first, "\(stores.count - 1)", weekly)
            : lemoraFormat("%@ · save ≈ %@/week", first, weekly)
    }

    private var sheet: some View {
        VStack(spacing: 0) {
            Capsule().fill(OB.track).frame(width: 40, height: 5).padding(.top, 10)
            OBArt.image("ob3_cart").resizable().scaledToFit().frame(width: 92, height: 92).padding(.top, 12)
            Text("Your cheapest week is ready.")
                .font(OB.font(26, 800)).tracking(-0.6).foregroundStyle(OB.ink)
                .multilineTextAlignment(.center)
                .padding(.top, 6)
            Text(verbatim: storeLine)
                .font(OB.font(14.5, 600)).foregroundStyle(OB.sub)
                .multilineTextAlignment(.center)
                .padding(.top, 8)
            HStack(spacing: 6) {
                Image(systemName: "checkmark").font(.system(size: 13, weight: .heavy))
                Text("Free. No card needed.").font(OB.font(14.5, 800))
            }
            .foregroundStyle(OB.green)
            .padding(.top, 16)
            OBPrimaryButton(title: "Get started", shine: true, loading: restoring) {
                store.track("locked_try_free_tapped", [:])
                m.go(store.data.account?.userId != nil ? .done : .account)
            }
            .padding(.top, 12)
            if let message {
                Text(verbatim: message).font(OB.font(12.5, 600)).foregroundStyle(OB.redText)
                    .multilineTextAlignment(.center).padding(.top, 10)
            }
            HStack(spacing: 6) {
                Button("Already purchased?") { Task { await restore() } }
                Text(verbatim: "·")
                if let termsURL = URL(string: "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/") {
                    Link("Terms", destination: termsURL)
                }
                Text(verbatim: "·")
                Button("Privacy") { showPrivacy = true }
            }
            .buttonStyle(.plain)
            .font(OB.font(12.5, 600))
            .foregroundStyle(OB.faint)
            .padding(.top, 14)
            Button("Have a code?") {
                codeInput = ""
                showCode = true
            }
            .buttonStyle(.plain)
            .font(OB.font(12.5, 700))
            .foregroundStyle(OB.faint)
            .padding(.top, 8)
        }
        .padding(.horizontal, 24)
        .padding(.bottom, 12)
        .frame(maxWidth: .infinity)
        .background(
            OB.cream
                .clipShape(UnevenRoundedRectangle(topLeadingRadius: 32, topTrailingRadius: 32))
                .shadow(color: OB.ink.opacity(0.18), radius: 18, x: 0, y: -4)
                .ignoresSafeArea(edges: .bottom)
        )
    }

    /// "AD" restarts the onboarding in creator mode; any other code is checked as a creator code.
    private func applyCode() {
        if OnboardingModel.isAdCode(codeInput) {
            m.startCreatorTake()
            return
        }
        m.codeText = codeInput
        Task { @MainActor in
            await m.applyCreatorCode()
            message = m.codeCheck == .unknown ? lemoraLocalized("This code doesn’t exist.") : lemoraLocalized("Code applied.")
        }
    }

    private func restore() async {
        restoring = true
        defer { restoring = false }
        message = nil
        let ok = await store.subscription.restore(paywallVariant: "locked")
        if store.isPremium {
            m.go(store.data.account?.userId != nil ? .done : .account)
        } else if ok {
            message = lemoraLocalized("No active subscription found for this Apple ID.")
        } else {
            message = lemoraLocalized("The restore didn’t go through. Please try again.")
        }
    }
}

// MARK: - Your Lemora plan: the 15 recipes picked for this week

/// One of the plan's recipes: photo, stats, ingredients and steps. Read-only (opened from the onboarding plan).
struct OB3RecipeDetail: View {
    let pick: ScoredRecipe
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let r = pick.recipe
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Color(hex: 0xEFE6D2)
                    .frame(height: 280)
                    .overlay { FoodImage(name: r.imageName, height: 280, radius: 0).allowsHitTesting(false) }
                    .clipped()
                VStack(alignment: .leading, spacing: 16) {
                    Text(r.title).font(OB.font(26, 800)).tracking(-0.5).foregroundStyle(OB.ink)
                        .fixedSize(horizontal: false, vertical: true)
                    if !r.summary.isEmpty {
                        Text(r.summary).font(OB.font(14, 500)).foregroundStyle(OB.sub)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
                        stat("⏱", "\(r.totalMinutes) min", "Total time")
                        stat("🍽️", "\(r.servings)", "Servings")
                        stat("💵", Money.format(pick.price.perServing), "Per serving")
                        stat("🔥", r.nutrition.calories.map { "\($0)" } ?? "—", "Calories")
                        stat("💪", r.nutrition.protein.map { "\($0) g" } ?? "—", "Protein")
                        stat("🎯", "\(pick.matchPercent)%", "Match for you")
                    }
                    if pick.price.savings > 0.01 {
                        Label {
                            Text(verbatim: lemoraFormat("Save %@ with this week's deals", Money.format(pick.price.savings)))
                        } icon: {
                            Image(systemName: "tag.fill")
                        }
                        .font(OB.font(14, 800))
                        .foregroundStyle(OB.mintText)
                        .padding(.horizontal, 14).padding(.vertical, 10)
                        .background(OB.mint, in: .capsule)
                    }

                    // Same rows as the app's recipe page: Lemora's ingredient name, the amount, and this week's deal
                    // at the stores picked earlier in the onboarding (store tag, regular price crossed out).
                    HStack(alignment: .firstTextBaseline) {
                        Text("Ingredients").font(OB.font(19, 800)).foregroundStyle(OB.ink)
                        Spacer()
                        if pick.price.savings > 0.01, let regular = pick.price.regularTotal {
                            Text(Money.format(regular)).font(OB.font(13, 600)).monospacedDigit()
                                .strikethrough().foregroundStyle(OB.sub)
                        }
                        Text(verbatim: pick.price.total.map { lemoraFormat("~%@ total", Money.format($0)) } ?? lemoraLocalized("Price unknown"))
                            .font(OB.font(15, 800)).monospacedDigit()
                            .foregroundStyle(pick.price.savings > 0.01 ? OB.mintText : OB.sub)
                    }
                    .padding(.top, 6)
                    VStack(spacing: 0) {
                        ForEach(Array(pick.price.lines.enumerated()), id: \.offset) { idx, line in
                            ingredientRow(line)
                            if idx < pick.price.lines.count - 1 { Divider().padding(.leading, 60) }
                        }
                    }
                    .background(.white, in: .rect(cornerRadius: 20))
                    .clipShape(.rect(cornerRadius: 20))

                    if !r.steps.isEmpty {
                        Text("Steps").font(OB.font(19, 800)).foregroundStyle(OB.ink).padding(.top, 6)
                        VStack(alignment: .leading, spacing: 14) {
                            ForEach(Array(r.steps.enumerated()), id: \.offset) { i, step in
                                HStack(alignment: .top, spacing: 12) {
                                    Text(verbatim: "\(i + 1)")
                                        .font(OB.font(13, 800)).foregroundStyle(OB.ink)
                                        .frame(width: 26, height: 26).background(OB.lemon, in: .circle)
                                    Text(verbatim: step).font(OB.font(15, 500)).foregroundStyle(OB.ink)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                            }
                        }
                        .padding(16)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(.white, in: .rect(cornerRadius: 20))
                    }
                }
                .padding(20)
                .padding(.bottom, 20)
            }
        }
        .ignoresSafeArea(edges: .top)
        .background(OB.cream.ignoresSafeArea())
        .overlay(alignment: .topTrailing) {
            Button { dismiss() } label: {
                Image(systemName: "xmark").font(.system(size: 15, weight: .bold)).foregroundStyle(OB.ink)
                    .frame(width: 36, height: 36).background(.white.opacity(0.92), in: .circle)
            }
            .buttonStyle(OBPress())
            .padding(16)
            .accessibilityLabel(Text("Close"))
        }
    }

    @ViewBuilder
    private func ingredientRow(_ line: PriceLine) -> some View {
        let onSale = line.deal != nil && line.savings > 0.01
        HStack(spacing: 12) {
            IngredientThumb(ingredientId: line.ingredientId, size: 34)
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: ProductNaming.ingredientName(line.ingredientId)).font(OB.font(15, 700)).foregroundStyle(OB.ink)
                HStack(spacing: 6) {
                    Text(line.unit.format(line.quantity)).font(OB.font(13, 500)).foregroundStyle(OB.sub)
                    if onSale, let deal = line.deal {
                        StoreChip(retailerId: deal.retailerId, name: deal.retailerDisplayName)
                    }
                }
            }
            Spacer()
            if onSale {
                VStack(alignment: .trailing, spacing: 2) {
                    Text(Money.format(line.regularCost)).font(OB.font(12, 600)).monospacedDigit()
                        .strikethrough().foregroundStyle(OB.sub)
                    Text(Money.format(line.cost)).font(OB.font(16, 800)).monospacedDigit().foregroundStyle(OB.mintText)
                }
            } else {
                Text(Money.format(line.cost)).font(OB.font(14, 600)).monospacedDigit().foregroundStyle(OB.sub)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(onSale ? OB.mint : Color.clear)
    }

    private func stat(_ icon: String, _ value: String, _ label: String) -> some View {
        VStack(spacing: 3) {
            Text(verbatim: icon).font(.system(size: 18))
            Text(verbatim: value).font(OB.font(16, 800)).foregroundStyle(OB.ink).lineLimit(1).minimumScaleFactor(0.7)
            Text(label).font(OB.font(11, 600)).foregroundStyle(OB.sub).lineLimit(1).minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12)
        .background(.white, in: .rect(cornerRadius: 16))
    }
}

/// "See all": the plan's recipes for this week (up to 15) in one scrolling list. Tap one to open it.
struct OB3AllRecipes: View {
    let picks: [ScoredRecipe]
    @Environment(\.dismiss) private var dismiss
    @State private var selected: ScoredRecipe?

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(spacing: 12) {
                    ForEach(picks, id: \.id) { p in
                        Button { selected = p } label: { row(p) }
                            .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
            }
            .background(OB.cream.ignoresSafeArea())
            .navigationTitle("This week's recipes")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }.font(OB.font(16, 800)).foregroundStyle(OB.ink)
                }
            }
            .sheet(item: $selected) { OB3RecipeDetail(pick: $0) }
        }
    }

    private func row(_ p: ScoredRecipe) -> some View {
        let r = p.recipe
        return HStack(spacing: 14) {
            Color(hex: 0xEFE6D2)
                .frame(width: 96, height: 96)
                .overlay { FoodImage(name: r.imageName, height: 96, radius: 0).allowsHitTesting(false) }
                .clipShape(.rect(cornerRadius: 16))
            VStack(alignment: .leading, spacing: 5) {
                Text(r.title).font(OB.font(16, 800)).foregroundStyle(OB.ink).lineLimit(2)
                Text(verbatim: "⏱ \(r.totalMinutes) min" + (r.nutrition.calories.map { " · \($0) kcal" } ?? ""))
                    .font(OB.font(12.5, 600)).foregroundStyle(OB.sub)
                HStack(spacing: 8) {
                    Text(verbatim: lemoraFormat("%@ / serving", Money.format(p.price.perServing))).font(OB.font(13, 800)).foregroundStyle(OB.ink)
                    Text(verbatim: lemoraFormat("%@ match", "\(p.matchPercent)%")).font(OB.font(11.5, 800)).foregroundStyle(OB.mintText)
                        .padding(.horizontal, 8).padding(.vertical, 3).background(OB.mint, in: .capsule)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Image(systemName: "chevron.right").font(.system(size: 13, weight: .bold)).foregroundStyle(OB.faint)
        }
        .padding(12)
        .background(.white, in: .rect(cornerRadius: 22))
        .shadow(color: OB.ink.opacity(0.05), radius: 5, x: 0, y: 2)
    }
}

// MARK: - Creator filming mode

/// "#ad" on the first screens while a creator films (referral code "AD"). Regular users never see it.
struct OB3AdBadge: View {
    @Environment(OnboardingModel.self) private var m
    private static let screens: Set<OnboardingModel.Screen> = [.landing, .zip, .finding, .stores]

    static func visible(_ m: OnboardingModel) -> Bool { m.adMode && !m.partnerIntro && screens.contains(m.screen) }

    @ViewBuilder var body: some View {
        if Self.visible(m) {
            Text(verbatim: "#AD")
                .font(OB.font(15, 800))
                .foregroundStyle(.white)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(OB.ink.opacity(0.88), in: .capsule)
                .accessibilityLabel(Text(verbatim: "Ad"))
        }
    }
}

// MARK: - Building your Lemora plan: their choices inside the ring

/// One picture per line of the checklist, in the same order: goal, diet, allergies, dislikes, stores, budget, people.
struct OB3GenRecap: View {
    @Environment(OnboardingModel.self) private var m
    let index: Int
    let pct: Int

    private struct Card { var emojis: [String] = []; var stores: [String] = []; let caption: String }

    private var cards: [Card] {
        let a = m.a
        var c: [Card] = []
        let goalIcons = m.selectedGoals.compactMap { id in OBCatalog.goals.first { $0.id == id }?.icon }
        c.append(Card(emojis: Array((goalIcons.isEmpty ? [m.goalInfo.icon] : goalIcons).prefix(3)), caption: lemoraLocalized("Your goals")))
        let dietIcons = a.diets.compactMap { id in OBCatalog.diets.first { $0.id == id }?.icon }
        c.append(a.diets.contains("none") || dietIcons.isEmpty
                 ? Card(emojis: ["🍽️"], caption: lemoraLocalized("You eat everything"))
                 : Card(emojis: Array(dietIcons.prefix(3)), caption: lemoraLocalized("Your diet")))
        c.append(a.noAllergy || a.allergies.isEmpty
                 ? Card(emojis: ["✅"], caption: lemoraLocalized("No allergens"))
                 : Card(emojis: ["🚫", "🥜"], caption: a.allergies.count == 1 ? lemoraLocalized("1 allergen removed") : lemoraL("%lld allergens removed", Int(a.allergies.count))))
        if !a.dislikes.isEmpty {
            c.append(Card(emojis: ["🙅"], caption: a.dislikes.count == 1 ? lemoraLocalized("1 food avoided") : lemoraL("%lld foods avoided", Int(a.dislikes.count))))
        }
        c.append(a.stores.isEmpty ? Card(emojis: ["🛒"], caption: lemoraLocalized("Stores near you"))
                                  : Card(stores: Array(a.stores.prefix(2)), caption: a.stores.count > 2 ? lemoraL("+ %lld more", Int(a.stores.count - 2)) : lemoraLocalized("Your stores")))
        c.append(a.cheapest == true ? Card(emojis: ["🏷️"], caption: lemoraLocalized("Cheapest week"))
                                    : Card(emojis: ["💰"], caption: lemoraFormat("%@/week", OnboardingModel.money(Double(a.budget)))))
        let people = max(1, a.household)
        c.append(Card(emojis: Array(repeating: "🧑", count: min(people, 4)),
                      caption: people == 1 ? lemoraLocalized("For 1 person") : lemoraL("For %lld people", Int(people))))
        return c
    }

    var body: some View {
        let all = cards
        let card = all[min(index, all.count - 1)]
        VStack(spacing: 6) {
            Group {
                if !card.stores.isEmpty {
                    VStack(spacing: 6) {
                        ForEach(card.stores, id: \.self) { name in
                            if let image = OB3StoreLogo.logo(name) {
                                Image(uiImage: image).resizable().scaledToFit().frame(width: 96, height: 30)
                            } else {
                                Text(verbatim: name).font(OB.font(14, 800)).foregroundStyle(OB.ink)
                                    .lineLimit(1).minimumScaleFactor(0.6).frame(width: 104, height: 30)
                            }
                        }
                    }
                } else {
                    HStack(spacing: 2) {
                        ForEach(Array(card.emojis.enumerated()), id: \.offset) { _, e in
                            Text(verbatim: e).font(.system(size: card.emojis.count == 1 ? 52 : (card.emojis.count == 2 ? 40 : 30)))
                        }
                    }
                }
            }
            .frame(height: 66)
            Text(verbatim: card.caption)
                .font(OB.font(12.5, 800)).foregroundStyle(OB.sub)
                .lineLimit(1).minimumScaleFactor(0.7)
                .frame(maxWidth: 120)
            Text(verbatim: "\(pct)%")
                .font(OB.font(13, 800)).foregroundStyle(OB.green).monospacedDigit()
        }
        .id(min(index, all.count - 1))
        .transition(.asymmetric(insertion: .scale(scale: 0.6).combined(with: .opacity),
                                removal: .scale(scale: 1.15).combined(with: .opacity)))
        .animation(.spring(response: 0.42, dampingFraction: 0.72), value: index)
    }
}

/// After typing "AD": a quick "you're in" before the onboarding restarts on the first filming screen.
struct OB3PartnerIntro: View {
    @State private var shown = false

    var body: some View {
        ZStack {
            OB.cream.ignoresSafeArea()
            VStack(spacing: 0) {
                ZStack {
                    Circle().fill(OB.green).frame(width: 110, height: 110)
                    Image(systemName: "checkmark")
                        .font(.system(size: 50, weight: .heavy))
                        .foregroundStyle(.white)
                        .scaleEffect(shown ? 1 : 0.3)
                }
                .scaleEffect(shown ? 1 : 0.5)
                .opacity(shown ? 1 : 0)
                Text("You're in!")
                    .font(OB.font(32, 800)).tracking(-0.8).foregroundStyle(OB.ink)
                    .padding(.top, 24)
                Text("Partner onboarding is on. Let's film it from the start.")
                    .font(OB.font(15, 600)).foregroundStyle(OB.sub)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 280)
                    .padding(.top, 8)
            }
            .offset(y: shown ? 0 : 14)
            .opacity(shown ? 1 : 0)
        }
        .sensoryFeedback(.success, trigger: shown)
        .onAppear { withAnimation(.spring(response: 0.45, dampingFraction: 0.62)) { shown = true } }
    }
}

/// Creator filming header, like "TapCook #ad": Zesty, the wordmark and "#AD" in the same font and color, centered.
struct OB3AdBrand: View {
    var body: some View {
        HStack(spacing: 8) {
            OBArt.image("ob3_wave").resizable().scaledToFit().frame(width: 38, height: 38)
            LemoraWordmark(size: 28, color: OB.ink)
            Text(verbatim: "#AD")
                .font(.custom(LemoraFont.name(for: .heavy), size: 28))
                .tracking(-0.7)
                .foregroundStyle(OB.ink)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: "Lemora, ad"))
    }
}
