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
///
/// Dlouhá hra: MultipeerConnectivity spojení občas samo zahodí (nebo ho nechá napůl mrtvé) a
/// stejného hostitele už sám znovu nenahlásí. Proto hostitel posílá jednou za 20 s malý ping a
/// host, který hostitele přes minutu neslyšel nebo ztratil spojení, se znovu připojuje sám
/// (1, 2, 4, 8, pak po 15 s; každý třetí pokus s novým hledáním i spojením).
///
/// Baterka: připojený host nehledá (hledání drží rádio vzhůru), hledá se jen při výpadku a na
/// obrazovce Sdílet stůl. Telefon má po celou dobu stejné `MCPeerID` (uložené), takže se po
/// výpadku nezakládají duchové a hostitel ho pozná.
@MainActor @Observable
final class SharedTable: NearbyLinkOwner {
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
    /// Profil majitele telefonu (`PlayerProfile.id`): podle něj se pozná „můj“ panel.
    @ObservationIgnored private var myProfile: String?
    /// Host si po připojení sám sedne na volné místo (jednou za připojení ke stolu).
    @ObservationIgnored private var needsSeat = false
    @ObservationIgnored private weak var game: GameModel?
    @ObservationIgnored private var host: TableHost?
    @ObservationIgnored private var guest: TableGuest?
    /// Delegát MultipeerConnectivity (drží na objekt jen slabý odkaz).
    @ObservationIgnored private lazy var link = NearbyLink(owner: self)
    @ObservationIgnored private var session: MCSession?
    @ObservationIgnored private var advertiser: MCNearbyServiceAdvertiser?
    @ObservationIgnored private var browser: MCNearbyServiceBrowser?
    @ObservationIgnored private var peerIDs: [String: MCPeerID] = [:]
    @ObservationIgnored private var isPaused = false
    /// Host: znovupřipojování po výpadku. Hostitel i host: ping / hlídání ticha.
    @ObservationIgnored private var reconnectTask: Task<Void, Never>?
    @ObservationIgnored private var heartbeatTask: Task<Void, Never>?
    /// Host: pozvánka k hostiteli právě běží (ať se nezvou dvě najednou).
    @ObservationIgnored private var inviting = false
    /// Host: kdy naposledy přišlo cokoli od hostitele.
    @ObservationIgnored private var lastHeard = Date()
    /// Hostitel: kdy se naposledy hostům něco poslalo (ping jen když je ticho).
    @ObservationIgnored private var lastSent = Date()
    /// Stejná identita telefonu po celou dobu (MultipeerConnectivity doporučuje `MCPeerID` neměnit).
    @ObservationIgnored private lazy var peerID: MCPeerID = Self.storedPeerID(displayName: me)

    init() {
        let defaults = UserDefaults.standard
        if let saved = defaults.string(forKey: Self.deviceIdKey) {
            me = saved
        } else {
            me = UUID().uuidString
            defaults.set(me, forKey: Self.deviceIdKey)
        }
    }

    // MARK: - Ovládání

    /// Hledá stoly v okolí (obrazovka Sdílet stůl je otevřená).
    func startBrowsing(game: GameModel, name: String) {
        self.game = game
        myName = name
        guard !isBrowsing else { return }
        openSession()
        let browser = MCNearbyServiceBrowser(peer: peerID, serviceType: Self.serviceType)
        browser.delegate = link
        browser.startBrowsingForPeers()
        self.browser = browser
        isBrowsing = true
    }

    /// Obrazovka Sdílet stůl se zavřela: dál se hledá jen při čekání na hostitele.
    func stopBrowsingIfIdle() {
        if case .joining = role { return }
        stopBrowsing()
    }

    /// Založí stůl s hrou, která je teď na tomhle telefonu.
    func hostTable(game: GameModel, name: String, profile: String) {
        leave()
        self.game = game
        myName = name
        myProfile = profile
        host = TableHost(game: game.game)
        role = .hosting
        game.onLocalChange = { [weak self] _, next in self?.hostChanged(to: next) }
        // Kdo stůl zakládá, sedí u svého panelu; když žádný nemá, u prvního (hráč 1 = vlevo dole).
        if !game.game.players.contains(where: { $0.profileId == profile }), let first = game.game.players.first {
            game.change { $0.assign(first.id, profileId: profile, deck: first.deck) }
        }
        startAdvertising()
        startHeartbeat()
    }

    /// Připojí se ke stolu. Hra na tomhle telefonu se nahradí hrou ze stolu.
    func join(_ table: NearbyTable, game: GameModel, name: String, profile: String) {
        // Ze stolu na stůl: nejdřív pryč z toho starého (telefon v okolí se pak najde znovu).
        if role != .off { leave() }
        self.game = game
        myName = name
        myProfile = profile
        needsSeat = true
        guest = TableGuest(me: me)
        role = .joining(host: table.id, name: table.name)
        game.onLocalChange = { [weak self] previous, next in self?.guestChanged(from: previous, to: next) }
        startBrowsing(game: game, name: name)
        startReconnecting()
    }

