import Foundation
import MultipeerConnectivity

/// Co se děje mezi telefony vedle sebe. Obě propojení (Parta a sdílený stůl) dostávají totéž.
@MainActor
protocol NearbyLinkOwner: AnyObject {
    func found(_ peer: MCPeerID, info: [String: String]?)
    func lost(_ peer: MCPeerID)
    func invited(by peer: MCPeerID, context: Data?, handler: InvitationHandler)
    func changed(_ peer: MCPeerID, to state: MCSessionState)
    func received(_ data: Data, from peer: MCPeerID)
}

/// Obal pro typy MultipeerConnectivity, které nejsou Sendable; používají se jen na hlavním vlákně.
struct UncheckedBox<Value>: @unchecked Sendable {
    let value: Value
}

/// Odpověď na pozvánku (closure z MultipeerConnectivity).
struct InvitationHandler: @unchecked Sendable {
    let handler: (Bool, MCSession?) -> Void
    func call(_ accept: Bool, _ session: MCSession?) { handler(accept, session) }
}

/// Delegát MultipeerConnectivity: volá se mimo hlavní vlákno, události předá vlastníkovi na hlavním.
@MainActor
final class NearbyLink: NSObject {
    private weak var owner: (any NearbyLinkOwner)?

    init(owner: any NearbyLinkOwner) { self.owner = owner }
}

extension NearbyLink: MCNearbyServiceBrowserDelegate {
    nonisolated func browser(_ browser: MCNearbyServiceBrowser, foundPeer peerID: MCPeerID, withDiscoveryInfo info: [String: String]?) {
        let peer = UncheckedBox(value: peerID)
        Task { @MainActor in self.owner?.found(peer.value, info: info) }
    }

    nonisolated func browser(_ browser: MCNearbyServiceBrowser, lostPeer peerID: MCPeerID) {
        let peer = UncheckedBox(value: peerID)
        Task { @MainActor in self.owner?.lost(peer.value) }
    }
}

extension NearbyLink: MCNearbyServiceAdvertiserDelegate {
    nonisolated func advertiser(
        _ advertiser: MCNearbyServiceAdvertiser, didReceiveInvitationFromPeer peerID: MCPeerID, withContext context: Data?,
        invitationHandler: @escaping (Bool, MCSession?) -> Void
    ) {
        let peer = UncheckedBox(value: peerID)
        let handler = InvitationHandler(handler: invitationHandler)
        Task { @MainActor in
            guard let owner = self.owner else { return handler.call(false, nil) }
            owner.invited(by: peer.value, context: context, handler: handler)
        }
    }
}

extension NearbyLink: MCSessionDelegate {
    nonisolated func session(_ session: MCSession, peer peerID: MCPeerID, didChange state: MCSessionState) {
        let peer = UncheckedBox(value: peerID)
        Task { @MainActor in self.owner?.changed(peer.value, to: state) }
    }

    nonisolated func session(_ session: MCSession, didReceive data: Data, fromPeer peerID: MCPeerID) {
        let peer = UncheckedBox(value: peerID)
        Task { @MainActor in self.owner?.received(data, from: peer.value) }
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
