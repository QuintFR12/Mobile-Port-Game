import SwiftUI
import RealityKit
import Combine
import UIKit

@main
struct MobilePortApp: App {
    var body: some SwiftUI.Scene {
        WindowGroup {
            SandboxLobbyView()
        }
    }
}

@MainActor
final class SandboxViewModel: ObservableObject {
    @Published var room: SandboxRoom?
    let session: InProcessSandboxSession
    @Published var playerName = "Speler"
    @Published var roomCode = ""
    @Published var statusMessage = "Kies een kamer" {
        didSet { statusRevision += 1 }
    }
    @Published var statusRevision = 0
    @Published var selectedContainerID: UUID?
    @Published var selectedDestination: HarborDestination?

    init(session: InProcessSandboxSession = InProcessSandboxSession(capacity: 2)) {
        self.session = session
    }

    func joinOrCreate() {
        room = session.joinOrCreate(playerName: playerName)
        statusMessage = "Neem de kraan in gebruik om te beginnen."
    }

    func joinCode() {
        guard !roomCode.isEmpty,
              let joined = session.join(roomID: roomCode.uppercased(), playerName: playerName) else {
            statusMessage = "Kamer niet gevonden of vol"
            return
        }
        room = joined
        statusMessage = "Verbonden met \(joined.id)"
    }

    func refresh() {
        room = session.roomSnapshot()
    }

    func claimCrane() {
        guard let player = room?.world.players.first,
              session.claimCrane(playerID: player.id) else {
            statusMessage = "Kraan is bezet"
            return
        }
        refresh()
        chooseNextContainer()
        statusMessage = "Volg de pijl naar de container. Groen betekent: horizontaal boven het doel."
    }

    var playerID: String? { room?.world.players.first?.id }
    var crane: SandboxCrane? { room?.world.cranes.first }
    var hasCrane: Bool { playerID != nil && crane?.ownerPlayerID == playerID }
    var selectedContainer: SandboxContainer? {
        room?.world.containers.first(where: { $0.id == selectedContainerID })
    }

    func selectContainer(_ container: SandboxContainer) {
        guard hasCrane, crane?.heldContainerID == nil, case .source = container.location else { return }
        selectedContainerID = container.id
        selectedDestination = SandboxWorldMutation.suggestedDestination(for: container.source)
        statusMessage = "Route voorgesteld. Je kunt ook een andere bestemming kiezen."
    }

    func move(x: Double, z: Double, height: Double, seconds: Double) {
        guard let playerID, hasCrane else { return }
        let previousDamage = crane?.damage ?? 0
        guard session.moveCrane(craneID: "kraan-1", playerID: playerID, x: x, z: z, height: height, seconds: seconds) else { return }
        refresh()
        if let crane, crane.damage > previousDamage {
            let obstacle = crane.lastCollisionObstacleID == "vrachtwagencabine" ? "vrachtwagencabine" : "container"
            statusMessage = crane.needsRepair
                ? "Botsing met \(obstacle). Kraan beschadigd: eerst repareren."
                : "Botsing met \(obstacle). Schade \(crane.damage) van 3."
        }
    }

    func repair() {
        guard let playerID, session.repairCrane(craneID: "kraan-1", playerID: playerID) else {
            statusMessage = "Reparatie niet mogelijk."
            return
        }
        refresh()
        statusMessage = "Kraan gerepareerd. Laat de bediening los voor je verdergaat."
    }

    func lift() {
        guard let playerID, let container = selectedContainer,
              session.liftContainer(craneID: "kraan-1", playerID: playerID, containerID: container.id) else {
            statusMessage = "Zet de spreader boven de gekozen container en zak tot hoogte 0."
            return
        }
        refresh()
        statusMessage = "Container van \(container.source.title) vergrendeld."
    }

