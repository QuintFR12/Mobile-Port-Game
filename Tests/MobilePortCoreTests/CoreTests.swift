import XCTest
@testable import MobilePortCore

final class ScoreEngineTests: XCTestCase {
    func testCorrectPlacementAddsScore() {
        let result = ScoreEngine().placement(correct: true, secondsRemaining: 30, streak: 2)
        XCTAssertTrue(result.correct)
        XCTAssertGreaterThan(result.points, 100)
    }

    func testIncorrectPlacementAddsNoPoints() {
        let result = ScoreEngine().placement(correct: false, secondsRemaining: 30, streak: 5)
        XCTAssertFalse(result.correct)
        XCTAssertEqual(result.points, 0)
    }

    func testRoundScoreRewardsEfficiencyAndSpeed() {
        let score = ScoreEngine().roundScore(correct: 9, mistakes: 0, secondsRemaining: 30)
        XCTAssertEqual(score, 1700)
    }

    func testScoreMultiplierIsApplied() {
        let score = ScoreEngine().roundScore(correct: 9, mistakes: 0, secondsRemaining: 30, multiplier: 1.20)
        XCTAssertEqual(score, 2040)
    }
}

final class RoundEngineTests: XCTestCase {
    func testRoundEndsAtZeroSeconds() {
        XCTAssertTrue(RoundEngine().shouldEnd(secondsRemaining: 0, remainingContainers: 3))
    }

    func testRoundEndsWhenContainersAreEmpty() {
        XCTAssertTrue(RoundEngine().shouldEnd(secondsRemaining: 30, remainingContainers: 0))
    }

    func testRoundContinuesWithTimeAndContainers() {
        XCTAssertFalse(RoundEngine().shouldEnd(secondsRemaining: 30, remainingContainers: 3))
    }

    func testCompetitiveSeedIsStable() {
        let engine = RoundEngine()
        XCTAssertEqual(engine.generatedContainers(seed: 20261126, count: 9),
                       engine.generatedContainers(seed: 20261126, count: 9))
    }
}

final class UserProfileTests: XCTestCase {
    func testProfileInitialsAreTrimmedAndUppercased() {
        let profile = UserProfile(initials: "abcde")
        XCTAssertEqual(profile.initials, "ABC")
    }

    func testProfileCanBeEncodedAndDecoded() throws {
        let profile = UserProfile(initials: "HX", background: .dusk, containerColor: .graphite, craneSymbol: .anchor)
        let data = try JSONEncoder().encode(profile)
        let decoded = try JSONDecoder().decode(UserProfile.self, from: data)
        XCTAssertEqual(decoded, profile)
    }

    func testTransportPlaceholderPropertiesAreDistinct() {
        XCTAssertLessThan(CargoType.barge.placeholderWaitSeconds, CargoType.deepsea.placeholderWaitSeconds)
        XCTAssertGreaterThan(CargoType.deepsea.placeholderCapacity, CargoType.barge.placeholderCapacity)
        XCTAssertEqual(CargoType.train.transportFamily, .land)
        XCTAssertEqual(CargoType.barge.transportFamily, .water)
    }
}

final class SandboxWorldTests: XCTestCase {
    private func move(_ session: InProcessSandboxSession, _ player: String, _ direction: CraneDirection, _ count: Int) {
        for _ in 0..<count {
            _ = session.advanceTruckMotion(seconds: 0.1)
            XCTAssertTrue(session.moveCrane(craneID: "kraan-1", playerID: player, direction: direction))
        }
    }

    private func setSpreaderLength(_ session: InProcessSandboxSession, _ player: String, _ length: ContainerLength) {
        XCTAssertTrue(session.setSpreaderLength(craneID: "kraan-1", playerID: player, length: length))
        for _ in 0..<10 {
            XCTAssertTrue(session.advanceSpreaderTransition(craneID: "kraan-1", playerID: player, seconds: 0.1))
        }
        XCTAssertEqual(session.roomSnapshot()?.world.cranes[0].spreaderLength, length)
    }

    func testProportionalMovementIsBoundedAndRequiresOwner() {
        let session = InProcessSandboxSession()
        let room = session.joinOrCreate(playerName: "A")
        let player = room.world.players[0].id
        let other = session.join(roomID: room.id, playerName: "B")!.world.players[1].id
        XCTAssertFalse(session.moveCrane(craneID: "kraan-1", playerID: player, x: 1, z: 0, height: 0, seconds: 0.1))
        XCTAssertTrue(session.claimCrane(playerID: player))
        XCTAssertFalse(session.moveCrane(craneID: "kraan-1", playerID: other, x: 1, z: 0, height: 0, seconds: 0.1))
        XCTAssertTrue(session.moveCrane(craneID: "kraan-1", playerID: player, x: 0.25, z: -0.5, height: 0, seconds: 0.2))
        var crane = session.roomSnapshot()!.world.cranes[0]
        XCTAssertEqual(crane.positionX, 0.1, accuracy: 0.00001)
        XCTAssertEqual(crane.positionZ, -1.2, accuracy: 0.00001)
        XCTAssertFalse(session.moveCrane(craneID: "kraan-1", playerID: player, x: 0, z: 0, height: 0, seconds: 0.2))
        XCTAssertFalse(session.moveCrane(craneID: "kraan-1", playerID: player, x: .nan, z: 0, height: 0, seconds: 0.2))
        for _ in 0..<20 {
            _ = session.moveCrane(craneID: "kraan-1", playerID: player, x: 1, z: -1, height: 0, seconds: 0.5)
        }
        crane = session.roomSnapshot()!.world.cranes[0]
        XCTAssertEqual(crane.positionX, 3.5)
        XCTAssertEqual(crane.positionZ, -4)
        XCTAssertFalse(session.moveCrane(craneID: "kraan-1", playerID: player, x: 1, z: -1, height: 0, seconds: 0.5))
        XCTAssertTrue(session.moveCrane(craneID: "kraan-1", playerID: player, x: 0, z: 0, height: -0.5, seconds: 0.25))
        crane = session.roomSnapshot()!.world.cranes[0]
        XCTAssertEqual(crane.spreaderLevel, 2.75, accuracy: 0.00001)
        XCTAssertTrue(session.moveCrane(craneID: "kraan-1", playerID: player, x: -1, z: 0, height: -0.5, seconds: 0.25))
        crane = session.roomSnapshot()!.world.cranes[0]
        XCTAssertEqual(crane.positionX, 3.0, accuracy: 0.00001)
        XCTAssertEqual(crane.spreaderLevel, 2.5, accuracy: 0.00001)
    }

    func testTruckCollisionStopsMovementAndRequiresOwnerRepair() {
        let session = InProcessSandboxSession()
        let room = session.joinOrCreate(playerName: "A")
        let owner = room.world.players[0].id
        let other = session.join(roomID: room.id, playerName: "B")!.world.players[1].id
        XCTAssertTrue(session.claimCrane(playerID: owner))
        var world = session.roomSnapshot()!.world
        world.cranes[0].positionX = 3
        world.cranes[0].positionZ = 1.5
        world.cranes[0].spreaderLevel = 0
        world.cranes[0].spreaderLength = .fortyFeet
        session.updateWorld(world)

        for expectedDamage in 1...3 {
            XCTAssertTrue(session.moveCrane(craneID: "kraan-1", playerID: owner, x: 1, z: 0, height: 0, seconds: 0.5))
            var snapshot = session.roomSnapshot()!
            XCTAssertEqual(snapshot.world.cranes[0].damage, expectedDamage)
            XCTAssertEqual(snapshot.world.metrics.incidents, expectedDamage)
            XCTAssertLessThanOrEqual(snapshot.world.cranes[0].positionX, 3.27501)
            for _ in 0..<4 {
                _ = session.moveCrane(craneID: "kraan-1", playerID: owner, x: 1, z: 0, height: 0, seconds: 0.5)
            }
            snapshot = session.roomSnapshot()!
            XCTAssertEqual(snapshot.world.cranes[0].damage, expectedDamage)
            if expectedDamage < 3 {
                XCTAssertTrue(session.moveCrane(craneID: "kraan-1", playerID: owner, x: -1, z: 0, height: 0, seconds: 0.25))
            }
        }
        let stopped = session.roomSnapshot()!.world.cranes[0]
        XCTAssertTrue(stopped.needsRepair)
        XCTAssertFalse(session.moveCrane(craneID: "kraan-1", playerID: owner, direction: .left))
        XCTAssertFalse(session.liftContainer(craneID: "kraan-1", playerID: owner, containerID: room.world.containers[0].id))
        XCTAssertFalse(session.lowerContainer(craneID: "kraan-1", playerID: owner, destination: .truck))
        XCTAssertFalse(session.repairCrane(craneID: "kraan-1", playerID: other))
        XCTAssertTrue(session.repairCrane(craneID: "kraan-1", playerID: owner))
        XCTAssertFalse(session.repairCrane(craneID: "kraan-1", playerID: owner))
        XCTAssertTrue(session.moveCrane(craneID: "kraan-1", playerID: owner, direction: .left))
        XCTAssertEqual(session.roomSnapshot()!.world.cranes[0].damage, 0)
    }

