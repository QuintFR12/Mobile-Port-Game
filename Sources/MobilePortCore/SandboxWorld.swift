import Foundation

public enum HarborSource: String, Codable, Sendable, CaseIterable {
    case barge
    case shortsea
    case deepsea

    public var title: String {
        switch self {
        case .barge: return "Barge"
        case .shortsea: return "Shortsea"
        case .deepsea: return "Deepsea"
        }
    }
}

public enum HarborDestination: String, Codable, Sendable, CaseIterable {
    case train
    case truck

    public var title: String {
        switch self {
        case .train: return "Treinwagon"
        case .truck: return "Vrachtwagen"
        }
    }
}

public enum SandboxLocation: Hashable, Codable, Sendable {
    case source(HarborSource)
    case crane
    case destination(HarborDestination)

    public var title: String {
        switch self {
        case .source(let source): return source.title
        case .crane: return "Kraan"
        case .destination(let destination): return destination.title
        }
    }

    public var position: (x: Double, z: Double)? {
        switch self {
        case .source(let source):
            switch source {
            case .barge: return (-3.5, -4)
            case .shortsea: return (0, -4)
            case .deepsea: return (3.5, -4)
            }
        case .destination(let destination):
            return (destination == .train ? -3 : 3, 1.5)
        case .crane:
            return nil
        }
    }
}

public enum CranePhase: String, Codable, Sendable {
    case idle
    case selected
    case lifting
    case moving
    case lowering
    case verifying
}

public enum CraneDirection: Sendable {
    case left, right, forward, backward, up, down
}

public struct SandboxContainer: Identifiable, Codable, Equatable, Sendable {
    public let id: UUID
    public let source: HarborSource
    public var location: SandboxLocation
    public var loadingStatus: String
    public var destinationLevel: Int?

    public init(id: UUID = UUID(), source: HarborSource, location: SandboxLocation) {
        self.id = id
        self.source = source
        self.location = location
        self.loadingStatus = "Beschikbaar"
        self.destinationLevel = nil
    }
}

public struct SandboxCrane: Identifiable, Codable, Equatable, Sendable {
    public let id: String
    public var ownerPlayerID: String?
    public var positionX: Double
    public var positionZ: Double
    public var spreaderLevel: Double
    public var phase: CranePhase
    public var heldContainerID: UUID?

    public init(id: String, ownerPlayerID: String? = nil, positionX: Double = 0, phase: CranePhase = .idle) {
        self.id = id
        self.ownerPlayerID = ownerPlayerID
        self.positionX = positionX
        self.positionZ = -1.0
        self.spreaderLevel = 3
        self.phase = phase
        self.heldContainerID = nil
    }
}

public struct SandboxPlayer: Identifiable, Codable, Equatable, Sendable {
    public let id: String
    public var name: String
    public var positionX: Double

    public init(id: String, name: String, positionX: Double = 0) {
        self.id = id
        self.name = name
        self.positionX = positionX
    }
}

public enum HelpRequestKind: String, Codable, Sendable, CaseIterable {
    case shortseaShortage
    case deepseaCrane
    case trainOrder
    case freeCrane

    public var title: String {
        switch self {
        case .shortseaShortage: return "Tekort shortsea"
        case .deepseaCrane: return "Deepsea-kraan nodig"
        case .trainOrder: return "Treinvolgorde"
        case .freeCrane: return "Vrije kraan gezocht"
        }
    }

    public var symbolName: String {
        switch self {
        case .shortseaShortage: return "shippingbox"
        case .deepseaCrane: return "crane"
        case .trainOrder: return "tram.fill"
        case .freeCrane: return "person.crop.circle.badge.checkmark"
        }
    }
}

public struct HelpRequest: Identifiable, Codable, Equatable, Sendable {
    public let id: UUID
    public let playerID: String
    public let kind: HelpRequestKind
    public let expiresAt: Date

    public init(playerID: String, kind: HelpRequestKind, validSeconds: TimeInterval = 90) {
        id = UUID()
        self.playerID = playerID
        self.kind = kind
        expiresAt = Date().addingTimeInterval(validSeconds)
    }

    public var isActive: Bool {
        expiresAt > Date()
    }
}

public struct HarborMetrics: Codable, Equatable, Sendable {
    public var throughput: Int
    public var averageWaitSeconds: Int
    public var energyUsed: Int
    public var incidents: Int
    public var harborReward: Int

    public init(throughput: Int = 0, averageWaitSeconds: Int = 0, energyUsed: Int = 0, incidents: Int = 0, harborReward: Int = 0) {
        self.throughput = throughput
        self.averageWaitSeconds = averageWaitSeconds
        self.energyUsed = energyUsed
        self.incidents = incidents
        self.harborReward = harborReward
    }

