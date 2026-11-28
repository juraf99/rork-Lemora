import SwiftUI
import AVFoundation
import UIKit

/// The welcome-screen loop from the Lemora Motion Library ("Lemora Onboarding Loop", v2): an iPhone slides in,
/// shows swiping, deals and plan-and-shop, then slides out, forever. Same idea as Cal AI's welcome screen.
///
/// - Silent: the file has no audio track, so it never touches the audio session or stops someone's music.
/// - Gapless: `AVPlayerLooper` queues the next pass before the current one ends. The first and last frames are
///   both the empty cream background, so the restart is invisible.
/// - No edge: the welcome screen uses the exact cream the video decodes to (#F9F1D1, tagged sRGB so iOS shows it
///   as is), and the edges are feathered on top of that.
/// - Reduce Motion: holds one still frame with the phone centred instead of playing.
struct OBLandingLoop: View {
    /// The cream behind the phone in the video. The welcome screen uses it as its background.
    static let backgroundColor = Color(hex: 0xF9F1D1)
    static let aspectRatio: CGFloat = 1080.0 / 1200.0

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        LoopingVideoView(resource: "lemora-onboarding-loop", fileExtension: "mp4", stillAt: reduceMotion ? 4.0 : nil)
            .aspectRatio(Self.aspectRatio, contentMode: .fit)
            // The edge fade is baked into the video itself: no mask over the live video layer (masks are drawn
            // off screen every frame and could tear on some devices).
            .accessibilityHidden(true)
    }

    /// Kept for reference: the same fade is now baked into the video file.
    private var edgeFade: some View {
        Rectangle()
            .fill(.black)
            .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.06),
                                         .init(color: .black, location: 0.86), .init(color: .clear, location: 1)],
                                 startPoint: .top, endPoint: .bottom))
            .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.05),
                                         .init(color: .black, location: 0.95), .init(color: .clear, location: 1)],
                                 startPoint: .leading, endPoint: .trailing))
    }
}

/// A bundled video playing on a loop through `AVPlayerLayer`. Pauses in the background and resumes on return.
private struct LoopingVideoView: UIViewRepresentable {
    let resource: String
    let fileExtension: String
    /// When set, shows this moment as a still frame instead of playing.
    let stillAt: Double?

    func makeUIView(context: Context) -> LoopingPlayerView {
        let view = LoopingPlayerView()
        if let url = Bundle.main.url(forResource: resource, withExtension: fileExtension) {
            view.load(url: url)
        }
        view.setStill(at: stillAt)
        return view
    }

    func updateUIView(_ view: LoopingPlayerView, context: Context) {
        view.setStill(at: stillAt)
    }

    static func dismantleUIView(_ view: LoopingPlayerView, coordinator: ()) {
        view.stop()
    }
}

final class LoopingPlayerView: UIView {
    override class var layerClass: AnyClass { AVPlayerLayer.self }
    private var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
    private var player: AVQueuePlayer?
    private var looper: AVPlayerLooper?
    private var stillAt: Double?
    private var observers: [NSObjectProtocol] = []

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        isUserInteractionEnabled = false
        playerLayer.videoGravity = .resizeAspect
        let center = NotificationCenter.default
        observers.append(center.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.resume() }
        })
        observers.append(center.addObserver(forName: UIApplication.willResignActiveNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.player?.pause() }
        })
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    func load(url: URL) {
        let item = AVPlayerItem(asset: AVURLAsset(url: url))
        let queue = AVQueuePlayer()
        queue.isMuted = true
        queue.preventsDisplaySleepDuringVideoPlayback = false
        queue.automaticallyWaitsToMinimizeStalling = false
        looper = AVPlayerLooper(player: queue, templateItem: item)
        player = queue
        playerLayer.player = queue
    }

    func setStill(at seconds: Double?) {
        stillAt = seconds
        resume()
    }

    private func resume() {
        guard let player else { return }
        if let stillAt {
            player.pause()
            player.seek(to: CMTime(seconds: stillAt, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
        } else if window != nil {
            player.play()
        }
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil { player?.pause() } else { resume() }
    }

    func stop() {
        observers.forEach { NotificationCenter.default.removeObserver($0) }
        observers = []
        player?.pause()
        looper?.disableLooping()
        looper = nil
        playerLayer.player = nil
        player = nil
    }
}
