import Foundation

public struct SandboxRoom: Codable, Equatable, Sendable {
    public let id: String
    public let capacity: Int
    public var world: SandboxWorld

    public init(id: String, capacity: Int = 2, world: SandboxWorld = SandboxWorld()) {
        self.id = id
        self.capacity = capacity
        self.world = world
    }

    public var isFull: Bool {
        world.players.count >= capacity
    }
}

public protocol SandboxSessionProtocol: AnyObject {
    var activeRoomID: String? { get }
    var capacity: Int { get }
    func joinOrCreate(playerName: String) -> SandboxRoom
    func join(roomID: String, playerName: String) -> SandboxRoom?
    func roomSnapshot() -> SandboxRoom?
}

public final class InProcessSandboxSession: SandboxSessionProtocol, @unchecked Sendable {
    public var activeRoomID: String?
    public let capacity: Int
    private let includeIncomingTruckCargo: Bool
    private var rooms: [String: SandboxRoom]
    private var nextRoomNumber: Int

    public init(capacity: Int = 2, includeIncomingTruckCargo: Bool = false) {
        self.capacity = max(1, capacity)
        self.includeIncomingTruckCargo = includeIncomingTruckCargo
        rooms = [:]
        nextRoomNumber = 1
    }

    public func joinOrCreate(playerName: String) -> SandboxRoom {
        if let room = rooms.values.first(where: { !$0.isFull }),
           let joined = join(roomID: room.id, playerName: playerName) {
            return joined
        }
        let roomID = String(format: "PORT-%03d", nextRoomNumber)
        nextRoomNumber += 1
        var room = SandboxRoom(id: roomID, capacity: capacity, world: SandboxWorld(includeIncomingTruckCargo: includeIncomingTruckCargo))
        room.world.players.append(SandboxPlayer(id: UUID().uuidString, name: playerName, positionX: -1.5))
        rooms[roomID] = room
        activeRoomID = roomID
        return room
    }

    public func join(roomID: String, playerName: String) -> SandboxRoom? {
        guard var room = rooms[roomID], !room.isFull else { return nil }
        let position = room.world.players.count == 0 ? -1.5 : 1.5
        room.world.players.append(SandboxPlayer(id: UUID().uuidString, name: playerName, positionX: position))
        rooms[roomID] = room
        activeRoomID = roomID
        return room
    }

    public func roomSnapshot() -> SandboxRoom? {
        guard let activeRoomID else { return nil }
        guard var room = rooms[activeRoomID] else { return nil }
        room.world.helpRequests.removeAll { !$0.isActive }
        rooms[activeRoomID] = room
        return room
    }

    public func updateWorld(_ world: SandboxWorld) {
        guard let activeRoomID, var room = rooms[activeRoomID] else { return }
        room.world = world
        rooms[activeRoomID] = room
    }

    public func claimCrane(playerID: String) -> Bool {
        guard let activeRoomID, var room = rooms[activeRoomID] else { return false }
        guard var crane = room.world.cranes.first else { return false }
        guard room.world.players.contains(where: { $0.id == playerID }),
              crane.ownerPlayerID == nil || crane.ownerPlayerID == playerID else { return false }
        if crane.ownerPlayerID == playerID { return true }
        crane.ownerPlayerID = playerID
        crane.phase = .selected
        room.world.cranes[0] = crane
        rooms[activeRoomID] = room
        return true
    }

    public func moveCrane(craneID: String, playerID: String, direction: CraneDirection) -> Bool {
        switch direction {
        case .left: return moveCrane(craneID: craneID, playerID: playerID, x: -1, z: 0, height: 0, seconds: 0.25)
        case .right: return moveCrane(craneID: craneID, playerID: playerID, x: 1, z: 0, height: 0, seconds: 0.25)
        case .forward: return moveCrane(craneID: craneID, playerID: playerID, x: 0, z: -1, height: 0, seconds: 0.25)
        case .backward: return moveCrane(craneID: craneID, playerID: playerID, x: 0, z: 1, height: 0, seconds: 0.25)
        case .up: return moveCrane(craneID: craneID, playerID: playerID, x: 0, z: 0, height: 1, seconds: 0.5)
        case .down: return moveCrane(craneID: craneID, playerID: playerID, x: 0, z: 0, height: -1, seconds: 0.5)
        }
    }