    /// Odpojí se (u hostitele zavře stůl). Hra na telefonu zůstane, jak je.
    func leave() {
        game?.onLocalChange = nil
        stopTasks()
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
        stopTasks()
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
        case .hosting:
            startAdvertising()
            startHeartbeat()
        case .joining, .joined:
            startBrowsing(game: game, name: myName)
            startReconnecting()
        }
    }

    // MARK: - Spojení

    private static let peerIDKey = "karticky-table-peer-id"

    /// `MCPeerID` uložené v UserDefaults; nové jen při prvním spuštění (nebo když se jméno nehodí).
    private static func storedPeerID(displayName: String) -> MCPeerID {
        let defaults = UserDefaults.standard
        if let data = defaults.data(forKey: peerIDKey),
           let saved = try? NSKeyedUnarchiver.unarchivedObject(ofClass: MCPeerID.self, from: data),
           saved.displayName == displayName {
            return saved
        }
        let peer = MCPeerID(displayName: displayName)
        if let data = try? NSKeyedArchiver.archivedData(withRootObject: peer, requiringSecureCoding: true) {
            defaults.set(data, forKey: peerIDKey)
        }
        return peer
    }

    private func openSession() {
        guard session == nil else { return }
        let session = MCSession(peer: peerID, securityIdentity: nil, encryptionPreference: .required)
        session.delegate = link
        self.session = session
    }

    private func startAdvertising() {
        openSession()
        let advertiser = MCNearbyServiceAdvertiser(
            peer: peerID,
            discoveryInfo: ["name": String(myName.prefix(40)), "players": "\(game?.game.players.count ?? 0)"],
            serviceType: Self.serviceType
        )
        advertiser.delegate = link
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
        guard !inviting, let session, let browser, let peer = peerIDs[hostId] else { return }
        let context = try? JSONEncoder().encode(PlayerProfile(id: me, name: myName))
        inviting = true
        browser.invitePeer(peer, to: session, withContext: context, timeout: 15)
    }

    private func send(_ message: TableMessage, to peers: [MCPeerID]) {
        guard let session, !peers.isEmpty, let data = try? message.encoded() else { return }
        try? session.send(data, toPeers: peers, with: .reliable)
        lastSent = Date()
    }

    private func stopTasks() {
        reconnectTask?.cancel()
        reconnectTask = nil
        heartbeatTask?.cancel()
        heartbeatTask = nil
        inviting = false
    }

    /// Host bez spojení: zkouší to znovu, dokud se nepřipojí nebo neodejde.
    private func startReconnecting() {
        heartbeatTask?.cancel()
        heartbeatTask = nil
        guard reconnectTask == nil else { return }
        reconnectTask = Task { [weak self] in
            var attempt = 0
            while !Task.isCancelled {
                guard let self, case let .joining(hostId, _) = self.role, let game = self.game else { break }
                if attempt > 0, attempt.isMultiple(of: TableTiming.freshStartEvery) {
                    // Uvízlé spojení: nové hledání i spojení (stejná identita telefonu).
                    self.tearDown()
                    self.inviting = false
                }
                self.startBrowsing(game: game, name: self.myName)
                self.invite(hostId)
                try? await Task.sleep(for: TableTiming.reconnectDelay(attempt: attempt))
                attempt += 1
            }
        }
    }

    /// Hostitel posílá v tichu ping; host hlídá, jestli hostitele pořád slyší.
    private func startHeartbeat() {
        heartbeatTask?.cancel()
        lastHeard = Date()
        heartbeatTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: TableTiming.keepAlive)
                guard !Task.isCancelled, let self else { break }
                self.heartbeat()
            }
        }
    }

    private func heartbeat() {
        switch role {
        case .hosting:
            guard let host, let peers = session?.connectedPeers, !peers.isEmpty else { return }
            if Date().timeIntervalSince(lastSent) >= 15 { send(.ping(revision: host.state.revision), to: peers) }
        case let .joined(hostId, name):
            guard Date().timeIntervalSince(lastHeard) > TableTiming.silenceLimit else { return }
            // Napůl mrtvé spojení: tváří se připojeně, ale nic nechodí. Zahodit a připojit znovu.
            tearDown()
            role = .joining(host: hostId, name: name)
            startReconnecting()
        default:
            break
        }
    }

    private func broadcast(_ state: TableState) {
        send(.state(state), to: session?.connectedPeers ?? [])
    }
}

// MARK: - Změny hry

