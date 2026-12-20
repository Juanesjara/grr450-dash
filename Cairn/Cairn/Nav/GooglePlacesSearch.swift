import Foundation
import CoreLocation
import Contacts
import MapKit
import Security

/// Google Places Text Search (New), with the rider's own key. Optional: without a key the
/// search uses Apple Maps and OpenStreetMap only.
enum GooglePlacesSearch {
    // ── The key, in the Keychain: never in the code or the IPA, which are public. ──
    private static let item: [CFString: Any] = [kSecClass: kSecClassGenericPassword,
                                                kSecAttrService: "google-places", kSecAttrAccount: "api-key"]

    static var apiKey: String? {
        var query = item
        query[kSecReturnData] = true
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess, let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func setAPIKey(_ key: String?) {
        SecItemDelete(item as CFDictionary)
        guard let key, !key.isEmpty else { return }
        var add = item
        add[kSecValueData] = Data(key.utf8)
        add[kSecAttrAccessible] = kSecAttrAccessibleAfterFirstUnlock
        SecItemAdd(add as CFDictionary, nil)
    }

    // ── One request per search (Text Search Pro: 5,000 free a month). ──
    static func places(_ text: String, near here: CLLocationCoordinate2D?) async throws -> [MKMapItem] {
        guard let key = apiKey else { return [] }
        var body: [String: Any] = ["textQuery": text, "languageCode": "es", "regionCode": "CO", "pageSize": 20]
        if let here {
            body["locationBias"] = ["circle": ["center": ["latitude": here.latitude, "longitude": here.longitude],
                                               "radius": 50_000.0]]
        } else {
            body["locationRestriction"] = ["rectangle": ["low": ["latitude": -4.3, "longitude": -81.8],
                                                         "high": ["latitude": 13.5, "longitude": -66.8]]]
        }
        var request = URLRequest(url: URL(string: "https://places.googleapis.com/v1/places:searchText")!, timeoutInterval: 10)
        request.httpMethod = "POST"
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(key, forHTTPHeaderField: "X-Goog-Api-Key")
        request.setValue("places.displayName,places.formattedAddress,places.location", forHTTPHeaderField: "X-Goog-FieldMask")
        // Lets the key be restricted to this app in Google Cloud.
        request.setValue(Bundle.main.bundleIdentifier, forHTTPHeaderField: "X-Ios-Bundle-Identifier")
        let (data, resp) = try await URLSession.shared.data(for: request)
        let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else {
            DiagnosticsLog.shared.log("search", "google http=\(status)")
            throw URLError(.badServerResponse)
        }
        return try parse(data)
    }

    /// With regionCode CO, Google leaves the country out of Colombian addresses, so keep
    /// what falls inside Colombia's bounding box (as the OpenStreetMap search does).
    static func parse(_ data: Data) throws -> [MKMapItem] {
        try JSONDecoder().decode(Response.self, from: data).places.compactMap { p in
            guard let name = p.displayName?.text, let c = p.location,
                  (-4.3...13.5).contains(c.latitude), (-81.8...(-66.8)).contains(c.longitude) else { return nil }
            let address = CNMutablePostalAddress()
            address.street = p.formattedAddress?.replacingOccurrences(of: ", Colombia", with: "") ?? ""
            address.country = "Colombia"
            address.isoCountryCode = "CO"
            let item = MKMapItem(placemark: MKPlacemark(
                coordinate: CLLocationCoordinate2D(latitude: c.latitude, longitude: c.longitude), postalAddress: address))
            item.name = name
            return item
        }
    }

    private struct Response: Decodable { var places: [Place] = [] 
        enum CodingKeys: CodingKey { case places }
        init(from d: Decoder) throws { places = try d.container(keyedBy: CodingKeys.self).decodeIfPresent([Place].self, forKey: .places) ?? [] }
    }
    private struct Place: Decodable {
        struct Text: Decodable { let text: String }
        struct Location: Decodable { let latitude, longitude: Double }
        let displayName: Text?
        let formattedAddress: String?
        let location: Location?
    }
}
