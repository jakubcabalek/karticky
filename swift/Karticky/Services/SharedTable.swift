import Foundation
import KartickyCore
import MultipeerConnectivity
import Observation

/// Sdílené počítadlo u stolu: telefony vedle sebe (Bluetooth / Wi-Fi, MultipeerConnectivity, bez
/// internetu a účtu) ukazují jednu hru. Jeden telefon stůl založí, ostatní se připojí; ťuknutí na
/// kterémkoli telefonu se ukáže všem. Slučování změn je v `KartickyCore` (`TableHost`, `TableGuest`).
///
/// Žije po celou dobu běhu aplikace (ne jen na obrazovce Hry), takže zavření Hry stůl nerozpojí.
/// Když aplikace jde do pozadí, spojení se přeruší a po návratu se samo obnoví.
@MainActor @Observable
final class SharedTable: NSObject {
    static let serviceType = "karticky-stul"
    private static let deviceIdKey = "karticky-table-device-id"

    enum Role: Equatable {
        case off
        /// Tenhle telefon stůl založil.
        case hosting
        /// Připojuje se (nebo po výpadku znovu připojuje) ke stolu hostitele.
        case joining(host: String, name: String)
        case joined(host: String, name: String)
    }

    /// Stůl v okolí (telefon, který stůl založil).
    struct NearbyTable: Identifiable, Equatable {
        let id: String
        var name: String
        var players: Int
    }

    private(set) var role: Role = .off
    private(set) var tables: [NearbyTable] = []
    /// U hostitele: připojené telefony (jména).
    private(set) var guests: [String: String] = [:]
    private(set) var isBrowsing = false

    var isActive: Bool { role != .off }
    var isConnected: Bool {
        switch role {
        case .hosting: !guests.isEmpty
        case .joined: true
        default: false
        }
    }

    @ObservationIgnored private let me: String
    @ObservationIgnored private var myName = ""
    @ObservationIgnored private weak var game: GameModel?
    @ObservationIgnored private var host: TableHost?
    @ObservationIgnored private var guest: TableGuest?
    @ObservationIgnored private var session: MCSession?
    @ObservationIgnored private var advertiser: MCNearbyServiceAdvertiser?
    @ObservationIgnored private var browser: MCNearbyServiceBrowser?
    @ObservationIgnored private var peerIDs: [String: MCPeerID] = [:]
    @ObservationIgnored private var isPaused = false

    override init() {
        let defaults = UserDefaults.standard
        if let saved = defaults.string(forKey: Self.deviceIdKey) {
            me = saved
        } else {
            me = UUID().uuidString
            defaults.set(me, forKey: Self.deviceIdKey)
        }
        super.init()
    }

    // MARK: - Ovládání

    /// Hledá stoly v okolí (obrazovka Sdílet stůl je otevřená).
    func startBrowsing(game: GameModel, name: String) {
        self.game = game
        myName = name
        guard !isBrowsing else { return }
        openSession()
        let browser = MCNearbyServiceBrowser(peer: peerID, serviceType: Self.serviceType)
        browser.delegate = self
        browser.startBrowsingForPeers()
        self.browser = browser
        isBrowsing = true
    }

    /// Obrazovka Sdílet stůl se zavřela: dál se hledá jen při čekání na hostitele.
    func stopBrowsingIfIdle() {
        if case .joining = role { return }
        if case .joined = role { return }
        stopBrowsing()
    }

    /// Založí stůl s hrou, která je teď na tomhle telefonu.
    func hostTable(game: GameModel, name: String) {
        leave()
        self.game = game
        myName = name
        host = TableHost(game: game.game)
        role = .hosting
        game.onLocalChange = { [weak self] _, next in self?.hostChanged(to: next) }
        startAdvertising()
    }

    /// Připojí se ke stolu. Hra na tomhle telefonu se nahradí hrou ze stolu.
    func join(_ table: NearbyTable, game: GameModel, name: String) {
        // Ze stolu na stůl: nejdřív pryč z toho starého (telefon v okolí se pak najde znovu).
        if role != .off { leave() }
        self.game = game
        myName = name
        guest = TableGuest(me: me)
        role = .joining(host: table.id, name: table.name)
        game.onLocalChange = { [weak self] previous, next in self?.guestChanged(from: previous, to: next) }
        startBrowsing(game: game, name: name)
        invite(table.id)
    }