    public func moveCrane(craneID: String, playerID: String, x: Double, z: Double, height: Double, seconds: Double) -> Bool {
        guard let activeRoomID, var room = rooms[activeRoomID],
              let index = room.world.cranes.firstIndex(where: { $0.id == craneID }),
              room.world.cranes[index].ownerPlayerID == playerID,
              !room.world.cranes[index].needsRepair,
              !room.world.cranes[index].isSpreaderTransitioning,
              x.isFinite, z.isFinite, height.isFinite, seconds.isFinite, seconds > 0 else { return false }
        var crane = room.world.cranes[index]
        let previous = crane
        let dt = min(seconds, 0.5)
        let dx = min(1, max(-1, x)) * 2 * dt
        let dz = min(1, max(-1, z)) * 2 * dt
        let dh = min(1, max(-1, height)) * 2 * dt
        let steps = max(1, Int(ceil(max(abs(dx), abs(dz), abs(dh) * HarborGeometry.levelHeight) / 0.04)))
        var collision: String?
        func candidate(from current: SandboxCrane, x: Double, z: Double, height: Double) -> SandboxCrane {
            var next = current
            next.positionX = min(3.5, max(-3.5, current.positionX + x))
            next.positionZ = min(1.5, max(-4, current.positionZ + z))
            next.spreaderLevel = min(3, max(0, current.spreaderLevel + height))
            if height < 0, let heldID = current.heldContainerID,
               let container = room.world.containers.first(where: { $0.id == heldID }) {
                let floor: Double?
                if let destination = HarborDestination.allCases.first(where: {
                    SandboxWorldMutation.isAligned(next, with: .destination($0))
                }) {
                    floor = Double(SandboxWorldMutation.stackHeight(world: room.world, destination: destination))
                } else {
                    let position = QuayPosition(x: next.positionX, z: next.positionZ)
                    floor = SandboxWorldMutation.quayDropLevel(
                        world: room.world, position: position, container: container
                    ).map(Double.init)
                }
                if let floor, current.spreaderLevel >= floor {
                    next.spreaderLevel = max(floor, next.spreaderLevel)
                }
            }
            return next
        }
        let stepX = dx / Double(steps)
        let stepZ = dz / Double(steps)
        let stepHeight = dh / Double(steps)
        for _ in 0..<steps {
            let next = candidate(from: crane, x: stepX, z: stepZ, height: stepHeight)
            if let obstacle = collisionObstacle(world: room.world, from: crane, to: next) {
                collision = obstacle
                for (x, z, height) in [(0.0, 0.0, stepHeight), (stepX, 0.0, 0.0), (0.0, stepZ, 0.0)] {
                    let sliding = candidate(from: crane, x: x, z: z, height: height)
                    if collisionObstacle(world: room.world, from: crane, to: sliding) == nil {
                        crane = sliding
                    }
                }
            } else {
                crane = next
            }
        }
        if abs(crane.positionX - 3.5) < 0.000001 { crane.positionX = 3.5 }
        if abs(crane.positionX + 3.5) < 0.000001 { crane.positionX = -3.5 }
        if abs(crane.positionZ - 1.5) < 0.000001 { crane.positionZ = 1.5 }
        if abs(crane.positionZ + 4) < 0.000001 { crane.positionZ = -4 }
        if abs(crane.spreaderLevel) < 0.000001 { crane.spreaderLevel = 0 }
        if abs(crane.spreaderLevel - 3) < 0.000001 { crane.spreaderLevel = 3 }
        var contacts = previous.contactObstacleIDs
        if let collision {
            if !previous.contactObstacleIDs.contains(collision) {
                crane.damage = min(3, crane.damage + 1)
                room.world.metrics.incidents += 1
                crane.lastCollisionObstacleID = collision
            }
            contacts = [collision]
        }
        if crane.positionX != previous.positionX || crane.positionZ != previous.positionZ || crane.spreaderLevel != previous.spreaderLevel {
            let obstacles = collisionObstacles(world: room.world)
            let boxes = [HarborGeometry.spreaderBox(crane)] + (crane.heldContainerID == nil ? [] : [HarborGeometry.heldContainerBox(crane)])
            crane.contactObstacleIDs = contacts.filter { id in
                guard let obstacle = obstacles.first(where: { $0.0 == id })?.1 else { return false }
                let margin = HarborBox(center: obstacle.center, size: obstacle.size + SIMD3<Double>(repeating: 0.1))
                return boxes.contains { $0.intersects(margin) }
            }
        } else {
            crane.contactObstacleIDs = contacts
        }
        guard crane != previous else { return false }
        if crane.heldContainerID == nil { crane.phase = .selected }
        else if crane.spreaderLevel > previous.spreaderLevel { crane.phase = .lifting }
        else if crane.spreaderLevel < previous.spreaderLevel { crane.phase = .lowering }
        else { crane.phase = .moving }
        room.world.cranes[index] = crane
        rooms[activeRoomID] = room
        return true
    }

