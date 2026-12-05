import AVFoundation
import SwiftUI
import UIKit

/// Haptics and sounds for every meaningful tap. Sounds mix with music and obey the silent switch.
@MainActor
enum Feedback {
    nonisolated enum Sound: String, CaseIterable {
        case tap, tick, untick, beep, done, pr
    }

    static var soundsOn: Bool { UserDefaults.standard.object(forKey: "sounds") as? Bool ?? true }
    static var hapticsOn: Bool { UserDefaults.standard.object(forKey: "haptics") as? Bool ?? true }

    private static var players: [Sound: AVAudioPlayer] = [:]
    private static var prepared = false
    private static let light = UIImpactFeedbackGenerator(style: .light)
    private static let medium = UIImpactFeedbackGenerator(style: .medium)
    private static let rigid = UIImpactFeedbackGenerator(style: .rigid)
    private static let notify = UINotificationFeedbackGenerator()
    private static let selection = UISelectionFeedbackGenerator()

    static func prepare() {
        guard !prepared else { return }
        prepared = true
        try? AVAudioSession.sharedInstance().setCategory(.ambient, options: [.mixWithOthers])
        for s in Sound.allCases {
            guard let url = Bundle.main.url(forResource: s.rawValue, withExtension: "wav"),
                  let p = try? AVAudioPlayer(contentsOf: url) else { continue }
            p.volume = s == .tap ? 0.45 : 0.8
            p.prepareToPlay()
            players[s] = p
        }
    }

    private static func play(_ s: Sound) {
        guard soundsOn else { return }
        prepare()
        guard let p = players[s] else { return }
        p.currentTime = 0
        p.play()
    }

    /// Any ordinary button.
    static func tap() {
        if hapticsOn { light.impactOccurred(intensity: 0.7) }
        play(.tap)
    }

    /// Picking from a list or changing a value.
    static func select() {
        if hapticsOn { selection.selectionChanged() }
        play(.tap)
    }

    static func setTicked() {
        if hapticsOn { medium.impactOccurred(intensity: 1) }
        play(.tick)
    }

    static func setUnticked() {
        if hapticsOn { light.impactOccurred() }
        play(.untick)
    }

    /// The last three seconds of rest.
    static func countdown() {
        if hapticsOn { rigid.impactOccurred(intensity: 0.6) }
        play(.beep)
    }

    static func restDone() {
        if hapticsOn { notify.notificationOccurred(.warning) }
        play(.done)
    }

    static func personalRecord() {
        if hapticsOn { notify.notificationOccurred(.success) }
        play(.pr)
    }

    static func success() {
        if hapticsOn { notify.notificationOccurred(.success) }
        play(.tick)
    }

    static func destructive() {
        if hapticsOn { notify.notificationOccurred(.error) }
    }
}

/// Button style that adds a tap click and haptic to any button, keeping the base look.
struct ClickyModifier: ViewModifier {
    func body(content: Content) -> some View {
        content.simultaneousGesture(TapGesture().onEnded { Feedback.tap() })
    }
}

extension View {
    /// Click and haptic on tap, without changing what the button does.
    func clicky() -> some View { modifier(ClickyModifier()) }
}