    func selectDestination(_ destination: HarborDestination) {
        guard hasCrane, selectedContainer != nil else { return }
        selectedDestination = destination
        statusMessage = crane?.heldContainerID == nil
            ? "Bestemming \(destination.title) gekozen. Na vergrendelen wijst de pijl daarnaartoe."
            : "Bestemming \(destination.title) gekozen. Volg de pijl."
    }

    func requestHelp(_ kind: HelpRequestKind) {
        guard let player = room?.world.players.first else { return }
        if session.addHelpRequest(playerID: player.id, kind: kind) {
            refresh()
            statusMessage = "Behoefte gedeeld: \(kind.title)"
        } else {
            statusMessage = "Maximum van twee actieve verzoeken bereikt"
        }
    }

    func vote(_ decision: HarborUpgradeDecision) {
        if session.voteUpgrade(decisionID: decision.id) {
            refresh()
            statusMessage = "Stem toegevoegd: \(decision.title)"
        }
    }

    func lower() {
        guard let playerID, let destination = selectedDestination,
              session.lowerContainer(craneID: "kraan-1", playerID: playerID, destination: destination) else {
            if let destination = selectedDestination, let world = room?.world,
               SandboxWorldMutation.stackHeight(world: world, destination: destination) >= SandboxWorldMutation.maxSpreaderLevel {
                statusMessage = "Bestemming is vol. Kies een andere bestemming."
            } else {
                statusMessage = "Zet de container boven de gekozen bestemming en zak tot de loshoogte."
            }
            return
        }
        refresh()
        chooseNextContainer()
        statusMessage = selectedContainerID == nil
            ? "Container gelost op \(destination.title). Alle containers zijn gelost."
            : "Container gelost op \(destination.title). De volgende route staat klaar."
    }

    private func chooseNextContainer() {
        let next = room?.world.containers.first {
            if case .source = $0.location { return true }
            return false
        }
        selectedContainerID = next?.id
        selectedDestination = next.map { SandboxWorldMutation.suggestedDestination(for: $0.source) }
    }
}

struct SandboxLobbyView: View {
    @StateObject private var model = SandboxViewModel()

    var body: some View {
        NavigationStack {
            ZStack {
                Color(red: 0.08, green: 0.13, blue: 0.17).ignoresSafeArea()
                if let room = model.room {
                    SandboxWorldView(model: model, room: room)
                } else {
                    LobbyView(model: model)
                }
            }
        }
        .task {
            if model.room == nil {
                model.joinOrCreate()
            }
        }
    }
}

struct LobbyView: View {
    @ObservedObject var model: SandboxViewModel

    var body: some View {
        VStack(spacing: 18) {
            Spacer()
            Text("HAVENWERK")
                .font(.system(size: 34, weight: .heavy, design: .rounded))
                .foregroundStyle(.white)
            Text("Cooperatieve haven")
                .foregroundStyle(.cyan)

            TextField("Spelernaam", text: $model.playerName)
                .textFieldStyle(.roundedBorder)
                .frame(maxWidth: 420)

            Button("Nieuwe of vrije kamer") {
                model.joinOrCreate()
            }
            .buttonStyle(.borderedProminent)

            HStack {
                TextField("Kamercode", text: $model.roomCode)
                    .textInputAutocapitalization(.characters)
                    .textFieldStyle(.roundedBorder)
                Button("Join") {
                    model.joinCode()
                }
                .buttonStyle(.bordered)
            }
            .frame(maxWidth: 420)

            Text(model.statusMessage)
                .foregroundStyle(.yellow)
                .frame(minHeight: 24)
            Spacer()
        }
        .padding()
    }
}

struct SandboxWorldView: View {
    @ObservedObject var model: SandboxViewModel
    let room: SandboxRoom
    @State private var showHelp = false
    @Environment(\.scenePhase) private var scenePhase
    @State private var input = CraneTouchInput()
    @State private var resetInput = 0
    @State private var lastTick: Date?
    @State private var requiresRelease = false
    @State private var feedback: String?
    @State private var feedbackTask: Task<Void, Never>?
    private let motionTimer = Timer.publish(every: 1.0 / 30.0, on: .main, in: .common).autoconnect()