    private func collisionObstacles(world: SandboxWorld) -> [(String, HarborBox)] {
        var obstacles: [(String, HarborBox)] = []
        if let truckCab = HarborGeometry.truckCab(in: world) {
            obstacles.append(("vrachtwagencabine", truckCab))
        }
        for container in world.containers {
            if let box = HarborGeometry.containerBox(container) {
                obstacles.append(("container-\(container.id.uuidString)", box))
            }
        }
        return obstacles
    }

    private func collisionObstacle(world: SandboxWorld, from: SandboxCrane, to: SandboxCrane) -> String? {
        let oldBoxes = [HarborGeometry.spreaderBox(from)] + (from.heldContainerID == nil ? [] : [HarborGeometry.heldContainerBox(from)])
        let newBoxes = [HarborGeometry.spreaderBox(to)] + (to.heldContainerID == nil ? [] : [HarborGeometry.heldContainerBox(to)])
        for obstacle in collisionObstacles(world: world) {
            for (old, next) in zip(oldBoxes, newBoxes) where next.intersects(obstacle.1) {
                if !old.intersects(obstacle.1) || next.overlapVolume(obstacle.1) > old.overlapVolume(obstacle.1) + 0.00001 {
                    return obstacle.0
                }
            }
        }
        return nil
    }

    public func repairCrane(craneID: String, playerID: String) -> Bool {
        guard let activeRoomID, var room = rooms[activeRoomID],
              let index = room.world.cranes.firstIndex(where: { $0.id == craneID }),
              room.world.cranes[index].ownerPlayerID == playerID,
              room.world.cranes[index].needsRepair else { return false }
        room.world.cranes[index].damage = 0
        rooms[activeRoomID] = room
        return true
    }

    public func setSpreaderLength(craneID: String, playerID: String, length: ContainerLength) -> Bool {
        guard let activeRoomID, var room = rooms[activeRoomID],
              let index = room.world.cranes.firstIndex(where: { $0.id == craneID }) else { return false }
        let previous = room.world.cranes[index]
        guard previous.ownerPlayerID == playerID, !previous.needsRepair,
              !previous.isSpreaderTransitioning,
              previous.heldContainerID == nil, previous.spreaderLength != length else { return false }
        var final = previous
        final.spreaderLength = length
        guard collisionObstacle(world: room.world, from: previous, to: final) == nil else { return false }
        var next = previous
        next.spreaderTargetLength = length
        next.spreaderTransitionProgress = 0
        room.world.cranes[index] = next
        rooms[activeRoomID] = room
        return true
    }

    @discardableResult
    public func advanceSpreaderTransition(craneID: String, playerID: String, seconds: Double) -> Bool {
        guard seconds.isFinite, seconds > 0,
              let activeRoomID, var room = rooms[activeRoomID],
              let index = room.world.cranes.firstIndex(where: { $0.id == craneID }) else { return false }
        var crane = room.world.cranes[index]
        guard crane.ownerPlayerID == playerID,
              let target = crane.spreaderTargetLength else { return false }
        crane.spreaderTransitionProgress = min(1, crane.spreaderTransitionProgress + min(seconds, 0.1))
        if crane.spreaderTransitionProgress >= 1 - 0.000001 {
            crane.spreaderLength = target
            crane.spreaderTargetLength = nil
            crane.spreaderTransitionProgress = 0
        }
        room.world.cranes[index] = crane
        rooms[activeRoomID] = room
        return true
    }