    func testHeldContainerCannotPassThroughAnotherContainer() {
        let session = InProcessSandboxSession()
        let room = session.joinOrCreate(playerName: "A")
        let owner = room.world.players[0].id
        XCTAssertTrue(session.claimCrane(playerID: owner))
        var world = session.roomSnapshot()!.world
        world.cranes[0].positionX = -3.5
        world.cranes[0].positionZ = -4
        world.cranes[0].spreaderLevel = 0
        session.updateWorld(world)
        XCTAssertTrue(session.liftContainer(craneID: "kraan-1", playerID: owner, containerID: room.world.containers[0].id))
        world = session.roomSnapshot()!.world
        world.cranes[0].positionX = -1.5
        session.updateWorld(world)
        XCTAssertTrue(session.moveCrane(craneID: "kraan-1", playerID: owner, x: 1, z: 0, height: 0, seconds: 0.5))
        let crane = session.roomSnapshot()!.world.cranes[0]
        XCTAssertLessThanOrEqual(crane.positionX, -0.99999)
        XCTAssertEqual(crane.damage, 1)
        XCTAssertEqual(crane.heldContainerID, room.world.containers[0].id)
        XCTAssertTrue(session.moveCrane(craneID: "kraan-1", playerID: owner, x: -1, z: 0, height: 1, seconds: 0.25))
        XCTAssertEqual(session.roomSnapshot()!.world.cranes[0].damage, 1)
    }

    func testExistingOverlapCanBeEscapedWithoutDamage() {
        let session = InProcessSandboxSession()
        let room = session.joinOrCreate(playerName: "A")
        let player = room.world.players[0].id
        XCTAssertTrue(session.claimCrane(playerID: player))
        var world = session.roomSnapshot()!.world
        world.cranes[0].positionX = 3.4
        world.cranes[0].positionZ = 1.5
        world.cranes[0].spreaderLevel = 0
        world.cranes[0].spreaderLength = .fortyFeet
        session.updateWorld(world)
        XCTAssertTrue(session.moveCrane(craneID: "kraan-1", playerID: player, direction: .left))
        XCTAssertEqual(session.roomSnapshot()!.world.cranes[0].damage, 0)
    }

    func testSimultaneousLiftCanEscapeAHorizontalCollision() {
        let session = InProcessSandboxSession()
        let room = session.joinOrCreate(playerName: "A")
        let player = room.world.players[0].id
        XCTAssertTrue(session.claimCrane(playerID: player))
        var world = session.roomSnapshot()!.world
        world.cranes[0].positionX = 3.27
        world.cranes[0].positionZ = 1.5
        world.cranes[0].spreaderLevel = 0
        world.cranes[0].spreaderLength = .fortyFeet
        session.updateWorld(world)
        XCTAssertTrue(session.moveCrane(craneID: "kraan-1", playerID: player, x: 1, z: 0, height: 1, seconds: 0.25))
        let crane = session.roomSnapshot()!.world.cranes[0]
        XCTAssertGreaterThan(crane.spreaderLevel, 0.4)
        XCTAssertEqual(crane.damage, 1)
    }

    func testFortyFootContainerNeedsMatchingSpreaderAndDeliversToEveryDestination() {
        for destination in HarborDestination.allCases {
            let session = InProcessSandboxSession()
            let room = session.joinOrCreate(playerName: "A")
            let player = room.world.players[0].id
            let container = room.world.containers[2]
            XCTAssertEqual(container.length, .fortyFeet)
            XCTAssertTrue(session.claimCrane(playerID: player))
            var world = session.roomSnapshot()!.world
            world.cranes[0].positionX = 3.5
            world.cranes[0].positionZ = -4
            world.cranes[0].spreaderLevel = 3
            session.updateWorld(world)
            let route = SandboxRoute.active(in: world, containerID: container.id, destination: destination)!
            XCTAssertTrue(route.isHorizontallyAligned(with: world.cranes[0]))
            XCTAssertFalse(route.matchesSpreader(world.cranes[0]))
            XCTAssertFalse(session.liftContainer(craneID: "kraan-1", playerID: player, containerID: container.id))
            setSpreaderLength(session, player, .fortyFeet)
            XCTAssertTrue(route.matchesSpreader(session.roomSnapshot()!.world.cranes[0]))
            move(session, player, .down, 3)
            XCTAssertTrue(session.liftContainer(craneID: "kraan-1", playerID: player, containerID: container.id))
            XCTAssertFalse(session.setSpreaderLength(craneID: "kraan-1", playerID: player, length: .twentyFeet))
            move(session, player, .up, 3)
            let leftSteps = switch destination {
            case .train: 13
            case .truck: 1
            case .backreach: 7
            }
            move(session, player, .left, leftSteps)
            move(session, player, .backward, 11)
            move(session, player, .down, 3)
            XCTAssertTrue(session.lowerContainer(craneID: "kraan-1", playerID: player, destination: destination))
            let delivered = session.roomSnapshot()!.world
            XCTAssertEqual(delivered.containers[2].length, .fortyFeet)
            XCTAssertEqual(
                delivered.containers[2].location,
                destination == .truck ? .truckTransit : .destination(destination)
            )
            XCTAssertEqual(delivered.metrics.incidents, 0)
            setSpreaderLength(session, player, .twentyFeet)
        }
    }

    func testSpreaderExtendsGraduallyAndBlocksCraneActionsDuringTransition() {
        let session = InProcessSandboxSession()
        let room = session.joinOrCreate(playerName: "A")
        let player = room.world.players[0].id
        let container = room.world.containers[2]
        XCTAssertTrue(session.claimCrane(playerID: player))
        var world = session.roomSnapshot()!.world
        let source = container.location.position!
        world.cranes[0].positionX = source.x
        world.cranes[0].positionZ = source.z
        world.cranes[0].spreaderLevel = 3
        session.updateWorld(world)

        XCTAssertTrue(session.setSpreaderLength(craneID: "kraan-1", playerID: player, length: .fortyFeet))
        var crane = session.roomSnapshot()!.world.cranes[0]
        XCTAssertTrue(crane.isSpreaderTransitioning)
        XCTAssertEqual(crane.visibleSpreaderLength, 1, accuracy: 0.00001)
        XCTAssertFalse(session.moveCrane(craneID: "kraan-1", playerID: player, x: 1, z: 0, height: 0, seconds: 0.1))
        XCTAssertFalse(session.setSpreaderLength(craneID: "kraan-1", playerID: player, length: .twentyFeet))

        for _ in 0..<5 {
            XCTAssertTrue(session.advanceSpreaderTransition(craneID: "kraan-1", playerID: player, seconds: 0.1))
        }
        crane = session.roomSnapshot()!.world.cranes[0]
        XCTAssertEqual(crane.visibleSpreaderLength, 1.5, accuracy: 0.00001)
        crane.spreaderLevel = 0
        world = session.roomSnapshot()!.world
        world.cranes[0] = crane
        session.updateWorld(world)
        XCTAssertFalse(session.liftContainer(craneID: "kraan-1", playerID: player, containerID: container.id))
        for _ in 0..<5 {
            XCTAssertTrue(session.advanceSpreaderTransition(craneID: "kraan-1", playerID: player, seconds: 0.1))
        }
        crane = session.roomSnapshot()!.world.cranes[0]
        XCTAssertFalse(crane.isSpreaderTransitioning)
        XCTAssertEqual(crane.spreaderLength, .fortyFeet)
        XCTAssertEqual(crane.visibleSpreaderLength, 2, accuracy: 0.00001)
        XCTAssertTrue(session.liftContainer(craneID: "kraan-1", playerID: player, containerID: container.id))

        var droppingWorld = SandboxWorld()
        droppingWorld.containers[2].location = .crane
        droppingWorld.cranes[0].heldContainerID = droppingWorld.containers[2].id
        droppingWorld.cranes[0].spreaderLength = .fortyFeet
        droppingWorld.cranes[0].spreaderTargetLength = .twentyFeet
        droppingWorld.cranes[0].spreaderTransitionProgress = 0.5
        XCTAssertEqual(
            SandboxWorldMutation.validateDrop(world: droppingWorld, craneID: "kraan-1", destination: .train),
            .equipmentTransitioning
        )
    }