    var body: some View {
        GeometryReader { geometry in
        ScrollView {
        VStack(spacing: 10) {
            HStack {
                Label(room.id, systemImage: "person.3.fill")
                Spacer()
                Label("\(room.world.players.count)/\(room.capacity)", systemImage: "person.fill")
                Label("\(room.world.deliveredCount)", systemImage: "shippingbox.fill")
            }
            .foregroundStyle(.white)
            .padding(.horizontal)

            HarborScene(world: room.world, route: SandboxRoute.active(in: room.world, containerID: model.selectedContainerID, destination: model.selectedDestination))
                .frame(maxWidth: 720)
                .frame(height: min(420, max(240, geometry.size.height * 0.36)))
                .accessibilityLabel(routeAccessibility)
                .clipShape(RoundedRectangle(cornerRadius: 16))
                .overlay(alignment: .top) {
                    if let feedback {
                        Text(feedback).font(.subheadline.bold()).foregroundStyle(.white)
                            .padding(8).background(.black.opacity(0.8), in: RoundedRectangle(cornerRadius: 8))
                            .padding(8).accessibilityHidden(true).allowsHitTesting(false)
                    }
                }
                .padding(.horizontal)

            if !model.hasCrane {
                Button("1. Neem kraan in gebruik") { model.claimCrane() }
                    .buttonStyle(.borderedProminent)
            } else if model.crane?.heldContainerID == nil {
                Text("Kies een container bij een schip")
                    .foregroundStyle(.white)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        ForEach(room.world.containers.filter {
                            if case .source = $0.location { return true }
                            return false
                        }) { container in
                            Button(model.selectedContainerID == container.id
                                   ? "Gekozen: \(container.source.title)"
                                   : "Container: \(container.source.title)") {
                                model.selectContainer(container)
                            }
                            .buttonStyle(.bordered)
                            .tint(model.selectedContainerID == container.id ? .yellow : .cyan)
                        }
                    }
                    .padding(.horizontal)
                }
                .fixedSize(horizontal: false, vertical: true)
                if model.selectedContainer == nil && !room.world.containers.contains(where: {
                    if case .source = $0.location { return true }
                    return false
                }) {
                    Text("Alle containers zijn gelost.").foregroundStyle(.white)
                }
            }

            if model.hasCrane, let container = model.selectedContainer, let destination = model.selectedDestination {
                Text("Opdracht: container \(container.source.title) → \(destination.title)")
                    .font(.subheadline.bold())
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.center)
                HStack(spacing: 12) {
                    ForEach(HarborDestination.allCases, id: \.self) { destination in
                        Button(model.selectedDestination == destination ? "Gekozen: \(destination.title)" : destination.title) {
                            model.selectDestination(destination)
                        }
                            .buttonStyle(.bordered)
                            .tint(model.selectedDestination == destination ? .yellow : .cyan)
                    }
                }
            }

            if model.hasCrane, let crane = model.crane {
                ContainerAttachmentIndicators(isAttached: crane.heldContainerID != nil)
                HStack {
                    Label("Schade \(crane.damage)/3", systemImage: "wrench.and.screwdriver")
                        .foregroundStyle(crane.damage > 0 ? .orange : .white)
                    if crane.needsRepair {
                        Button("Repareer kraan (gratis)") { requiresRelease = true; model.repair() }
                            .buttonStyle(.borderedProminent)
                    }
                }
                .frame(height: 44)
                CraneTouchControls(input: $input, reset: resetInput)
                    .frame(width: 295, height: 110)
                    .accessibilityLabel("Kraan en spreader. Gebruik de acties om te bewegen.")
                    .accessibilityAction(named: "Links") { model.move(x: -1, z: 0, height: 0, seconds: 0.25) }
                    .accessibilityAction(named: "Rechts") { model.move(x: 1, z: 0, height: 0, seconds: 0.25) }
                    .accessibilityAction(named: "Vooruit") { model.move(x: 0, z: -1, height: 0, seconds: 0.25) }
                    .accessibilityAction(named: "Achteruit") { model.move(x: 0, z: 1, height: 0, seconds: 0.25) }
                    .accessibilityAction(named: "Omhoog") { model.move(x: 0, z: 0, height: 1, seconds: 0.25) }
                    .accessibilityAction(named: "Omlaag") { model.move(x: 0, z: 0, height: -1, seconds: 0.25) }
                Button(crane.heldContainerID == nil ? "Vergrendel container" : "Ontgrendel container") {
                    if crane.heldContainerID == nil { model.lift() } else { model.lower() }
                }
                .disabled(model.selectedContainer == nil || crane.needsRepair)
                .buttonStyle(.borderedProminent)
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    dashboardItem("Doorvoer", "\(room.world.metrics.throughput)")
                    dashboardItem("Wacht", "\(room.world.metrics.averageWaitSeconds)s")
                    dashboardItem("Energie", "\(room.world.metrics.energyUsed)")
                    dashboardItem("Storingen", "\(room.world.metrics.incidents)")
                    dashboardItem("Score", "\(room.world.metrics.harborScore)")
                }
                .padding(.horizontal)
            }