    public var harborScore: Int {
        max(0, throughput * 100 - averageWaitSeconds * 2 - energyUsed - incidents * 250 + harborReward)
    }
}

public struct SharedContract: Identifiable, Codable, Equatable, Sendable {
    public let id: UUID
    public let title: String
    public let target: Int
    public var progress: Int
    public let expiresAt: Date

    public init(title: String, target: Int, validMinutes: Int = 10) {
        id = UUID()
        self.title = title
        self.target = target
        progress = 0
        expiresAt = Date().addingTimeInterval(TimeInterval(validMinutes * 60))
    }
}

public struct HarborUpgradeDecision: Identifiable, Codable, Equatable, Sendable {
    public let id: UUID
    public let title: String
    public var votes: Int

    public init(title: String) {
        id = UUID()
        self.title = title
        votes = 0
    }
}

public struct SandboxWorld: Codable, Equatable, Sendable {
    public var players: [SandboxPlayer]
    public var cranes: [SandboxCrane]
    public var containers: [SandboxContainer]
    public var deliveredCount: Int
    public var helpRequests: [HelpRequest]
    public var metrics: HarborMetrics
    public var contracts: [SharedContract]
    public var upgradeDecisions: [HarborUpgradeDecision]

    public init() {
        players = []
        cranes = [SandboxCrane(id: "kraan-1", positionX: 0)]
        containers = [
            SandboxContainer(source: .barge, location: .source(.barge)),
            SandboxContainer(source: .shortsea, location: .source(.shortsea)),
            SandboxContainer(source: .deepsea, location: .source(.deepsea))
        ]
        deliveredCount = 0
        helpRequests = []
        metrics = HarborMetrics()
        contracts = [SharedContract(title: "Los 3 containers", target: 3)]
        upgradeDecisions = [
            HarborUpgradeDecision(title: "Efficienter kraanlicht"),
            HarborUpgradeDecision(title: "Snellere treinzone")
        ]
    }
}

public struct SandboxRoute: Equatable, Sendable {
    public enum Stage: Sendable { case collect, deliver }
    public let containerID: UUID
    public let source: HarborSource
    public let destination: HarborDestination
    public let stage: Stage
    public let target: SandboxLocation

    public func isHorizontallyAligned(with crane: SandboxCrane) -> Bool {
        SandboxWorldMutation.isAligned(crane, with: target)
    }

    public static func active(in world: SandboxWorld, containerID: UUID?, destination: HarborDestination?) -> SandboxRoute? {
        guard let containerID, let destination,
              let container = world.containers.first(where: { $0.id == containerID }) else { return nil }
        let stage: Stage
        let target: SandboxLocation
        switch container.location {
        case .source(let source):
            stage = .collect
            target = .source(source)
        case .crane where world.cranes.contains(where: { $0.heldContainerID == containerID }):
            stage = .deliver
            target = .destination(destination)
        default: return nil
        }
        return SandboxRoute(containerID: containerID, source: container.source, destination: destination, stage: stage, target: target)
    }
}

public enum LoadingValidation: Equatable, Sendable {
    case valid
    case noContainer
    case craneNotReady
    case destinationUnavailable
}

public struct SandboxWorldMutation {
    public static let maxSpreaderLevel = 3
    public static let alignmentTolerance = 0.22

    public static func isAligned(_ crane: SandboxCrane, with location: SandboxLocation) -> Bool {
        guard let point = location.position else { return false }
        return abs(crane.positionX - point.x) <= alignmentTolerance
            && abs(crane.positionZ - point.z) <= alignmentTolerance
    }

    public static func suggestedDestination(for source: HarborSource) -> HarborDestination {
        source == .shortsea ? .truck : .train
    }

    public static func stackHeight(world: SandboxWorld, destination: HarborDestination) -> Int {
        world.containers.filter { $0.location == .destination(destination) }.count
    }

    public static func validateDrop(world: SandboxWorld, craneID: String, destination: HarborDestination) -> LoadingValidation {
        guard let crane = world.cranes.first(where: { $0.id == craneID }) else {
            return .craneNotReady
        }
        guard let containerID = crane.heldContainerID,
              world.containers.contains(where: { $0.id == containerID && $0.location == .crane }) else {
            return .noContainer
        }
        let stackHeight = stackHeight(world: world, destination: destination)
        guard stackHeight < maxSpreaderLevel else { return .destinationUnavailable }
        guard isAligned(crane, with: .destination(destination)),
              abs(crane.spreaderLevel - Double(stackHeight)) < 0.05 else {
            return .craneNotReady
        }
        return .valid
    }
}