    public func liftContainer(craneID: String, playerID: String, containerID: UUID) -> Bool {
        liftContainerAtSpreader(craneID: craneID, playerID: playerID, expectedID: containerID) == .pickedUp(containerID)
    }

    public func liftContainerAtSpreader(craneID: String, playerID: String) -> PickupResult {
        liftContainerAtSpreader(craneID: craneID, playerID: playerID, expectedID: nil)
    }

    @discardableResult
    public func advanceTruckMotion(seconds: Double) -> Bool {
        guard seconds.isFinite, seconds > 0,
              let activeRoomID, var room = rooms[activeRoomID] else { return false }
        let delta = min(seconds, 0.1)
        switch room.world.truckMotionPhase {
        case .ready:
            return false
        case .departingLoaded, .departingEmpty:
            room.world.truckMotionProgress = min(1, room.world.truckMotionProgress + delta)
            if room.world.truckMotionProgress >= 1 - 0.000001 {
                room.world.truckMotionProgress = 1
                if room.world.truckMotionPhase == .departingLoaded,
                   var mission = room.world.truckDeliveryMission,
                   room.world.containers.contains(where: {
                       $0.id == mission.targetContainerID && $0.location == .truckTransit
                   }) {
                    mission.isCompleted = true
                    room.world.truckDeliveryMission = mission
                }
                room.world.truckMotionPhase = .away
                room.world.truckMotionProgress = 0
            }
        case .away:
            room.world.truckMotionPhase = .arrivingEmpty
            room.world.truckMotionProgress = 0
        case .arrivingEmpty:
            room.world.truckMotionProgress = min(1, room.world.truckMotionProgress + delta)
            if room.world.truckMotionProgress >= 1 - 0.000001 {
                room.world.truckMotionPhase = .ready
                room.world.truckMotionProgress = 0
            }
        }
        rooms[activeRoomID] = room
        return true
    }

    private func liftContainerAtSpreader(craneID: String, playerID: String, expectedID: UUID?) -> PickupResult {
        guard let activeRoomID, var room = rooms[activeRoomID],
              var crane = room.world.cranes.first(where: { $0.id == craneID }),
              crane.ownerPlayerID == playerID else { return .craneNotReady }
        let result = SandboxWorldMutation.pickupCandidate(world: room.world, crane: crane)
        guard case .pickedUp(let containerID) = result else { return result }
        guard expectedID == nil || expectedID == containerID else { return .noContainer }
        guard var container = room.world.containers.first(where: { $0.id == containerID }) else { return .noContainer }
        let wasOnTruck = container.location == .destination(.truck)
        crane.phase = .lifting
        crane.heldContainerID = containerID
        container.location = .crane
        container.loadingStatus = "Vastgepakt"
        if let craneIndex = room.world.cranes.firstIndex(where: { $0.id == craneID }) {
            room.world.cranes[craneIndex] = crane
        }
        if let containerIndex = room.world.containers.firstIndex(where: { $0.id == containerID }) {
            room.world.containers[containerIndex] = container
        }
        if wasOnTruck,
           !room.world.containers.contains(where: { $0.location == .destination(.truck) }) {
            room.world.truckMotionPhase = .departingEmpty
            room.world.truckMotionProgress = 0
        }
        rooms[activeRoomID] = room
        return .pickedUp(containerID)
    }

    public func addHelpRequest(playerID: String, kind: HelpRequestKind) -> Bool {
        guard let activeRoomID, var room = rooms[activeRoomID] else { return false }
        room.world.helpRequests.removeAll { !$0.isActive }
        let activeCount = room.world.helpRequests.filter { $0.playerID == playerID }.count
        guard activeCount < 2 else { return false }
        room.world.helpRequests.append(HelpRequest(playerID: playerID, kind: kind))
        rooms[activeRoomID] = room
        return true
    }