            HStack {
                Button("Vraag hulp") {
                    showHelp = true
                }
                .buttonStyle(.bordered)

                ForEach(room.world.helpRequests.prefix(4)) { request in
                    Label(request.kind.title, systemImage: request.kind.symbolName)
                        .font(.caption)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 4)
                        .background(.yellow.opacity(0.18))
                        .clipShape(Capsule())
                        .foregroundStyle(.yellow)
                }
            }
        }
        .padding(.bottom, 10)
        }
        .scrollDisabled(input.active)
        }
        .onReceive(motionTimer) { now in
            defer { lastTick = now }
            guard scenePhase == .active, !showHelp, model.hasCrane, model.crane?.needsRepair == false,
                  let previous = lastTick else { return }
            if requiresRelease {
                if !input.active { requiresRelease = false }
                return
            }
            let x = input.x
            let z = input.z
            let height = input.height
            guard x != 0 || z != 0 || height != 0 else { return }
            model.move(x: x, z: z, height: height, seconds: min(now.timeIntervalSince(previous), 0.1))
        }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { resetInput += 1; lastTick = nil; requiresRelease = true }
        }
        .onChange(of: showHelp) { _, showing in
            if showing { resetInput += 1; lastTick = nil; requiresRelease = true }
        }
        .onChange(of: model.crane?.needsRepair) { _, needed in
            if needed == true { requiresRelease = true }
        }
        .onChange(of: model.statusRevision) { _, _ in
            let message = model.statusMessage
            feedbackTask?.cancel()
            feedback = message
            UIAccessibility.post(notification: .announcement, argument: message)
            feedbackTask = Task { @MainActor in
                try? await Task.sleep(for: .seconds(3))
                if !Task.isCancelled { feedback = nil }
            }
        }
        .onDisappear { resetInput += 1; lastTick = nil; requiresRelease = true; feedbackTask?.cancel() }
        .sheet(isPresented: $showHelp) {
            NavigationStack {
                List {
                    ForEach(HelpRequestKind.allCases, id: \.self) { kind in
                        Button {
                            model.requestHelp(kind)
                            showHelp = false
                        } label: {
                            Label(kind.title, systemImage: kind.symbolName)
                        }
                    }
                }
                .navigationTitle("Behoefte melden")
            }
        }
    }

    private var routeAccessibility: String {
        guard let crane = model.crane,
              let route = SandboxRoute.active(in: room.world, containerID: model.selectedContainerID, destination: model.selectedDestination) else {
            return "Haven"
        }
        let target = route.stage == .collect ? "container" : "bestemming"
        return "Haven. Pijl naar \(target), \(route.isHorizontallyAligned(with: crane) ? "groen, horizontaal uitgelijnd" : "geel, nog niet uitgelijnd")."
    }

    @ViewBuilder
    private func dashboardItem(_ title: String, _ value: String) -> some View {
        VStack(spacing: 2) {
            Text(title)
                .font(.caption2)
            Text(value)
                .font(.headline)
        }
        .foregroundStyle(.white)
        .frame(width: 82, height: 44)
        .background(.white.opacity(0.10))
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }
}

