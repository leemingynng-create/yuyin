import MapKit
import UIKit

/// 开发用，都只在带启动参数时才跑：
///   -snap 纬度,经度,宽多少米,文件名     在 Documents 里存一张深色的苹果地图
///   -plan 纬度,经度,宽多少米,文件名     存一张带经纬度格子的浅色地图（挑演示路线的点用）
///   -route 文件名 纬度,经度;纬度,经度;…  相邻两点之间按步行路线走，把整条线的坐标存成 JSON
enum SnapTool {
    static var docs: URL { FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0] }

    static func runIfAsked() {
        let a = ProcessInfo.processInfo.arguments
        if let i = a.firstIndex(of: "-snap"), i + 1 < a.count { snap(a[i + 1], grid: false) }
        if let i = a.firstIndex(of: "-plan"), i + 1 < a.count { snap(a[i + 1], grid: true) }
        if let i = a.firstIndex(of: "-route"), i + 2 < a.count { route(file: a[i + 1], points: a[i + 2]) }
    }

    private static func snap(_ arg: String, grid: Bool) {
        let p = arg.split(separator: ",").map(String.init)
        guard p.count == 4, let lat = Double(p[0]), let lon = Double(p[1]), let m = Double(p[2]) else { return }
        let o = MKMapSnapshotter.Options()
        o.region = MKCoordinateRegion(center: .init(latitude: lat, longitude: lon), latitudinalMeters: m * 1.25, longitudinalMeters: m)
        o.size = grid ? CGSize(width: 800, height: 1000) : CGSize(width: 400, height: 500)
        o.scale = 2
        o.traitCollection = UITraitCollection(userInterfaceStyle: grid ? .light : .dark)
        if !grid { o.pointOfInterestFilter = .excludingAll }
        MKMapSnapshotter(options: o).start { s, e in
            guard let s else { print("SNAP ERR", e as Any); return }
            var img = s.image
            if grid {
                img = UIGraphicsImageRenderer(size: o.size).image { _ in
                    s.image.draw(at: .zero)
                    let step = m > 6000 ? 0.01 : m > 2500 ? 0.004 : 0.002
                    let attr: [NSAttributedString.Key: Any] = [.font: UIFont.boldSystemFont(ofSize: 13), .foregroundColor: UIColor.red, .backgroundColor: UIColor.white.withAlphaComponent(0.8)]
                    UIColor.red.withAlphaComponent(0.55).setStroke()
                    var la = (lat - 0.05 / step * step).rounded(toPlaces: 3, step: step)
                    while la < lat + 0.05 {
                        let y = s.point(for: .init(latitude: la, longitude: lon)).y
                        if y > 0 && y < o.size.height {
                            let b = UIBezierPath(); b.move(to: .init(x: 0, y: y)); b.addLine(to: .init(x: o.size.width, y: y)); b.lineWidth = 1; b.stroke()
                            (String(format: "%.3f", la) as NSString).draw(at: .init(x: 2, y: y - 8), withAttributes: attr)
                        }
                        la += step
                    }
                    var lo = (lon - 0.05 / step * step).rounded(toPlaces: 3, step: step)
                    while lo < lon + 0.05 {
                        let x = s.point(for: .init(latitude: lat, longitude: lo)).x
                        if x > 0 && x < o.size.width {
                            let b = UIBezierPath(); b.move(to: .init(x: x, y: 0)); b.addLine(to: .init(x: x, y: o.size.height)); b.lineWidth = 1; b.stroke()
                            (String(format: "%.3f", lo) as NSString).draw(at: .init(x: x + 2, y: 2), withAttributes: attr)
                        }
                        lo += step
                    }
                }
            }
            let url = docs.appendingPathComponent(p[3])
            if let d = img.pngData() { try? d.write(to: url); print("SNAP OK", url.path) }
        }
    }

    private static func route(file: String, points: String) {
        let pts: [CLLocationCoordinate2D] = points.split(separator: ";").compactMap {
            let v = $0.split(separator: ",").compactMap { Double($0) }
            return v.count == 2 ? .init(latitude: v[0], longitude: v[1]) : nil
        }
        guard pts.count > 1 else { return }
        Task {
            var out: [[[Double]]] = [], note: [String] = []
            for i in 0..<(pts.count - 1) {
                let r = MKDirections.Request()
                r.source = MKMapItem(placemark: MKPlacemark(coordinate: pts[i]))
                r.destination = MKMapItem(placemark: MKPlacemark(coordinate: pts[i + 1]))
                r.transportType = .walking
                do {
                    let resp = try await MKDirections(request: r).calculate()
                    guard let rt = resp.routes.first else { throw NSError(domain: "no route", code: 0) }
                    var cs = [CLLocationCoordinate2D](repeating: .init(), count: rt.polyline.pointCount)
                    rt.polyline.getCoordinates(&cs, range: NSRange(location: 0, length: cs.count))
                    out.append(cs.map { [($0.latitude * 1e6).rounded() / 1e6, ($0.longitude * 1e6).rounded() / 1e6] })
                    note.append("leg \(i): \(Int(rt.distance)) m, \(cs.count) pts")
                } catch {
                    out.append([[pts[i].latitude, pts[i].longitude], [pts[i + 1].latitude, pts[i + 1].longitude]])
                    note.append("leg \(i): FAILED \(error.localizedDescription)")
                }
            }
            let obj: [String: Any] = ["legs": out, "note": note]
            if let d = try? JSONSerialization.data(withJSONObject: obj) { try? d.write(to: docs.appendingPathComponent(file)) }
            print("ROUTE", file, note)
        }
    }
}

private extension Double {
    func rounded(toPlaces: Int, step: Double) -> Double { (self / step).rounded() * step }
}