    func testMixedLengthsCanBeDeliveredAndStackedWithoutDamage() {
        let session = InProcessSandboxSession()
        let room = session.joinOrCreate(playerName: "A")
        let player = room.world.players[0].id
        XCTAssertTrue(session.claimCrane(playerID: player))
        for (index, destination, landingLevel) in [
            (0, HarborDestination.train, 0),
            (1, .train, 1),
            (2, .truck, 0)
        ] {
            var world = session.roomSnapshot()!.world
            let container = world.containers[index]
            let source = container.location.position!
            world.cranes[0].positionX = source.x
            world.cranes[0].positionZ = source.z
            world.cranes[0].spreaderLevel = 3
            session.updateWorld(world)
            if world.cranes[0].spreaderLength != container.length {
                setSpreaderLength(session, player, container.length)
            }
            world = session.roomSnapshot()!.world
            world.cranes[0].spreaderLevel = 0
            world.cranes[0].phase = .selected
            session.updateWorld(world)
            XCTAssertTrue(session.liftContainer(craneID: "kraan-1", playerID: player, containerID: container.id))
            move(session, player, .up, 3)
            let delta = SandboxLocation.destination(destination).position!.x - source.x
            move(session, player, delta < 0 ? .left : .right, Int(abs(delta) * 2))
            move(session, player, .backward, 11)
            move(session, player, .down, 3 - landingLevel)
            XCTAssertTrue(session.lowerContainer(craneID: "kraan-1", playerID: player, destination: destination))
        }
        let result = session.roomSnapshot()!.world
        XCTAssertEqual(result.metrics.throughput, 3)
        XCTAssertEqual(result.cranes[0].damage, 0)
    }

    func testExtensionRespectsOwnerRepairAndObstacles() {
        let session = InProcessSandboxSession()
        let room = session.joinOrCreate(playerName: "A")
        let player = room.world.players[0].id
        let other = session.join(roomID: room.id, playerName: "B")!.world.players[1].id
        XCTAssertTrue(session.claimCrane(playerID: player))
        XCTAssertFalse(session.setSpreaderLength(craneID: "kraan-1", playerID: other, length: .fortyFeet))
        var world = session.roomSnapshot()!.world
        world.cranes[0].positionX = 3.4
        world.cranes[0].positionZ = 1.5
        world.cranes[0].spreaderLevel = 0
        session.updateWorld(world)
        XCTAssertFalse(session.setSpreaderLength(craneID: "kraan-1", playerID: player, length: .fortyFeet))
        XCTAssertEqual(session.roomSnapshot()!.world.cranes[0].spreaderLength, .twentyFeet)
        XCTAssertEqual(session.roomSnapshot()!.world.metrics.incidents, 0)
        move(session, player, .up, 1)
        setSpreaderLength(session, player, .fortyFeet)
        world = session.roomSnapshot()!.world
        world.cranes[0].damage = 3
        session.updateWorld(world)
        XCTAssertFalse(session.setSpreaderLength(craneID: "kraan-1", playerID: player, length: .twentyFeet))
    }

    func testExtendedSpreaderCannotLiftTwentyFootContainer() {
        let session = InProcessSandboxSession()
        let room = session.joinOrCreate(playerName: "A")
        let player = room.world.players[0].id
        XCTAssertTrue(session.claimCrane(playerID: player))
        move(session, player, .forward, 6)
        setSpreaderLength(session, player, .fortyFeet)
        XCTAssertFalse(session.liftContainer(craneID: "kraan-1", playerID: player, containerID: room.world.containers[1].id))
        setSpreaderLength(session, player, .twentyFeet)
        move(session, player, .down, 3)
        XCTAssertTrue(session.liftContainer(craneID: "kraan-1", playerID: player, containerID: room.world.containers[1].id))
    }

    func testFortyFootLoadUsesItsFullWidthForCollisions() {
        let session = InProcessSandboxSession()
        let room = session.joinOrCreate(playerName: "A")
        let player = room.world.players[0].id
        XCTAssertTrue(session.claimCrane(playerID: player))
        var world = session.roomSnapshot()!.world
        world.cranes[0].positionX = -1.8
        world.cranes[0].positionZ = -4
        world.cranes[0].spreaderLevel = 0
        world.cranes[0].spreaderLength = .fortyFeet
        world.cranes[0].heldContainerID = world.containers[2].id
        world.containers[2].location = .crane
        session.updateWorld(world)
        XCTAssertTrue(session.moveCrane(craneID: "kraan-1", playerID: player, x: 1, z: 0, height: 0, seconds: 0.5))
        let crane = session.roomSnapshot()!.world.cranes[0]
        XCTAssertLessThanOrEqual(crane.positionX, -1.49999)
        XCTAssertEqual(crane.damage, 1)
    }

    func testStackingPreservesSizeRuleAndExactSpreaderMatch() {
        var world = SandboxWorld()
        world.containers[0].location = .destination(.train)
        world.containers[0].destinationLevel = 0
        world.containers[2].location = .crane
        world.cranes[0].heldContainerID = world.containers[2].id
        world.cranes[0].spreaderLength = .fortyFeet
        world.cranes[0].positionX = -3
        world.cranes[0].positionZ = 1.5
        world.cranes[0].spreaderLevel = 1
        XCTAssertEqual(SandboxWorldMutation.validateDrop(world: world, craneID: "kraan-1", destination: .train), .unsupportedStack)
        world.containers[0].location = .source(.barge)
        world.cranes[0].spreaderLevel = 0
        XCTAssertEqual(SandboxWorldMutation.validateDrop(world: world, craneID: "kraan-1", destination: .train), .valid)
        world.cranes[0].spreaderLength = .twentyFeet
        XCTAssertEqual(SandboxWorldMutation.validateDrop(world: world, craneID: "kraan-1", destination: .train), .spreaderMismatch)
        world.containers[0] = SandboxContainer(source: .barge, location: .destination(.train), length: .fortyFeet)
        world.containers[0].destinationLevel = 0
        world.containers[2] = SandboxContainer(source: .deepsea, location: .crane, length: .fortyFeet)
        world.cranes[0].heldContainerID = world.containers[2].id
        world.cranes[0].spreaderLength = .fortyFeet
        world.cranes[0].positionX = -3
        world.cranes[0].positionZ = 1.5
        world.cranes[0].spreaderLevel = 1
        XCTAssertEqual(SandboxWorldMutation.validateDrop(world: world, craneID: "kraan-1", destination: .train), .valid)
        world.containers[1].location = .crane
        world.cranes[0].heldContainerID = world.containers[1].id
        world.cranes[0].spreaderLength = .twentyFeet
        XCTAssertEqual(SandboxWorldMutation.validateDrop(world: world, craneID: "kraan-1", destination: .train), .valid)
    }

    func testRouteFollowsContainerAndEndsOnDelivery() {
        let session = InProcessSandboxSession()
        let room = session.joinOrCreate(playerName: "A")
        let player = room.world.players[0].id
        let container = room.world.containers[1]
        let destination = SandboxWorldMutation.suggestedDestination(for: container.source)
        XCTAssertEqual(destination, .truck)
        XCTAssertEqual(SandboxRoute.active(in: room.world, containerID: container.id, destination: destination)?.stage, .collect)
        XCTAssertNil(SandboxRoute.active(in: room.world, containerID: nil, destination: destination))
        XCTAssertTrue(session.claimCrane(playerID: player))
        move(session, player, .forward, 6)
        move(session, player, .down, 3)
        XCTAssertTrue(session.liftContainer(craneID: "kraan-1", playerID: player, containerID: container.id))
        XCTAssertEqual(SandboxRoute.active(in: session.roomSnapshot()!.world, containerID: container.id, destination: destination)?.stage, .deliver)
        move(session, player, .up, 3)
        move(session, player, .right, 6)
        move(session, player, .backward, 11)
        move(session, player, .down, 3)
        XCTAssertTrue(session.lowerContainer(craneID: "kraan-1", playerID: player, destination: destination))
        XCTAssertNil(SandboxRoute.active(in: session.roomSnapshot()!.world, containerID: container.id, destination: destination))
    }