    /// Odpojí se (u hostitele zavře stůl). Hra na telefonu zůstane, jak je.
    func leave() {
        game?.onLocalChange = nil
        tearDown()
        host = nil
        guest = nil
        guests = [:]
        tables = []
        role = .off
    }

    /// Aplikace jde do pozadí: spojení se přeruší, stůl zůstane.
    func pause() {
        guard isActive, !isPaused else { return }
        isPaused = true
        tearDown()
        guests = [:]
        if case let .joined(host, name) = role { role = .joining(host: host, name: name) }
    }

    /// Návrat do aplikace: stůl se znovu otevře, host se znovu připojí, jakmile hostitele uvidí.
    func resume() {
        guard isPaused else { return }
        isPaused = false
        guard let game else { return }
        switch role {
        case .off: break
        case .hosting: startAdvertising()
        case .joining, .joined: startBrowsing(game: game, name: myName)
        }
    }

    // MARK: - Spojení

    private var peerID: MCPeerID {
        if let session { return session.myPeerID }
        return MCPeerID(displayName: me)
    }

    private func openSession() {
        guard session == nil else { return }
        let session = MCSession(peer: MCPeerID(displayName: me), securityIdentity: nil, encryptionPreference: .required)
        session.delegate = self
        self.session = session
    }

    private func startAdvertising() {
        openSession()
        let advertiser = MCNearbyServiceAdvertiser(
            peer: peerID,
            discoveryInfo: ["name": String(myName.prefix(40)), "players": "\(game?.game.players.count ?? 0)"],
            serviceType: Self.serviceType
        )
        advertiser.delegate = self
        advertiser.startAdvertisingPeer()
        self.advertiser = advertiser
    }

    private func stopBrowsing() {
        browser?.stopBrowsingForPeers()
        browser = nil
        isBrowsing = false
        tables = []
    }

    private func tearDown() {
        advertiser?.stopAdvertisingPeer()
        advertiser = nil
        stopBrowsing()
        session?.disconnect()
        session = nil
        peerIDs = [:]
    }

    private func invite(_ hostId: String) {
        guard let session, let browser, let peer = peerIDs[hostId] else { return }
        let context = try? JSONEncoder().encode(PlayerProfile(id: me, name: myName))
        browser.invitePeer(peer, to: session, withContext: context, timeout: 20)
    }

    private func send(_ message: TableMessage, to peers: [MCPeerID]) {
        guard let session, !peers.isEmpty, let data = try? message.encoded() else { return }
        try? session.send(data, toPeers: peers, with: .reliable)
    }

    private func broadcast(_ state: TableState) {
        send(.state(state), to: session?.connectedPeers ?? [])
    }

    // MARK: - Změny hry

    private func hostChanged(to next: LifeGame) {
        guard let state = host?.change(to: next) else { return }
        broadcast(state)
    }

    private func guestChanged(from previous: LifeGame, to next: LifeGame) {
        guard let edit = guest?.change(from: previous, to: next) else { return }
        guard case let .joined(hostId, _) = role, let peer = peerIDs[hostId] else { return }
        send(.edit(edit), to: [peer])
    }

    // MARK: - Události

    fileprivate func found(_ peer: MCPeerID, info: [String: String]?) {
        let id = peer.displayName
        guard id != me else { return }
        peerIDs[id] = peer
        let table = NearbyTable(id: id, name: info?["name"] ?? "", players: Int(info?["players"] ?? "") ?? 0)
        if let index = tables.firstIndex(where: { $0.id == id }) {
            tables[index] = table
        } else {
            tables.append(table)
        }
        // Výpadek spojení: hostitel je zase vidět, host se připojí sám.
        if case let .joining(hostId, _) = role, hostId == id { invite(id) }
    }

    fileprivate func lost(_ peer: MCPeerID) {
        let id = peer.displayName
        tables.removeAll { $0.id == id }
    }

