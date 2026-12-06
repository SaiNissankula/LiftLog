import Compression
import Foundation
import SwiftData
import UniformTypeIdentifiers

/// One program packed to travel inside an iMessage URL or a `.liftlog` file (#60).
/// Carries the cycle, each routine's targets and supersets, and each exercise's muscles and
/// logging mechanics — with no personal notes, cues, or history.
public nonisolated struct SharedProgram: Codable, Equatable, Sendable {
    public static let currentVersion = 1
    public static let fileExtension = "liftlog"
    public static let utTypeIdentifier = "com.sainissankula.liftlog.program"
    public static let urlScheme = "liftlog"
    /// The domain share links and the App Clip live on (#97). The Xcode project's
    /// `LIFTLOG_LINK_DOMAIN` build setting (used by the entitlements) must match; a test checks it.
    public static let linkDomain = "sainissankula.github.io"
    /// Share links open the App Clip when LiftLog isn't installed. Older links on
    /// github.com/SaiNissankula/LiftLog still decode: only the `?p=` query matters.
    public static let messageBaseURL = "https://\(linkDomain)/r"
    public static let queryKey = "p"
    public static let appGroup = "group.com.sainissankula.liftlog"

    public static var contentType: UTType {
        UTType(utTypeIdentifier)
            ?? UTType(filenameExtension: fileExtension, conformingTo: .json)
            ?? .json
    }

    public var version: Int
    public var name: String
    public var slots: [Slot]
    public var routines: [RoutineSpec]
    public var exercises: [ExerciseSpec]

    public init(version: Int = SharedProgram.currentVersion,
                name: String,
                slots: [Slot],
                routines: [RoutineSpec],
                exercises: [ExerciseSpec]) {
        self.version = version
        self.name = name
        self.slots = slots
        self.routines = routines
        self.exercises = exercises
    }

    // MARK: Nested specs

    public nonisolated struct Slot: Codable, Equatable, Sendable {
        /// Index into `routines`, or `nil` for a planned rest day.
        public var routine: Int?

        public var isRest: Bool { routine == nil }

        public init(routine: Int? = nil) {
            self.routine = routine
        }

        private enum CodingKeys: String, CodingKey {
            case routine, rest
        }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            if let r = try c.decodeIfPresent(Int.self, forKey: .routine) {
                self.routine = r
            } else {
                _ = try c.decodeIfPresent(Bool.self, forKey: .rest)
                self.routine = nil
            }
        }

        public func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            if let routine {
                try c.encode(routine, forKey: .routine)
            } else {
                try c.encode(true, forKey: .rest)
            }
        }
    }

    public nonisolated struct RoutineSpec: Codable, Equatable, Sendable {
        public var name: String
        public var items: [ItemSpec]

        public init(name: String, items: [ItemSpec]) {
            self.name = name
            self.items = items
        }
    }

    public nonisolated struct ItemSpec: Codable, Equatable, Sendable {
        public var exercise: Int
        public var sets: Int
        public var repLow: Int
        public var repHigh: Int
        public var rpe: Double?
        public var rest: Int
        public var superset: Int?

        public init(exercise: Int, sets: Int, repLow: Int, repHigh: Int,
                    rpe: Double? = nil, rest: Int = 120, superset: Int? = nil) {
            self.exercise = exercise
            self.sets = sets
            self.repLow = repLow
            self.repHigh = repHigh
            self.rpe = rpe
            self.rest = rest
            self.superset = superset
        }
    }

    public nonisolated struct ExerciseSpec: Codable, Equatable, Sendable {
        public var name: String
        public var equipment: Equipment
        public var primary: [String]
        public var secondary: [String]
        public var tracking: Tracking
        public var unilateral: Bool
        public var singleBell: Bool
        public var plateLoaded: Bool
        public var sideRest: Int
        public var defaultRest: Int
        /// Present for built-in exercises (e.g. "bench-press"), so an import still matches when
        /// the recipient renamed a built-in in their library.
        public var seedKey: String?
        /// The sender's `Exercise.uid`. Matches first, so a program shared between your own
        /// devices (or re-imported) attaches to the same exercise even after a rename.
        public var uid: String?

        public init(name: String,
                    equipment: Equipment,
                    primary: [String],
                    secondary: [String] = [],
                    tracking: Tracking = .reps,
                    unilateral: Bool = false,
                    singleBell: Bool = false,
                    plateLoaded: Bool = false,
                    sideRest: Int = 20,
                    defaultRest: Int = 120,
                    seedKey: String? = nil,
                    uid: String? = nil) {
            self.name = name
            self.equipment = equipment
            self.primary = primary
            self.secondary = secondary
            self.tracking = tracking
            self.unilateral = unilateral
            self.singleBell = singleBell
            self.plateLoaded = plateLoaded
            self.sideRest = sideRest
            self.defaultRest = defaultRest
            self.seedKey = seedKey
            self.uid = uid
        }

        private enum CodingKeys: String, CodingKey {
            case name, equipment, primary, secondary
            case tracking, unilateral, singleBell, plateLoaded, sideRest, defaultRest, seedKey
            case uid = "id"
        }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            name = try c.decode(String.self, forKey: .name)
            equipment = (try? c.decode(Equipment.self, forKey: .equipment)) ?? .other
            primary = (try? c.decode([String].self, forKey: .primary)) ?? []
            secondary = (try? c.decode([String].self, forKey: .secondary)) ?? []
            tracking = (try? c.decode(Tracking.self, forKey: .tracking)) ?? .reps
            unilateral = (try? c.decode(Bool.self, forKey: .unilateral)) ?? false
            singleBell = (try? c.decode(Bool.self, forKey: .singleBell)) ?? false
            plateLoaded = (try? c.decode(Bool.self, forKey: .plateLoaded)) ?? false
            sideRest = (try? c.decode(Int.self, forKey: .sideRest)) ?? 20
            defaultRest = (try? c.decode(Int.self, forKey: .defaultRest)) ?? 120
            seedKey = try? c.decodeIfPresent(String.self, forKey: .seedKey)
            uid = try? c.decodeIfPresent(String.self, forKey: .uid)
        }

        public func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encode(name, forKey: .name)
            try c.encode(equipment, forKey: .equipment)
            try c.encode(primary, forKey: .primary)
            if !secondary.isEmpty { try c.encode(secondary, forKey: .secondary) }
            if tracking != .reps { try c.encode(tracking, forKey: .tracking) }
            if unilateral { try c.encode(true, forKey: .unilateral) }
            if singleBell { try c.encode(true, forKey: .singleBell) }
            if plateLoaded { try c.encode(true, forKey: .plateLoaded) }
            if unilateral && sideRest != 20 { try c.encode(sideRest, forKey: .sideRest) }
            if defaultRest != 120 { try c.encode(defaultRest, forKey: .defaultRest) }
            if let seedKey, !seedKey.isEmpty { try c.encode(seedKey, forKey: .seedKey) }
            if let uid, !uid.isEmpty { try c.encode(uid, forKey: .uid) }
        }
    }

    public nonisolated enum ShareError: LocalizedError, Equatable, Sendable {
        case emptyProgram
        case unreadable
        case newerVersion(Int)

        public var errorDescription: String? {
            switch self {
            case .emptyProgram:
                "Add at least one workout to the cycle before sharing."
            case .unreadable:
                "That program couldn't be read."
            case .newerVersion(let v):
                "That program uses format v\(v). Update LiftLog to open it."
            }
        }
    }
}