struct CraneTouchInput {
    var x = 0.0
    var z = 0.0
    var height = 0.0
    var active = false
}

struct CraneTouchControls: UIViewRepresentable {
    @Binding var input: CraneTouchInput
    let reset: Int

    func makeUIView(context: Context) -> CraneTouchView {
        let view = CraneTouchView()
        view.onChange = { input = $0 }
        return view
    }

    func updateUIView(_ view: CraneTouchView, context: Context) {
        view.onChange = { input = $0 }
        if view.resetVersion != reset {
            view.resetVersion = reset
            view.resetTouches()
        }
    }
}

final class CraneTouchView: UIView {
    var onChange: ((CraneTouchInput) -> Void)?
    var resetVersion = 0
    private var stickTouch: UITouch?
    private var heightTouch: UITouch?
    private var stickOrigin = CGPoint.zero
    private var stickOffset = CGPoint.zero
    private var heightValue = 0.0

    override init(frame: CGRect) {
        super.init(frame: frame)
        isMultipleTouchEnabled = true
        isOpaque = false
        backgroundColor = .clear
        isAccessibilityElement = true
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func draw(_ rect: CGRect) {
        let circle = UIBezierPath(ovalIn: CGRect(x: 0, y: 0, width: 110, height: 110))
        UIColor.white.withAlphaComponent(0.12).setFill()
        circle.fill()
        UIColor.white.withAlphaComponent(0.6).setStroke()
        circle.stroke()
        UIColor.systemCyan.setFill()
        UIBezierPath(ovalIn: CGRect(x: 35 + stickOffset.x, y: 35 + stickOffset.y, width: 40, height: 40)).fill()
        for (index, label) in ["Omhoog", "Omlaag"].enumerated() {
            let frame = CGRect(x: 130, y: index == 0 ? 0 : 58, width: 165, height: 52)
            UIColor.white.withAlphaComponent(0.18).setFill()
            UIBezierPath(roundedRect: frame, cornerRadius: 10).fill()
            let attributes: [NSAttributedString.Key: Any] = [.font: UIFont.boldSystemFont(ofSize: 15), .foregroundColor: UIColor.white]
            let size = (label as NSString).size(withAttributes: attributes)
            (label as NSString).draw(at: CGPoint(x: frame.midX - size.width / 2, y: frame.midY - size.height / 2), withAttributes: attributes)
        }
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches {
            let point = touch.location(in: self)
            if point.x <= 110, stickTouch == nil {
                stickTouch = touch
                stickOrigin = point
            } else if point.x >= 130, heightTouch == nil {
                heightTouch = touch
                heightValue = point.y < 55 ? 1 : -1
            }
        }
        publish()
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        if let stickTouch, touches.contains(stickTouch) {
            let point = stickTouch.location(in: self)
            let dx = point.x - stickOrigin.x
            let dy = point.y - stickOrigin.y
            let magnitude = max(45, hypot(dx, dy))
            stickOffset = CGPoint(x: dx * 45 / magnitude, y: dy * 45 / magnitude)
        }
        if let heightTouch, touches.contains(heightTouch) {
            let point = heightTouch.location(in: self)
            heightValue = bounds.contains(point) && point.x >= 130 ? (point.y < 55 ? 1 : -1) : 0
        }
        publish()
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        if let stickTouch, touches.contains(stickTouch) { self.stickTouch = nil; stickOffset = .zero }
        if let heightTouch, touches.contains(heightTouch) { self.heightTouch = nil; heightValue = 0 }
        publish()
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        touchesEnded(touches, with: event)
    }

    func resetTouches() {
        stickTouch = nil
        heightTouch = nil
        stickOffset = .zero
        heightValue = 0
        setNeedsDisplay()
        DispatchQueue.main.async { [weak self] in self?.publish() }
    }

    private func publish() {
        onChange?(CraneTouchInput(x: Double(stickOffset.x / 45), z: Double(stickOffset.y / 45),
                                  height: heightValue, active: stickTouch != nil || heightTouch != nil))
        setNeedsDisplay()
    }
}

struct ContainerAttachmentIndicators: View {
    let isAttached: Bool