    func testBargeContainersRespectStackAndCanBeDeliveredInAnyOrder() {
        let session = InProcessSandboxSession()
        let room = session.joinOrCreate(playerName: "A")
        let player = room.world.players[0].id
        let first = room.world.containers.first { $0.bargePosition?.row == 2 && $0.bargePosition?.layer == 1 }!
        let upper = room.world.containers.first { $0.bargePosition?.row == 2 && $0.bargePosition?.layer == 2 }!
        let forty = room.world.containers.first { $0.bargePosition?.row == 3 && $0.length == .fortyFeet }!
        let remainingOnShip = room.world.containers.first {
            $0.source == .barge && $0.bargePosition?.row == 1
        }!
        XCTAssertTrue(SandboxWorldMutation.isBlockedOnBarge(first, world: room.world))
        XCTAssertFalse(SandboxWorldMutation.isBlockedOnBarge(upper, world: room.world))
        XCTAssertFalse(SandboxWorldMutation.isBlockedOnBarge(forty, world: room.world))
        XCTAssertEqual(forty.length, .fortyFeet)
        XCTAssertTrue(forty.bargePosition!.fits(forty.length))
        XCTAssertFalse(BargePosition(row: 1, slot: 15, layer: 1).fits(.fortyFeet))
        let route = SandboxRoute.active(in: room.world, containerID: upper.id, destination: .train)
        XCTAssertEqual(route?.targetPosition?.z, upper.sourcePosition.z)
        var world = room.world
        world.cranes[0].ownerPlayerID = player
        world.cranes[0].phase = .selected
        world.cranes[0].positionX = first.sourcePosition.x
        world.cranes[0].positionZ = first.sourcePosition.z
        world.cranes[0].spreaderLevel = 0
        session.updateWorld(world)
        XCTAssertFalse(session.liftContainer(craneID: "kraan-1", playerID: player, containerID: first.id))
        world.cranes[0].spreaderLevel = 1
        session.updateWorld(world)
        XCTAssertTrue(session.liftContainer(craneID: "kraan-1", playerID: player, containerID: upper.id))
        world = session.roomSnapshot()!.world
        XCTAssertFalse(SandboxWorldMutation.isBlockedOnBarge(first, world: world))
        world.cranes[0].positionX = 0
        world.cranes[0].positionZ = 1.5
        world.cranes[0].spreaderLevel = 0
        session.updateWorld(world)
        XCTAssertTrue(session.lowerContainer(craneID: "kraan-1", playerID: player, destination: .backreach))

        var updatedWorld = session.roomSnapshot()!.world
        XCTAssertEqual(updatedWorld.deliveredCount, 1)
        XCTAssertEqual(updatedWorld.containers.first(where: { $0.id == remainingOnShip.id })?.location, .source(.barge))

        updatedWorld.cranes[0].positionX = first.sourcePosition.x
        updatedWorld.cranes[0].positionZ = first.sourcePosition.z
        updatedWorld.cranes[0].spreaderLength = first.length
        updatedWorld.cranes[0].spreaderLevel = 0
        session.updateWorld(updatedWorld)

        XCTAssertTrue(session.liftContainer(craneID: "kraan-1", playerID: player, containerID: first.id))
        updatedWorld = session.roomSnapshot()!.world
        updatedWorld.cranes[0].positionX = -3
        updatedWorld.cranes[0].positionZ = 1.5
        session.updateWorld(updatedWorld)
        XCTAssertTrue(session.lowerContainer(craneID: "kraan-1", playerID: player, destination: .train))

        updatedWorld = session.roomSnapshot()!.world
        updatedWorld.cranes[0].positionX = forty.sourcePosition.x
        updatedWorld.cranes[0].positionZ = forty.sourcePosition.z
        updatedWorld.cranes[0].spreaderLength = .fortyFeet
        session.updateWorld(updatedWorld)
        XCTAssertTrue(session.liftContainer(craneID: "kraan-1", playerID: player, containerID: forty.id))
        updatedWorld = session.roomSnapshot()!.world
        updatedWorld.cranes[0].positionX = 3
        updatedWorld.cranes[0].positionZ = 1.5
        session.updateWorld(updatedWorld)
        XCTAssertTrue(session.lowerContainer(craneID: "kraan-1", playerID: player, destination: .truck))
        let completedWorld = session.roomSnapshot()!.world
        XCTAssertEqual(completedWorld.deliveredCount, 3)
        XCTAssertEqual(completedWorld.containers.first(where: { $0.id == remainingOnShip.id })?.location, .source(.barge))
        XCTAssertEqual(completedWorld.contracts.first?.progress, 3)
    }

    func testBargeFortyFootFootprintAndBlockingOnEitherSlot() {
        let position = BargePosition(row: 2, slot: 7, layer: 1)
        XCTAssertTrue(position.occupies(slot: 7, length: .fortyFeet))
        XCTAssertTrue(position.occupies(slot: 8, length: .fortyFeet))
        XCTAssertFalse(position.occupies(slot: 9, length: .fortyFeet))
        XCTAssertFalse(BargePosition(row: 5, slot: 7, layer: 1).fits(.twentyFeet))
        XCTAssertFalse(BargePosition(row: 1, slot: 1, layer: 7).fits(.twentyFeet))
        let bottom = SandboxContainer(source: .barge, location: .source(.barge),
                                      length: .fortyFeet, bargePosition: position)
        let top = SandboxContainer(source: .barge, location: .source(.barge),
                                   bargePosition: BargePosition(row: 2, slot: 8, layer: 2))
        var world = SandboxWorld()
        world.containers = [bottom, top]
        XCTAssertTrue(SandboxWorldMutation.isBlockedOnBarge(bottom, world: world))
        world.containers[1].location = .crane
        XCTAssertFalse(SandboxWorldMutation.isBlockedOnBarge(bottom, world: world))
    }

    func testUpperBargeContainerCanBeManuallyApproachedAndDelivered() {
        let session = InProcessSandboxSession()
        let room = session.joinOrCreate(playerName: "A")
        let player = room.world.players[0].id
        let upper = room.world.containers.first(where: { $0.bargePosition?.layer == 2 })!
        XCTAssertTrue(session.claimCrane(playerID: player))
        move(session, player, .left, 7)
        move(session, player, .forward, 4)
        XCTAssertTrue(session.moveCrane(craneID: "kraan-1", playerID: player, x: 0, z: -0.5, height: 0, seconds: 0.25))
        move(session, player, .down, 2)
        XCTAssertTrue(session.liftContainer(craneID: "kraan-1", playerID: player, containerID: upper.id))
        move(session, player, .up, 2)
        move(session, player, .right, 7)
        XCTAssertTrue(session.moveCrane(craneID: "kraan-1", playerID: player, x: 0, z: 0.5, height: 0, seconds: 0.25))
        move(session, player, .backward, 9)
        move(session, player, .down, 3)
        XCTAssertTrue(session.lowerContainer(craneID: "kraan-1", playerID: player, destination: .backreach))
        XCTAssertEqual(session.roomSnapshot()!.world.deliveredCount, 1)
        XCTAssertEqual(session.roomSnapshot()!.world.metrics.incidents, 0)
    }

    func testFortyFootBargeContainerCanBeManuallyDeliveredFirst() {
        let session = InProcessSandboxSession()
        let room = session.joinOrCreate(playerName: "A")
        let player = room.world.players[0].id
        let forty = room.world.containers.first(where: { $0.source == .barge && $0.length == .fortyFeet })!
        XCTAssertTrue(session.claimCrane(playerID: player))
        setSpreaderLength(session, player, .fortyFeet)
        move(session, player, .left, 6)
        move(session, player, .forward, 3)
        move(session, player, .down, 3)
        XCTAssertTrue(session.liftContainer(craneID: "kraan-1", playerID: player, containerID: forty.id))
        move(session, player, .up, 3)
        move(session, player, .right, 6)
        move(session, player, .backward, 8)
        move(session, player, .down, 3)
        XCTAssertTrue(session.lowerContainer(craneID: "kraan-1", playerID: player, destination: .backreach))
        XCTAssertEqual(session.roomSnapshot()!.world.deliveredCount, 1)
        XCTAssertEqual(session.roomSnapshot()!.world.metrics.incidents, 0)
    }

