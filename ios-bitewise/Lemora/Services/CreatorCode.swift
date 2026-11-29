import Foundation
import RevenueCat
import OSLog
import SideShift

/// Creator (affiliate) codes. A creator's link, lemoraapp.com/r/CODE, copies their code; the person pastes it
/// on the "How did you hear about us?" step. A valid code is saved on this device and set as the RevenueCat
/// subscriber attribute `affiliate_code`, which the `rc-webhook` function reads to credit that creator with
/// 20% of every payment, for life (the first code wins on the server).
/// The `aff-event` function checks the code against active partners and logs a `code_applied` funnel event.
enum CreatorCode {
    enum Check: Equatable { case valid, unknown, offline }

    static let attributeKey = "affiliate_code"
    private static let storageKey = "lemora-creator-code"
    private static let anonymousIdKey = "lemora-anonymous-id"
    private static let endpoint = URL(string: "https://fsucqlqsafoligouzgrl.supabase.co/functions/v1/aff-event")!
    private static let logger = Logger(subsystem: "app.lemora", category: "creator-code")

    /// The code saved on this device, if any.
    static var saved: String? { UserDefaults.standard.string(forKey: storageKey) }

    /// Accepts "JULES", " jules ", or a pasted link like "https://lemoraapp.com/r/JULES?x=1".
    static func normalize(_ raw: String) -> String {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if let r = s.range(of: "/r/", options: .caseInsensitive) { s = String(s[r.upperBound...]) }
        if let end = s.firstIndex(where: { "?#/".contains($0) }) { s = String(s[..<end]) }
        let ascii = s.uppercased().filter { $0.isASCII && ($0.isLetter || $0.isNumber) }
        return String(ascii.prefix(32))
    }

    static func isWellFormed(_ code: String) -> Bool { (3...32).contains(code.count) }

    /// Checks the code with the server. A valid code is saved and tagged on RevenueCat right away.
    /// When the server can't be reached, the code is still saved: the server checks it again when money comes in.
    static func apply(_ raw: String, source: String = "manual_onboarding") async -> Check {
        let code = normalize(raw)
        guard isWellFormed(code) else { return .unknown }
        let result = await verify(code, source: source)
        if result != .unknown { save(code) }
        return result
    }

    /// Re-applies the saved code to the current RevenueCat user (call after `Purchases.logIn`).
    static func tagRevenueCat() {
        guard let code = saved, Purchases.isConfigured else { return }
        Purchases.shared.attribution.setAttributes([attributeKey: code])
    }

    private static func save(_ code: String) {
        UserDefaults.standard.set(code, forKey: storageKey)
        tagRevenueCat()
        // Same code in SideShift (the creator's tracking link code), so SideShift credits them too.
        SideShift.applyCode(code)
    }

    private static var anonymousId: String {
        if let id = UserDefaults.standard.string(forKey: anonymousIdKey) { return id }
        let id = UUID().uuidString.lowercased()
        UserDefaults.standard.set(id, forKey: anonymousIdKey)
        return id
    }

    private struct Response: Decodable { let code_valid: Bool? }

    private static func verify(_ code: String, source: String) async -> Check {
        let event: [String: Any] = [
            "event_id": UUID().uuidString.lowercased(),
            "event_name": "code_applied",
            "anonymous_id": anonymousId,
            "app_user_id": Purchases.isConfigured ? Purchases.shared.appUserID : NSNull(),
            "code": code,
            "source": source,
            "ts": ISO8601DateFormatter().string(from: Date()),
        ]
        guard let body = try? JSONSerialization.data(withJSONObject: ["events": [event]]) else { return .offline }
        var req = URLRequest(url: endpoint)
        req.httpMethod = "POST"
        req.setValue(LemoraBackend.publishableKey, forHTTPHeaderField: "apikey")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = body
        req.timeoutInterval = 12
        do {
            let (data, response) = try await URLSession.shared.data(for: req)
            guard (response as? HTTPURLResponse)?.statusCode == 200,
                  let valid = try JSONDecoder().decode(Response.self, from: data).code_valid else { return .offline }
            return valid ? .valid : .unknown
        } catch {
            logger.error("Creator code check failed: \(error.localizedDescription, privacy: .public)")
            return .offline
        }
    }
}
