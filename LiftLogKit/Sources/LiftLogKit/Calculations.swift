import Foundation
import SwiftUI

public nonisolated enum Lift: Sendable {
    /// Epley, RPE-adjusted: reps in reserve (10 − RPE) are added to the reps done.
    public static func e1RM(weight: Double, reps: Int, rpe: Double?) -> Double {
        guard weight > 0, reps > 0 else { return 0 }
        let rir = rpe.map { max(0, 10 - $0) } ?? 0
        let effective = Double(reps) + rir
        if effective <= 1 { return weight }
        return weight * (1 + effective / 30)
    }

    /// Warmup ramp toward a working weight, rounded to the smallest plate jump.
    public static func warmupRamp(to working: Double, bar: Double, step: Double) -> [(weight: Double, reps: Int)] {
        guard working > 0 else { return [] }
        let start = max(bar, 0)
        var out: [(Double, Int)] = []
        if start > 0, start < working * 0.6 { out.append((start, 10)) }
        for (pct, reps) in [(0.5, 5), (0.7, 3), (0.85, 2)] {
            let w = Units.round(working * pct, to: step)
            if w > (out.last?.0 ?? 0), w < working { out.append((w, reps)) }
        }
        return out
    }
}

public nonisolated enum RPE: Sendable {
    public static let values: [Double] = stride(from: 6.0, through: 10.0, by: 0.5).map { $0 }
    public static func format(_ v: Double) -> String {
        v.truncatingRemainder(dividingBy: 1) == 0 ? String(Int(v)) : String(format: "%.1f", v)
    }
}

public nonisolated enum WeightUnit: String, CaseIterable, Identifiable, Sendable {
    case lb, kg
    public var id: String { rawValue }
    public var smallestJump: Double { self == .lb ? 5 : 2.5 }
    public var defaultBar: Double { self == .lb ? 45 : 20 }
    /// The usual plate in a pin-loaded weight stack.
    public var stackStep: Double { self == .lb ? 10 : 5 }
    public var defaultPlates: [PlateSpec] {
        switch self {
        case .lb: [45, 35, 25, 10, 5, 2.5].map { PlateSpec(size: $0, pairs: $0 == 45 ? 4 : 2) }
        case .kg: [25, 20, 15, 10, 5, 2.5, 1.25].map { PlateSpec(size: $0, pairs: $0 >= 20 ? 4 : 2) }
        }
    }
}

public nonisolated enum Units: Sendable {
    public static var current: WeightUnit {
        WeightUnit(rawValue: UserDefaults.standard.string(forKey: "unit") ?? "lb") ?? .lb
    }
    public static var symbol: String { current.rawValue }

    /// First-run unit for a device with no setting yet (the App Clip): lb in the US, or wherever
    /// the region's measurement system is US customary; kg elsewhere. Region wins over the
    /// Measurement System setting, since a US lifter with metric temperatures still loads lb plates.
    public static func defaultUnit(for locale: Locale) -> WeightUnit {
        if locale.region == .unitedStates || locale.measurementSystem == .us { return .lb }
        return .kg
    }
    /// Carries follow the weight unit: yards with lb, meters with kg.
    public static var distanceSymbol: String { current == .lb ? "yd" : "m" }
    public static var distanceStep: Double { 5 }

    public static func format(_ w: Double) -> String {
        if w.truncatingRemainder(dividingBy: 1) == 0 { return String(Int(w)) }
        let s = String(format: "%.2f", w)
        return s.replacingOccurrences(of: #"\.?0+$"#, with: "", options: .regularExpression)
    }

    public static func round(_ w: Double, to step: Double) -> Double {
        guard step > 0 else { return w }
        return (w / step).rounded() * step
    }
}

public nonisolated struct PlateSpec: Codable, Hashable, Identifiable, Sendable {
    public var size: Double
    /// Number of pairs you own (one per side).
    public var pairs: Int
    public var id: Double { size }
    public init(size: Double, pairs: Int) { self.size = size; self.pairs = pairs }
}

public nonisolated enum PlateInventory: Sendable {
    public static var plates: [PlateSpec] {
        get {
            let key = "plates.\(Units.current.rawValue)"
            if let data = UserDefaults.standard.data(forKey: key),
               let list = try? JSONDecoder().decode([PlateSpec].self, from: data) { return list }
            return Units.current.defaultPlates
        }
        set {
            let key = "plates.\(Units.current.rawValue)"
            UserDefaults.standard.set(try? JSONEncoder().encode(newValue), forKey: key)
        }
    }

    public struct Load: Sendable {
        public var perSide: [Double]
        public var achieved: Double
        public var target: Double
        public var exact: Bool { abs(achieved - target) < 0.001 }
    }

    /// Greedy per-side load using only the plates you own.
    public static func load(target: Double, bar: Double, plates: [PlateSpec] = plates) -> Load {
        var remaining = (target - bar) / 2
        var side: [Double] = []
        if remaining > 0 {
            for p in plates.sorted(by: { $0.size > $1.size }) {
                var used = 0
                while used < p.pairs, remaining + 0.0001 >= p.size {
                    side.append(p.size)
                    remaining -= p.size
                    used += 1
                }
            }
        }
        let achieved = bar + 2 * side.reduce(0, +)
        return Load(perSide: side, achieved: achieved, target: target)
    }
}

/// Pin-loaded weight stacks: which plate the pin goes in, and what's left for an add-on.
public nonisolated enum WeightStack: Sendable {
    public static func pin(weight: Double, step: Double) -> (plate: Int, extra: Double) {
        guard step > 0 else { return (1, 0) }
        let plate = max(1, Int((weight / step + 0.0001).rounded(.down)))
        return (plate, max(0, weight - Double(plate) * step))
    }
}

public extension TimeInterval {
    var clock: String {
        let t = Int(self.rounded())
        return t >= 3600 ? String(format: "%d:%02d:%02d", t / 3600, (t % 3600) / 60, t % 60)
                         : String(format: "%d:%02d", t / 60, t % 60)
    }
}

public extension Color {
    static let liftGreen = Color(red: 0.32, green: 0.78, blue: 0.20)
    static func plate(_ size: Double) -> Color {
        let lb = Units.current == .lb
        switch size {
        case lb ? 45 : 25: return .red
        case lb ? 35 : 20: return .blue
        case lb ? 25 : 15: return .yellow
        case lb ? 10 : 10: return .green
        case lb ? 5 : 5: return .white
        default: return .gray
        }
    }
}