extension SharedTable {
    private func hostChanged(to next: LifeGame) {
        guard let state = host?.change(to: next) else { return }
        broadcast(state)
    }

    private func guestChanged(from previous: LifeGame, to next: LifeGame) {
        guard let edit = guest?.change(from: previous, to: next) else { return }
        guard case let .joined(hostId, _) = role, let peer = peerIDs[hostId] else { return }
        send(.edit(edit), to: [peer])
    }

    /// Host po prvním stavu od hostitele: když u stolu ještě nesedí, sedne si na první volný panel,
    /// ať má na svém telefonu dole sebe. Jde změnit v Sdílet stůl → Kde sedíš.
    private func takeFreeSeat() {
        guard needsSeat, let game, let myProfile else { return }
        needsSeat = false
        let players = game.game.players
        guard !players.contains(where: { $0.profileId == myProfile }),
              let free = players.first(where: { $0.profileId == nil }) else { return }
        game.change { $0.assign(free.id, profileId: myProfile, deck: free.deck) }
    }
}

// MARK: - Události

extension SharedTable {
    func found(_ peer: MCPeerID, info: [String: String]?) {
        let id = peer.displayName
        guard id != me else { return }
        peerIDs[id] = peer
        let table = NearbyTable(id: id, name: info?["name"] ?? "", players: Int(info?["players"] ?? "") ?? 0)
        if let index = tables.firstIndex(where: { $0.id == id }) {
            tables[index] = table
        } else {
            tables.append(table)
        }
        // Výpadek spojení: hostitel je zase vidět, host se připojí hned (nečeká na další pokus).
        if case let .joining(hostId, _) = role, hostId == id { invite(id) }
    }

    func lost(_ peer: MCPeerID) {
        let id = peer.displayName
        tables.removeAll { $0.id == id }
        // Staré MCPeerID hostitele by pozvánka nedoručila; počká se, až ho hledání najde znovu.
        if case .joining = role, peerIDs[id] === peer { peerIDs[id] = nil }
    }

    func invited(by peer: MCPeerID, context: Data?, handler: InvitationHandler) {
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

    func changed(_ peer: MCPeerID, to state: MCSessionState) {
        let id = peer.displayName
        if isStaleDisconnect(state, of: id) { return }
        switch (state, role) {
        case (.connected, .hosting):
            peerIDs[id] = peer
            if guests[id] == nil { guests[id] = "" }
            if let host { send(.state(host.state), to: [peer]) }
        case let (.connected, .joining(hostId, name)) where hostId == id:
            peerIDs[id] = peer
            inviting = false
            role = .joined(host: hostId, name: name)
            reconnectTask?.cancel()
            reconnectTask = nil
            guest?.reconnected()
            for edit in guest?.unsent ?? [] { send(.edit(edit), to: [peer]) }
            // Připojeno: hledání se vypne (šetří baterku), hlídá se jen ticho.
            stopBrowsing()
            startHeartbeat()
        case (.notConnected, .hosting):
            guests[id] = nil
        case let (.notConnected, .joining(hostId, _)) where hostId == id:
            // Pozvánka nevyšla (hostitel nebyl k zastižení): zkusí se při dalším pokusu.
            inviting = false
        case let (.notConnected, .joined(hostId, name)) where hostId == id:
            inviting = false
            role = .joining(host: hostId, name: name)
            startReconnecting()
        default:
            break
        }
    }

    /// Odpojení ze starého (už zahozeného) spojení nebo starého MCPeerID: aktuální spojení
    /// s tímhle telefonem pořád běží, takže se nic neděje.
    private func isStaleDisconnect(_ state: MCSessionState, of id: String) -> Bool {
        state == .notConnected && session?.connectedPeers.contains { $0.displayName == id } == true
    }

    /// Host: platná hra od hostitele.
    private func applyHostState(_ state: TableState) {
        lastHeard = Date()
        guard var guest else { return }
        guest.receive(state)
        self.guest = guest
        if let display = guest.display { game?.receive(display) }
        takeFreeSeat()
    }

    func received(_ data: Data, from peer: MCPeerID) {
        guard let message = TableMessage.decode(data) else { return }
        let id = peer.displayName
        switch (message, role) {
        case let (.edit(edit), .hosting):
            guard var host else { return }
            let state = host.receive(edit, from: id)
            self.host = host
            game?.receive(state.game)
            broadcast(state)
        case (.resync, .hosting):
            if let host { send(.state(host.state), to: [peer]) }
        case let (.state(state), .joined(hostId, _)) where hostId == id:
            applyHostState(state)
        case let (.ping(revision), .joined(hostId, _)) where hostId == id:
            lastHeard = Date()
            if guest?.needsResync(hostRevision: revision) == true { send(.resync, to: [peer]) }
        default:
            break
        }
    }
}