    func testActiveArrowSwitchesTargetAndSharesActionAlignment() {
        let session = InProcessSandboxSession()
        let room = session.joinOrCreate(playerName: "A")
        let player = room.world.players[0].id
        let container = room.world.containers[1]
        XCTAssertTrue(session.claimCrane(playerID: player))

        var world = session.roomSnapshot()!.world
        world.cranes[0].positionX = SandboxWorldMutation.alignmentTolerance
        world.cranes[0].positionZ = -4
        var route = SandboxRoute.active(in: world, containerID: container.id, destination: .truck)!
        XCTAssertEqual(route.target, .source(.shortsea))
        XCTAssertEqual(route.stage, .collect)
        XCTAssertTrue(route.isHorizontallyAligned(with: world.cranes[0]))
        session.updateWorld(world)
        XCTAssertFalse(session.liftContainer(craneID: "kraan-1", playerID: player, containerID: container.id))
        world.cranes[0].positionX += 0.0001
        XCTAssertFalse(route.isHorizontallyAligned(with: world.cranes[0]))
        world.cranes[0].spreaderLevel = 0
        session.updateWorld(world)
        XCTAssertFalse(session.liftContainer(craneID: "kraan-1", playerID: player, containerID: container.id))
        XCTAssertEqual(SandboxRoute.active(in: world, containerID: container.id, destination: .train)?.target, .source(.shortsea))
        world.cranes[0].positionX = 0
        session.updateWorld(world)
        XCTAssertTrue(session.liftContainer(craneID: "kraan-1", playerID: player, containerID: container.id))

        world = session.roomSnapshot()!.world
        route = SandboxRoute.active(in: world, containerID: container.id, destination: .truck)!
        XCTAssertEqual(route.stage, .deliver)
        XCTAssertEqual(route.target, .quay(QuayPosition(x: 0, z: -4)))
        XCTAssertFalse(route.dropZoneAvailable)
        XCTAssertTrue(route.isHorizontallyAligned(with: world.cranes[0]))
        world.cranes[0].positionX = 3
        world.cranes[0].positionZ = 1.5
        world.cranes[0].spreaderLevel = 3
        route = SandboxRoute.active(in: world, containerID: container.id, destination: .truck)!
        XCTAssertEqual(route.target, .destination(.truck))
        XCTAssertTrue(route.dropZoneAvailable)
        XCTAssertTrue(route.isHorizontallyAligned(with: world.cranes[0]))
        session.updateWorld(world)
        XCTAssertFalse(session.lowerContainer(craneID: "kraan-1", playerID: player, destination: .truck))
        XCTAssertEqual(SandboxRoute.active(in: world, containerID: container.id, destination: .train)?.target, .destination(.truck))
        world.cranes[0].positionZ = 1.5 - SandboxWorldMutation.alignmentTolerance - 0.0001
        XCTAssertFalse(route.isHorizontallyAligned(with: world.cranes[0]))
        world.cranes[0].positionZ = 1.5
        world.cranes[0].spreaderLevel = 0
        session.updateWorld(world)
        XCTAssertTrue(session.lowerContainer(craneID: "kraan-1", playerID: player, destination: .truck))
        world = session.roomSnapshot()!.world
        XCTAssertNil(SandboxRoute.active(in: world, containerID: container.id, destination: .truck))
        XCTAssertEqual(SandboxRoute.active(in: world, containerID: room.world.containers[0].id, destination: .train)?.target, .source(.barge))
    }

    func testFreeQuayDropStoresActualPositionAndUpdatesDeliveryMetrics() {
        let session = InProcessSandboxSession()
        let room = session.joinOrCreate(playerName: "A")
        let player = room.world.players[0].id
        let container = room.world.containers.first { $0.source == .barge && $0.bargePosition?.row == 1 }!
        XCTAssertTrue(session.claimCrane(playerID: player))

        var world = session.roomSnapshot()!.world
        let position = QuayPosition(x: 0.6, z: -1.5)
        world.cranes[0].positionX = position.x
        world.cranes[0].positionZ = position.z
        world.cranes[0].spreaderLevel = 0
        world.cranes[0].spreaderLength = container.length
        world.cranes[0].heldContainerID = container.id
        world.cranes[0].phase = .lifting
        world.containers[world.containers.firstIndex(where: { $0.id == container.id })!].location = .crane
        session.updateWorld(world)

        let route = SandboxRoute.active(in: world, containerID: container.id, destination: .train)!
        XCTAssertEqual(route.target, .quay(position))
        XCTAssertTrue(route.dropZoneAvailable)
        XCTAssertTrue(route.isHorizontallyAligned(with: world.cranes[0]))
        XCTAssertEqual(SandboxWorldMutation.validateDrop(world: world, craneID: "kraan-1", at: position), .valid)
        XCTAssertTrue(session.lowerContainer(craneID: "kraan-1", playerID: player, at: position))

        let dropped = session.roomSnapshot()!.world
        XCTAssertEqual(dropped.containers.first(where: { $0.id == container.id })?.location, .quay(position))
        XCTAssertEqual(dropped.containers.first(where: { $0.id == container.id })?.destinationLevel, 0)
        XCTAssertEqual(HarborGeometry.containerBox(dropped.containers.first(where: { $0.id == container.id })!)?.center.x, position.x)
        XCTAssertEqual(HarborGeometry.containerBox(dropped.containers.first(where: { $0.id == container.id })!)?.center.z, position.z)
        XCTAssertEqual(dropped.deliveredCount, 1)
        XCTAssertEqual(dropped.contracts[0].progress, 1)
    }

    func testQuayDropAllowsReachableOpenPavingBeyondTheInnerQuayZone() {
        var world = SandboxWorld()
        let container = world.containers[0]
        world.containers = [container]
        world.containers[0].location = .crane
        let position = QuayPosition(x: 1.5, z: 1.0)
        world.cranes[0].heldContainerID = container.id
        world.cranes[0].phase = .lifting
        world.cranes[0].spreaderLength = container.length
        world.cranes[0].positionX = position.x
        world.cranes[0].positionZ = position.z
        world.cranes[0].spreaderLevel = 0

        XCTAssertTrue(HarborGeometry.isReachableQuayPosition(position, length: container.length))
        XCTAssertEqual(
            SandboxWorldMutation.validateDrop(world: world, craneID: "kraan-1", at: position),
            .valid
        )
    }

    func testQuayDropRejectsTruckCabOverlap() {
        let container = SandboxContainer(
            source: .deepsea, location: .crane, length: .fortyFeet
        )
        var world = SandboxWorld()
        world.containers = [container]
        world.cranes[0].heldContainerID = container.id
        world.cranes[0].phase = .lifting
        world.cranes[0].spreaderLength = .fortyFeet
        world.cranes[0].positionX = 3.5
        world.cranes[0].positionZ = 1.5
        world.cranes[0].spreaderLevel = 0
        let position = QuayPosition(x: 3.5, z: 1.5)

        XCTAssertEqual(
            SandboxWorldMutation.validateDrop(world: world, craneID: "kraan-1", at: position),
            .positionOccupied
        )
    }

    func testQuayDropRejectsWaterAndOccupiedFootprints() {
        let session = InProcessSandboxSession()
        let room = session.joinOrCreate(playerName: "A")
        let player = room.world.players[0].id
        let container = room.world.containers[1]
        XCTAssertTrue(session.claimCrane(playerID: player))
        var world = session.roomSnapshot()!.world
        let waterPosition = QuayPosition(x: 0, z: -3.3)
        world.cranes[0].positionX = waterPosition.x
        world.cranes[0].positionZ = waterPosition.z
        world.cranes[0].spreaderLevel = 0
        world.cranes[0].heldContainerID = container.id
        world.cranes[0].phase = .lifting
        world.containers[1].location = .crane
        session.updateWorld(world)
        XCTAssertEqual(
            SandboxWorldMutation.validateDrop(world: world, craneID: "kraan-1", at: waterPosition),
            .dropZoneUnavailable
        )
        XCTAssertFalse(session.lowerContainer(craneID: "kraan-1", playerID: player, at: waterPosition))

        let occupied = QuayPosition(x: 0, z: -1.5)
        var blockedWorld = session.roomSnapshot()!.world
        var parked = SandboxContainer(
            source: .barge, location: .quay(occupied),
            length: .fortyFeet
        )
        parked.destinationLevel = 0
        blockedWorld.containers.append(parked)
        blockedWorld.cranes[0].positionX = 1.2
        blockedWorld.cranes[0].positionZ = occupied.z
        session.updateWorld(blockedWorld)
        let overlap = QuayPosition(x: 1.2, z: occupied.z)
        XCTAssertEqual(
            SandboxWorldMutation.validateDrop(world: blockedWorld, craneID: "kraan-1", at: overlap),
            .positionOccupied
        )
        XCTAssertFalse(session.lowerContainer(craneID: "kraan-1", playerID: player, at: overlap))
    }

