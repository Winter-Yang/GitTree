import Foundation
import GitTreeCore

struct GraphParentLink {
    var lane: Int
    var parent: String
}

struct GraphRow {
    var lane: Int
    var lanesBefore: [String?]
    var lanesAfter: [String?]
    var mergeLanes: [Int]
    var parentLinks: [GraphParentLink]
    var isNewLane: Bool
}

struct GraphLayout {
    var rows: [GraphRow]
    var laneCount: Int
}

enum GraphLayoutBuilder {
    static let maxLanes = 12

    static func build(commits: [CommitSummary]) -> GraphLayout {
        var lanes: [String?] = []
        var rows: [GraphRow] = []
        for commit in commits {
            var lane = lanes.firstIndex(where: { $0 == commit.hash }) ?? -1
            let isNewLane = lane < 0
            if lane < 0 {
                if let empty = lanes.firstIndex(where: { $0 == nil }) {
                    lane = empty
                    lanes[empty] = commit.hash
                } else {
                    lane = lanes.count
                    if lane >= maxLanes {
                        lane = maxLanes - 1
                        lanes[lane] = commit.hash
                    } else {
                        lanes.append(commit.hash)
                    }
                }
            }

            let lanesBefore = lanes
            var mergeLanes = lanesBefore.enumerated().compactMap { index, hash in
                hash == commit.hash ? index : nil
            }
            if mergeLanes.isEmpty { mergeLanes = [lane] }
            let primary = mergeLanes.contains(lane) ? lane : (mergeLanes.first ?? lane)

            var lanesAfter = lanesBefore
            if lanesAfter.indices.contains(primary) {
                lanesAfter[primary] = commit.parents.first
            }
            for index in mergeLanes where index != primary {
                if lanesAfter.indices.contains(index) { lanesAfter[index] = nil }
            }

            var parentLinks: [GraphParentLink] = []
            for (index, parent) in commit.parents.enumerated() {
                if index == 0 {
                    parentLinks.append(GraphParentLink(lane: primary, parent: parent))
                    continue
                }
                var existing = lanesAfter.firstIndex(where: { $0 == parent })
                if existing == nil {
                    existing = lanesAfter.firstIndex(where: { $0 == nil })
                    if existing == nil {
                        existing = lanesAfter.count
                        lanesAfter.append(parent)
                    } else {
                        lanesAfter[existing!] = parent
                    }
                }
                parentLinks.append(GraphParentLink(lane: min(existing ?? primary, maxLanes - 1), parent: parent))
            }

            rows.append(GraphRow(
                lane: primary,
                lanesBefore: Array(lanesBefore.prefix(maxLanes)),
                lanesAfter: Array(lanesAfter.prefix(maxLanes)),
                mergeLanes: mergeLanes,
                parentLinks: parentLinks,
                isNewLane: isNewLane
            ))
            lanes = Array(lanesAfter.prefix(maxLanes))
            while lanes.count > 1 && lanes.last == nil {
                lanes.removeLast()
            }
        }
        let count = max(1, rows.reduce(1) { partial, row in
            max(partial, max(row.lanesBefore.count, row.lanesAfter.count, row.lane + 1))
        })
        return GraphLayout(rows: rows, laneCount: min(maxLanes, count))
    }
}

let lanePalette: [UInt32] = [
    0x3B82F6, 0xF59E0B, 0x10B981, 0x8B5CF6, 0xEF4444, 0x06B6D4,
    0xEAB308, 0xEC4899, 0x84CC16, 0xF97316, 0x14B8A6, 0x6366F1
]

func laneColor(_ lane: Int) -> UInt32 {
    lanePalette[abs(lane) % lanePalette.count]
}