    var body: some View {
        HStack(spacing: 16) {
            indicator("CONTAINER BEVESTIGD", color: .green, active: isAttached)
            indicator("GEEN CONTAINER", color: .red, active: !isAttached)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(isAttached ? "Container bevestigd" : "Geen container")
    }

    private func indicator(_ title: String, color: Color, active: Bool) -> some View {
        HStack(spacing: 5) {
            Circle()
                .fill(active ? color : .gray.opacity(0.35))
                .frame(width: 12, height: 12)
            Text(title)
                .font(.caption2.weight(.bold))
                .foregroundStyle(active ? .white : .white.opacity(0.45))
        }
    }
}

struct HarborScene: View {
    let world: SandboxWorld
    let route: SandboxRoute?

    var body: some View {
        RealityView { content in
            let worldEntity = Entity()
            worldEntity.name = "sandbox-world"
            let camera = PerspectiveCamera()
            camera.position = [0, 7.2, 8.8]
            camera.transform.rotation = simd_quatf(angle: -.pi / 4.8, axis: [1, 0, 0])
            worldEntity.addChild(camera)

            let asphalt = HarborScene.makeBox([12, 0.12, 7], [0, -0.06, 0], .init(red: 0.18, green: 0.19, blue: 0.20, alpha: 1))
            worldEntity.addChild(asphalt)
            worldEntity.addChild(HarborScene.makeBox([12, 0.08, 2.8], [0, -0.02, -4.8], .init(red: 0.12, green: 0.34, blue: 0.43, alpha: 1)))
            worldEntity.addChild(HarborScene.makeBox([12, 0.35, 0.35], [0, 0.12, -3.35], .init(red: 0.46, green: 0.48, blue: 0.48, alpha: 1)))

            for (index, source) in HarborSource.allCases.enumerated() {
                let x = Float(index) * 3.5 - 3.5
                worldEntity.addChild(HarborScene.makeBox([2.4, 0.22, 0.7], [x, 0.12, -4], HarborScene.sourceColor(source)))
            }

            worldEntity.addChild(HarborScene.makeBox([2.2, 0.23, 1.4], [-3, 0.115, 1.5], HarborScene.destinationColor(.train)))
            worldEntity.addChild(HarborScene.makeBox([2.2, 0.23, 1.4], [3, 0.115, 1.5], HarborScene.destinationColor(.truck)))
            let cab = HarborGeometry.truckCab
            worldEntity.addChild(HarborScene.makeBox(
                SIMD3<Float>(cab.size), SIMD3<Float>(cab.center),
                UIColor(red: 0.85, green: 0.35, blue: 0.18, alpha: 1)
            ))
            worldEntity.addChild(HarborScene.makeCommandBoard(metrics: world.metrics))

            let cranePosition = world.cranes.first?.positionX ?? 0
            let craneZ = world.cranes.first?.positionZ ?? -1
            let level = world.cranes.first?.spreaderLevel ?? 3
            worldEntity.addChild(HarborScene.makeCrane(positionX: Float(cranePosition), positionZ: Float(craneZ), level: level))
            content.add(worldEntity)
        } update: { content in
            guard let worldEntity = content.entities.first(where: { $0.name == "sandbox-world" }) else { return }
            let cranePosition = world.cranes.first?.positionX ?? 0
            let craneZ = world.cranes.first?.positionZ ?? -1
            let level = world.cranes.first?.spreaderLevel ?? 3
            if let crane = worldEntity.children.first(where: { $0.name == "live-crane" }) {
                HarborScene.updateCrane(crane, positionX: Float(cranePosition), positionZ: Float(craneZ), level: level)
            }

            for container in world.containers {
                let position: SIMD3<Float>
                switch container.location {
                case .source:
                    guard let point = container.location.position else { continue }
                    position = [Float(point.x), Float(HarborGeometry.containerBaseY), Float(point.z)]
                case .crane:
                    position = [Float(cranePosition), Float(HarborGeometry.containerBaseY + level * HarborGeometry.levelHeight), Float(craneZ)]
                case .destination:
                    guard let point = container.location.position else { continue }
                    position = [Float(point.x), Float(HarborGeometry.containerBaseY + Double(container.destinationLevel ?? 0) * HarborGeometry.levelHeight), Float(point.z)]
                }
                let name = "container-\(container.id.uuidString)"
                let entity: Entity
                if let existing = worldEntity.children.first(where: { $0.name == name }) {
                    entity = existing
                    entity.position = position
                } else {
                    entity = HarborScene.makeBox(SIMD3<Float>(HarborGeometry.containerSize), position, HarborScene.containerColor(container.source))
                    entity.name = name
                    worldEntity.addChild(entity)
                }
            }
            var markerPosition: SIMD3<Float>?
            if let route, let point = route.target.position {
                let height: Float
                switch route.target {
                case .source: height = Float(HarborGeometry.containerBaseY + 0.9)
                case .destination(let destination):
                    height = Float(HarborGeometry.containerBaseY + 0.55 + Double(SandboxWorldMutation.stackHeight(world: world, destination: destination)) * HarborGeometry.levelHeight)
                case .crane: height = 1.0
                }
                markerPosition = [Float(point.x), height, Float(point.z)]
            }
            let aligned = world.cranes.first.map { crane in
                route?.isHorizontallyAligned(with: crane) ?? false
            } ?? false
            HarborScene.updateMarker(in: worldEntity, position: markerPosition, aligned: aligned)
        }
    }

