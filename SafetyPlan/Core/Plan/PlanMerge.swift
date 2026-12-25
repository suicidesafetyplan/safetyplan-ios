import Foundation

/// Adds one plan to another without losing or repeating anything. Used when a file is imported with "Add",
/// and when an old plan is imported again after a failure.
nonisolated enum PlanMerge {
    struct Result: Sendable {
        var plan: Plan
        /// Entries that were added.
        var added: [PlanItem]
        var otherChanged: Bool
    }

    /// Entries that are already in `existing` are skipped. Repeats inside `incoming` itself are kept, because
    /// the person wrote them twice. New ones go to the end.
    static func add(_ incoming: Plan, to existing: Plan) -> Result {
        var plan = existing
        var added: [PlanItem] = []
        var ids = Set(existing.items.map(\.id))
        for var item in incoming.items where !item.isBlank && !isCovered(item, by: existing.items) {
            while !ids.insert(item.id).inserted { item.id = UUID().uuidString }
            plan.items.append(item)
            added.append(item)
        }
        plan.other = join(existing.other, incoming.other)
        return Result(plan: plan, added: added, otherChanged: plan.other != existing.other)
    }

    /// Whether everything `item` says is already in one of `items`.
    static func isCovered(_ item: PlanItem, by items: [PlanItem]) -> Bool {
        let name = PlanText.key(item.text), hasPhone = !PlanText.isBlank(item.phone ?? "")
        return items.contains { other in
            guard other.section == item.section else { return false }
            let sameName = PlanText.key(other.text) == name
            guard hasPhone else { return sameName }
            guard PhoneNumber.isSame(other.phone, item.phone) else { return false }
            return sameName || name.isEmpty
        }
    }

    /// Someone changed `base` to `text` while the plan's own text became `current`: both are kept.
    static func edited(_ text: String, from base: String, now current: String) -> String {
        guard current != base else { return text }
        guard current.hasPrefix(base) else { return join(text, current) }
        return join(text, PlanText.trimmed(String(current.dropFirst(base.count))))
    }

    static func join(_ existing: String, _ incoming: String) -> String {
        if PlanText.isBlank(incoming) { return existing }
        if PlanText.isBlank(existing) { return incoming }
        if PlanText.key(existing).contains(PlanText.key(incoming)) { return existing }
        return existing + "\n\n" + incoming
    }
}