// MARK: - Display summaries (shared by bubble, drawer, iOS and Mac)

public nonisolated extension SharedProgram {
    struct SlotSummary: Equatable, Sendable {
        public let index: Int
        public let isRest: Bool
        public let title: String
        public let exerciseCount: Int
        public let exerciseList: String
    }

    var displayName: String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "Untitled program" : trimmed
    }

    var workoutCount: Int { slots.filter { !$0.isRest }.count }
    var restCount: Int { slots.filter(\.isRest).count }

    /// For example: "6 slots · 4 workouts, 2 rest days".
    var summaryLine: String {
        let slotWord = slots.count == 1 ? "1 slot" : "\(slots.count) slots"
        let workoutWord = workoutCount == 1 ? "1 workout" : "\(workoutCount) workouts"
        guard restCount > 0 else { return "\(slotWord) · \(workoutWord)" }
        let restWord = restCount == 1 ? "1 rest day" : "\(restCount) rest days"
        return "\(slotWord) · \(workoutWord), \(restWord)"
    }

    var slotSummaries: [SlotSummary] {
        slots.prefix(14).enumerated().map { idx, slot in
            guard let rIdx = slot.routine, routines.indices.contains(rIdx) else {
                return SlotSummary(index: idx, isRest: true, title: "Rest", exerciseCount: 0, exerciseList: "")
            }
            let r = routines[rIdx]
            let title = r.name.trimmingCharacters(in: .whitespacesAndNewlines)
            let liftNames = r.items.compactMap { exercises.indices.contains($0.exercise) ? exercises[$0.exercise].name : nil }
            return SlotSummary(
                index: idx,
                isRest: false,
                title: title.isEmpty ? "Workout" : title,
                exerciseCount: liftNames.count,
                exerciseList: liftNames.joined(separator: " · ")
            )
        }
    }

    /// Working sets planned per primary muscle across one cycle, most first.
    var plannedSets: [(muscle: String, sets: Int)] {
        var counts: [String: Int] = [:]
        for slot in slots.prefix(14) {
            guard let rIdx = slot.routine, routines.indices.contains(rIdx) else { continue }
            for item in routines[rIdx].items where exercises.indices.contains(item.exercise) {
                let raw = exercises[item.exercise].primary.first ?? "Other"
                let muscle = Muscles.normalized(raw)
                counts[muscle, default: 0] += max(1, item.sets)
            }
        }
        return counts.map { ($0.key, $0.value) }.sorted { $0.1 != $1.1 ? $0.1 > $1.1 : $0.0 < $1.0 }
    }

    var totalPlannedSets: Int {
        plannedSets.reduce(0) { $0 + $1.sets }
    }
}