    func testQuayStackSupportsTwentyOnFortyButRejectsFortyOnTwenty() {
        let position = QuayPosition(x: 0, z: -1.5)
        var lowerForty = SandboxContainer(
            source: .barge, location: .quay(position), length: .fortyFeet
        )
        lowerForty.destinationLevel = 0
        let upperTwenty = SandboxContainer(
            source: .shortsea, location: .crane
        )
        var world = SandboxWorld()
        world.containers.append(lowerForty)
        world.containers[1] = upperTwenty
        world.cranes[0].heldContainerID = upperTwenty.id
        world.cranes[0].spreaderLength = .twentyFeet
        world.cranes[0].positionX = position.x
        world.cranes[0].positionZ = position.z
        world.cranes[0].spreaderLevel = 1
        XCTAssertEqual(
            SandboxWorldMutation.validateDrop(world: world, craneID: "kraan-1", at: position),
            .valid
        )

        var lowerTwenty = SandboxContainer(source: .barge, location: .quay(position))
        lowerTwenty.destinationLevel = 0
        let upperForty = SandboxContainer(
            source: .deepsea, location: .crane, length: .fortyFeet
        )
        world.containers = [lowerTwenty, upperForty]
        world.cranes[0].heldContainerID = upperForty.id
        world.cranes[0].spreaderLength = .fortyFeet
        XCTAssertEqual(
            SandboxWorldMutation.validateDrop(world: world, craneID: "kraan-1", at: position),
            .unsupportedStack
        )
    }

    func testQuayStackCannotExceedThreeContainers() {
        let position = QuayPosition(x: 0, z: -1.5)
        var lower = SandboxContainer(source: .barge, location: .quay(position), length: .fortyFeet)
        var middle = SandboxContainer(source: .barge, location: .quay(position))
        var upper = SandboxContainer(source: .barge, location: .quay(position))
        lower.destinationLevel = 0
        middle.destinationLevel = 1
        upper.destinationLevel = 2
        let held = SandboxContainer(source: .deepsea, location: .crane)
        var world = SandboxWorld()
        world.containers = [lower, middle, upper, held]
        world.cranes[0].heldContainerID = held.id
        world.cranes[0].spreaderLength = held.length
        world.cranes[0].positionX = position.x
        world.cranes[0].positionZ = position.z
        world.cranes[0].spreaderLevel = 3

        XCTAssertEqual(
            SandboxWorldMutation.validateDrop(world: world, craneID: "kraan-1", at: position),
            .destinationUnavailable
        )
    }

    func testFractionalAlignmentAndSafeLowering() {
        let session = InProcessSandboxSession()
        let room = session.joinOrCreate(playerName: "A")
        let player = room.world.players[0].id
        let container = room.world.containers[1]
        XCTAssertTrue(session.claimCrane(playerID: player))
        move(session, player, .forward, 6)
        XCTAssertTrue(session.moveCrane(craneID: "kraan-1", playerID: player, x: 0.2, z: 0, height: 0, seconds: 0.5))
        move(session, player, .down, 3)
        XCTAssertTrue(session.liftContainer(craneID: "kraan-1", playerID: player, containerID: container.id))
        XCTAssertFalse(session.moveCrane(craneID: "kraan-1", playerID: player, x: 0, z: 0, height: -1, seconds: 0.5))
        move(session, player, .up, 3)
        XCTAssertTrue(session.moveCrane(craneID: "kraan-1", playerID: player, x: 0, z: 0, height: -1, seconds: 0.5))
        move(session, player, .up, 1)
        move(session, player, .right, 6)
        move(session, player, .backward, 11)
        move(session, player, .down, 3)
        XCTAssertTrue(session.lowerContainer(craneID: "kraan-1", playerID: player, destination: .truck))
    }

    func testHelpRequestsAreCappedAtTwoPerPlayer() {
        let session = InProcessSandboxSession(capacity: 2)
        let room = session.joinOrCreate(playerName: "A")
        let playerID = room.world.players[0].id
        XCTAssertTrue(session.addHelpRequest(playerID: playerID, kind: .freeCrane))
        XCTAssertTrue(session.addHelpRequest(playerID: playerID, kind: .trainOrder))
        XCTAssertFalse(session.addHelpRequest(playerID: playerID, kind: .deepseaCrane))
        XCTAssertEqual(session.roomSnapshot()?.world.helpRequests.count, 2)
    }

    func testExpiredHelpRequestsArePruned() {
        let playerID = "A"
        var request = HelpRequest(playerID: playerID, kind: .shortseaShortage, validSeconds: -1)
        XCTAssertFalse(request.isActive)
        request = HelpRequest(playerID: playerID, kind: .shortseaShortage, validSeconds: 90)
        XCTAssertTrue(request.isActive)
    }

    func testSuccessfulDropUpdatesSharedHarborMetrics() {
        let session = InProcessSandboxSession(capacity: 2)
        let room = session.joinOrCreate(playerName: "A")
        let playerID = room.world.players[0].id
        XCTAssertTrue(session.claimCrane(playerID: playerID))
        let container = room.world.containers[0]
        move(session, playerID, .left, 7)
        move(session, playerID, .forward, 6)
        move(session, playerID, .down, 3)
        XCTAssertTrue(session.liftContainer(craneID: "kraan-1", playerID: playerID, containerID: container.id))
        move(session, playerID, .up, 3)
        move(session, playerID, .right, 13)
        move(session, playerID, .backward, 11)
        move(session, playerID, .down, 3)
        XCTAssertTrue(session.lowerContainer(craneID: "kraan-1", playerID: playerID, destination: .truck))
        let snapshot = session.roomSnapshot()
        XCTAssertEqual(snapshot?.world.metrics.throughput, 1)
        XCTAssertGreaterThan(snapshot?.world.metrics.harborScore ?? 0, 0)
        XCTAssertEqual(snapshot?.world.contracts[0].progress, 1)
    }

    func testDirectPickupAndRepositionFromQuayAndVehicle() {
        let session = InProcessSandboxSession()
        let room = session.joinOrCreate(playerName: "A")
        let player = room.world.players[0].id
        let container = room.world.containers[1]
        XCTAssertTrue(session.claimCrane(playerID: player))
        move(session, player, .forward, 6)
        move(session, player, .down, 3)
        XCTAssertEqual(session.liftContainerAtSpreader(craneID: "kraan-1", playerID: player), .pickedUp(container.id))
        move(session, player, .up, 3)
        move(session, player, .backward, 8)
        move(session, player, .down, 3)
        let quay = QuayPosition(x: 0, z: 0)
        XCTAssertTrue(session.lowerContainer(craneID: "kraan-1", playerID: player, at: quay))
        XCTAssertEqual(session.liftContainerAtSpreader(craneID: "kraan-1", playerID: player), .pickedUp(container.id))
        move(session, player, .up, 3)
        move(session, player, .backward, 3)
        move(session, player, .down, 3)
        XCTAssertTrue(session.lowerContainer(craneID: "kraan-1", playerID: player, destination: .backreach))
        XCTAssertEqual(session.liftContainerAtSpreader(craneID: "kraan-1", playerID: player), .pickedUp(container.id))
        XCTAssertEqual(session.roomSnapshot()?.world.cranes[0].heldContainerID, container.id)
    }

    func testDirectPickupRejectsWrongPositionHeightSizeAndAmbiguity() {
        let session = InProcessSandboxSession()
        let room = session.joinOrCreate(playerName: "A")
        let player = room.world.players[0].id
        let forty = room.world.containers.first { $0.source == .deepsea && $0.length == .fortyFeet }!
        XCTAssertTrue(session.claimCrane(playerID: player))
        XCTAssertEqual(session.liftContainerAtSpreader(craneID: "kraan-1", playerID: player), .noContainer)
        var world = session.roomSnapshot()!.world
        world.cranes[0].positionX = forty.sourcePosition.x
        world.cranes[0].positionZ = forty.sourcePosition.z
        session.updateWorld(world)
        XCTAssertEqual(session.liftContainerAtSpreader(craneID: "kraan-1", playerID: player), .wrongHeight)
        world.cranes[0].spreaderLevel = 0
        session.updateWorld(world)
        XCTAssertEqual(session.liftContainerAtSpreader(craneID: "kraan-1", playerID: player), .spreaderMismatch)
        world.cranes[0].spreaderLength = .fortyFeet
        var duplicate = SandboxContainer(source: .deepsea, location: .source(.deepsea), length: .fortyFeet)
        world.containers.append(duplicate)
        session.updateWorld(world)
        XCTAssertEqual(session.liftContainerAtSpreader(craneID: "kraan-1", playerID: player), .ambiguous)
        XCTAssertNil(session.roomSnapshot()?.world.cranes[0].heldContainerID)
        duplicate.location = .crane
        world.containers[world.containers.count - 1] = duplicate
        session.updateWorld(world)
        XCTAssertEqual(session.liftContainerAtSpreader(craneID: "kraan-1", playerID: "other"), .craneNotReady)
        XCTAssertEqual(session.liftContainerAtSpreader(craneID: "kraan-1", playerID: player), .pickedUp(forty.id))
    }

