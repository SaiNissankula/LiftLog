import Foundation
import SwiftData

/// Building a routine: add, reorder, remove and superset exercises. Shared by the iPhone
/// routine editor and the Mac routine builder so both keep `order` and supersets consistent.
public extension Routine {
    /// Adds `exercise` at `index` (the end when nil or past the end) and renumbers.
    @discardableResult
    func insert(_ exercise: Exercise, at index: Int? = nil, in context: ModelContext) -> RoutineExercise {
        var list = orderedItems
        let item = RoutineExercise(exercise: exercise, order: 0)
        context.insert(item)
        item.routine = self
        let at = min(max(index ?? list.count, 0), list.count)
        list.insert(item, at: at)
        // Dropping between two members of a superset puts the new one in it.
        if at > 0, at + 1 < list.count, let g = list[at - 1].supersetGroup, list[at + 1].supersetGroup == g {
            item.supersetGroup = g
        }
        renumber(list)
        return item
    }

    /// Moves the items at `offsets` to before `destination`, with the same meaning as SwiftUI's
    /// `onMove`. Supersets that get split up are cleaned up.
    func move(fromOffsets offsets: IndexSet, toOffset destination: Int) {
        var list = orderedItems
        let moving = offsets.sorted().map { list[$0] }
        let before = offsets.filter { $0 < destination }.count
        for i in offsets.sorted(by: >) { list.remove(at: i) }
        list.insert(contentsOf: moving, at: min(destination - before, list.count))
        renumber(list)
        tidySupersets()
    }

    func remove(_ item: RoutineExercise, in context: ModelContext) {
        let list = orderedItems.filter { $0 !== item }
        item.routine = nil
        context.delete(item)
        renumber(list)
        tidySupersets(list)
    }

    /// In a superset: takes the whole superset apart. Otherwise: supersets this item with the
    /// next one, joining the next one's superset if it already has one.
    func toggleSuperset(_ item: RoutineExercise) {
        let list = orderedItems
        if let g = item.supersetGroup {
            for i in list where i.supersetGroup == g { i.supersetGroup = nil }
        } else if let idx = list.firstIndex(where: { $0 === item }), idx + 1 < list.count {
            let g = list[idx + 1].supersetGroup ?? (list.compactMap(\.supersetGroup).max() ?? 0) + 1
            item.supersetGroup = g
            list[idx + 1].supersetGroup = g
        }
    }

    /// The items grouped the way they're performed: a superset is one block.
    var blocks: [[RoutineExercise]] {
        var out: [[RoutineExercise]] = []
        for item in orderedItems {
            if let g = item.supersetGroup, let last = out.last?.last, last.supersetGroup == g {
                out[out.count - 1].append(item)
            } else {
                out.append([item])
            }
        }
        return out
    }

    /// A copy with the same exercises and targets.
    func duplicate(in context: ModelContext) -> Routine {
        let copy = Routine(name: "\(name) copy")
        copy.notes = notes
        context.insert(copy)
        for item in orderedItems {
            guard let ex = item.exercise else { continue }
            let c = copy.insert(ex, in: context)
            c.targetSets = item.targetSets
            c.repLow = item.repLow
            c.repHigh = item.repHigh
            c.targetRPE = item.targetRPE
            c.restSeconds = item.restSeconds
            c.supersetGroup = item.supersetGroup
        }
        return copy
    }

    private func renumber(_ list: [RoutineExercise]) {
        for (i, item) in list.enumerated() where item.order != i { item.order = i }
    }

    /// A superset only makes sense for neighbours: drop group numbers left on an item with no
    /// neighbour in the same group.
    private func tidySupersets(_ list: [RoutineExercise]? = nil) {
        let list = list ?? orderedItems
        for (i, item) in list.enumerated() {
            guard let g = item.supersetGroup else { continue }
            let prev = i > 0 ? list[i - 1].supersetGroup : nil
            let next = i + 1 < list.count ? list[i + 1].supersetGroup : nil
            if prev != g && next != g { item.supersetGroup = nil }
        }
    }
}
