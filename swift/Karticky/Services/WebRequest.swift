import Foundation

extension URLRequest {
    /// Jak se aplikace představuje službám (Scryfall a další to po klientech chtějí): „Karticky/0.2.0“.
    static let kartickyAgent =
        "Karticky/\(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0")"

    /// Dotaz s hlavičkami, které posílají všichni klienti aplikace.
    static func karticky(_ url: URL, accept: String? = "application/json", timeout: TimeInterval = 60) -> URLRequest {
        var request = URLRequest(url: url, timeoutInterval: timeout)
        if let accept { request.setValue(accept, forHTTPHeaderField: "Accept") }
        request.setValue(kartickyAgent, forHTTPHeaderField: "User-Agent")
        return request
    }
}

extension URLResponse {
    /// Stavový kód HTTP; 0, když odpověď není z HTTP.
    var httpStatus: Int { (self as? HTTPURLResponse)?.statusCode ?? 0 }
}
