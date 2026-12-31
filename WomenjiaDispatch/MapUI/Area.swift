import MapKit
import SwiftUI

/// 地图看到哪一级。离得越近，图钉上写得越细
enum MapStop: String, CaseIterable, Identifiable {
    case block = "小区"
    case downtown = "市区"
    case district = "婺城区"
    case city = "金华市"

    var id: String { rawValue }

    /// 屏幕上下跨多少纬度，算哪一级
    init(span: Double) {
        if span > 1.0 {
            self = .city
        } else if span > 0.3 {
            self = .district
        } else if span > 0.045 {
            self = .downtown
        } else {
            self = .block
        }
    }
}

/// 地图的几个常用范围
enum Area {
    /// 整个金华市
    static let city = region(29.108, 120.004, 1.30, 1.70)
    /// 整个婺城区
    static let district = region(29.010, 119.530, 0.62, 0.56)
    /// 婺城城区，江北、江南、秋滨这一片
    static let downtown = region(29.090, 119.630, 0.12, 0.15)

    /// 地图最远只能缩到金华市，最近能看清一栋楼
    static let limits = MapCameraBounds(
        centerCoordinateBounds: city,
        minimumDistance: 120,
        maximumDistance: 420_000
    )

    static func contains(_ point: CLLocationCoordinate2D) -> Bool {
        abs(point.latitude - city.center.latitude) <= city.span.latitudeDelta / 2
            && abs(point.longitude - city.center.longitude) <= city.span.longitudeDelta / 2
    }

    /// 刚好装下这些点的范围
    static func fitting(_ points: [CLLocationCoordinate2D]) -> MKCoordinateRegion? {
        let latitudes = points.map(\.latitude)
        let longitudes = points.map(\.longitude)
        guard let south = latitudes.min(), let north = latitudes.max(),
              let west = longitudes.min(), let east = longitudes.max() else { return nil }
        return region(
            (south + north) / 2,
            (west + east) / 2,
            max(0.012, (north - south) * 1.7),
            max(0.012, (east - west) * 1.7)
        )
    }

    private static func region(_ latitude: Double, _ longitude: Double, _ height: Double, _ width: Double) -> MKCoordinateRegion {
        MKCoordinateRegion(
            center: CLLocationCoordinate2D(latitude: latitude, longitude: longitude),
            span: MKCoordinateSpan(latitudeDelta: height, longitudeDelta: width)
        )
    }
}