    static func makeBox(_ size: SIMD3<Float>, _ position: SIMD3<Float>, _ color: UIColor) -> ModelEntity {
        let mesh = MeshResource.generateBox(size: size)
        let material = UnlitMaterial(color: color)
        let entity = ModelEntity(mesh: mesh, materials: [material])
        entity.position = position
        return entity
    }

    static func makeCommandBoard(metrics: HarborMetrics) -> Entity {
        let board = Entity()
        board.name = "command-board"
        board.position = [0, 0.55, 3.0]
        board.addChild(makeBox([4.6, 0.12, 1.15], [0, 0.8, 0], UIColor(red: 0.16, green: 0.20, blue: 0.22, alpha: 1)))

        let scoreColor = UIColor(red: 0.38, green: 0.58, blue: 0.42, alpha: 1)
        let score = makeBox([1.2, 0.08, 0.18], [-1.2, 1.42, 0], scoreColor)
        board.addChild(score)

        let throughput = makeBox([1.2, 0.08, 0.18], [0, 1.42, 0], HarborScene.destinationColor(.train))
        board.addChild(throughput)

        let energy = makeBox([1.2, 0.08, 0.18], [1.2, 1.42, 0], HarborScene.destinationColor(.truck))
        board.addChild(energy)
        return board
    }

