import Foundation
import KartickyCore
import MultipeerConnectivity
import Observation

/// Propojení s kamarády přes telefony vedle sebe (Bluetooth / Wi-Fi, MultipeerConnectivity).
/// Bez serveru, bez účtu a zdarma. Běží jen, když je otevřená obrazovka Parta:
/// telefony se navzájem uvidí, nový kamarád se spáruje ťuknutím (druhý potvrdí),
/// se spárovaným kamarádem se hry vymění samy, jakmile jsou oba telefony na Partě.
@MainActor @Observable
final class NearbyParty: NearbyLinkOwner {
    static let serviceType = "karticky-hry"

    enum PeerState: Equatable {
        case nearby, connecting, synced(Int), failed
    }

    struct Peer: Identifiable, Equatable {
        let id: String
        var name: String
        var state: PeerState
    }

    /// Žádost o spárování od někoho, kdo ještě není kamarád.
    struct Invitation: Identifiable {
        let id: String
        let name: String
        fileprivate let respond: InvitationHandler
    }

    private(set) var peers: [Peer] = []
    private(set) var invitation: Invitation?
    private(set) var isRunning = false

    @ObservationIgnored private var stats: StatsModel?
    @ObservationIgnored private var decks: @MainActor () -> [Deck] = { [] }
    /// Delegát MultipeerConnectivity (drží na objekt jen slabý odkaz).
    @ObservationIgnored private lazy var link = NearbyLink(owner: self)
    @ObservationIgnored private var session: MCSession?
    @ObservationIgnored private var advertiser: MCNearbyServiceAdvertiser?
    @ObservationIgnored private var browser: MCNearbyServiceBrowser?
    @ObservationIgnored private var peerIDs: [String: MCPeerID] = [:]

    func start(stats: StatsModel, decks: @escaping @MainActor () -> [Deck]) {
        guard !isRunning else { return }
        self.stats = stats
        self.decks = decks
        let me = MCPeerID(displayName: stats.profile.id)
        let session = MCSession(peer: me, securityIdentity: nil, encryptionPreference: .required)
        session.delegate = link
        let advertiser = MCNearbyServiceAdvertiser(
            peer: me, discoveryInfo: ["id": stats.profile.id, "name": String(stats.sharedName.prefix(40))], serviceType: Self.serviceType
        )
        advertiser.delegate = link
        let browser = MCNearbyServiceBrowser(peer: me, serviceType: Self.serviceType)
        browser.delegate = link
        self.session = session
        self.advertiser = advertiser
        self.browser = browser
        advertiser.startAdvertisingPeer()
        browser.startBrowsingForPeers()
        isRunning = true
    }

    func stop() {
        advertiser?.stopAdvertisingPeer()
        browser?.stopBrowsingForPeers()
        session?.disconnect()
        advertiser = nil
        browser = nil
        session = nil
        peerIDs = [:]
        peers = []
        invitation?.respond.call(false, nil)
        invitation = nil
        isRunning = false
    }

    func isFriend(_ id: String) -> Bool {
        stats?.friends.contains { $0.id == id } ?? false
    }

    /// Spárovat / synchronizovat s telefonem v okolí.
    func connect(_ id: String) {
        guard let session, let browser, let peer = peerIDs[id], let stats else { return }
        setState(id, .connecting)
        let context = try? JSONEncoder().encode(PlayerProfile(id: stats.profile.id, name: stats.sharedName))
        browser.invitePeer(peer, to: session, withContext: context, timeout: 30)
    }

    func answerInvitation(_ accept: Bool) {
        guard let invitation else { return }
        invitation.respond.call(accept, accept ? session : nil)
        if accept { setState(invitation.id, .connecting) }
        self.invitation = nil
    }

    // MARK: - Události

    func found(_ peer: MCPeerID, info: [String: String]?) {
        guard let id = info?["id"], id != stats?.profile.id else { return }
        peerIDs[id] = peer
        let name = Friend.displayName(info?["name"] ?? "")
        if let index = peers.firstIndex(where: { $0.id == id }) {
            peers[index].name = name
        } else {
            peers.append(Peer(id: id, name: name, state: .nearby))
        }
        // Spárovaný kamarád: synchronizace sama. Zve jen jeden z dvojice, ať se pozvánky nepotkají.
        if isFriend(id), let me = stats?.profile.id, me < id { connect(id) }
    }

    func lost(_ peer: MCPeerID) {
        let id = peer.displayName
        peerIDs[id] = nil
        peers.removeAll { $0.id == id && $0.state == .nearby }
    }

    func invited(by peer: MCPeerID, context: Data?, handler: InvitationHandler) {
        guard let profile = context.flatMap({ try? JSONDecoder().decode(PlayerProfile.self, from: $0) }),
              profile.id == peer.displayName else {
            handler.call(false, nil)
            return
        }
        if isFriend(profile.id) {
            handler.call(true, session)
            setState(profile.id, .connecting)
        } else {
            invitation?.respond.call(false, nil)
            invitation = Invitation(id: profile.id, name: Friend.displayName(profile.name), respond: handler)
        }
    }

    func changed(_ peer: MCPeerID, to state: MCSessionState) {
        let id = peer.displayName
        switch state {
        case .connected:
            guard let stats, let session else { return }
            if peers.first(where: { $0.id == id }) == nil { peers.append(Peer(id: id, name: "", state: .connecting)) }
            let packet = stats.packet(for: "id:\(id)", decks: decks())
            if let data = try? JSONEncoder().encode(packet) {
                try? session.send(data, toPeers: [peer], with: .reliable)
            }
        case .notConnected:
            if let current = peers.first(where: { $0.id == id }), current.state == .connecting { setState(id, .failed) }
        case .connecting:
            setState(id, .connecting)
        @unknown default:
            break
        }
    }

    func received(_ data: Data, from peer: MCPeerID) {
        guard let stats, let packet = try? JSONDecoder().decode(SyncPacket.self, from: data),
              packet.profile.id == peer.displayName else { return }
        let changed = stats.receive(packet)
        if let index = peers.firstIndex(where: { $0.id == packet.profile.id }) {
            peers[index].name = Friend.displayName(packet.profile.name)
            peers[index].state = .synced(changed)
        }
    }

    private func setState(_ id: String, _ state: PeerState) {
        if let index = peers.firstIndex(where: { $0.id == id }) { peers[index].state = state }
    }
}
