import AVFoundation
import UIKit

/// Plays the streak celebration's sounds on their beats. Ambient: it mixes with the user's music and stays
/// quiet when the ring/silent switch is on. Files live in Resources/Streak (m4a).
@MainActor
final class StreakSounds {
    static let shared = StreakSounds()
    private var players: [AVAudioPlayer] = []

    /// Schedules every cue against one clock, `at` seconds after the returned start delay.
    @discardableResult
    func play(_ cues: [(name: String, at: TimeInterval)], lead: TimeInterval = 0.05) -> TimeInterval {
        stop()
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.ambient, mode: .default, options: [.mixWithOthers])
        try? session.setActive(true)
        var made: [(AVAudioPlayer, TimeInterval)] = []
        for cue in cues {
            guard let url = Bundle.main.url(forResource: cue.name, withExtension: "m4a"),
                  let player = try? AVAudioPlayer(contentsOf: url) else { continue }
            player.prepareToPlay()
            made.append((player, max(0, cue.at)))
        }
        guard let clock = made.first?.0 else { return lead }
        let start = clock.deviceCurrentTime + lead
        for (player, at) in made { player.play(atTime: start + at) }
        players = made.map(\.0)
        return lead
    }

    func stop() {
        players.forEach { $0.stop() }
        players = []
    }
}

/// The celebration's haptics, on the same beats as the sound.
enum StreakHaptics {
    @MainActor
    static func play(_ beats: [(at: TimeInterval, kind: Kind)]) -> Task<Void, Never> {
        Task { @MainActor in
            let start = Date()
            for beat in beats.sorted(by: { $0.at < $1.at }) {
                let wait = beat.at - Date().timeIntervalSince(start)
                if wait > 0 { try? await Task.sleep(for: .seconds(wait)) }
                if Task.isCancelled { return }
                switch beat.kind {
                case .heavy: UIImpactFeedbackGenerator(style: .heavy).impactOccurred()
                case .medium: UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                case .soft: UIImpactFeedbackGenerator(style: .soft).impactOccurred()
                case .light: UIImpactFeedbackGenerator(style: .light).impactOccurred()
                case .success: UINotificationFeedbackGenerator().notificationOccurred(.success)
                }
            }
        }
    }

    enum Kind { case heavy, medium, soft, light, success }
}
