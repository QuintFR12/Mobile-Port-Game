import Foundation

public enum HarborSource: String, Codable, Sendable, CaseIterable {
    case barge
    case shortsea
    case deepsea

    public var title: String {
        switch self {
        case .barge: return "Binnenvaart"
        case .shortsea: return "Shortsea"
        case .deepsea: return "Deepsea"
        }
    }
}

public enum HarborDestination: String, Codable, Sendable, CaseIterable {
    case train
    case truck
    case backreach

    public var title: String {
        switch self {
        case .train: return "Treinwagon"
        case .truck: return "Vrachtwagen"
        case .backreach: return "Backreach"
        }
    }
}

public struct QuayPosition: Hashable, Codable, Sendable {
    public let x: Double
    public let z: Double

    public init(x: Double, z: Double) {
        self.x = x
        self.z = z
    }
}

public enum SandboxLocation: Hashable, Codable, Sendable {
    case source(HarborSource)
    case crane
    case destination(HarborDestination)
    case quay(QuayPosition)
    case truckTransit

    public var title: String {
        switch self {
        case .source(let source): return source.title
        case .crane: return "Kraan"
        case .destination(let destination): return destination.title
        case .quay: return "Kade"
        case .truckTransit: return "Onderweg met vrachtwagen"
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
            switch destination {
            case .train: return (-3, 1.5)
            case .truck: return (3, 1.5)
            case .backreach: return (0, 1.5)
            }
        case .quay(let position):
            return (position.x, position.z)
        case .crane:
            return nil
        case .truckTransit:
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

public enum ContainerLength: Int, Codable, CaseIterable, Sendable {
    case twentyFeet = 20
    case fortyFeet = 40

    public var title: String { "\(rawValue)ft" }
    public var worldLength: Double { Double(rawValue) / 20 }
}

public struct BargePosition: Codable, Equatable, Sendable {
    public let row: Int
    public let slot: Int
    public let layer: Int

    public init(row: Int, slot: Int, layer: Int) {
        self.row = row
        self.slot = slot
        self.layer = layer
    }

    public func fits(_ length: ContainerLength) -> Bool {
        (1...4).contains(row) && (1...6).contains(layer)
            && slot >= 1 && slot + length.rawValue / 20 - 1 <= 15
    }

    public func occupies(slot: Int, length: ContainerLength) -> Bool {
        slot >= self.slot && slot < self.slot + length.rawValue / 20
    }

    public func scenePosition(length: ContainerLength) -> (x: Double, z: Double) {
        (Double(slot - 7) - 3.5 + (length == .fortyFeet ? 0.5 : 0),
         -4 + Double(row - 1) * 0.75)
    }

    public func overlaps(_ other: BargePosition, length: ContainerLength, otherLength: ContainerLength) -> Bool {
        row == other.row && slot < other.slot + otherLength.rawValue / 20
            && other.slot < slot + length.rawValue / 20
    }
}

public struct SandboxContainer: Identifiable, Codable, Equatable, Sendable {
    public let id: UUID
    public let source: HarborSource
    public let sourceSlot: Int
    public let bargePosition: BargePosition?
    public var location: SandboxLocation
    public var loadingStatus: String
    public var destinationLevel: Int?
    public let length: ContainerLength

    public init(id: UUID = UUID(), source: HarborSource, location: SandboxLocation, length: ContainerLength = .twentyFeet, sourceSlot: Int = 0, bargePosition: BargePosition? = nil) {
        self.id = id
        self.source = source
        self.sourceSlot = sourceSlot
        self.bargePosition = bargePosition
        self.location = location
        self.loadingStatus = "Beschikbaar"
        self.destinationLevel = nil
        self.length = length
    }

    public var sourcePosition: (x: Double, z: Double) {
        if source == .barge, let position = bargePosition {
            return position.scenePosition(length: length)
        }
        return HarborGeometry.sourcePosition(source, slot: sourceSlot)
    }

    public var sourceLevel: Int { source == .barge ? (bargePosition?.layer ?? 1) - 1 : 0 }
}

public struct SandboxCrane: Identifiable, Codable, Equatable, Sendable {
    public let id: String
    public var ownerPlayerID: String?
    public var positionX: Double
    public var positionZ: Double
    public var spreaderLevel: Double
    public var phase: CranePhase
    public var heldContainerID: UUID?
    public var damage: Int
    public var contactObstacleIDs: [String]
    public var lastCollisionObstacleID: String?
    public var spreaderLength: ContainerLength
    public var spreaderTargetLength: ContainerLength?
    public var spreaderTransitionProgress: Double

    public var isSpreaderTransitioning: Bool { spreaderTargetLength != nil }
    public var visibleSpreaderLength: Double {
        guard let spreaderTargetLength else { return spreaderLength.worldLength }
        return spreaderLength.worldLength + (spreaderTargetLength.worldLength - spreaderLength.worldLength) * min(1, max(0, spreaderTransitionProgress))
    }

    public var needsRepair: Bool { damage >= 3 }

    public init(id: String, ownerPlayerID: String? = nil, positionX: Double = 0, phase: CranePhase = .idle) {
        self.id = id
        self.ownerPlayerID = ownerPlayerID
        self.positionX = positionX
        self.positionZ = -1.0
        self.spreaderLevel = 3
        self.phase = phase
        self.heldContainerID = nil
        self.damage = 0
        self.contactObstacleIDs = []
        self.lastCollisionObstacleID = nil
        self.spreaderLength = .twentyFeet
        self.spreaderTargetLength = nil
        self.spreaderTransitionProgress = 0
    }
}

public struct HarborBox: Sendable {
    public let center: SIMD3<Double>
    public let size: SIMD3<Double>

    public init(center: SIMD3<Double>, size: SIMD3<Double>) {
        self.center = center
        self.size = size
    }

    public func intersects(_ other: HarborBox) -> Bool {
        (0..<3).allSatisfy {
            abs(center[$0] - other.center[$0]) < (size[$0] + other.size[$0]) / 2 - 0.00001
        }
    }

    public func overlapVolume(_ other: HarborBox) -> Double {
        (0..<3).reduce(1.0) {
            $0 * max(0, (size[$1] + other.size[$1]) / 2 - abs(center[$1] - other.center[$1]))
        }
    }
}

public enum HarborGeometry {
    private static let quayCenterXRange = -3.5...3.5
    private static let quayCenterZRange = -2.8...1.5

    public static func containerSize(_ length: ContainerLength) -> SIMD3<Double> {
        [length.worldLength, 0.55, 0.55]
    }
    public static func spreaderSize(_ length: ContainerLength) -> SIMD3<Double> {
        [length.worldLength, 0.08, 0.55]
    }
    public static func spreaderSize(worldLength: Double) -> SIMD3<Double> {
        [worldLength, 0.08, 0.55]
    }
    public static let truckCab = HarborBox(center: [4.6, 0.53, 1.5], size: [0.65, 0.6, 0.7])
    public static let containerBaseY = 0.505
    public static let levelHeight = 0.55

    public static func truckCab(in world: SandboxWorld) -> HarborBox? {
        guard world.truckMotionPhase != .away else { return nil }
        let offset = world.truckMotionPhase.horizontalOffset(progress: world.truckMotionProgress)
        return HarborBox(
            center: [truckCab.center.x + offset, truckCab.center.y, truckCab.center.z],
            size: truckCab.size
        )
    }

    public static func isReachableQuayPosition(_ position: QuayPosition, length: ContainerLength) -> Bool {
        let halfLength = containerSize(length).x / 2
        let halfDepth = containerSize(length).z / 2
        return quayCenterXRange.contains(position.x)
            && quayCenterZRange.contains(position.z)
            && position.x - halfLength >= -6
            && position.x + halfLength <= 6
            && position.z - halfDepth >= -3.1
            && position.z + halfDepth <= 3.5
    }

    public static func sourcePosition(_ source: HarborSource, slot: Int) -> (x: Double, z: Double) {
        switch source {
        case .barge: return (-3.5, -4)
        case .shortsea: return (0, -4)
        case .deepsea: return (3.5, -4 + Double(max(0, slot)) * 0.75)
        }
    }

    public static func containerBox(_ container: SandboxContainer) -> HarborBox? {
        let point: (x: Double, z: Double)
        let level: Int
        switch container.location {
        case .source:
            point = container.sourcePosition
            level = container.sourceLevel
        case .destination, .quay:
            guard let destinationPoint = container.location.position else { return nil }
            point = destinationPoint
            level = container.destinationLevel ?? 0
        case .crane:
            return nil
        case .truckTransit:
            return nil
        }
        return HarborBox(
            center: [point.x, containerBaseY + Double(level) * levelHeight, point.z],
            size: containerSize(container.length)
        )
    }

    public static func spreaderBox(_ crane: SandboxCrane) -> HarborBox {
        HarborBox(center: [crane.positionX, containerBaseY + crane.spreaderLevel * levelHeight + 0.315, crane.positionZ], size: spreaderSize(worldLength: crane.visibleSpreaderLength))
    }

    public static func heldContainerBox(_ crane: SandboxCrane) -> HarborBox {
        HarborBox(center: [crane.positionX, containerBaseY + crane.spreaderLevel * levelHeight, crane.positionZ], size: containerSize(crane.spreaderLength))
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

public struct TruckDeliveryMission: Codable, Equatable, Sendable {
    public let targetContainerID: UUID
    public var isCompleted: Bool

    public init(targetContainerID: UUID, isCompleted: Bool = false) {
        self.targetContainerID = targetContainerID
        self.isCompleted = isCompleted
    }
}

public enum TruckMotionPhase: String, Codable, Equatable, Sendable {
    case ready
    case departingLoaded
    case departingEmpty
    case away
    case arrivingEmpty

    public func horizontalOffset(progress: Double) -> Double {
        let progress = min(1, max(0, progress))
        return switch self {
        case .ready: 0
        case .departingLoaded, .departingEmpty: 12 * progress
        case .away: 12
        case .arrivingEmpty: 12 * (1 - progress)
        }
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
    public var truckDeliveryMission: TruckDeliveryMission?
    public var truckMotionPhase: TruckMotionPhase
    public var truckMotionProgress: Double

    public init(includeIncomingTruckCargo: Bool = false) {
        players = []
        cranes = [SandboxCrane(id: "kraan-1", positionX: 0)]
        let bargeContainer = SandboxContainer(source: .barge, location: .source(.barge), bargePosition: BargePosition(row: 1, slot: 7, layer: 1))
        let shortseaContainer = SandboxContainer(source: .shortsea, location: .source(.shortsea))
        let deepseaFortyFoot = SandboxContainer(source: .deepsea, location: .source(.deepsea), length: .fortyFeet)
        let deepseaTwentyFoot = SandboxContainer(source: .deepsea, location: .source(.deepsea), sourceSlot: 1)
        let deepseaRemainingCargo = SandboxContainer(source: .deepsea, location: .source(.deepsea), sourceSlot: 2)
        let bargeLower = SandboxContainer(source: .barge, location: .source(.barge), bargePosition: BargePosition(row: 2, slot: 7, layer: 1))
        let bargeUpper = SandboxContainer(source: .barge, location: .source(.barge), bargePosition: BargePosition(row: 2, slot: 7, layer: 2))
        let bargeForty = SandboxContainer(source: .barge, location: .source(.barge), length: .fortyFeet, bargePosition: BargePosition(row: 3, slot: 7, layer: 1))
        containers = [bargeContainer, shortseaContainer, deepseaFortyFoot, deepseaTwentyFoot, deepseaRemainingCargo, bargeLower, bargeUpper, bargeForty]
        if includeIncomingTruckCargo {
            var incomingTruckContainer = SandboxContainer(source: .deepsea, location: .destination(.truck), sourceSlot: 3)
            incomingTruckContainer.destinationLevel = 0
            incomingTruckContainer.loadingStatus = "Aangekomen"
            containers.append(incomingTruckContainer)
        }
        truckDeliveryMission = TruckDeliveryMission(targetContainerID: shortseaContainer.id)
        truckMotionPhase = .ready
        truckMotionProgress = 0
        deliveredCount = 0
        helpRequests = []
        metrics = HarborMetrics()
        contracts = [SharedContract(title: "Containerverplaatsingen", target: 3)]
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
    public let targetLevel: Int
    public let dropZoneAvailable: Bool
    public let containerLength: ContainerLength
    public let sourceSlot: Int
    public let bargePosition: BargePosition?

    public func isHorizontallyAligned(with crane: SandboxCrane) -> Bool {
        guard let point = targetPosition else { return false }
        return SandboxWorldMutation.isAligned(crane, x: point.x, z: point.z)
    }

    public func matchesSpreader(_ crane: SandboxCrane) -> Bool {
        crane.spreaderLength == containerLength
    }

    public var targetPosition: (x: Double, z: Double)? {
        if stage == .collect, source == .barge, let position = bargePosition {
            return position.scenePosition(length: containerLength)
        }
        return stage == .collect ? HarborGeometry.sourcePosition(source, slot: sourceSlot) : target.position
    }

    public static func active(in world: SandboxWorld, containerID: UUID?, destination: HarborDestination?) -> SandboxRoute? {
        guard let containerID, let destination,
              let container = world.containers.first(where: { $0.id == containerID }) else { return nil }
        let stage: Stage
        let target: SandboxLocation
        let targetLevel: Int
        let dropZoneAvailable: Bool
        switch container.location {
        case .source(let source):
            stage = .collect
            target = .source(source)
            targetLevel = container.sourceLevel
            dropZoneAvailable = true
        case .crane where world.cranes.contains(where: { $0.heldContainerID == containerID }):
            stage = .deliver
            guard let crane = world.cranes.first(where: { $0.heldContainerID == containerID }) else { return nil }
            if let vehicle = HarborDestination.allCases.first(where: {
                SandboxWorldMutation.isAligned(crane, with: .destination($0))
            }) {
                target = .destination(vehicle)
                targetLevel = SandboxWorldMutation.stackHeight(world: world, destination: vehicle)
                dropZoneAvailable = SandboxWorldMutation.destinationCanSupport(
                    container: container, world: world, destination: vehicle
                )
            } else {
                let position = QuayPosition(x: crane.positionX, z: crane.positionZ)
                target = .quay(position)
                if let level = SandboxWorldMutation.quayDropLevel(
                    world: world, position: position, container: container
                ) {
                    targetLevel = level
                    dropZoneAvailable = true
                } else {
                    targetLevel = 0
                    dropZoneAvailable = false
                }
            }
        default: return nil
        }
        return SandboxRoute(
            containerID: containerID, source: container.source, destination: destination,
            stage: stage, target: target, targetLevel: targetLevel,
            dropZoneAvailable: dropZoneAvailable, containerLength: container.length,
            sourceSlot: container.sourceSlot, bargePosition: container.bargePosition
        )
    }
}

public enum LoadingValidation: Equatable, Sendable {
    case valid
    case noContainer
    case craneNotReady
    case destinationUnavailable
    case spreaderMismatch
    case equipmentTransitioning
    case unsupportedStack
    case dropZoneUnavailable
    case positionOccupied
    case truckUnavailable
}

public enum PickupResult: Equatable, Sendable {
    case pickedUp(UUID)
    case craneNotReady
    case noContainer
    case wrongHeight
    case spreaderMismatch
    case blocked
    case ambiguous
    case truckUnavailable
}

public struct SandboxWorldMutation {
    public static let maxSpreaderLevel = 3
    public static let alignmentTolerance = 0.22

    public static func isBlockedOnBarge(_ container: SandboxContainer, world: SandboxWorld) -> Bool {
        guard container.source == .barge, case .source(.barge) = container.location,
              let position = container.bargePosition else { return false }
        return world.containers.contains { other in
            guard other.id != container.id, other.source == .barge,
                  case .source(.barge) = other.location,
                  let above = other.bargePosition, above.layer > position.layer else { return false }
            return position.overlaps(above, length: container.length, otherLength: other.length)
        }
    }

    public static func pickupCandidate(world: SandboxWorld, crane: SandboxCrane) -> PickupResult {
        guard crane.phase == .selected, crane.heldContainerID == nil,
              !crane.needsRepair, !crane.isSpreaderTransitioning else { return .craneNotReady }
        let aligned = world.containers.filter { container in
            guard let box = HarborGeometry.containerBox(container) else { return false }
            return isAligned(crane, x: box.center.x, z: box.center.z)
        }
        guard !aligned.isEmpty else { return .noContainer }
        let atHeight = aligned.filter { container in
            guard let box = HarborGeometry.containerBox(container) else { return false }
            let level = (box.center.y - HarborGeometry.containerBaseY) / HarborGeometry.levelHeight
            return abs(crane.spreaderLevel - level) < 0.05
        }
        guard !atHeight.isEmpty else { return .wrongHeight }
        let matching = atHeight.filter { $0.length == crane.spreaderLength }
        guard !matching.isEmpty else { return .spreaderMismatch }
        guard matching.count == 1, let candidate = matching.first,
              let candidateBox = HarborGeometry.containerBox(candidate) else { return .ambiguous }
        if candidate.location == .destination(.truck), crane.spreaderLevel <= 1,
           world.truckMotionPhase != .ready {
            return .truckUnavailable
        }
        let heldBox = HarborGeometry.heldContainerBox(crane)
        let blocked = world.containers.contains { other in
            guard other.id != candidate.id, let box = HarborGeometry.containerBox(other) else { return false }
            let overlapsFootprint = abs(candidateBox.center.x - box.center.x) < (candidateBox.size.x + box.size.x) / 2 - 0.00001
                && abs(candidateBox.center.z - box.center.z) < (candidateBox.size.z + box.size.z) / 2 - 0.00001
            return heldBox.intersects(box) || (overlapsFootprint && box.center.y > candidateBox.center.y)
        }
        guard !blocked, !(HarborGeometry.truckCab(in: world).map(heldBox.intersects) ?? false),
              !isBlockedOnBarge(candidate, world: world) else { return .blocked }
        return .pickedUp(candidate.id)
    }

    public static func isAligned(_ crane: SandboxCrane, with location: SandboxLocation) -> Bool {
        guard let point = location.position else { return false }
        return isAligned(crane, x: point.x, z: point.z)
    }

    public static func isAligned(_ crane: SandboxCrane, x: Double, z: Double) -> Bool {
        abs(crane.positionX - x) <= alignmentTolerance
            && abs(crane.positionZ - z) <= alignmentTolerance
    }

    public static func suggestedDestination(for source: HarborSource) -> HarborDestination {
        source == .shortsea ? .truck : .train
    }

    public static func stackHeight(world: SandboxWorld, destination: HarborDestination) -> Int {
        world.containers.filter { $0.location == .destination(destination) }.count
    }

    public static func quayDropLevel(
        world: SandboxWorld,
        position: QuayPosition,
        container: SandboxContainer
    ) -> Int? {
        guard HarborGeometry.isReachableQuayPosition(position, length: container.length) else { return nil }
        let overlapping = overlappingContainers(world: world, position: position, container: container)
        let level: Int
        if overlapping.isEmpty {
            level = 0
        } else {
            guard isSameQuayStack(overlapping, at: position),
                  let top = overlapping.max(by: { ($0.destinationLevel ?? 0) < ($1.destinationLevel ?? 0) }),
                  let topLevel = top.destinationLevel else { return nil }
            let levels = overlapping.compactMap(\.destinationLevel)
            guard Set(levels).count == levels.count,
                  topLevel >= 0,
                  Set(levels) == Set(0...topLevel),
                  topLevel + 1 < maxSpreaderLevel,
                  canSupport(container: container, on: top) else { return nil }
            level = topLevel + 1
        }
        guard !quayPositionIntersectsTruckCab(world: world, position, length: container.length, level: level) else { return nil }
        return level
    }

    public static func validateDrop(
        world: SandboxWorld,
        craneID: String,
        at position: QuayPosition
    ) -> LoadingValidation {
        guard let crane = world.cranes.first(where: { $0.id == craneID }) else { return .craneNotReady }
        guard let containerID = crane.heldContainerID,
              let container = world.containers.first(where: { $0.id == containerID && $0.location == .crane }) else {
            return .noContainer
        }
        guard !crane.isSpreaderTransitioning else { return .equipmentTransitioning }
        guard crane.spreaderLength == container.length else { return .spreaderMismatch }
        if isAligned(crane, with: .destination(.truck)), world.truckMotionPhase != .ready {
            return .truckUnavailable
        }

        if let destination = HarborDestination.allCases.first(where: {
            isAligned(crane, x: position.x, z: position.z)
                && isAligned(crane, with: .destination($0))
        }) {
            return validateDrop(world: world, craneID: craneID, destination: destination)
        }
        guard HarborGeometry.isReachableQuayPosition(position, length: container.length) else {
            return .dropZoneUnavailable
        }
        guard let level = quayDropLevel(world: world, position: position, container: container) else {
            let overlapping = overlappingContainers(world: world, position: position, container: container)
            if overlapping.isEmpty,
               quayPositionIntersectsTruckCab(world: world, position, length: container.length, level: 0) {
                return .positionOccupied
            }
            if isSameQuayStack(overlapping, at: position),
               let top = overlapping.max(by: { ($0.destinationLevel ?? 0) < ($1.destinationLevel ?? 0) }),
               let topLevel = top.destinationLevel {
                if !canSupport(container: container, on: top) { return .unsupportedStack }
                if topLevel + 1 >= maxSpreaderLevel { return .destinationUnavailable }
            }
            return overlapping.isEmpty ? .destinationUnavailable : .positionOccupied
        }
        guard isAligned(crane, x: position.x, z: position.z),
              abs(crane.spreaderLevel - Double(level)) < 0.05 else { return .craneNotReady }
        return .valid
    }

    public static func validateDrop(world: SandboxWorld, craneID: String, destination: HarborDestination) -> LoadingValidation {
        guard let crane = world.cranes.first(where: { $0.id == craneID }) else {
            return .craneNotReady
        }
        guard let containerID = crane.heldContainerID,
              let container = world.containers.first(where: { $0.id == containerID && $0.location == .crane }) else {
            return .noContainer
        }
        guard !crane.isSpreaderTransitioning else { return .equipmentTransitioning }
        guard crane.spreaderLength == container.length else { return .spreaderMismatch }
        if destination == .truck, world.truckMotionPhase != .ready { return .truckUnavailable }
        let stackHeight = stackHeight(world: world, destination: destination)
        guard stackHeight < maxSpreaderLevel else { return .destinationUnavailable }
        guard destinationCanSupport(container: container, world: world, destination: destination) else { return .unsupportedStack }
        guard isAligned(crane, with: .destination(destination)),
              abs(crane.spreaderLevel - Double(stackHeight)) < 0.05 else {
            return .craneNotReady
        }
        return .valid
    }

    public static func destinationCanSupport(
        container: SandboxContainer,
        world: SandboxWorld,
        destination: HarborDestination
    ) -> Bool {
        guard let top = world.containers.filter({ $0.location == .destination(destination) })
            .max(by: { ($0.destinationLevel ?? 0) < ($1.destinationLevel ?? 0) }) else { return true }
        return canSupport(container: container, on: top)
    }

    public static func canSupport(container: SandboxContainer, on top: SandboxContainer) -> Bool {
        !(top.length == .twentyFeet && container.length == .fortyFeet)
    }

    private static func overlappingContainers(
        world: SandboxWorld,
        position: QuayPosition,
        container: SandboxContainer
    ) -> [SandboxContainer] {
        world.containers.filter { other in
            guard other.id != container.id, let box = HarborGeometry.containerBox(other) else { return false }
            let size = HarborGeometry.containerSize(container.length)
            return abs(position.x - box.center.x) < (size.x + box.size.x) / 2 - 0.00001
                && abs(position.z - box.center.z) < (size.z + box.size.z) / 2 - 0.00001
        }
    }

    private static func quayPositionIntersectsTruckCab(
        world: SandboxWorld,
        _ position: QuayPosition,
        length: ContainerLength,
        level: Int
    ) -> Bool {
        let candidate = HarborBox(
            center: [
                position.x,
                HarborGeometry.containerBaseY + Double(level) * HarborGeometry.levelHeight,
                position.z
            ],
            size: HarborGeometry.containerSize(length)
        )
        return HarborGeometry.truckCab(in: world)?.intersects(candidate) ?? false
    }

    private static func isSameQuayStack(_ containers: [SandboxContainer], at position: QuayPosition) -> Bool {
        !containers.isEmpty && containers.allSatisfy { container in
            guard case .quay = container.location, let point = container.location.position else { return false }
            return abs(position.x - point.x) <= 0.05 && abs(position.z - point.z) <= 0.05
        }
    }
}
