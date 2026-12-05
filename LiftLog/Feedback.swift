import AudioToolbox
import SwiftUI
import UIKit

/// Haptics and sounds for every meaningful tap. Sounds are preloaded system sounds: they start in a few
/// milliseconds, play over music and obey the silent switch. Volumes are baked into the files.
@MainActor
enum Feedback {
    nonisolated enum Sound: String, CaseIterable {
        case tap, tick, untick, beep, done, pr
    }

    static var soundsOn: Bool { UserDefaults.standard.object(forKey: "sounds") as? Bool ?? true }
    static var hapticsOn: Bool { UserDefaults.standard.object(forKey: "haptics") as? Bool ?? true }

    private static var ids: [Sound: SystemSoundID] = [:]
    private static var prepared = false
    private static let light = UIImpactFeedbackGenerator(style: .light)
    private static let medium = UIImpactFeedbackGenerator(style: .medium)
    private static let rigid = UIImpactFeedbackGenerator(style: .rigid)
    private static let notify = UINotificationFeedbackGenerator()
    private static let selection = UISelectionFeedbackGenerator()

    /// Loads every sound and wakes the Taptic Engine, so the first tap isn't slow.
    static func prepare() {
        guard !prepared else { return }
        prepared = true
        for s in Sound.allCases {
            guard let url = Bundle.main.url(forResource: s.rawValue, withExtension: "wav") else { continue }
            var id: SystemSoundID = 0
            if AudioServicesCreateSystemSoundID(url as CFURL, &id) == noErr { ids[s] = id }
        }
        warm()
    }

    /// Generators go cold after a few seconds; keep them ready for the next tap.
    private static func warm() {
        light.prepare(); medium.prepare(); rigid.prepare(); notify.prepare(); selection.prepare()
    }

    private static func play(_ s: Sound) {
        guard soundsOn else { return }
        prepare()
        if let id = ids[s] { AudioServicesPlaySystemSound(id) }
    }

    private static func impact(_ g: UIImpactFeedbackGenerator, _ intensity: CGFloat = 1) {
        guard hapticsOn else { return }
        g.impactOccurred(intensity: intensity)
        g.prepare()
    }

    private static func notification(_ type: UINotificationFeedbackGenerator.FeedbackType) {
        guard hapticsOn else { return }
        notify.notificationOccurred(type)
        notify.prepare()
    }

    /// Any ordinary button.
    static func tap() {
        impact(light, 0.7)
        play(.tap)
    }

    /// Picking from a list or changing a value.
    static func select() {
        if hapticsOn { selection.selectionChanged(); selection.prepare() }
        play(.tap)
    }

    static func setTicked() {
        impact(medium)
        play(.tick)
    }

    static func setUnticked() {
        impact(light)
        play(.untick)
    }

    /// The last three seconds of rest.
    static func countdown() {
        impact(rigid, 0.6)
        play(.beep)
    }

    static func restDone() {
        notification(.warning)
        play(.done)
    }

    static func personalRecord() {
        notification(.success)
        play(.pr)
    }

    static func success() {
        notification(.success)
        play(.tick)
    }

    static func destructive() {
        notification(.error)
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
