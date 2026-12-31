import CoreLocation
import MapKit

struct PlaceHit: Identifiable, Hashable {
    let id = UUID()
    let name: String
    let address: String
    let latitude: Double
    let longitude: Double

    var coordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }
}

/// 在金华市范围里搜地址。用的是苹果自带的地图搜索，不用另外申请密钥。
@MainActor
enum PlaceSearch {
    static func find(_ text: String) async -> [PlaceHit] {
        let key = text.trimmed
        guard !key.isEmpty else { return [] }
        let hits = await search(key)
        if !hits.isEmpty || key.contains("金华") { return hits }
        return await search("金华市" + key)
    }

    private static func search(_ query: String) async -> [PlaceHit] {
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = query
        request.region = Area.city
        request.regionPriority = .required
        request.resultTypes = [.address, .pointOfInterest]
        guard let response = try? await MKLocalSearch(request: request).start() else { return [] }

        var hits: [PlaceHit] = []
        for item in response.mapItems {
            let point = item.location.coordinate
            guard Area.contains(point) else { continue }
            hits.append(PlaceHit(
                name: item.name ?? query,
                address: item.address?.fullAddress ?? "",
                latitude: point.latitude,
                longitude: point.longitude
            ))
        }
        return hits
    }
}
