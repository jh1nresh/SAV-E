import CoreLocation
import Foundation

/// Drawer chips that filter confirmed Map Stamps without adding park amenities.
enum SaveMapDrawerIntent: String, Hashable, CaseIterable, Identifiable {
    case wantToGo
    case visited
    case nearby

    var id: String { rawValue }

    var accessibilityIdentifier: String {
        "drawer.filter.\(rawValue)"
    }

    var systemImage: String {
        switch self {
        case .wantToGo:
            return "bookmark"
        case .visited:
            return "figure.walk"
        case .nearby:
            return "location"
        }
    }

    func chipLabel(language: AppLanguage) -> String {
        switch self {
        case .wantToGo:
            return language.localized(
                english: "Want to try",
                traditionalChinese: "想去",
                simplifiedChinese: "想去",
                japanese: "行ってみたい",
                korean: "가고 싶음"
            )
        case .visited:
            return language.localized(
                english: "Visited",
                traditionalChinese: "去過",
                simplifiedChinese: "去过",
                japanese: "訪問済み",
                korean: "방문함"
            )
        case .nearby:
            return language.localized(
                english: "Nearby",
                traditionalChinese: "附近",
                simplifiedChinese: "附近",
                japanese: "近く",
                korean: "주변"
            )
        }
    }
}

enum SaveMapIntentFilter {
    static let nearbyRadiusMeters: CLLocationDistance = 2_000

    private static func validAnchorLocation(from anchor: CLLocationCoordinate2D?) -> CLLocation? {
        guard let anchor,
              CLLocationCoordinate2DIsValid(anchor),
              anchor.latitude.isFinite,
              anchor.longitude.isFinite else {
            return nil
        }
        return CLLocation(latitude: anchor.latitude, longitude: anchor.longitude)
    }

    static func places(
        _ places: [Place],
        categories: Set<PlaceCategory>,
        intents: Set<SaveMapDrawerIntent>,
        nearbyAnchor: CLLocationCoordinate2D?
    ) -> [Place] {
        let wantsNearby = intents.contains(.nearby)
        let anchorLocation: CLLocation?
        if wantsNearby {
            guard let validAnchor = validAnchorLocation(from: nearbyAnchor) else {
                return []
            }
            anchorLocation = validAnchor
        } else {
            anchorLocation = nil
        }

        let wantToGo = intents.contains(.wantToGo)
        let visited = intents.contains(.visited)
        let hasStatusIntent = wantToGo || visited
        // 2,000m is < 0.0185 deg latitude; 0.025 deg gives generous safety margin before exact geodesic distance.
        let maxLatDelta = 0.025
        let anchorLat = anchorLocation?.coordinate.latitude ?? 0

        return places.filter { place in
            if !categories.isEmpty, !categories.contains(place.category) {
                return false
            }
            if hasStatusIntent {
                let matchesStatus = (wantToGo && place.status == .wantToGo)
                    || (visited && place.status == .visited)
                if !matchesStatus { return false }
            }
            if let anchorLocation {
                guard place.isMapKitMappable else { return false }
                let target = place.wgs84Coordinate
                guard target.latitude.isFinite, target.longitude.isFinite,
                      abs(target.latitude - anchorLat) <= maxLatDelta else {
                    return false
                }
                let distance = anchorLocation.distance(
                    from: CLLocation(latitude: target.latitude, longitude: target.longitude)
                )
                guard distance.isFinite, distance <= nearbyRadiusMeters else {
                    return false
                }
            }
            return true
        }
    }

    static func matches(
        _ place: Place,
        categories: Set<PlaceCategory>,
        intents: Set<SaveMapDrawerIntent>,
        nearbyAnchor: CLLocationCoordinate2D?
    ) -> Bool {
        if !categories.isEmpty, !categories.contains(place.category) {
            return false
        }

        let wantToGo = intents.contains(.wantToGo)
        let visited = intents.contains(.visited)
        if wantToGo || visited {
            let matchesWantToGo = wantToGo && place.status == .wantToGo
            let matchesVisited = visited && place.status == .visited
            if !matchesWantToGo && !matchesVisited {
                return false
            }
        }

        if intents.contains(.nearby) {
            guard let anchorLocation = validAnchorLocation(from: nearbyAnchor),
                  place.isMapKitMappable else { return false }
            let target = place.wgs84Coordinate
            guard target.latitude.isFinite, target.longitude.isFinite else { return false }
            let distance = anchorLocation.distance(
                from: CLLocation(latitude: target.latitude, longitude: target.longitude)
            )
            guard distance.isFinite, distance <= nearbyRadiusMeters else {
                return false
            }
        }

        return true
    }
}