    func testDirectPickupRespectsStackBlockingAtQuayAndBarge() {
        let session = InProcessSandboxSession()
        let room = session.joinOrCreate(playerName: "A")
        let player = room.world.players[0].id
        XCTAssertTrue(session.claimCrane(playerID: player))
        let lower = room.world.containers.first { $0.bargePosition?.row == 2 && $0.bargePosition?.layer == 1 }!
        let upper = room.world.containers.first { $0.bargePosition?.row == 2 && $0.bargePosition?.layer == 2 }!
        var world = session.roomSnapshot()!.world
        world.cranes[0].positionX = lower.sourcePosition.x
        world.cranes[0].positionZ = lower.sourcePosition.z
        world.cranes[0].spreaderLevel = 0
        session.updateWorld(world)
        XCTAssertEqual(session.liftContainerAtSpreader(craneID: "kraan-1", playerID: player), .blocked)
        world.cranes[0].spreaderLevel = 1
        session.updateWorld(world)
        XCTAssertEqual(session.liftContainerAtSpreader(craneID: "kraan-1", playerID: player), .pickedUp(upper.id))

        world = session.roomSnapshot()!.world
        let quay = QuayPosition(x: 0, z: 0)
        let lowerIndex = world.containers.firstIndex { $0.id == lower.id }!
        let upperIndex = world.containers.firstIndex { $0.id == upper.id }!
        world.containers[lowerIndex].location = .quay(quay)
        world.containers[lowerIndex].destinationLevel = 0
        world.containers[upperIndex].location = .quay(quay)
        world.containers[upperIndex].destinationLevel = 1
        world.cranes[0].heldContainerID = nil
        world.cranes[0].phase = .selected
        world.cranes[0].positionX = quay.x
        world.cranes[0].positionZ = quay.z
        world.cranes[0].spreaderLevel = 0
        session.updateWorld(world)
        XCTAssertEqual(session.liftContainerAtSpreader(craneID: "kraan-1", playerID: player), .blocked)
        world.cranes[0].spreaderLevel = 1
        session.updateWorld(world)
        XCTAssertEqual(session.liftContainerAtSpreader(craneID: "kraan-1", playerID: player), .pickedUp(upper.id))
    }

    func testTruckDeliveryMissionCountsOnlyGoalAfterLoadedTruckDeparts() {
        let session = InProcessSandboxSession()
        let room = session.joinOrCreate(playerName: "A")
        let player = room.world.players[0].id
        let mission = room.world.truckDeliveryMission!
        let goal = room.world.containers.first(where: { $0.id == mission.targetContainerID })!
        let other = room.world.containers.first(where: { $0.id != goal.id })!
        XCTAssertEqual(goal.location, .source(.shortsea))
        var world = room.world
        world.cranes[0].ownerPlayerID = player
        world.cranes[0].phase = .lifting
        world.cranes[0].heldContainerID = other.id
        world.cranes[0].positionX = 3
        world.cranes[0].positionZ = 1.5
        world.cranes[0].spreaderLevel = 0
        world.cranes[0].spreaderLength = other.length
        world.containers[world.containers.firstIndex(where: { $0.id == other.id })!].location = .crane
        session.updateWorld(world)
        XCTAssertTrue(session.lowerContainer(craneID: "kraan-1", playerID: player, destination: .truck))
        var snapshot = session.roomSnapshot()!
        XCTAssertEqual(snapshot.world.containers.first(where: { $0.id == other.id })?.location, .truckTransit)
        XCTAssertFalse(snapshot.world.truckDeliveryMission!.isCompleted)
        for _ in 0..<10 { XCTAssertTrue(session.advanceTruckMotion(seconds: 0.1)) }
        snapshot = session.roomSnapshot()!
        XCTAssertEqual(snapshot.world.truckMotionPhase, .away)
        XCTAssertFalse(snapshot.world.truckDeliveryMission!.isCompleted)

        while session.roomSnapshot()!.world.truckMotionPhase != .ready {
            XCTAssertTrue(session.advanceTruckMotion(seconds: 0.1))
        }
        snapshot = session.roomSnapshot()!
        XCTAssertEqual(snapshot.world.truckMotionPhase, .ready)
        var goalWorld = snapshot.world
        goalWorld.cranes[0].phase = .selected
        goalWorld.cranes[0].heldContainerID = nil
        goalWorld.cranes[0].positionX = goal.sourcePosition.x
        goalWorld.cranes[0].positionZ = goal.sourcePosition.z
        goalWorld.cranes[0].spreaderLevel = 0
        goalWorld.cranes[0].spreaderLength = goal.length
        session.updateWorld(goalWorld)
        XCTAssertEqual(session.liftContainerAtSpreader(craneID: "kraan-1", playerID: player), .pickedUp(goal.id))

        goalWorld = session.roomSnapshot()!.world
        goalWorld.cranes[0].positionX = 3
        goalWorld.cranes[0].positionZ = 1.5
        goalWorld.cranes[0].spreaderLevel = 0
        session.updateWorld(goalWorld)
        XCTAssertTrue(session.lowerContainer(craneID: "kraan-1", playerID: player, destination: .truck))
        snapshot = session.roomSnapshot()!
        XCTAssertFalse(snapshot.world.truckDeliveryMission!.isCompleted)
        XCTAssertEqual(snapshot.world.containers.first(where: { $0.id == goal.id })?.location, .truckTransit)
        for _ in 0..<9 { XCTAssertTrue(session.advanceTruckMotion(seconds: 0.1)) }
        XCTAssertFalse(session.roomSnapshot()!.world.truckDeliveryMission!.isCompleted)
        XCTAssertTrue(session.advanceTruckMotion(seconds: 0.1))
        snapshot = session.roomSnapshot()!
        XCTAssertEqual(snapshot.world.truckMotionPhase, .away)
        XCTAssertTrue(snapshot.world.truckDeliveryMission!.isCompleted)
    }

    func testLoadedTruckDepartsAfterItsCargoIsUnloaded() {
        let session = InProcessSandboxSession(includeIncomingTruckCargo: true)
        let room = session.joinOrCreate(playerName: "A")
        let player = room.world.players[0].id
        let incoming = room.world.containers.first(where: { $0.location == .destination(.truck) })!
        XCTAssertEqual(room.world.truckMotionPhase, .ready)
        XCTAssertTrue(session.claimCrane(playerID: player))
        var world = session.roomSnapshot()!.world
        world.cranes[0].positionX = 3
        world.cranes[0].positionZ = 1.5
        world.cranes[0].spreaderLevel = 0
        world.cranes[0].spreaderLength = incoming.length
        session.updateWorld(world)
        XCTAssertEqual(
            session.liftContainerAtSpreader(craneID: "kraan-1", playerID: player),
            .pickedUp(incoming.id)
        )
        XCTAssertEqual(session.roomSnapshot()!.world.truckMotionPhase, .departingEmpty)
        XCTAssertEqual(session.roomSnapshot()!.world.containers.first(where: { $0.id == incoming.id })?.location, .crane)
        while session.roomSnapshot()!.world.truckMotionPhase != .away {
            XCTAssertTrue(session.advanceTruckMotion(seconds: 0.1))
        }
        XCTAssertEqual(session.roomSnapshot()!.world.truckMotionPhase, .away)
        XCTAssertFalse(session.lowerContainer(craneID: "kraan-1", playerID: player, destination: .truck))
        XCTAssertEqual(SandboxWorldMutation.validateDrop(
            world: session.roomSnapshot()!.world, craneID: "kraan-1", destination: .truck
        ), .truckUnavailable)
    }