    static func updateMarker(in world: Entity, position: SIMD3<Float>?, aligned: Bool) {
        let name = aligned ? "active-marker-aligned" : "active-marker-waiting"
        let color: UIColor = aligned ? .systemGreen : .yellow
        let marker: Entity
        if let existing = world.children.first(where: { $0.name.hasPrefix("active-marker-") }) {
            marker = existing
            if marker.name != name {
                for case let part as ModelEntity in marker.children {
                    part.model?.materials = [UnlitMaterial(color: color)]
                }
                marker.name = name
            }
        } else {
            marker = makeMarker(color: color)
            marker.name = name
            world.addChild(marker)
        }
        marker.isEnabled = position != nil
        if let position { marker.position = position }
    }

    static func makeMarker(color: UIColor) -> Entity {
        let marker = Entity()
        let tip = ModelEntity(mesh: .generateCone(height: 0.35, radius: 0.20), materials: [UnlitMaterial(color: color)])
        tip.transform.rotation = simd_quatf(angle: .pi, axis: [1, 0, 0])
        marker.addChild(tip)
        marker.addChild(makeBox([0.12, 0.35, 0.12], [0, 0.3, 0], color))
        return marker
    }

    static func makeCrane(positionX: Float, positionZ: Float, level: Double) -> Entity {
        let crane = Entity()
        crane.name = "live-crane"
        crane.position = [positionX, 0, 0]
        let orange = UIColor(red: 0.72, green: 0.43, blue: 0.16, alpha: 1)
        crane.addChild(makeBox([0.16, 2.8, 0.16], [0, 1.4, -4.25], orange))
        crane.addChild(makeBox([0.16, 2.8, 0.16], [0, 1.4, 1.75], orange))
        crane.addChild(makeBox([0.18, 0.18, 6.2], [0, 2.8, -1.25], orange))
        let cable = makeBox([0.05, 1, 0.05], [0, 0, 0], .lightGray)
        cable.name = "cable"
        crane.addChild(cable)
        let spreader = makeBox(SIMD3<Float>(HarborGeometry.spreaderSize), [0, 0, 0], .yellow)
        spreader.name = "spreader"
        crane.addChild(spreader)
        updateCrane(crane, positionX: positionX, positionZ: positionZ, level: level)
        return crane
    }

    static func updateCrane(_ crane: Entity, positionX: Float, positionZ: Float, level: Double) {
        crane.position.x = positionX
        let spreaderY = Float(HarborGeometry.containerBaseY + level * HarborGeometry.levelHeight + 0.315)
        let cableLength = 2.8 - spreaderY
        if let cable = crane.children.first(where: { $0.name == "cable" }) {
            cable.position = [0, spreaderY + cableLength / 2, positionZ]
            cable.scale.y = cableLength
        }
        crane.children.first(where: { $0.name == "spreader" })?.position = [0, spreaderY, positionZ]
    }

    static func sourceColor(_ source: HarborSource) -> UIColor {
        switch source {
        case .barge: return UIColor(red: 0.38, green: 0.50, blue: 0.55, alpha: 1)
        case .shortsea: return UIColor(red: 0.11, green: 0.34, blue: 0.50, alpha: 1)
        case .deepsea: return UIColor(red: 0.16, green: 0.25, blue: 0.31, alpha: 1)
        }
    }

    static func containerColor(_ source: HarborSource) -> UIColor {
        switch source {
        case .barge: return UIColor(red: 0.71, green: 0.83, blue: 0.86, alpha: 1)
        case .shortsea: return UIColor(red: 0.23, green: 0.66, blue: 0.88, alpha: 1)
        case .deepsea: return UIColor(red: 0.56, green: 0.64, blue: 0.76, alpha: 1)
        }
    }

    static func destinationColor(_ destination: HarborDestination) -> UIColor {
        switch destination {
        case .train: return UIColor(red: 0.70, green: 0.36, blue: 0.13, alpha: 1)
        case .truck: return UIColor(red: 0.62, green: 0.18, blue: 0.12, alpha: 1)
        }
    }
}
