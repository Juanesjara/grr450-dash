import Foundation
import CoreLocation
import Contacts
import MapKit

/// OpenStreetMap places (keyless Photon server): partial names and every branch of a chain,
/// where Apple Maps often returns only its best match.
enum PhotonSearch {
    static func places(_ text: String, near here: CLLocationCoordinate2D?) async throws -> [MKMapItem] {
        var url = URLComponents(string: "https://photon.komoot.io/api/")!
        url.queryItems = [URLQueryItem(name: "q", value: text), URLQueryItem(name: "limit", value: "30"),
                          URLQueryItem(name: "bbox", value: "-81.8,-4.3,-66.8,13.5")]   // Colombia
        if let here {   // rounded to about 1 km: enough to rank, and not the exact position
            url.queryItems! += [URLQueryItem(name: "lat", value: String(format: "%.2f", here.latitude)),
                                URLQueryItem(name: "lon", value: String(format: "%.2f", here.longitude))]
        }
        let (data, resp) = try await URLSession.shared.data(for: URLRequest(url: url.url!, timeoutInterval: 10))
        guard (resp as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        return try parse(data, matching: text)
    }

    /// Only places in Colombia that contain every word typed (Photon also returns look-alikes).
    static func parse(_ data: Data, matching text: String) throws -> [MKMapItem] {
        let words = fold(text).split(whereSeparator: { !$0.isLetter && !$0.isNumber })
        return try JSONDecoder().decode(Response.self, from: data).features.compactMap { f in
            let p = f.properties
            guard p.countrycode == "CO", let name = p.name, f.geometry.coordinates.count == 2 else { return nil }
            let all = fold([name, p.street, p.locality, p.district, p.city, p.state].compactMap { $0 }.joined(separator: " "))
            guard words.allSatisfy({ all.contains($0) }) else { return nil }
            let address = CNMutablePostalAddress()
            address.street = [p.street, p.housenumber].compactMap { $0 }.joined(separator: " ")
            address.city = p.city ?? p.district ?? ""
            address.state = p.state ?? ""
            address.country = "Colombia"
            address.isoCountryCode = "CO"
            let c = CLLocationCoordinate2D(latitude: f.geometry.coordinates[1], longitude: f.geometry.coordinates[0])
            let item = MKMapItem(placemark: MKPlacemark(coordinate: c, postalAddress: address))
            item.name = name
            return item
        }
    }

    /// "Éxito" and "exito" are the same.
    static func fold(_ s: String) -> String {
        s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
    }

    private struct Response: Decodable { let features: [Feature] }
    private struct Feature: Decodable { let properties: Properties; let geometry: Geometry }
    private struct Geometry: Decodable { let coordinates: [Double] }
    private struct Properties: Decodable {
        let name, street, housenumber, locality, district, city, state, countrycode: String?
    }
}
