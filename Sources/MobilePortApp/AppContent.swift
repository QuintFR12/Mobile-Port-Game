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
    @Published var selectedDestination: HarborDestination?

    init(session: InProcessSandboxSession = InProcessSandboxSession(capacity: 2, includeIncomingTruckCargo: true)) {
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
        selectedDestination = nil
        statusMessage = "Stuur de spreader boven een container en zak tot de bovenkant. Er staat ook een geladen vrachtwagen klaar."
    }

    var playerID: String? { room?.world.players.first?.id }
    var crane: SandboxCrane? { room?.world.cranes.first }
    var hasCrane: Bool { playerID != nil && crane?.ownerPlayerID == playerID }
    var selectedContainerID: UUID? { crane?.heldContainerID }
    var selectedContainer: SandboxContainer? {
        room?.world.containers.first(where: { $0.id == selectedContainerID })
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

    @discardableResult
    func toggleSpreaderLength() -> Bool {
        guard let playerID, let crane else { return false }
        let length: ContainerLength = crane.spreaderLength == .twentyFeet ? .fortyFeet : .twentyFeet
        guard session.setSpreaderLength(craneID: crane.id, playerID: playerID, length: length) else {
            statusMessage = crane.heldContainerID != nil
                ? "Ontgrendel de container voordat je de spreaderlengte verandert."
                : "Spreader niet versteld. Repareer de kraan of maak ruimte rond de spreader."
            return false
        }
        refresh()
        statusMessage = "Spreader wordt ingesteld op \(length.title)."
        return true
    }

    func advanceSpreaderTransition(seconds: Double) {
        guard let playerID, let crane,
              session.advanceSpreaderTransition(craneID: crane.id, playerID: playerID, seconds: seconds) else { return }
        refresh()
    }

    func lift() {
        guard let playerID else { return }
        switch session.liftContainerAtSpreader(craneID: "kraan-1", playerID: playerID) {
        case .pickedUp(let id):
            refresh()
            guard let container = room?.world.containers.first(where: { $0.id == id }) else { return }
            selectedDestination = SandboxWorldMutation.suggestedDestination(for: container.source)
            statusMessage = "Container \(container.length.title) vergrendeld. Kies zelf een vrije losplek."
        case .noContainer:
            statusMessage = "Er staat geen container recht onder de spreader."
        case .wrongHeight:
            statusMessage = "Breng de spreader op de bovenkant van de container."
        case .spreaderMismatch:
            statusMessage = "De spreadermaat past niet. Kies 20ft of 40ft passend bij de container."
        case .blocked:
            statusMessage = "De container is geblokkeerd door andere lading of een obstakel."
        case .ambiguous:
            statusMessage = "Meerdere containers liggen onder de spreader. Verplaats de spreader nauwkeuriger."
        case .truckUnavailable:
            statusMessage = "De vrachtwagen is onderweg. Wacht tot de volgende vrachtwagen stilstaat."
        case .craneNotReady:
            statusMessage = "Vergrendelen niet mogelijk. Controleer de kraan en spreader."
        }
    }

    func advanceTruckMotion(seconds: Double) {
        guard let previousPhase = room?.world.truckMotionPhase,
              session.advanceTruckMotion(seconds: seconds) else { return }
        refresh()
        guard previousPhase == .departingLoaded || previousPhase == .departingEmpty,
              room?.world.truckMotionPhase == .away else { return }
        if room?.world.truckDeliveryMission?.isCompleted == true {
            statusMessage = "Vrachtwagen vertrokken met de missiecontainer. Missie afgerond!"
        } else if previousPhase == .departingEmpty {
            statusMessage = "Vrachtwagen vertrokken na het lossen."
        } else {
            statusMessage = "Vrachtwagen vertrokken met de container."
        }
    }

    func selectDestination(_ destination: HarborDestination) {
        guard hasCrane, selectedContainer != nil else { return }
        selectedDestination = destination
        statusMessage = "Voorgestelde plek: \(destination.title). Je kunt ook op een vrije kadeplek lossen."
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
        guard let playerID, let crane, let container = selectedContainer else { return }
        let position = QuayPosition(x: crane.positionX, z: crane.positionZ)
        let validation = room.map {
            SandboxWorldMutation.validateDrop(world: $0.world, craneID: crane.id, at: position)
        } ?? .craneNotReady
        guard validation == .valid,
              session.lowerContainer(craneID: crane.id, playerID: playerID, at: position) else {
            switch validation {
            case .dropZoneUnavailable:
                statusMessage = "Hier is water of buiten de bereikbare kade. Verplaats de spreader naar de kade of een voertuig."
            case .positionOccupied:
                statusMessage = "Deze plek is bezet. Kies een vrije plek op de kade."
            case .unsupportedStack:
                statusMessage = "Een 40ft-container kan niet op een 20ft-container."
            case .destinationUnavailable:
                statusMessage = "Deze stapel is vol. Kies een andere plek."
            case .spreaderMismatch:
                statusMessage = "De spreadermaat moet overeenkomen met de container."
            case .equipmentTransitioning:
                statusMessage = "Wacht tot de spreader is uitgeschoven of ingetrokken."
            case .truckUnavailable:
                statusMessage = "De vrachtwagen is onderweg. Wacht tot hij stilstaat."
            default:
                statusMessage = "Zet de spreader op een vrije plek en zak tot de loshoogte."
            }
            return
        }
        refresh()
        let droppedLocation = room?.world.containers.first(where: { $0.id == container.id })?.location
        selectedDestination = nil
        if case .quay? = droppedLocation {
            statusMessage = "Container neergezet op de kade."
        } else if case .truckTransit? = droppedLocation {
            statusMessage = "Container geladen. De vrachtwagen rijdt weg met de lading."
        } else if case .destination(let destination)? = droppedLocation {
            statusMessage = "Container neergezet op \(destination.title)."
        } else {
            statusMessage = "Container neergezet."
        }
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

enum HarborCameraMode: String, CaseIterable, Identifiable {
    case overview
    case topDown
    case spreader

    var id: String { rawValue }
    var title: String {
        switch self {
        case .overview: "Schuin overzicht"
        case .topDown: "Bovenaanzicht"
        case .spreader: "Spreaderbeeld"
        }
    }
    var shortTitle: String {
        switch self {
        case .overview: "Schuin"
        case .topDown: "Boven"
        case .spreader: "Spreader"
        }
    }
    var symbolName: String {
        switch self {
        case .overview: "view.3d"
        case .topDown: "square.grid.3x3"
        case .spreader: "camera.macro"
        }
    }
}

struct SandboxWorldView: View {
    @ObservedObject var model: SandboxViewModel
    let room: SandboxRoom
    @State private var showHelp = false
    @State private var cameraMode = HarborCameraMode.overview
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
            if UIDevice.current.userInterfaceIdiom == .pad {
                ipadLayout(size: geometry.size)
            } else {
                phoneLayout(size: geometry.size)
            }
        }
        .onReceive(motionTimer) { now in
            defer { lastTick = now }
            guard scenePhase == .active, !showHelp, let previous = lastTick else { return }
            let delta = min(now.timeIntervalSince(previous), 0.1)
            model.advanceTruckMotion(seconds: delta)
            guard model.hasCrane, model.crane?.needsRepair == false else { return }
            if model.crane?.isSpreaderTransitioning == true {
                model.advanceSpreaderTransition(seconds: delta)
                return
            }
            if requiresRelease {
                if !input.active { requiresRelease = false }
                return
            }
            let x = input.x
            let z = input.z
            let height = input.height
            guard x != 0 || z != 0 || height != 0 else { return }
            model.move(x: x, z: z, height: height, seconds: delta)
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

    private func ipadLayout(size: CGSize) -> some View {
        VStack(spacing: 8) {
            VStack(spacing: 6) {
                HStack {
                    roomHeader
                    cameraMenu
                    Button("Vraag hulp") { showHelp = true }
                        .buttonStyle(.bordered)
                }
                dashboardMetrics
                ipadAssignment
            }
            .padding(.horizontal, 16)
            .padding(.top, 4)
            .fixedSize(horizontal: false, vertical: true)

            harborScene
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .layoutPriority(1)

            ipadControlDock
                .padding(.horizontal, 16)
                .padding(.bottom, 8)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder
    private var ipadAssignment: some View {
        VStack(spacing: 6) {
            if model.hasCrane {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 16) { ipadAssignmentChoices }
                    VStack(spacing: 6) { ipadAssignmentChoices }
                }
            } else {
                Button("Neem kraan in gebruik") { model.claimCrane() }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
            }
            missionCard
        }
    }

    @ViewBuilder
    private var missionCard: some View {
        if let mission = room.world.truckDeliveryMission,
           let container = room.world.containers.first(where: { $0.id == mission.targetContainerID }) {
            HStack(spacing: 8) {
                Image(systemName: mission.isCompleted ? "checkmark.circle.fill" : "star.circle.fill")
                    .foregroundStyle(mission.isCompleted ? .green : .yellow)
                VStack(alignment: .leading, spacing: 2) {
                    Text(mission.isCompleted ? "Missie afgerond" : "Missie · optioneel")
                        .font(.caption.bold())
                    Text("\(container.source.title) \(container.length.title) → vrachtwagen")
                        .font(.caption)
                }
                Spacer(minLength: 4)
                Text(mission.isCompleted ? "1/1" : "0/1")
                    .font(.caption.bold())
                    .monospacedDigit()
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(.white.opacity(0.10), in: RoundedRectangle(cornerRadius: 8))
            .accessibilityElement(children: .combine)
            .accessibilityLabel(Text(verbatim: "Optionele missie: verplaats de gemarkeerde \(container.source.title)-container van \(container.length.title) naar de vrachtwagen. Voortgang \(mission.isCompleted ? 1 : 0) van 1."))
        }
    }

    @ViewBuilder
    private var ipadAssignmentChoices: some View {
        if let container = model.selectedContainer, let destination = model.selectedDestination {
            Text("Vast: \(container.length.title) · \(destination.title) (optioneel)")
                .font(.headline)
                .foregroundStyle(.white)
        } else {
            Text("Stuur de spreader boven een container en vergrendel.").foregroundStyle(.white)
        }
        Menu {
            ForEach(HarborDestination.allCases, id: \.self) { destination in
                Button(destination.title) { model.selectDestination(destination) }
            }
        } label: {
            Label("Bestemming kiezen", systemImage: "arrow.down.to.line")
        }
        .disabled(model.selectedContainer == nil)
        .buttonStyle(.bordered)
    }

    private var ipadControlDock: some View {
        VStack(spacing: 6) {
            if let crane = model.crane, model.hasCrane {
                HStack {
                    ContainerAttachmentIndicators(isAttached: crane.heldContainerID != nil)
                    Spacer()
                    if crane.needsRepair {
                        Button("Repareer (gratis)") { requiresRelease = true; model.repair() }
                            .buttonStyle(.borderedProminent)
                            .accessibilityLabel("Kraan volledig beschadigd. Repareer gratis.")
                    } else {
                        Label("Schade \(crane.damage)/3", systemImage: "wrench.and.screwdriver")
                            .foregroundStyle(crane.damage > 0 ? .orange : .white)
                    }
                }
                .frame(height: 44)
                HStack {
                    Spacer()
                    spreaderLengthButton(crane: crane)
                    Button(crane.heldContainerID == nil ? "Vergrendel container" : "Ontgrendel container") {
                        if crane.heldContainerID == nil { model.lift() } else { model.lower() }
                    }
                    .disabled(crane.needsRepair || crane.isSpreaderTransitioning)
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                }
                .frame(height: 44)
                CraneTouchControls(input: $input, reset: resetInput)
                    .frame(maxWidth: .infinity)
                    .frame(height: 140)
                    .accessibilityLabel("Kraan en spreader. Thumbstick linksonder; hoogteknoppen rechtsonder.")
                    .accessibilityAction(named: "Links") { model.move(x: -1, z: 0, height: 0, seconds: 0.25) }
                    .accessibilityAction(named: "Rechts") { model.move(x: 1, z: 0, height: 0, seconds: 0.25) }
                    .accessibilityAction(named: "Vooruit") { model.move(x: 0, z: -1, height: 0, seconds: 0.25) }
                    .accessibilityAction(named: "Achteruit") { model.move(x: 0, z: 1, height: 0, seconds: 0.25) }
                    .accessibilityAction(named: "Omhoog") { model.move(x: 0, z: 0, height: 1, seconds: 0.25) }
                    .accessibilityAction(named: "Omlaag") { model.move(x: 0, z: 0, height: -1, seconds: 0.25) }
            } else {
                Color.clear.frame(height: 240)
            }
        }
    }

    private func phoneLayout(size: CGSize) -> some View {
        VStack(spacing: 8) {
            VStack(spacing: 6) {
                roomHeader
            }
            .frame(maxWidth: 1_050)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 10)
            .padding(.top, 4)

            ScrollView {
                VStack(spacing: 14) {
                    cameraMenu
                    harborScene.frame(height: portraitSceneHeight(size))
                    gameControls(availableWidth: size.width - 32)
                    dashboardAndHelp
                }
                .frame(maxWidth: 1_050)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 10)
                .padding(.bottom, 12)
            }
            .scrollDisabled(input.active)
            .scrollBounceBehavior(.basedOnSize)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var roomHeader: some View {
        HStack {
            Label(room.id, systemImage: "person.3.fill")
            Spacer()
            Label("\(room.world.players.count)/\(room.capacity)", systemImage: "person.fill")
        }
        .foregroundStyle(.white)
        .font(.headline)
        .padding(.horizontal, 8)
        .frame(maxWidth: .infinity)
    }

    private var harborScene: some View {
        let route = SandboxRoute.active(in: room.world, containerID: model.selectedContainerID, destination: model.selectedDestination)
        return HarborScene(
            world: room.world,
            route: route,
            cameraMode: cameraMode
        )
        .frame(maxWidth: .infinity)
        .accessibilityLabel(routeAccessibility)
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .overlay(alignment: cameraInsetAlignment(route: route)) {
            if model.hasCrane {
                HarborScene(
                    world: room.world,
                    route: route,
                    cameraMode: cameraMode == .spreader ? .overview : .spreader
                )
                .frame(
                    width: UIDevice.current.userInterfaceIdiom == .pad ? 190 : 128,
                    height: UIDevice.current.userInterfaceIdiom == .pad ? 132 : 100
                )
                .clipShape(RoundedRectangle(cornerRadius: 12))
                .overlay(alignment: .topLeading) {
                    Text(cameraMode == .spreader ? "Haven" : "Spreader")
                        .font(.caption2.bold())
                        .foregroundStyle(.white)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 3)
                        .background(.black.opacity(0.75), in: Capsule())
                        .padding(5)
                }
                .overlay {
                    RoundedRectangle(cornerRadius: 12)
                        .stroke(.white.opacity(0.8), lineWidth: 1)
                }
                .accessibilityLabel(cameraMode == .spreader ? "Klein havenoverzicht met de doelpijl" : "Klein spreaderbeeld met grijperhoeken en ruimte eronder")
                .allowsHitTesting(false)
                .padding(8)
            }
        }
        .overlay(alignment: .top) {
            if let feedback {
                Text(feedback)
                    .font(.subheadline.bold())
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .padding(8)
                    .background(.black.opacity(0.8), in: RoundedRectangle(cornerRadius: 8))
                    .padding(8)
                    .accessibilityHidden(true)
                    .allowsHitTesting(false)
            }
        }
        .padding(.horizontal, 4)
    }

    private func cameraInsetAlignment(route: SandboxRoute?) -> Alignment {
        guard let point = route?.targetPosition else { return .topTrailing }
        return Alignment(horizontal: point.x < 0 ? .trailing : .leading,
                         vertical: point.z < 0 ? .bottom : .top)
    }

    private var cameraMenu: some View {
        Menu {
            Picker("Camerastand", selection: $cameraMode) {
                ForEach(HarborCameraMode.allCases) { mode in
                    Label(mode.title, systemImage: mode.symbolName).tag(mode)
                }
            }
        } label: {
            Label(cameraMode.shortTitle, systemImage: "viewfinder")
        }
        .buttonStyle(.bordered)
        .accessibilityLabel("Camerastand: \(cameraMode.title)")
        .accessibilityHint("Kies schuin overzicht, bovenaanzicht of een volledig spreaderbeeld.")
    }

    @ViewBuilder
    private func gameControls(availableWidth: CGFloat) -> some View {
        if !model.hasCrane {
            Button("1. Neem kraan in gebruik") { model.claimCrane() }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .frame(maxWidth: .infinity)
        } else {
            VStack(spacing: 12) {
                if let container = model.selectedContainer, let destination = model.selectedDestination {
                    assignmentControls(container: container, destination: destination)
                } else {
                    Text("Stuur de spreader boven een container en vergrendel.")
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.8))
                }

                if let crane = model.crane {
                    craneStatusAndControls(crane: crane, availableWidth: availableWidth)
                }
            }
            .frame(maxWidth: .infinity)
        }
    }

    private func assignmentControls(container: SandboxContainer, destination: HarborDestination) -> some View {
        VStack(spacing: 8) {
            Text("Vast: \(container.length.title) · herkomst \(container.source.title) · voorstel: \(destination.title)")
                .font(.headline)
                .foregroundStyle(.white)
                .multilineTextAlignment(.center)
            Text("De voertuigplek is optioneel. Je kunt ook op een vrije plek op de kade neerzetten.")
                .font(.caption)
                .foregroundStyle(.white.opacity(0.8))
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) {
                    destinationButtons
                }
                VStack(spacing: 8) {
                    destinationButtons
                }
            }
        }
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder
    private var destinationButtons: some View {
        ForEach(HarborDestination.allCases, id: \.self) { option in
            Button(option.title) {
                model.selectDestination(option)
            }
            .accessibilityLabel(model.selectedDestination == option ? "Gekozen: \(option.title)" : option.title)
            .buttonStyle(.bordered)
            .controlSize(.large)
            .tint(model.selectedDestination == option ? .yellow : .cyan)
        }
    }

    private func craneStatusAndControls(crane: SandboxCrane, availableWidth: CGFloat) -> some View {
        VStack(spacing: 10) {
            ContainerAttachmentIndicators(isAttached: crane.heldContainerID != nil)
            HStack(spacing: 12) {
                Label("Schade \(crane.damage)/3", systemImage: "wrench.and.screwdriver")
                    .foregroundStyle(crane.damage > 0 ? .orange : .white)
                    .font(.headline)
                if crane.needsRepair {
                    Button("Repareer kraan (gratis)") { requiresRelease = true; model.repair() }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.large)
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: 48)
            HStack {
                Spacer()
                spreaderLengthButton(crane: crane)
            }
            CraneTouchControls(input: $input, reset: resetInput)
                .frame(width: min(390, max(295, availableWidth - 24)),
                       height: min(152, max(118, (availableWidth - 24) * 0.4)))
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
            .disabled(crane.needsRepair || crane.isSpreaderTransitioning)
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
        }
        .frame(maxWidth: .infinity)
    }

    private func spreaderLengthButton(crane: SandboxCrane) -> some View {
        Button(spreaderButtonTitle(crane)) {
        if model.toggleSpreaderLength() {
            requiresRelease = true
            resetInput += 1
            lastTick = nil
        }
        }
        .buttonStyle(.bordered)
        .controlSize(.large)
        .disabled(crane.heldContainerID != nil || crane.needsRepair || crane.isSpreaderTransitioning)
        .accessibilityLabel(crane.isSpreaderTransitioning
            ? "Spreader wordt ingesteld op \(crane.spreaderTargetLength?.title ?? crane.spreaderLength.title)"
            : "Spreader \(crane.spreaderLength.title). \(crane.spreaderLength == .twentyFeet ? "Uitschuiven naar 40ft" : "Inschuiven naar 20ft")")
    }

    private func spreaderButtonTitle(_ crane: SandboxCrane) -> String {
        if crane.isSpreaderTransitioning {
            return "Spreader: \(Int((crane.visibleSpreaderLength * 20).rounded()))ft…"
        }
        return crane.spreaderLength == .twentyFeet ? "Spreader: 20ft → 40ft" : "Spreader: 40ft → 20ft"
    }

    private var dashboardAndHelp: some View {
        VStack(spacing: 10) {
            missionCard
            dashboardMetrics
            helpRequestControls
        }
    }

    private var helpRequestControls: some View {
        HStack {
            Button("Vraag hulp") { showHelp = true }
                .buttonStyle(.bordered)
                .controlSize(.large)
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
        .frame(maxWidth: .infinity)
    }

    private var dashboardMetrics: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                dashboardItem("Doorvoer", "\(room.world.metrics.throughput)")
                dashboardItem("Wacht", "\(room.world.metrics.averageWaitSeconds)s")
                dashboardItem("Energie", "\(room.world.metrics.energyUsed)")
                dashboardItem("Storingen", "\(room.world.metrics.incidents)")
                dashboardItem("Score", "\(room.world.metrics.harborScore)")
            }
            .padding(.horizontal, 4)
        }
    }

    private func portraitSceneHeight(_ size: CGSize) -> CGFloat {
        let fraction: CGFloat = size.width >= 700 ? 0.44 : 0.34
        let maximum: CGFloat = size.width >= 700 ? 640 : 420
        return min(maximum, max(240, size.height * fraction))
    }

    private var routeAccessibility: String {
        guard let crane = model.crane,
              let route = SandboxRoute.active(in: room.world, containerID: model.selectedContainerID, destination: model.selectedDestination) else {
            return "Haven"
        }
        let target = route.stage == .collect ? "container" : "bestemming"
        let ready = route.isHorizontallyAligned(with: crane) && route.matchesSpreader(crane)
        return "Haven. Pijl naar \(target) \(route.containerLength.title), \(ready ? "groen, horizontaal uitgelijnd en passend formaat" : "geel, controleer positie en spreaderformaat")."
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
    private var previousSize = CGSize.zero

    override init(frame: CGRect) {
        super.init(frame: frame)
        isMultipleTouchEnabled = true
        isOpaque = false
        backgroundColor = .clear
        isAccessibilityElement = true
        contentMode = .redraw
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func layoutSubviews() {
        super.layoutSubviews()
        if bounds.size != previousSize {
            previousSize = bounds.size
            resetTouches()
        }
        setNeedsDisplay()
    }

    override func draw(_ rect: CGRect) {
        let stickSize = min(140, bounds.height)
        let stickCenter = CGPoint(x: stickSize / 2, y: bounds.midY)
        let buttonStart = heightButtonStart
        let buttonWidth = max(0, bounds.width - buttonStart)
        let buttonHeight = max(44, (bounds.height - 8) / 2)
        let circle = UIBezierPath(ovalIn: CGRect(x: 0, y: bounds.midY - stickSize / 2, width: stickSize, height: stickSize))
        UIColor.white.withAlphaComponent(0.12).setFill()
        circle.fill()
        UIColor.white.withAlphaComponent(0.6).setStroke()
        circle.stroke()
        UIColor.systemCyan.setFill()
        let knobSize = stickSize * 0.36
        UIBezierPath(ovalIn: CGRect(
            x: stickCenter.x + stickOffset.x - knobSize / 2,
            y: stickCenter.y + stickOffset.y - knobSize / 2,
            width: knobSize,
            height: knobSize
        )).fill()
        for (index, label) in ["Omhoog", "Omlaag"].enumerated() {
            let frame = CGRect(x: buttonStart, y: CGFloat(index) * (buttonHeight + 8), width: buttonWidth, height: buttonHeight)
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
            if point.x <= min(140, bounds.height) + 10, stickTouch == nil {
                stickTouch = touch
                stickOrigin = point
            } else if point.x >= heightButtonStart, heightTouch == nil {
                heightTouch = touch
                heightValue = point.y < bounds.midY ? 1 : -1
            }
        }
        publish()
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        if let stickTouch, touches.contains(stickTouch) {
            let point = stickTouch.location(in: self)
            let dx = point.x - stickOrigin.x
            let dy = point.y - stickOrigin.y
            let radius = min(140, bounds.height) * 0.41
            let magnitude = max(radius, hypot(dx, dy))
            stickOffset = CGPoint(x: dx * radius / magnitude, y: dy * radius / magnitude)
        }
        if let heightTouch, touches.contains(heightTouch) {
            let point = heightTouch.location(in: self)
            heightValue = bounds.contains(point) && point.x >= heightButtonStart
                ? (point.y < bounds.midY ? 1 : -1)
                : 0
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
        let radius = max(1, min(140, bounds.height) * 0.41)
        onChange?(CraneTouchInput(x: Double(stickOffset.x / radius), z: Double(stickOffset.y / radius),
                                  height: heightValue, active: stickTouch != nil || heightTouch != nil))
        setNeedsDisplay()
    }

    private var heightButtonStart: CGFloat {
        let stickSize = min(140, bounds.height)
        let minimumStart = stickSize + 18
        return max(minimumStart, bounds.width - 180)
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
    let cameraMode: HarborCameraMode

    var body: some View {
        GeometryReader { geometry in
        RealityView { content in
            let worldEntity = Entity()
            worldEntity.name = "sandbox-world"
            let camera = PerspectiveCamera()
            camera.name = "harbor-camera"
            HarborScene.updateCamera(camera, viewport: geometry.size, mode: cameraMode, crane: world.cranes.first)
            worldEntity.addChild(camera)

            let asphalt = HarborScene.makeBox([12, 0.12, 7], [0, -0.06, 0], .init(red: 0.18, green: 0.19, blue: 0.20, alpha: 1))
            worldEntity.addChild(asphalt)
            worldEntity.addChild(HarborScene.makeBox([12, 0.08, 4.0], [0, -0.02, -4.2], .init(red: 0.12, green: 0.34, blue: 0.43, alpha: 1)))
            worldEntity.addChild(HarborScene.makeBox([12, 0.35, 0.35], [0, 0.12, -3.35], .init(red: 0.46, green: 0.48, blue: 0.48, alpha: 1)))

            for (index, source) in HarborSource.allCases.enumerated() {
                let x = Float(index) * 3.5 - 3.5
                let centerZ: Float = source == .shortsea ? -4 : -3.25
                let depth: Float = source == .shortsea ? 0.7 : 2.3
                worldEntity.addChild(HarborScene.makeBox([2.4, 0.22, depth], [x, 0.12, centerZ], HarborScene.sourceColor(source)))
            }

            for destination in HarborDestination.allCases {
                guard let point = SandboxLocation.destination(destination).position else { continue }
                if destination == .truck { continue }
                worldEntity.addChild(HarborScene.makeBox(
                    [2.2, 0.23, 1.4],
                    [Float(point.x), 0.115, Float(point.z)],
                    HarborScene.destinationColor(destination)
                ))
            }
            let truckRig = Entity()
            truckRig.name = "truck-rig"
            truckRig.position = [
                3 + Float(world.truckMotionPhase.horizontalOffset(progress: world.truckMotionProgress)),
                0,
                1.5
            ]
            truckRig.addChild(HarborScene.makeBox(
                [2.2, 0.23, 1.4], [0, 0.115, 0],
                HarborScene.destinationColor(.truck)
            ))
            truckRig.addChild(HarborScene.makeBox(
                [Float(HarborGeometry.truckCab.size.x), Float(HarborGeometry.truckCab.size.y), Float(HarborGeometry.truckCab.size.z)],
                [1.6, Float(HarborGeometry.truckCab.center.y), 0],
                UIColor(red: 0.85, green: 0.35, blue: 0.18, alpha: 1)
            ))
            worldEntity.addChild(truckRig)
            worldEntity.addChild(HarborScene.makeCommandBoard(metrics: world.metrics))

            let cranePosition = world.cranes.first?.positionX ?? 0
            let craneZ = world.cranes.first?.positionZ ?? -1
            let level = world.cranes.first?.spreaderLevel ?? 3
            let length = world.cranes.first?.visibleSpreaderLength ?? 1
            let craneEntity = HarborScene.makeCrane(
                positionX: Float(cranePosition), positionZ: Float(craneZ), level: level, length: length
            )
            HarborScene.setOperatorCameraVisibility(cameraMode == .spreader, crane: craneEntity)
            worldEntity.addChild(craneEntity)
            content.add(worldEntity)
        } update: { content in
            guard let worldEntity = content.entities.first(where: { $0.name == "sandbox-world" }) else { return }
            if let camera = worldEntity.children.first(where: { $0.name == "harbor-camera" }) as? PerspectiveCamera {
                HarborScene.updateCamera(camera, viewport: geometry.size, mode: cameraMode, crane: world.cranes.first)
            }
            let cranePosition = world.cranes.first?.positionX ?? 0
            let craneZ = world.cranes.first?.positionZ ?? -1
            let level = world.cranes.first?.spreaderLevel ?? 3
            guard let truckRig = worldEntity.children.first(where: { $0.name == "truck-rig" }) else { return }
            truckRig.position.x = 3 + Float(world.truckMotionPhase.horizontalOffset(progress: world.truckMotionProgress))
            if let crane = worldEntity.children.first(where: { $0.name == "live-crane" }) {
                HarborScene.updateCrane(crane, positionX: Float(cranePosition), positionZ: Float(craneZ), level: level,
                                        length: world.cranes.first?.visibleSpreaderLength ?? 1)
                HarborScene.setOperatorCameraVisibility(cameraMode == .spreader, crane: crane)
            }

            for container in world.containers {
                let position: SIMD3<Float>
                let ridesTruck: Bool
                switch container.location {
                case .source:
                    let point = container.sourcePosition
                    position = [Float(point.x), Float(HarborGeometry.containerBaseY + Double(container.sourceLevel) * HarborGeometry.levelHeight), Float(point.z)]
                    ridesTruck = false
                case .crane:
                    position = [Float(cranePosition), Float(HarborGeometry.containerBaseY + level * HarborGeometry.levelHeight), Float(craneZ)]
                    ridesTruck = false
                case .destination(.truck):
                    position = [0, Float(HarborGeometry.containerBaseY + Double(container.destinationLevel ?? 0) * HarborGeometry.levelHeight), 0]
                    ridesTruck = true
                case .truckTransit:
                    guard world.truckMotionPhase == .departingLoaded else {
                        truckRig.children.first(where: { $0.name == "container-\(container.id.uuidString)" })?.removeFromParent()
                        continue
                    }
                    position = [0, Float(HarborGeometry.containerBaseY + Double(container.destinationLevel ?? 0) * HarborGeometry.levelHeight), 0]
                    ridesTruck = true
                case .destination, .quay:
                    guard let point = container.location.position else { continue }
                    position = [Float(point.x), Float(HarborGeometry.containerBaseY + Double(container.destinationLevel ?? 0) * HarborGeometry.levelHeight), Float(point.z)]
                    ridesTruck = false
                }
                let name = "container-\(container.id.uuidString)"
                let entity: Entity
                if let existing = truckRig.children.first(where: { $0.name == name })
                    ?? worldEntity.children.first(where: { $0.name == name }) {
                    entity = existing
                } else {
                    entity = HarborScene.makeBox(SIMD3<Float>(HarborGeometry.containerSize(container.length)), position, HarborScene.containerColor(container.source))
                    entity.name = name
                }
                if ridesTruck {
                    if entity.parent !== truckRig {
                        entity.removeFromParent()
                        truckRig.addChild(entity)
                    }
                } else if entity.parent !== worldEntity {
                    entity.removeFromParent()
                    worldEntity.addChild(entity)
                }
                entity.position = position
                let isMissionTarget = world.truckDeliveryMission?.targetContainerID == container.id
                    && world.truckDeliveryMission?.isCompleted == false
                if isMissionTarget, entity.children.first(where: { $0.name == "mission-tag" }) == nil {
                    let tag = HarborScene.makeBox([0.38, 0.07, 0.38], [0, 0.32, 0], .systemYellow)
                    tag.name = "mission-tag"
                    entity.addChild(tag)
                } else if !isMissionTarget {
                    entity.children.first(where: { $0.name == "mission-tag" })?.removeFromParent()
                }
            }
            var markerPosition: SIMD3<Float>?
            if let route, let point = route.targetPosition {
                let height: Float
                switch route.target {
                case .source:
                    let sourceLevel = world.containers.first(where: { $0.id == route.containerID })?.sourceLevel ?? 0
                    height = Float(HarborGeometry.containerBaseY + 0.9 + Double(sourceLevel) * HarborGeometry.levelHeight)
                case .destination, .quay:
                    height = Float(HarborGeometry.containerBaseY + 0.55 + Double(route.targetLevel) * HarborGeometry.levelHeight)
                case .crane: height = 1.0
                case .truckTransit: height = 1.0
                }
                markerPosition = [Float(point.x), height, Float(point.z)]
            }
            let aligned = world.cranes.first.map { crane in
                (route?.isHorizontallyAligned(with: crane) ?? false)
                    && (route?.matchesSpreader(crane) ?? false)
                    && (route?.dropZoneAvailable ?? true)
            } ?? false
            HarborScene.updateMarker(in: worldEntity, position: markerPosition, aligned: aligned)
        }
        }
    }

    static func updateCamera(_ camera: PerspectiveCamera, viewport: CGSize, mode: HarborCameraMode, crane: SandboxCrane?) {
        let aspect = Float(max(1, viewport.width) / max(1, viewport.height))
        let distance = max(12, 12 / max(0.5, aspect))
        camera.camera.fieldOfViewInDegrees = mode == .spreader ? 88 : 55
        switch mode {
        case .overview:
            let target = SIMD3<Float>(0, 0.8, -1.6)
            let direction = simd_normalize(SIMD3<Float>(4.5, 10, 11))
            camera.look(at: target, from: target + direction * distance, relativeTo: nil)
        case .topDown:
            let target = SIMD3<Float>(0, 0.7, -0.7)
            camera.look(
                at: target,
                from: target + SIMD3<Float>(0, distance, 0),
                upVector: SIMD3<Float>(0, 0, -1),
                relativeTo: nil
            )
        case .spreader:
            let crane = crane ?? SandboxCrane(id: "kraan-1")
            let spreaderY = Float(HarborGeometry.containerBaseY + crane.spreaderLevel * HarborGeometry.levelHeight + 0.315)
            let cameraPosition = SIMD3<Float>(Float(crane.positionX), 2.64, Float(crane.positionZ) + 1.8)
            let target = SIMD3<Float>(
                Float(crane.positionX),
                max(0.08, spreaderY - 0.9),
                Float(crane.positionZ) - 0.6
            )
            camera.look(at: target, from: cameraPosition, relativeTo: nil)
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

    static func makeCrane(positionX: Float, positionZ: Float, level: Double, length: Double) -> Entity {
        let crane = Entity()
        crane.name = "live-crane"
        crane.position = [positionX, 0, 0]
        let steel = UIColor(red: 0.31, green: 0.37, blue: 0.40, alpha: 1)
        let lightSteel = UIColor(red: 0.48, green: 0.53, blue: 0.54, alpha: 1)
        let shadowSteel = UIColor(red: 0.20, green: 0.25, blue: 0.28, alpha: 1)
        let safetyOrange = UIColor(red: 0.82, green: 0.31, blue: 0.12, alpha: 1)
        let yellow = UIColor(red: 0.95, green: 0.72, blue: 0.10, alpha: 1)

        let portalX: [Float] = [-1.4, 1.4]
        let portalZ: [Float] = [-4.0, 1.55]
        for x in portalX {
            for z in portalZ {
                crane.addChild(makeBox([0.16, 2.55, 0.18], [x, 1.28, z], steel))
                crane.addChild(makeBox([0.66, 0.18, 0.72], [x, 0.12, z], shadowSteel))
                for wheelOffset in [-0.20 as Float, 0.20] {
                    let wheel = ModelEntity(
                        mesh: .generateCylinder(height: 0.18, radius: 0.11),
                        materials: [UnlitMaterial(color: UIColor.darkGray)]
                    )
                    wheel.position = [x, 0.15, z + wheelOffset]
                    wheel.transform.rotation = simd_quatf(angle: .pi / 2, axis: [0, 0, 1])
                    crane.addChild(wheel)
                }
            }
        }

        for x in portalX {
            for zSign: Float in [-1, 1] {
                let bottom = SIMD3<Float>(x, 0.28, zSign < 0 ? -4.0 : 1.55)
                let top = SIMD3<Float>(x * 0.72, 2.72, zSign < 0 ? -3.25 : 0.80)
                crane.addChild(makeBeam(from: bottom, to: top, thickness: 0.13, color: lightSteel))
            }
            crane.addChild(makeBeam(
                from: [x, 0.32, -4.0],
                to: [x * 0.65, 2.55, 1.55],
                thickness: 0.10,
                color: shadowSteel
            ))
        }

        for x in portalX {
            crane.addChild(makeBox([0.16, 0.16, 9.0], [x, 2.82, -1.25], steel))
            crane.addChild(makeBox([0.20, 0.06, 9.0], [x, 2.69, -1.25], lightSteel))
        }
        crane.addChild(makeBox([2.95, 0.14, 0.16], [0, 2.78, -4.0], steel))
        crane.addChild(makeBox([2.95, 0.14, 0.16], [0, 2.78, 1.55], steel))

        for x in portalX {
            crane.addChild(makeBeam(
                from: [x, 2.78, -4.0],
                to: [x, 2.78, -7.0],
                thickness: 0.26,
                color: steel
            ))
            crane.addChild(makeBeam(
                from: [x, 2.78, -4.0],
                to: [x, 2.08, -6.9],
                thickness: 0.12,
                color: lightSteel
            ))
            crane.addChild(makeBeam(
                from: [x, 2.08, -6.9],
                to: [x, 2.78, -5.3],
                thickness: 0.10,
                color: shadowSteel
            ))
        }

        let trolley = Entity()
        trolley.name = "trolley"
        trolley.addChild(makeBox([2.45, 0.12, 0.35], [0, 2.48, 0], safetyOrange))
        trolley.addChild(makeBox([2.30, 0.08, 0.25], [0, 2.62, 0], yellow))
        for x in [-1.25 as Float, 1.25] {
            for z in [-0.22 as Float, 0.22] {
                let roller = ModelEntity(
                    mesh: .generateCylinder(height: 0.22, radius: 0.10),
                    materials: [UnlitMaterial(color: shadowSteel)]
                )
                roller.position = [x, 2.77, z]
                trolley.addChild(roller)
            }
        }
        let cabin = makeBox([0.55, 0.45, 0.65], [0, 2.05, 0], safetyOrange)
        cabin.name = "operator-cabin"
        trolley.addChild(cabin)
        trolley.addChild(makeBox([0.60, 0.08, 0.70], [0, 2.32, 0], shadowSteel))
        trolley.position.z = positionZ
        crane.addChild(trolley)

        let cable = makeBox([0.05, 1, 0.05], [0, 0, 0], .lightGray)
        cable.name = "cable"
        crane.addChild(cable)
        let spreader = Entity()
        spreader.name = "spreader"
        let body = makeBox(SIMD3<Float>(HarborGeometry.spreaderSize(.twentyFeet)), [0, 0, 0], yellow)
        body.name = "spreader-body"
        spreader.addChild(body)
        for (name, x) in [("spreader-left-lock", -0.43 as Float), ("spreader-right-lock", 0.43)] {
            let lock = makeBox([0.10, 0.08, 0.12], [x, 0, 0], shadowSteel)
            lock.name = name
            spreader.addChild(lock)
        }
        crane.addChild(spreader)
        updateCrane(crane, positionX: positionX, positionZ: positionZ, level: level, length: length)
        return crane
    }

    static func makeBeam(from start: SIMD3<Float>, to end: SIMD3<Float>, thickness: Float, color: UIColor) -> Entity {
        let direction = end - start
        let length = simd_length(direction)
        let beam = makeBox([thickness, length, thickness], (start + end) / 2, color)
        beam.transform.rotation = simd_quatf(from: [0, 1, 0], to: direction / length)
        return beam
    }

    static func updateCrane(_ crane: Entity, positionX: Float, positionZ: Float, level: Double, length: Double) {
        crane.position.x = positionX
        let spreaderY = Float(HarborGeometry.containerBaseY + level * HarborGeometry.levelHeight + 0.315)
        let cableLength = 2.8 - spreaderY
        if let trolley = crane.children.first(where: { $0.name == "trolley" }) {
            trolley.position.z = positionZ
        }
        if let cable = crane.children.first(where: { $0.name == "cable" }) {
            cable.position = [0, spreaderY + cableLength / 2, positionZ]
            cable.scale.y = cableLength
        }
        if let spreader = crane.children.first(where: { $0.name == "spreader" }) {
            spreader.position = [0, spreaderY, positionZ]
            spreader.children.first(where: { $0.name == "spreader-body" })?.scale.x = Float(length)
            let endX = Float(length / 2 - 0.07)
            spreader.children.first(where: { $0.name == "spreader-left-lock" })?.position.x = -endX
            spreader.children.first(where: { $0.name == "spreader-right-lock" })?.position.x = endX
        }
    }

    static func setOperatorCameraVisibility(_ isOperatorView: Bool, crane: Entity) {
        for component in crane.children where component.name != "spreader" {
            component.isEnabled = !isOperatorView
        }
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
        case .backreach: return UIColor(red: 0.28, green: 0.48, blue: 0.32, alpha: 1)
        }
    }
}