// MARK: - Wire encoding (.liftlog JSON + compressed URL query)

public nonisolated extension SharedProgram {
    func validated() throws -> SharedProgram {
        if version > Self.currentVersion { throw ShareError.newerVersion(version) }
        guard version >= 1, !slots.isEmpty, workoutCount > 0 else { throw ShareError.unreadable }
        var copy = self
        if copy.slots.count > 14 { copy.slots = Array(copy.slots.prefix(14)) }
        for slot in copy.slots {
            if let r = slot.routine, !copy.routines.indices.contains(r) {
                throw ShareError.unreadable
            }
        }
        for r in copy.routines {
            for item in r.items where !copy.exercises.indices.contains(item.exercise) {
                throw ShareError.unreadable
            }
        }
        return copy
    }

    /// Readable UTF-8 JSON written to `.liftlog` files.
    func fileData() throws -> Data {
        guard !slots.isEmpty, workoutCount > 0 else { throw ShareError.emptyProgram }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(self)
    }

    static let maxFileBytes = 524_288
    static let maxTokenBytes = 16_384
    static let maxDecompressedBytes = 262_144

    static func decode(fileData data: Data) throws -> SharedProgram {
        guard !data.isEmpty, data.count <= maxFileBytes else { throw ShareError.unreadable }
        // Peek at `version` first so future versions fail with a clear message even if schema grows.
        struct VersionHeader: Decodable { let version: Int }
        if let header = try? JSONDecoder().decode(VersionHeader.self, from: data),
           header.version > currentVersion {
            throw ShareError.newerVersion(header.version)
        }
        guard let decoded = try? JSONDecoder().decode(SharedProgram.self, from: data) else {
            throw ShareError.unreadable
        }
        return try decoded.validated()
    }

    /// Compact zlib + base64url token for URL query items.
    func encodedToken() throws -> String {
        guard !slots.isEmpty, workoutCount > 0 else { throw ShareError.emptyProgram }
        let compact = try JSONEncoder().encode(self)
        guard let compressed = Self.compressZlib(compact) else { throw ShareError.unreadable }
        return Self.base64URLEncode(compressed)
    }

    static func decode(token: String) throws -> SharedProgram {
        guard !token.isEmpty, token.utf8.count <= maxTokenBytes,
              let compressed = base64URLDecode(token),
              let data = decompressZlib(compressed, maxOutputBytes: maxDecompressedBytes) else {
            throw ShareError.unreadable
        }
        return try decode(fileData: data)
    }

    /// HTTP(S) URL carried by `MSMessage.url` across iMessage.
    func messageURL() throws -> URL {
        var components = URLComponents(string: Self.messageBaseURL)!
        components.queryItems = [URLQueryItem(name: Self.queryKey, value: try encodedToken())]
        guard let url = components.url else { throw ShareError.unreadable }
        return url
    }

    /// Custom-scheme URL opened by the Messages extension to foreground LiftLog.
    func appImportURL() throws -> URL {
        var components = URLComponents()
        components.scheme = Self.urlScheme
        components.host = "program"
        components.queryItems = [URLQueryItem(name: Self.queryKey, value: try encodedToken())]
        guard let url = components.url else { throw ShareError.unreadable }
        return url
    }

    /// Reads either an iMessage / `liftlog://` URL or a `.liftlog` file URL.
    static func decode(from url: URL) throws -> SharedProgram {
        if url.isFileURL {
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            if let size = (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize,
               size > maxFileBytes {
                throw ShareError.unreadable
            }
            guard let data = try? Data(contentsOf: url, options: .mappedIfSafe),
                  data.count <= maxFileBytes else { throw ShareError.unreadable }
            return try decode(fileData: data)
        }
        if let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
           let token = components.queryItems?.first(where: { $0.name == queryKey })?.value {
            return try decode(token: token)
        }
        throw ShareError.unreadable
    }

    /// Writes `<Program Name>.liftlog` into a temporary folder for `ShareLink` / share sheets.
    func writeTemporaryFile() throws -> URL {
        let data = try fileData()
        let safe = displayName
            .replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ":", with: "-")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let filename = (safe.isEmpty ? "Program" : safe) + ".\(Self.fileExtension)"
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(filename)
        try data.write(to: url, options: .atomic)
        return url
    }

    private static func base64URLEncode(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    private static func base64URLDecode(_ string: String) -> Data? {
        var b64 = string
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        let remainder = b64.count % 4
        if remainder > 0 {
            b64 += String(repeating: "=", count: 4 - remainder)
        }
        return Data(base64Encoded: b64)
    }

    private static func compressZlib(_ input: Data) -> Data? {
        guard !input.isEmpty else { return nil }
        let capacity = max(input.count + 512, 1024)
        var out = Data(count: capacity)
        let written = out.withUnsafeMutableBytes { dst in
            input.withUnsafeBytes { src in
                guard let dstBase = dst.bindMemory(to: UInt8.self).baseAddress,
                      let srcBase = src.bindMemory(to: UInt8.self).baseAddress else { return 0 }
                return compression_encode_buffer(dstBase, capacity, srcBase, input.count, nil, COMPRESSION_ZLIB)
            }
        }
        guard written > 0 else { return nil }
        out.count = written
        return out
    }

    /// Bounded raw-deflate decompression so a crafted zip-bomb token never allocates past `maxOutputBytes`.
    private static func decompressZlib(_ compressed: Data, maxOutputBytes: Int) -> Data? {
        guard !compressed.isEmpty else { return nil }
        // Allocate 1 extra byte so filling the buffer means the payload exceeded `maxOutputBytes`.
        let probeCapacity = maxOutputBytes + 1
        var out = Data(count: probeCapacity)
        let decoded = out.withUnsafeMutableBytes { dst in
            compressed.withUnsafeBytes { src in
                guard let dstBase = dst.bindMemory(to: UInt8.self).baseAddress,
                      let srcBase = src.bindMemory(to: UInt8.self).baseAddress else { return 0 }
                return compression_decode_buffer(dstBase, probeCapacity, srcBase, compressed.count, nil, COMPRESSION_ZLIB)
            }
        }
        guard decoded > 0, decoded <= maxOutputBytes else { return nil }
        out.count = decoded
        return out
    }
}

// MARK: - SwiftData export, duplicate check, and import

public struct ProgramImportResult {
    public let program: Program
    public let newExercises: [String]
}

public extension SharedProgram {
    init(program: Program) {
        self = Self.pack(name: program.name,
                         cycle: program.cycle.prefix(Program.maxSlots).map { $0.isRest ? nil : $0.routine })
    }

    /// One routine as a one-slot program: what "Share routine" sends and the App Clip runs (#97).
    init(routine: Routine) {
        self = Self.pack(name: routine.name, cycle: [routine])
    }

    /// True for a one-routine share: no rest days, one workout.
    var isSingleRoutine: Bool { slots.count == 1 && !slots[0].isRest }

    /// Packs a cycle (nil = rest day). Routines and exercises used more than once are stored once.
    private static func pack(name: String, cycle: [Routine?]) -> SharedProgram {
        var routineMap: [PersistentIdentifier: Int] = [:]
        var routineSpecs: [RoutineSpec] = []
        var exerciseMap: [PersistentIdentifier: Int] = [:]
        var exerciseSpecs: [ExerciseSpec] = []

        func exerciseIndex(for ex: Exercise) -> Int {
            if let idx = exerciseMap[ex.persistentModelID] { return idx }
            let primary = ex.primaryMuscles.map(Muscles.normalized).filter { !$0.isEmpty }
            let secondary = ex.secondaryMuscles.map(Muscles.normalized)
                .filter { !$0.isEmpty && !primary.contains($0) }
            let spec = ExerciseSpec(
                name: ex.name.trimmingCharacters(in: .whitespacesAndNewlines),
                equipment: ex.equipment,
                primary: primary.isEmpty ? [Muscles.guess(ex.name)] : primary,
                secondary: secondary,
                tracking: ex.tracking,
                unilateral: ex.unilateral,
                singleBell: ex.singleBell,
                plateLoaded: ex.plateLoaded,
                sideRest: ex.sideRestSeconds,
                defaultRest: ex.defaultRestSeconds,
                seedKey: ex.isCustom ? nil : (ex.seedKey ?? SeedData.key(ex.name)),
                uid: ex.uid.isEmpty ? nil : ex.uid
            )
            let idx = exerciseSpecs.count
            exerciseSpecs.append(spec)
            exerciseMap[ex.persistentModelID] = idx
            return idx
        }

        func routineIndex(for routine: Routine) -> Int {
            if let idx = routineMap[routine.persistentModelID] { return idx }
            let items: [ItemSpec] = routine.orderedItems.compactMap { item in
                guard let ex = item.exercise else { return nil }
                return ItemSpec(
                    exercise: exerciseIndex(for: ex),
                    sets: item.targetSets,
                    repLow: item.repLow,
                    repHigh: item.repHigh,
                    rpe: item.targetRPE,
                    rest: item.restSeconds,
                    superset: item.supersetGroup
                )
            }
            let idx = routineSpecs.count
            routineSpecs.append(RoutineSpec(name: routine.name, items: items))
            routineMap[routine.persistentModelID] = idx
            return idx
        }

        let builtSlots: [Slot] = cycle.map { routine in
            guard let routine else { return Slot(routine: nil) }
            return Slot(routine: routineIndex(for: routine))
        }

        return SharedProgram(
            version: Self.currentVersion,
            name: name,
            slots: builtSlots,
            routines: routineSpecs,
            exercises: exerciseSpecs
        )
    }

    /// Exercises in the payload that aren't in the user's library yet (matched by `uid`, then `seedKey`, else name + equipment).
    func newExerciseNames(in context: ModelContext) -> [String] {
        SeedData.assignSeedKeys(context)
        let existing = (try? context.fetch(FetchDescriptor<Exercise>())) ?? []
        var seen: Set<String> = []
        var missing: [String] = []
        for spec in exercises {
            let trimmed = spec.name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            let dedupKey = spec.uid.map { "id:\($0)" } ?? spec.seedKey.map { "seed:\($0)" } ?? "\(trimmed.lowercased())|\(spec.equipment.rawValue)"
            guard seen.insert(dedupKey).inserted else { continue }
            if Self.matchExercise(spec, in: existing) == nil {
                missing.append(trimmed)
            }
        }
        return missing
    }

    /// True when a program in `context` already has the same name and cycle structure.
    func matchesExistingProgram(in context: ModelContext) -> Bool {
        SeedData.assignSeedKeys(context)
        let all = (try? context.fetch(FetchDescriptor<Program>())) ?? []
        let targetSignature = canonicalSignature
        return all.contains { existing in
            existing.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == displayName.lowercased()
                && SharedProgram(program: existing).canonicalSignature == targetSignature
        }
    }

    /// Matches a shared exercise against `library`: the sender's stable `uid` first, then built-in
    /// `seedKey` (so renamed built-ins still match), then case-insensitive name + equipment. Deterministic sort picks the same
    /// canonical `keep` row as `StoreMaintenance.mergeDuplicateBuiltIns` during an iCloud sync merge.
    private static func matchExercise(_ spec: ExerciseSpec, in library: [Exercise]) -> Exercise? {
        func canonicalOrder(_ a: Exercise, _ b: Exercise) -> Bool {
            if a.isCustom != b.isCustom { return !a.isCustom && b.isCustom }
            if a.createdAt != b.createdAt { return a.createdAt < b.createdAt }
            return a.uid < b.uid
        }
        if let uid = spec.uid, !uid.isEmpty,
           let byID = library.filter({ $0.uid == uid }).min(by: canonicalOrder) {
            return byID
        }
        if let sk = spec.seedKey, !sk.isEmpty,
           let bySeed = library.filter({ $0.seedKey == sk }).min(by: canonicalOrder) {
            return bySeed
        }
        let nameKey = spec.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !nameKey.isEmpty else { return nil }
        return library.filter {
            $0.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == nameKey
                && $0.equipment == spec.equipment
        }.min(by: canonicalOrder)
    }

    /// Finds or creates the library exercise for each payload exercise (all of them, or only
    /// `indices`). Matches by `uid`, `seedKey`, then name + equipment, like `importInto`; unknown
    /// exercises are created as custom ones. Keys are indices into `exercises`.
    func resolveExercises(_ indices: Set<Int>? = nil,
                          in context: ModelContext) -> (exercises: [Int: Exercise], newNames: [String]) {
        SeedData.assignSeedKeys(context)
        var library = (try? context.fetch(FetchDescriptor<Exercise>())) ?? []
        let activeUnit = UnitSync.settings(in: context)?.unit ?? Units.current
        var newNames: [String] = []
        var resolved: [Int: Exercise] = [:]

        for (idx, spec) in exercises.enumerated() where indices?.contains(idx) ?? true {
            let trimmed = spec.name.trimmingCharacters(in: .whitespacesAndNewlines)
            let name = trimmed.isEmpty ? "Exercise" : trimmed
            if let match = Self.matchExercise(spec, in: library) {
                resolved[idx] = match
                continue
            }
            let primary = spec.primary.map(Muscles.normalized).filter { !$0.isEmpty }
            let secondary = spec.secondary.map(Muscles.normalized)
                .filter { !$0.isEmpty && !primary.contains($0) }
            let created = Exercise(
                name: name,
                equipment: spec.equipment,
                primary: primary.isEmpty ? [Muscles.guess(name)] : primary,
                secondary: secondary,
                barWeight: spec.equipment == .barbell ? activeUnit.defaultBar : 0,
                rest: max(0, spec.defaultRest),
                isCustom: true,
                singleBell: spec.singleBell,
                plateLoaded: spec.plateLoaded,
                tracking: spec.tracking,
                unilateral: spec.unilateral
            )
            created.sideRestSeconds = max(0, spec.sideRest)
            created.unitRaw = activeUnit.rawValue
            context.insert(created)
            library.append(created)
            newNames.append(name)
            resolved[idx] = created
        }
        return (resolved, newNames)
    }

    /// A fresh `Routine` from one routine of the payload, items filled in from `exercises`.
    private func makeRoutine(_ rSpec: RoutineSpec, exercises: [Int: Exercise],
                             in context: ModelContext) -> Routine {
        let rName = rSpec.name.trimmingCharacters(in: .whitespacesAndNewlines)
        let routine = Routine(name: rName.isEmpty ? "Workout" : rName)
        context.insert(routine)
        for itemSpec in rSpec.items {
            guard let ex = exercises[itemSpec.exercise] else { continue }
            let item = routine.insert(ex, in: context)
            item.targetSets = max(1, itemSpec.sets)
            let low = max(1, itemSpec.repLow)
            item.repLow = low
            item.repHigh = max(low, itemSpec.repHigh)
            item.targetRPE = itemSpec.rpe
            item.restSeconds = max(0, itemSpec.rest)
            item.supersetGroup = itemSpec.superset
        }
        return routine
    }

    /// Copies one routine of the payload into `context` as a plain routine (no program): how the
    /// App Clip runs a share and how the full app takes the App Clip's routine over (#97).
    /// Only that routine's exercises are matched or created. Not saved: the caller saves.
    func importRoutine(at index: Int, into context: ModelContext) throws -> (routine: Routine, exercises: [Int: Exercise]) {
        let valid = try validated()
        guard valid.routines.indices.contains(index) else { throw ShareError.unreadable }
        let rSpec = valid.routines[index]
        let (resolved, _) = valid.resolveExercises(Set(rSpec.items.map(\.exercise)), in: context)
        return (valid.makeRoutine(rSpec, exercises: resolved, in: context), resolved)
    }

    /// Copies the program into `context` as an inactive `Program` with fresh `Routine` copies.
    /// Matches existing exercises by `uid`, `seedKey`, or name + equipment, and creates unknown ones as custom exercises.
    @discardableResult
    func importInto(_ context: ModelContext, asCopy: Bool = false) throws -> ProgramImportResult {
        let valid = try validated()
        let (resolved, newNames) = valid.resolveExercises(in: context)

        let createdRoutines: [Routine] = valid.routines.map { valid.makeRoutine($0, exercises: resolved, in: context) }

        let targetName = finalProgramName(in: context, asCopy: asCopy)
        let program = Program.make(named: targetName, in: context)
        program.isActive = false
        for slot in valid.slots.prefix(Program.maxSlots) {
            if let rIdx = slot.routine, createdRoutines.indices.contains(rIdx) {
                program.add(createdRoutines[rIdx], in: context)
            } else {
                program.addRest(in: context)
            }
        }
        context.saveOrReport("the shared program")
        return ProgramImportResult(program: program, newExercises: newNames)
    }

    private func finalProgramName(in context: ModelContext, asCopy: Bool) -> String {
        let base = displayName
        guard asCopy else { return base }
        let taken = Set(((try? context.fetch(FetchDescriptor<Program>())) ?? [])
            .map { $0.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() })
        var candidate = "\(base) copy"
        var n = 2
        while taken.contains(candidate.lowercased()) {
            candidate = "\(base) copy \(n)"
            n += 1
        }
        return candidate
    }

    private var canonicalSignature: String {
        slots.prefix(14).map { slot in
            guard let rIdx = slot.routine, routines.indices.contains(rIdx) else { return "REST" }
            let r = routines[rIdx]
            let rTitle = r.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let itemsSig = r.items.compactMap { item -> String? in
                guard exercises.indices.contains(item.exercise) else { return nil }
                let ex = exercises[item.exercise]
                let exKey = ex.seedKey ?? ex.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                return "\(exKey):\(ex.equipment.rawValue):\(item.sets)x\(item.repLow)-\(item.repHigh)"
            }.joined(separator: ",")
            return "W(\(rTitle))[\(itemsSig)]"
        }.joined(separator: "|")
    }
}

public extension Program {
    var canShare: Bool {
        let slots = cycle
        return !slots.isEmpty && slots.contains { !$0.isRest }
    }
}

// MARK: - App Group snapshot bridge (LiftLog <-> LiftLogMessages)

public nonisolated struct SharedProgramSnapshot: Codable, Equatable, Sendable, Identifiable {
    public var id: String
    public var isActive: Bool
    public var program: SharedProgram

    public init(id: String, isActive: Bool, program: SharedProgram) {
        self.id = id
        self.isActive = isActive
        self.program = program
    }
}

/// Lightweight JSON bridge in `group.com.sainissankula.liftlog` so the Messages extension reads
/// programs instantly without touching or locking the CloudKit SwiftData store.
public nonisolated enum ProgramSnapshotStore {
    public static let group = SharedProgram.appGroup
    private static let snapshotsKey = "sharedPrograms.v1"
    private static let pendingKey = "pendingSharedProgram.v1"

    private static func fileURL(_ filename: String, directory: URL? = nil) -> URL? {
        if let directory { return directory.appendingPathComponent(filename) }
        #if targetEnvironment(simulator)
        // Unsigned CI simulator runs (`CODE_SIGNING_ALLOWED=NO`) fall back to `UserDefaults(suiteName:)`.
        return nil
        #else
        return FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group)?
            .appendingPathComponent(filename)
        #endif
    }

    private static var defaults: UserDefaults {
        UserDefaults(suiteName: group) ?? .standard
    }

    public static func saveSnapshots(_ list: [SharedProgramSnapshot], directory: URL? = nil) {
        guard let data = try? JSONEncoder().encode(list) else { return }
        if let url = fileURL("programs-share.json", directory: directory) {
            try? data.write(to: url, options: .atomic)
        } else {
            defaults.set(data, forKey: snapshotsKey)
        }
    }

    public static func loadSnapshots(directory: URL? = nil) -> [SharedProgramSnapshot] {
        let data: Data? = if let url = fileURL("programs-share.json", directory: directory) {
            try? Data(contentsOf: url)
        } else {
            defaults.data(forKey: snapshotsKey)
        }
        guard let data, let list = try? JSONDecoder().decode([SharedProgramSnapshot].self, from: data) else {
            return []
        }
        return list
    }

    public static func savePendingImport(_ program: SharedProgram?, directory: URL? = nil) {
        if let url = fileURL("pending-program-import.json", directory: directory) {
            if let program, let data = try? JSONEncoder().encode(program) {
                try? data.write(to: url, options: .atomic)
            } else {
                try? FileManager.default.removeItem(at: url)
            }
        } else if let program, let data = try? JSONEncoder().encode(program) {
            defaults.set(data, forKey: pendingKey)
        } else {
            defaults.removeObject(forKey: pendingKey)
        }
    }

    public static func consumePendingImport(directory: URL? = nil) -> SharedProgram? {
        let data: Data?
        if let url = fileURL("pending-program-import.json", directory: directory) {
            data = try? Data(contentsOf: url)
            try? FileManager.default.removeItem(at: url)
        } else {
            data = defaults.data(forKey: pendingKey)
            defaults.removeObject(forKey: pendingKey)
        }
        guard let data else { return nil }
        return try? SharedProgram.decode(fileData: data)
    }

    @MainActor
    public static func sync(from context: ModelContext, directory: URL? = nil) {
        let all = (try? context.fetch(FetchDescriptor<Program>())) ?? []
        let sorted = all.filter(\.canShare).sorted {
            if $0.isActive != $1.isActive { return $0.isActive && !$1.isActive }
            return $0.createdAt > $1.createdAt
        }
        let snapshots = sorted.map { program in
            SharedProgramSnapshot(
                id: program.uid,
                isActive: program.isActive,
                program: SharedProgram(program: program)
            )
        }
        saveSnapshots(snapshots, directory: directory)
    }
}