    func testLiftAndDropStateMachine() {
        let session = InProcessSandboxSession(capacity: 2)
        let room = session.joinOrCreate(playerName: "A")
        let playerID = room.world.players[0].id
        XCTAssertTrue(session.claimCrane(playerID: playerID))

        let container = room.world.containers[0]
        XCTAssertNil(session.roomSnapshot()?.world.cranes[0].heldContainerID)
        XCTAssertFalse(session.liftContainer(craneID: "kraan-1", playerID: playerID, containerID: container.id))
        move(session, playerID, .left, 7)
        move(session, playerID, .forward, 6)
        XCTAssertFalse(session.liftContainer(craneID: "kraan-1", playerID: playerID, containerID: container.id))
        move(session, playerID, .down, 3)
        XCTAssertTrue(session.liftContainer(craneID: "kraan-1", playerID: playerID, containerID: container.id))
        XCTAssertEqual(session.roomSnapshot()?.world.cranes[0].heldContainerID, container.id)
        XCTAssertTrue(session.claimCrane(playerID: playerID))
        XCTAssertFalse(session.lowerContainer(craneID: "kraan-1", playerID: playerID, destination: .truck))
        XCTAssertEqual(session.roomSnapshot()?.world.cranes[0].heldContainerID, container.id)
        move(session, playerID, .up, 3)
        move(session, playerID, .right, 13)
        move(session, playerID, .backward, 11)
        XCTAssertFalse(session.lowerContainer(craneID: "kraan-1", playerID: playerID, destination: .truck))
        move(session, playerID, .down, 3)
        XCTAssertFalse(session.lowerContainer(craneID: "kraan-1", playerID: playerID, destination: .train))
        XCTAssertTrue(session.lowerContainer(craneID: "kraan-1", playerID: playerID, destination: .truck))

        let snapshot = session.roomSnapshot()
        XCTAssertEqual(snapshot?.world.deliveredCount, 1)
        XCTAssertEqual(snapshot?.world.containers[0].location, .truckTransit)
        XCTAssertEqual(snapshot?.world.containers[0].loadingStatus, "Meegereden")
        XCTAssertEqual(snapshot?.world.cranes[0].phase, .selected)
        XCTAssertNil(snapshot?.world.cranes[0].heldContainerID)
        let next = room.world.containers[1]
        move(session, playerID, .up, 3)
        move(session, playerID, .left, 6)
        move(session, playerID, .forward, 11)
        move(session, playerID, .down, 3)
        XCTAssertTrue(session.liftContainer(craneID: "kraan-1", playerID: playerID, containerID: next.id))
    }

    func testContainerCannotDropBeforeVerifying() {
        let session = InProcessSandboxSession(capacity: 2)
        let room = session.joinOrCreate(playerName: "A")
        XCTAssertFalse(session.lowerContainer(craneID: "kraan-1", playerID: room.world.players[0].id, destination: .train))
    }

    func testOnlyOwnerCanOperateCraneOrReplaceHeldContainer() {
        let session = InProcessSandboxSession()
        let room = session.joinOrCreate(playerName: "A")
        let owner = room.world.players[0].id
        let other = session.join(roomID: room.id, playerName: "B")!.world.players[1].id
        let container = room.world.containers[0]
        XCTAssertFalse(session.claimCrane(playerID: "unknown"))
        XCTAssertTrue(session.claimCrane(playerID: owner))
        XCTAssertFalse(session.claimCrane(playerID: other))
        XCTAssertFalse(session.moveCrane(craneID: "kraan-1", playerID: other, direction: .left))
        move(session, owner, .left, 7)
        XCTAssertFalse(session.moveCrane(craneID: "kraan-1", playerID: owner, direction: .left))
        move(session, owner, .forward, 6)
        move(session, owner, .down, 3)
        XCTAssertFalse(session.moveCrane(craneID: "kraan-1", playerID: owner, direction: .down))
        XCTAssertFalse(session.liftContainer(craneID: "kraan-1", playerID: other, containerID: container.id))
        XCTAssertTrue(session.liftContainer(craneID: "kraan-1", playerID: owner, containerID: container.id))
        XCTAssertFalse(session.liftContainer(craneID: "kraan-1", playerID: owner, containerID: room.world.containers[1].id))
        move(session, owner, .up, 3)
        XCTAssertFalse(session.moveCrane(craneID: "kraan-1", playerID: owner, direction: .up))
        move(session, owner, .right, 1)
        move(session, owner, .backward, 11)
        move(session, owner, .down, 3)
        XCTAssertFalse(session.lowerContainer(craneID: "kraan-1", playerID: other, destination: .train))
        XCTAssertEqual(session.roomSnapshot()?.world.containers[0].location, .crane)
    }

    func testStackingUsesActualLandingHeightAndPreservesOrder() {
        let session = InProcessSandboxSession()
        let room = session.joinOrCreate(playerName: "A")
        let player = room.world.players[0].id
        let barge = room.world.containers[0]
        let shortsea = room.world.containers[1]
        XCTAssertTrue(session.claimCrane(playerID: player))

        move(session, player, .forward, 6)
        move(session, player, .down, 3)
        XCTAssertTrue(session.liftContainer(craneID: "kraan-1", playerID: player, containerID: shortsea.id))
        move(session, player, .up, 3)
        move(session, player, .left, 6)
        move(session, player, .backward, 11)
        move(session, player, .down, 3)
        XCTAssertTrue(session.lowerContainer(craneID: "kraan-1", playerID: player, destination: .train))

        move(session, player, .up, 3)
        move(session, player, .left, 1)
        move(session, player, .forward, 11)
        move(session, player, .down, 3)
        XCTAssertTrue(session.liftContainer(craneID: "kraan-1", playerID: player, containerID: barge.id))
        move(session, player, .up, 3)
        move(session, player, .right, 1)
        move(session, player, .backward, 11)
        move(session, player, .down, 2)
        XCTAssertFalse(session.moveCrane(craneID: "kraan-1", playerID: player, direction: .down))
        XCTAssertTrue(session.lowerContainer(craneID: "kraan-1", playerID: player, destination: .train))
        let snapshot = session.roomSnapshot()!
        XCTAssertEqual(snapshot.world.containers.first(where: { $0.id == shortsea.id })?.destinationLevel, 0)
        XCTAssertEqual(snapshot.world.containers.first(where: { $0.id == barge.id })?.destinationLevel, 1)
        XCTAssertEqual(snapshot.world.deliveredCount, 2)
        XCTAssertEqual(snapshot.world.metrics.incidents, 0)
    }

    func testRoomCapacityRejectsThirdPlayer() {
        let session = InProcessSandboxSession(capacity: 2)
        let first = session.joinOrCreate(playerName: "A")
        let second = session.join(roomID: first.id, playerName: "B")
        XCTAssertNotNil(second)
        XCTAssertTrue(second?.isFull ?? false)
        XCTAssertNil(session.join(roomID: first.id, playerName: "C"))
    }

    func testMatchmakingCreatesRoomWhenNoRoomIsAvailable() {
        let session = InProcessSandboxSession(capacity: 1)
        let first = session.joinOrCreate(playerName: "A")
        let second = session.joinOrCreate(playerName: "B")
        XCTAssertNotEqual(first.id, second.id)
        XCTAssertEqual(second.world.players.count, 1)
    }

    func testMatchmakingJoinsExistingOpenRoom() {
        let session = InProcessSandboxSession(capacity: 2)
        let first = session.joinOrCreate(playerName: "A")
        let second = session.joinOrCreate(playerName: "B")
        XCTAssertEqual(first.id, second.id)
        XCTAssertEqual(second.world.players.count, 2)
    }

    func testDestinationValidationRequiresReadyCrane() {
        var world = SandboxWorld()
        world.cranes[0].phase = .idle
        XCTAssertEqual(
            SandboxWorldMutation.validateDrop(world: world, craneID: "kraan-1", destination: .train),
            .noContainer
        )
    }
}

final class UpgradeTests: XCTestCase {
    func testExtraTimeAddsSeconds() {
        var effect = UpgradeEffect()
        effect.apply(.extraTime)
        XCTAssertEqual(effect.bonusSeconds, 15)
    }

    func testScoreBoostStacksToTwentyPercent() {
        var effect = UpgradeEffect()
        effect.apply(.scoreBoost)
        XCTAssertEqual(effect.scoreMultiplier, 1.20, accuracy: 0.001)
    }

    func testMistakeShieldAndHintStack() {
        var effect = UpgradeEffect()
        effect.apply(.mistakeShield)
        effect.apply(.hintVision)
        XCTAssertEqual(effect.mistakeShields, 1)
        XCTAssertTrue(effect.hintVision)
    }

    func testRoguelikeRunCompletesAfterConfiguredRounds() {
        var run = RoguelikeRun(roundCount: 4)
        for _ in 1...4 {
            run.applyRoundScore(100)
        }
        XCTAssertTrue(run.completed)
        XCTAssertEqual(run.totalScore, 400)
    }

    func testRoguelikeRoundCountIsCappedBetweenFourAndSix() {
        XCTAssertEqual(RoguelikeRun(roundCount: 1).roundCount, 4)
        XCTAssertEqual(RoguelikeRun(roundCount: 99).roundCount, 6)
    }
}
