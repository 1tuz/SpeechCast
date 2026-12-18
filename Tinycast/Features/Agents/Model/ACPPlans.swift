import Foundation

struct ACPPlans: Equatable, Sendable, Codable {
    private(set) var plans: [ACPPlan] = []

    mutating func apply(_ event: ACPEvent) {
        switch event {
        case .plan(let entries):
            let plan = ACPPlan(id: ACPPlan.legacyID, source: .items(entries))
            upsert(plan)
        case .planUpdate(let plan):
            upsert(plan)
        case .planRemoved(let id):
            plans.removeAll { $0.id == id }
        default:
            break
        }
    }

    var primary: ACPPlan? {
        plans.first { if case .items = $0.source { return true } else { return false } }
    }

    var progress: (done: Int, total: Int)? {
        guard let primary, let entries = primary.entries, !entries.isEmpty else { return nil }
        return (primary.completedCount, entries.count)
    }

    private mutating func upsert(_ plan: ACPPlan) {
        if let index = plans.firstIndex(where: { $0.id == plan.id }) {
            plans[index] = plan
        } else {
            plans.append(plan)
        }
    }
}