    public func voteUpgrade(decisionID: UUID) -> Bool {
        guard let activeRoomID, var room = rooms[activeRoomID] else { return false }
        guard let index = room.world.upgradeDecisions.firstIndex(where: { $0.id == decisionID }) else { return false }
        room.world.upgradeDecisions[index].votes += 1
        rooms[activeRoomID] = room
        return true
    }

    public func lowerContainer(craneID: String, playerID: String, destination: HarborDestination) -> Bool {
        guard let activeRoomID, var room = rooms[activeRoomID] else { return false }
        let validation = SandboxWorldMutation.validateDrop(world: room.world, craneID: craneID, destination: destination)
        guard validation == .valid else { return false }
        let level = SandboxWorldMutation.stackHeight(world: room.world, destination: destination)
        guard finishLowering(
            room: &room, craneID: craneID, playerID: playerID,
            location: .destination(destination), level: level
        ) else { return false }
        rooms[activeRoomID] = room
        return true
    }

    public func lowerContainer(craneID: String, playerID: String, at position: QuayPosition) -> Bool {
        guard let activeRoomID, var room = rooms[activeRoomID],
              let crane = room.world.cranes.first(where: { $0.id == craneID }) else { return false }
        if let destination = HarborDestination.allCases.first(where: {
            SandboxWorldMutation.isAligned(crane, x: position.x, z: position.z)
                && SandboxWorldMutation.isAligned(crane, with: .destination($0))
        }) {
            guard SandboxWorldMutation.validateDrop(
                world: room.world, craneID: craneID, destination: destination
            ) == .valid else { return false }
            let level = SandboxWorldMutation.stackHeight(world: room.world, destination: destination)
            guard finishLowering(
                room: &room, craneID: craneID, playerID: playerID,
                location: .destination(destination), level: level
            ) else { return false }
        } else {
            guard SandboxWorldMutation.validateDrop(
                world: room.world, craneID: craneID, at: position
            ) == .valid,
            let container = crane.heldContainerID.flatMap({ id in room.world.containers.first(where: { $0.id == id }) }),
            let level = SandboxWorldMutation.quayDropLevel(
                world: room.world, position: position, container: container
            ) else { return false }
            guard finishLowering(
                room: &room, craneID: craneID, playerID: playerID,
                location: .quay(position), level: level
            ) else { return false }
        }
        rooms[activeRoomID] = room
        return true
    }

    private func finishLowering(
        room: inout SandboxRoom,
        craneID: String,
        playerID: String,
        location: SandboxLocation,
        level: Int
    ) -> Bool {
        guard var crane = room.world.cranes.first(where: { $0.id == craneID }),
              crane.ownerPlayerID == playerID,
              !crane.needsRepair,
              let containerID = crane.heldContainerID,
              var container = room.world.containers.first(where: { $0.id == containerID }) else { return false }
        crane.phase = .selected
        crane.heldContainerID = nil
        container.location = location
        container.loadingStatus = "Gelost"
        container.destinationLevel = level
        room.world.deliveredCount += 1
        room.world.metrics.throughput += 1
        room.world.metrics.energyUsed += 2
        room.world.metrics.harborReward += 100
        for index in room.world.contracts.indices {
            room.world.contracts[index].progress = min(
                room.world.contracts[index].target,
                room.world.contracts[index].progress + 1
            )
        }
        if let craneIndex = room.world.cranes.firstIndex(where: { $0.id == craneID }) {
            room.world.cranes[craneIndex] = crane
        }
        if let containerIndex = room.world.containers.firstIndex(where: { $0.id == containerID }) {
            room.world.containers[containerIndex] = container
        }
        if location == .destination(.truck) {
            for index in room.world.containers.indices where room.world.containers[index].location == .destination(.truck) {
                room.world.containers[index].location = .truckTransit
                room.world.containers[index].loadingStatus = "Meegereden"
            }
            room.world.truckMotionPhase = .departingLoaded
            room.world.truckMotionProgress = 0
        }
        return true
    }
}
