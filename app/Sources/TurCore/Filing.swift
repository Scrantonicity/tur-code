import Foundation

public enum Destination: Codable, Equatable, Sendable { case lane(id: String), watch, inbox }

public enum Filing {
    public static func destination(text: String, source: TicketSource, headingToBundleID: String?, config: Config) -> Destination {
        if LinkDetector.isBareLink(text) { return .watch }
        if source == .shield, let app = headingToBundleID, let id = config.learnedFiling[app],
           config.lanes.contains(where: { $0.id == id }) {
            return .lane(id: id)
        }
        return .inbox
    }

    public static func learn(bundleID: String, laneID: String, in config: inout Config) {
        if config.lanes.contains(where: { $0.id == laneID }) { config.learnedFiling[bundleID] = laneID }
    }

    public static func listName(for destination: Destination, config: Config) -> String {
        switch destination {
        case .lane(let id): config.lanes.first { $0.id == id }?.list ?? config.capture.inboxList
        case .watch: config.capture.watchList
        case .inbox: config.capture.inboxList
        }
    }
}
