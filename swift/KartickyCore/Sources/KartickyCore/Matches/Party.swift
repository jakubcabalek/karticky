import Foundation

// Parta: kamarádi s aplikací. Telefony vedle sebe si vymění, kdo jsou, jaké mají balíčky
// a hry, ve kterých hráli spolu. Bez serveru a bez účtu (Bluetooth / Wi-Fi v aplikaci).

/// Kamarád spárovaný přes telefon.
public struct Friend: Hashable, Sendable, Codable, Identifiable {
    public var profile: PlayerProfile
    /// Jeho balíčky, ať jdou vybrat u jeho panelu ve hře.
    public var decks: [MatchDeck]
    public var lastSyncAt: String?
    /// Karty těch balíčků pro simulaci kurzů (nil = kamarád má starší verzi aplikace).
    public var lists: [DeckList]?

    public init(profile: PlayerProfile, decks: [MatchDeck] = [], lastSyncAt: String? = nil, lists: [DeckList]? = nil) {
        self.profile = profile
        self.decks = decks
        self.lists = lists
        self.lastSyncAt = lastSyncAt
    }

    public var id: String { profile.id }
}

/// Co si dva telefony pošlou.
public struct SyncPacket: Hashable, Sendable, Codable {
    public static let currentVersion = 1
    public var version: Int
    public var profile: PlayerProfile
    public var decks: [MatchDeck]
    /// Jen hry, ve kterých hrál i příjemce (`matchesShared`), včetně smazaných značek.
    public var matches: [MatchRecord]
    /// Karty balíčků, ať jdou spočítat kurzy stolu. Starší verze pole nezná a přeskočí ho.
    public var lists: [DeckList]?

    public init(profile: PlayerProfile, decks: [MatchDeck], matches: [MatchRecord], lists: [DeckList]? = nil) {
        version = Self.currentVersion
        self.profile = profile
        self.decks = decks
        self.matches = matches
        self.lists = lists
    }

    /// Balíček pro kamaráda `friendKey`: moje balíčky a hry, kde hrál i on.
    public init(from profile: PlayerProfile, decks: [MatchDeck], matches: [MatchRecord], to friendKey: String,
                lists: [DeckList]? = nil) {
        self.init(profile: profile, decks: decks, matches: matchesShared(with: friendKey, in: matches), lists: lists)
    }
}

/// Výsledek přijetí balíčku od kamaráda.
public struct SyncResult: Hashable, Sendable {
    public var matches: [MatchRecord]
    public var friends: [Friend]
    /// Kolik her přibylo nebo se změnilo.
    public var changed: Int
}

/// Zpracuje balíček od kamaráda: spojí hry (přijme jen ty, ve kterých hrál on i já) a uloží ho
/// mezi kamarády s jeho aktuálním jménem a balíčky.
public func receive(_ packet: SyncPacket, me: PlayerProfile, matches: [MatchRecord], friends: [Friend], now: String) -> SyncResult {
    guard packet.profile.id != me.id else { return SyncResult(matches: matches, friends: friends, changed: 0) }
    let relevant = packet.matches.filter { $0.includes([me.playerKey, packet.profile.playerKey]) }
    let merged = mergeMatches(matches, relevant)
    let before = Dictionary(matches.map { ($0.id, $0) }) { first, _ in first }
    let changed = merged.filter { before[$0.id] != $0 }.count
    var friends = friends.filter { $0.id != packet.profile.id }
    friends.append(Friend(profile: packet.profile, decks: packet.decks, lastSyncAt: now, lists: packet.lists))
    friends.sort { $0.profile.name.localizedCompare($1.profile.name) == .orderedAscending }
    return SyncResult(matches: merged, friends: friends, changed: changed)
}