    fileprivate func invited(by peer: MCPeerID, context: Data?, handler: InvitationHandler) {
        // Stůl je otevřený pro každého u stolu: přijme se bez potvrzování.
        guard role == .hosting, let session,
              let profile = context.flatMap({ try? JSONDecoder().decode(PlayerProfile.self, from: $0) }),
              profile.id == peer.displayName else {
            handler.call(false, nil)
            return
        }
        guests[profile.id] = profile.name
        handler.call(true, session)
    }

    fileprivate func changed(_ peer: MCPeerID, to state: MCSessionState) {
        let id = peer.displayName
        switch (state, role) {
        case (.connected, .hosting):
            peerIDs[id] = peer
            if guests[id] == nil { guests[id] = "" }
            if let host { send(.state(host.state), to: [peer]) }
        case let (.connected, .joining(hostId, name)) where hostId == id:
            peerIDs[id] = peer
            role = .joined(host: hostId, name: name)
            guest?.reconnected()
            for edit in guest?.unsent ?? [] { send(.edit(edit), to: [peer]) }
        case (.notConnected, .hosting):
            guests[id] = nil
        case let (.notConnected, .joined(hostId, name)) where hostId == id:
            role = .joining(host: hostId, name: name)
        default:
            break
        }
    }

    fileprivate func received(_ data: Data, from peer: MCPeerID) {
        guard let message = TableMessage.decode(data) else { return }
        let id = peer.displayName
        switch (message, role) {
        case let (.edit(edit), .hosting):
            guard var host else { return }
            let state = host.receive(edit, from: id)
            self.host = host
            game?.receive(state.game)
            broadcast(state)
        case let (.state(state), .joined(hostId, _)) where hostId == id:
            guard var guest else { return }
            guest.receive(state)
            self.guest = guest
            if let display = guest.display { game?.receive(display) }
        default:
            break
        }
    }
}

// MARK: - Delegáti (volají se mimo hlavní vlákno)

extension SharedTable: MCNearbyServiceBrowserDelegate {
    nonisolated func browser(_ browser: MCNearbyServiceBrowser, foundPeer peerID: MCPeerID, withDiscoveryInfo info: [String: String]?) {
        let peer = UncheckedBox(value: peerID)
        Task { @MainActor in self.found(peer.value, info: info) }
    }

    nonisolated func browser(_ browser: MCNearbyServiceBrowser, lostPeer peerID: MCPeerID) {
        let peer = UncheckedBox(value: peerID)
        Task { @MainActor in self.lost(peer.value) }
    }
}

extension SharedTable: MCNearbyServiceAdvertiserDelegate {
    nonisolated func advertiser(
        _ advertiser: MCNearbyServiceAdvertiser, didReceiveInvitationFromPeer peerID: MCPeerID, withContext context: Data?,
        invitationHandler: @escaping (Bool, MCSession?) -> Void
    ) {
        let peer = UncheckedBox(value: peerID)
        let handler = InvitationHandler(handler: invitationHandler)
        Task { @MainActor in self.invited(by: peer.value, context: context, handler: handler) }
    }
}

extension SharedTable: MCSessionDelegate {
    nonisolated func session(_ session: MCSession, peer peerID: MCPeerID, didChange state: MCSessionState) {
        let peer = UncheckedBox(value: peerID)
        Task { @MainActor in self.changed(peer.value, to: state) }
    }

    nonisolated func session(_ session: MCSession, didReceive data: Data, fromPeer peerID: MCPeerID) {
        let peer = UncheckedBox(value: peerID)
        Task { @MainActor in self.received(data, from: peer.value) }
    }

    nonisolated func session(
        _ session: MCSession, didReceive stream: InputStream, withName streamName: String, fromPeer peerID: MCPeerID
    ) {}

    nonisolated func session(
        _ session: MCSession, didStartReceivingResourceWithName resourceName: String, fromPeer peerID: MCPeerID, with progress: Progress
    ) {}

    nonisolated func session(
        _ session: MCSession, didFinishReceivingResourceWithName resourceName: String, fromPeer peerID: MCPeerID, at localURL: URL?,
        withError error: (any Error)?
    ) {}
}
