#if DEBUG && SAVVY_MAIN_APP && SAVVY_DATE_PLAN_PHONE_PREVIEW
import SceneKit
import SwiftUI
import UIKit

// MARK: - Fabric Map Pin Model

struct SavvyFabricPin: Identifiable, Equatable, Sendable {
    let id: String
    let placeID: UUID?
    let name: String
    let subtitle: String
    let description: String
    let u: CGFloat
    let v: CGFloat
    let labelOnLeft: Bool

    static func fromPlaces(_ places: [Place]) -> [SavvyFabricPin] {
        let located = places.filter { $0.latitude != nil && $0.longitude != nil }
        guard !located.isEmpty else { return fallbackTaipei }

        let lats = located.compactMap(\.latitude)
        let lons = located.compactMap(\.longitude)
        let minLat = (lats.min() ?? 25.02) - 0.008
        let maxLat = (lats.max() ?? 25.06) + 0.008
        let minLon = (lons.min() ?? 121.51) - 0.010
        let maxLon = (lons.max() ?? 121.57) + 0.010
        let spanLat = max(0.012, maxLat - minLat)
        let spanLon = max(0.015, maxLon - minLon)

        return located.prefix(12).enumerated().map { idx, place in
            let lat = place.latitude ?? 25.04
            let lon = place.longitude ?? 121.54
            let u = min(0.84, max(0.16, CGFloat((lon - minLon) / spanLon)))
            let v = min(0.80, max(0.18, CGFloat(1.0 - (lat - minLat) / spanLat)))
            return SavvyFabricPin(
                id: place.id.uuidString,
                placeID: place.id,
                name: place.name.isEmpty ? "Saved place" : place.name,
                subtitle: place.address ?? "Saved in Savvy",
                description: "\(place.category.displayName(language: .english)) · Tap to open details and directions.",
                u: u,
                v: v,
                labelOnLeft: u > 0.65 || idx % 3 == 2
            )
        }
    }

    static let fallbackTaipei: [SavvyFabricPin] = [
        SavvyFabricPin(id: "dtf", placeID: nil, name: "Din Tai Fung", subtitle: "Yongkang St · 0.0 km", description: "Steamed dumplings and tea before walking east.", u: 0.34, v: 0.52, labelOnLeft: false),
        SavvyFabricPin(id: "qingtian", placeID: nil, name: "Qingtian 76", subtitle: "Qingtian St · 0.8 km", description: "Quiet Japanese-era wooden house shaded by banyan trees.", u: 0.48, v: 0.62, labelOnLeft: false),
        SavvyFabricPin(id: "chifeng", placeID: nil, name: "Chifeng St", subtitle: "Datong · 3.4 km", description: "Independent bookshops, coffee roasters, and vintage lanes.", u: 0.28, v: 0.28, labelOnLeft: true),
        SavvyFabricPin(id: "songshan", placeID: nil, name: "Songshan Park", subtitle: "Xinyi · 4.9 km", description: "Tobacco factory courtyard & evening design walk.", u: 0.72, v: 0.44, labelOnLeft: false),
    ]
}

// MARK: - Woven Plum-Indigo Fabric Textures (SaveBrandUI Palette)

private enum SavvyFabricTextures {
    static let size = CGSize(width: 1536, height: 1024)

    // Savvy BrandUI + Sakuga palette
    private static let plumBase = UIColor(red: 0.137, green: 0.094, blue: 0.208, alpha: 1)    // #231835
    private static let deepPlum = UIColor(red: 0.102, green: 0.067, blue: 0.161, alpha: 1)    // #1A1129
    private static let surface = UIColor(red: 1.000, green: 0.980, blue: 0.992, alpha: 1)     // #FFFAFD
    private static let lavender = UIColor(red: 0.518, green: 0.506, blue: 0.961, alpha: 1)    // #8481F5
    private static let softPink = UIColor(red: 0.988, green: 0.867, blue: 0.918, alpha: 1)    // #FCDDEA

    static func drawWovenBase(in ctx: CGContext, rect: CGRect, base: UIColor) {
        ctx.setFillColor(base.cgColor)
        ctx.fill(rect)

        ctx.saveGState()
        let step: CGFloat = 6
        var y: CGFloat = 0
        while y < rect.height {
            let light = Int(y) % 12 == 0
            ctx.setFillColor(light ? lavender.withAlphaComponent(0.05).cgColor : UIColor.black.withAlphaComponent(0.14).cgColor)
            ctx.fill(CGRect(x: 0, y: y, width: rect.width, height: 1.5))
            y += step
        }
        var x: CGFloat = 0
        while x < rect.width {
            let light = Int(x) % 12 == 0
            ctx.setFillColor(light ? softPink.withAlphaComponent(0.035).cgColor : UIColor.black.withAlphaComponent(0.11).cgColor)
            ctx.fill(CGRect(x: x, y: 0, width: 1.5, height: rect.height))
            x += step
        }
        ctx.restoreGState()
    }

    static func makeFrontTexture(pins: [SavvyFabricPin], title: String) -> UIImage {
        let renderer = UIGraphicsImageRenderer(size: size)
        return renderer.image { rctx in
            let ctx = rctx.cgContext
            let w = size.width
            let h = size.height
            drawWovenBase(in: ctx, rect: CGRect(origin: .zero, size: size), base: plumBase)

            // 3x2 fold creases
            ctx.saveGState()
            ctx.setStrokeColor(lavender.withAlphaComponent(0.12).cgColor)
            ctx.setLineWidth(1.5)
            for ux in [CGFloat(1) / 3, CGFloat(2) / 3] {
                ctx.move(to: CGPoint(x: ux * w, y: 0))
                ctx.addLine(to: CGPoint(x: ux * w, y: h))
            }
            ctx.move(to: CGPoint(x: 0, y: h * 0.5))
            ctx.addLine(to: CGPoint(x: w, y: h * 0.5))
            ctx.strokePath()
            ctx.restoreGState()

            // Halftone dot-matrix terrain clustered around saved pins
            let step: CGFloat = 11
            var py: CGFloat = 28
            while py < h - 28 {
                var px: CGFloat = 28
                while px < w - 28 {
                    let u = px / w
                    let v = py / h
                    var density: CGFloat = 0.08
                    for pin in pins {
                        let d = hypot((u - pin.u) * 1.4, v - pin.v)
                        if d < 0.24 {
                            let t = 1 - d / 0.24
                            density += t * t * 0.72
                        }
                    }
                    let hash = sin(px * 12.9898 + py * 78.233) * 43758.5453
                    let noise = hash - floor(hash)
                    if density >= 0.16 || noise >= 0.58 {
                        let r = min(2.8, 0.8 + density * 2.0)
                        let alpha = min(0.55, 0.10 + density * 0.42)
                        ctx.setFillColor(lavender.withAlphaComponent(alpha).cgColor)
                        ctx.fillEllipse(in: CGRect(x: px - r, y: py - r, width: r * 2, height: r * 2))
                    }
                    px += step
                }
                py += step
            }

            // Soft contour rings around clusters
            ctx.saveGState()
            ctx.setStrokeColor(softPink.withAlphaComponent(0.16).cgColor)
            ctx.setLineWidth(1.4)
            for pin in pins.prefix(4) {
                ctx.strokeEllipse(in: CGRect(x: pin.u * w - 68, y: pin.v * h - 48, width: 136, height: 96))
            }
            ctx.restoreGState()

            // Dashed Lavender-Pink Walking Route connecting saved pins
            if pins.count >= 2 {
                ctx.saveGState()
                ctx.setStrokeColor(softPink.withAlphaComponent(0.88).cgColor)
                ctx.setLineWidth(2.6)
                ctx.setLineDash(phase: 0, lengths: [7, 7])
                ctx.setLineCap(.round)
                for (i, pin) in pins.enumerated() {
                    let gp = CGPoint(x: pin.u * w, y: pin.v * h)
                    if i == 0 {
                        ctx.move(to: gp)
                    } else {
                        let prev = pins[i - 1]
                        let cx = (prev.u + pin.u) * 0.5 * w + (i % 2 == 0 ? -16 : 16)
                        let cy = (prev.v + pin.v) * 0.5 * h + 10
                        ctx.addQuadCurve(to: gp, control: CGPoint(x: cx, y: cy))
                    }
                }
                ctx.strokePath()
                ctx.restoreGState()
            }

            // Landmarks & Labels
            let labelAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 18, weight: .semibold),
                .foregroundColor: surface,
            ]
            for pin in pins {
                let x = pin.u * w
                let y = pin.v * h
                ctx.setFillColor(surface.cgColor)
                ctx.fillEllipse(in: CGRect(x: x - 5.5, y: y - 5.5, width: 11, height: 11))
                ctx.setStrokeColor(lavender.cgColor)
                ctx.setLineWidth(2)
                ctx.strokeEllipse(in: CGRect(x: x - 5.5, y: y - 5.5, width: 11, height: 11))

                let ns = pin.name as NSString
                let sz = ns.size(withAttributes: labelAttrs)
                let lx = pin.labelOnLeft ? x - 12 - sz.width : x + 12
                ns.draw(at: CGPoint(x: lx, y: y - sz.height * 0.5), withAttributes: labelAttrs)
            }

            // Top-right North Arrow
            let nx = w - 64
            let ny: CGFloat = 62
            ctx.setFillColor(softPink.withAlphaComponent(0.85).cgColor)
            ctx.move(to: CGPoint(x: nx, y: ny - 16))
            ctx.addLine(to: CGPoint(x: nx - 5.5, y: ny + 2))
            ctx.addLine(to: CGPoint(x: nx, y: ny - 3))
            ctx.addLine(to: CGPoint(x: nx + 5.5, y: ny + 2))
            ctx.closePath()
            ctx.fillPath()
            ("N" as NSString).draw(
                at: CGPoint(x: nx - 5, y: ny + 8),
                withAttributes: [.font: UIFont.systemFont(ofSize: 14, weight: .bold), .foregroundColor: softPink.withAlphaComponent(0.85)]
            )

            // Bottom-left Title & Scale Bar
            let lx: CGFloat = 56
            let ly = h - 104
            (title as NSString).draw(
                at: CGPoint(x: lx, y: ly),
                withAttributes: [.font: UIFont.systemFont(ofSize: 26, weight: .bold), .foregroundColor: surface]
            )
            ("\(pins.count) saved places · Savvy Fabric Map" as NSString).draw(
                at: CGPoint(x: lx, y: ly + 32),
                withAttributes: [.font: UIFont.systemFont(ofSize: 16, weight: .medium), .foregroundColor: softPink.withAlphaComponent(0.75)]
            )
        }
    }

    static func makeBackTexture(pins: [SavvyFabricPin], title: String) -> UIImage {
        let renderer = UIGraphicsImageRenderer(size: size)
        return renderer.image { rctx in
            let ctx = rctx.cgContext
            let w = size.width
            let h = size.height
            let colW = w / 3
            let rowH = h / 2

            drawWovenBase(in: ctx, rect: CGRect(origin: .zero, size: size), base: deepPlum)

            ctx.setStrokeColor(lavender.withAlphaComponent(0.14).cgColor)
            ctx.setLineWidth(1.5)
            ctx.move(to: CGPoint(x: colW, y: 0)); ctx.addLine(to: CGPoint(x: colW, y: h))
            ctx.move(to: CGPoint(x: colW * 2, y: 0)); ctx.addLine(to: CGPoint(x: colW * 2, y: h))
            ctx.move(to: CGPoint(x: 0, y: rowH)); ctx.addLine(to: CGPoint(x: w, y: rowH))
            ctx.strokePath()

            // Top-center Cover Panel (rotated 180deg so it reads upright when folded forward)
            ctx.saveGState()
            ctx.translateBy(x: colW * 1.5, y: rowH * 0.5)
            ctx.rotate(by: .pi)
            for pin in pins {
                let px = (pin.u - 0.5) * colW * 0.65
                let py = (pin.v - 0.5) * rowH * 0.50 - 24
                ctx.setFillColor(softPink.withAlphaComponent(0.85).cgColor)
                ctx.fillEllipse(in: CGRect(x: px - 4, y: py - 4, width: 8, height: 8))
            }
            (title as NSString).draw(
                at: CGPoint(x: -colW * 0.38, y: rowH * 0.16),
                withAttributes: [.font: UIFont.systemFont(ofSize: 26, weight: .bold), .foregroundColor: surface]
            )
            ("Fabric Map · \(pins.count) Saved" as NSString).draw(
                at: CGPoint(x: -colW * 0.38, y: rowH * 0.27),
                withAttributes: [.font: UIFont.systemFont(ofSize: 16, weight: .medium), .foregroundColor: softPink.withAlphaComponent(0.75)]
            )
            ctx.restoreGState()

            // Left Column: Key + Route Summary
            let headAttrs: [NSAttributedString.Key: Any] = [.font: UIFont.systemFont(ofSize: 20, weight: .bold), .foregroundColor: surface]
            let bodyAttrs: [NSAttributedString.Key: Any] = [.font: UIFont.systemFont(ofSize: 16, weight: .medium), .foregroundColor: softPink.withAlphaComponent(0.82)]
            let lx: CGFloat = 56
            ("Key" as NSString).draw(at: CGPoint(x: lx, y: 74), withAttributes: headAttrs)
            for (i, label) in ["Walking route", "Saved place", "Cluster density", "Folded pocket"].enumerated() {
                let ky = 122 + CGFloat(i) * 42
                ctx.setFillColor(i == 0 ? softPink.cgColor : lavender.cgColor)
                ctx.fillEllipse(in: CGRect(x: lx + 8, y: ky + 5, width: 8, height: 8))
                (label as NSString).draw(at: CGPoint(x: lx + 34, y: ky), withAttributes: bodyAttrs)
            }
            ("Savvy Pocket" as NSString).draw(at: CGPoint(x: lx, y: rowH + 74), withAttributes: headAttrs)
            ("Your saved places woven into a foldable pocket map. Peel any corner to inspect." as NSString).draw(
                in: CGRect(x: lx, y: rowH + 114, width: colW - 80, height: 180),
                withAttributes: bodyAttrs
            )

            // Right Column: Saved Highlights
            let rx = colW * 2 + 52
            ("Saved stops" as NSString).draw(at: CGPoint(x: rx, y: 74), withAttributes: headAttrs)
            for (i, pin) in pins.prefix(5).enumerated() {
                ("• \(pin.name)" as NSString).draw(at: CGPoint(x: rx, y: 122 + CGFloat(i) * 34), withAttributes: bodyAttrs)
            }
        }
    }
}

// MARK: - SceneKit 3D Cloth Coordinator

@MainActor
private final class SavvyClothCoordinator: NSObject, SCNSceneRendererDelegate, UIGestureRecognizerDelegate {
    private let sheetW: Float = 3.0
    private let sheetH: Float = 2.0
    private let segX = 64
    private let segY = 44

    let scene = SCNScene()
    let cameraNode = SCNNode()
    let clothNode = SCNNode()
    private var frontNode = SCNNode()
    private var backNode = SCNNode()

    private var baseUVs: [CGPoint] = []
    private var vertices: [SCNVector3] = []
    private var normals: [SCNVector3] = []
    private var indices: [Int32] = []

    var targetUnfold: Double = 0
    private var currentUnfold: Double = 0
    private var unfoldVelocity: Double = 0
    private var lastUpdateTime: TimeInterval?

    var targetPeel: Double = 0
    private var currentPeel: Double = 0
    var peelCornerU: Float = 1
    var peelCornerV: Float = 0
    var peelAngle: Float = .pi * 0.75

    struct Ripple {
        let u: Float
        let v: Float
        let start: CFTimeInterval
        let strength: Float
    }
    var ripples: [Ripple] = []

    var pins: [SavvyFabricPin] = []
    var selectedPin: SavvyFabricPin?
    var viewportSize: CGSize = CGSize(width: 360, height: 280)
    private var lastReportedPinPos: CGPoint = .zero
    private var lastReportedPinVisible = false

    var onPinScreenUpdate: ((CGPoint, Bool) -> Void)?
    var onToggleUnfold: (() -> Void)?
    var onSelectPin: ((SavvyFabricPin, CGPoint) -> Void)?
    var onDismissPopover: (() -> Void)?
    var onPeelRelease: ((CGPoint) -> Void)?

    weak var scnView: SCNView?
    private var materials: (SCNMaterial, SCNMaterial)?

    init(pins: [SavvyFabricPin], title: String) {
        self.pins = pins
        self.selectedPin = pins.first
        super.init()
        setupScene()
        buildClothBuffers()
        rebuildMaterials(pins: pins, title: title)
        updateMeshGeometry(time: 0)
    }

    func rebuildMaterials(pins: [SavvyFabricPin], title: String) {
        self.pins = pins
        let frontMat = SCNMaterial()
        frontMat.diffuse.contents = SavvyFabricTextures.makeFrontTexture(pins: pins, title: title)
        frontMat.roughness.contents = 0.88
        frontMat.lightingModel = .physicallyBased
        frontMat.isDoubleSided = false

        let backMat = SCNMaterial()
        backMat.diffuse.contents = SavvyFabricTextures.makeBackTexture(pins: pins, title: title)
        backMat.roughness.contents = 0.90
        backMat.lightingModel = .physicallyBased
        backMat.isDoubleSided = false
        backMat.cullMode = .front

        materials = (frontMat, backMat)
    }

    private func setupScene() {
        let camera = SCNCamera()
        camera.fieldOfView = 34
        camera.zNear = 0.1
        camera.zFar = 50
        cameraNode.camera = camera
        cameraNode.position = SCNVector3(0, 0, 5.4)
        scene.rootNode.addChildNode(cameraNode)

        let ambient = SCNLight()
        ambient.type = .ambient
        ambient.intensity = 560
        let ambNode = SCNNode()
        ambNode.light = ambient
        scene.rootNode.addChildNode(ambNode)

        let key = SCNLight()
        key.type = .directional
        key.intensity = 960
        let keyNode = SCNNode()
        keyNode.light = key
        keyNode.position = SCNVector3(-2.5, 3.0, 4.0)
        keyNode.look(at: SCNVector3Zero)
        scene.rootNode.addChildNode(keyNode)

        let rim = SCNLight()
        rim.type = .directional
        rim.intensity = 460
        let rimNode = SCNNode()
        rimNode.light = rim
        rimNode.position = SCNVector3(2.5, -2.0, 2.5)
        rimNode.look(at: SCNVector3Zero)
        scene.rootNode.addChildNode(rimNode)

        scene.rootNode.addChildNode(clothNode)
    }

    private func buildClothBuffers() {
        let cols = segX + 1
        let rows = segY + 1
        baseUVs.reserveCapacity(cols * rows)
        vertices = Array(repeating: SCNVector3Zero, count: cols * rows)
        normals = Array(repeating: SCNVector3(0, 0, 1), count: cols * rows)

        for y in 0...segY {
            let v = CGFloat(y) / CGFloat(segY)
            for x in 0...segX {
                baseUVs.append(CGPoint(x: CGFloat(x) / CGFloat(segX), y: v))
            }
        }
        for y in 0..<segY {
            for x in 0..<segX {
                let a = Int32(y * cols + x)
                let b = a + 1
                let c = a + Int32(cols)
                let d = c + 1
                indices.append(contentsOf: [a, b, d, a, d, c])
            }
        }
    }

    private func smoothstep(_ e0: Float, _ e1: Float, _ x: Float) -> Float {
        let t = min(1, max(0, (x - e0) / (e1 - e0)))
        return t * t * (3 - 2 * t)
    }

    private func updateMeshGeometry(time: CFTimeInterval) {
        let fold = Float(1 - min(1, max(0, currentUnfold)))
        let foldH = smoothstep(0.0, 0.62, fold)
        let foldV = smoothstep(0.35, 1.0, fold)
        let thirdW = sheetW / 3
        let halfH = sheetH / 2
        let packetOffsetY = foldV * (halfH * 0.5)
        let flatWeight = 1 - fold * 0.85

        for i in baseUVs.indices {
            let u = Float(baseUVs[i].x)
            let v = Float(baseUVs[i].y)
            var x = (u - 0.5) * sheetW
            var y = (v - 0.5) * sheetH
            var z: Float = 0

            if flatWeight > 0.01 {
                z += sin(u * .pi * 2 + Float(time) * 1.1) * cos(v * .pi * 1.5 + Float(time) * 0.85) * 0.008 * flatWeight
                for rp in ripples {
                    let age = Float(time - rp.start)
                    if age > 0 && age < 2.2 {
                        let dist = hypot((u - rp.u) * 1.5, v - rp.v)
                        let wf = age * 1.35
                        let band = exp(-pow((dist - wf) * 4.5, 2))
                        let decay = exp(-age * 2.1)
                        z += sin((dist - wf) * 22) * band * decay * rp.strength * flatWeight
                    }
                }
            }

            let peelAmt = Float(currentPeel)
            if peelAmt > 0.001 && currentUnfold > 0.85 {
                let cx = (peelCornerU - 0.5) * sheetW
                let cy = (peelCornerV - 0.5) * sheetH
                let dirX = cos(peelAngle)
                let dirY = sin(peelAngle)
                let proj = (x - cx) * dirX + (y - cy) * dirY
                let reach = peelAmt * 1.45
                if proj < reach {
                    let distPast = reach - proj
                    let radius: Float = 0.22 + (1 - peelAmt) * 0.08
                    let theta = distPast / radius
                    let creaseX = cx + dirX * reach
                    let creaseY = cy + dirY * reach
                    let perpX = x - creaseX - (proj - reach) * dirX
                    let perpY = y - creaseY - (proj - reach) * dirY
                    if theta <= .pi {
                        x = creaseX + perpX - dirX * (radius * sin(theta))
                        y = creaseY + perpY - dirY * (radius * sin(theta))
                        z += radius * (1 - cos(theta))
                    } else {
                        let extra = distPast - .pi * radius
                        x = creaseX + perpX + dirX * extra
                        y = creaseY + perpY + dirY * extra
                        z += radius * 2.0 + extra * 0.08
                    }
                }
            }

            if foldH > 0.0001 {
                let hingeR: Float = 0.032
                if u < 1.0 / 3.0 {
                    let pivotX = -thirdW * 0.5
                    let bendT = smoothstep(0, 0.06, pivotX - x)
                    let a = -.pi * foldH * bendT
                    let dx = x - pivotX
                    let dz = z - (-hingeR * foldH)
                    x = pivotX + dx * cos(a) - dz * sin(a)
                    z = (-hingeR * foldH) + dx * sin(a) + dz * cos(a)
                } else if u > 2.0 / 3.0 {
                    let pivotX = thirdW * 0.5
                    let bendT = smoothstep(0, 0.06, x - pivotX)
                    let a = .pi * foldH * bendT
                    let dx = x - pivotX
                    let dz = z - (-hingeR * foldH)
                    x = pivotX + dx * cos(a) - dz * sin(a)
                    z = (-hingeR * foldH) + dx * sin(a) + dz * cos(a)
                }
            }

            if foldV > 0.0001 && v > 0.5 {
                let hingeR: Float = 0.036
                let bendT = smoothstep(0, 0.07, y)
                let a = .pi * foldV * bendT
                let dy = y
                let dz = z - hingeR * foldV
                y = dy * cos(a) - dz * sin(a)
                z = hingeR * foldV + dy * sin(a) + dz * cos(a) + 0.012 * foldV
            }

            if foldH > 0.0001 {
                if u < 1.0 / 3.0 { z -= 0.16 * foldH }
                else if u > 2.0 / 3.0 { z -= 0.22 * foldH }
                else if v > 0.5 { z += 0.03 * foldV }
            }

            y += packetOffsetY
            vertices[i] = SCNVector3(x, y, z)
        }

        let cols = segX + 1
        for row in 0...segY {
            for col in 0...segX {
                let idx = row * cols + col
                let l = vertices[row * cols + max(0, col - 1)]
                let r = vertices[row * cols + min(segX, col + 1)]
                let d = vertices[max(0, row - 1) * cols + col]
                let u = vertices[min(segY, row + 1) * cols + col]
                let vx = SCNVector3(r.x - l.x, r.y - l.y, r.z - l.z)
                let vy = SCNVector3(u.x - d.x, u.y - d.y, u.z - d.z)
                let nx = vx.y * vy.z - vx.z * vy.y
                let ny = vx.z * vy.x - vx.x * vy.z
                let nz = vx.x * vy.y - vx.y * vy.x
                let len = max(1e-5, sqrt(nx * nx + ny * ny + nz * nz))
                normals[idx] = SCNVector3(nx / len, ny / len, nz / len)
            }
        }

        let vSrc = SCNGeometrySource(vertices: vertices)
        let nSrc = SCNGeometrySource(normals: normals)
        let uvFront = SCNGeometrySource(textureCoordinates: baseUVs.map { CGPoint(x: $0.x, y: 1 - $0.y) })
        let uvBack = SCNGeometrySource(textureCoordinates: baseUVs.map { CGPoint(x: 1 - $0.x, y: 1 - $0.y) })
        let elem = SCNGeometryElement(indices: indices, primitiveType: .triangles)

        let frontGeo = SCNGeometry(sources: [vSrc, nSrc, uvFront], elements: [elem])
        let backGeo = SCNGeometry(sources: [vSrc, nSrc, uvBack], elements: [elem])
        if let materials {
            frontGeo.materials = [materials.0]
            backGeo.materials = [materials.1]
        }
        frontNode.geometry = frontGeo
        backNode.geometry = backGeo
        if frontNode.parent == nil {
            clothNode.addChildNode(frontNode)
            clothNode.addChildNode(backNode)
        }
    }

    nonisolated func renderer(_ renderer: SCNSceneRenderer, updateAtTime time: TimeInterval) {
        Task { @MainActor [weak self] in
            self?.stepFrame(time: time)
        }
    }

    private func stepFrame(time: TimeInterval) {
        let dt: Double
        if let last = lastUpdateTime {
            dt = min(0.05, max(0.001, time - last))
        } else {
            dt = 1.0 / 60.0
        }
        lastUpdateTime = time

        // Deliberate, unhurried Sakuga spring (~1.3s fold/unfold)
        let stiffness = 42.0
        let damping = 12.2
        let force = -stiffness * (currentUnfold - targetUnfold) - damping * unfoldVelocity
        unfoldVelocity += force * dt
        currentUnfold += unfoldVelocity * dt

        currentPeel += (targetPeel - currentPeel) * min(1, dt * 13.0)

        let foldTilt = Float(1 - min(1, max(0, currentUnfold)))
        clothNode.eulerAngles = SCNVector3(
            cos(Float(time) * 0.5) * 0.025 * foldTilt,
            sin(Float(time) * 0.7) * 0.04 * foldTilt,
            0
        )

        if viewportSize.width > 0 && viewportSize.height > 0 {
            let aspect = Float(viewportSize.width / viewportSize.height)
            let halfFovRad = Float(17.0 * .pi / 180.0)
            let fitW = (sheetW * 1.12) / (2 * tan(halfFovRad) * aspect)
            let fitH = (sheetH * 1.30) / (2 * tan(halfFovRad))
            cameraNode.position.z = max(4.8, fitW, fitH)
        }

        updateMeshGeometry(time: time)

        if let lm = selectedPin, currentUnfold > 0.92, let view = scnView {
            let col = Int(round(lm.u * CGFloat(segX)))
            let row = Int(round((1 - lm.v) * CGFloat(segY)))
            let idx = row * (segX + 1) + col
            if idx >= 0 && idx < vertices.count {
                let worldPos = clothNode.convertPosition(vertices[idx], to: nil)
                let projected = view.projectPoint(worldPos)
                let pt = CGPoint(x: CGFloat(projected.x), y: CGFloat(projected.y))
                if !lastReportedPinVisible || hypot(pt.x - lastReportedPinPos.x, pt.y - lastReportedPinPos.y) > 0.5 {
                    lastReportedPinPos = pt
                    lastReportedPinVisible = true
                    onPinScreenUpdate?(pt, true)
                }
            }
        } else if lastReportedPinVisible {
            lastReportedPinVisible = false
            onPinScreenUpdate?(.zero, false)
        }
    }

    // MARK: - Gestures

    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard let pan = gestureRecognizer as? UIPanGestureRecognizer, let view = scnView else { return true }
        guard currentUnfold > 0.9 else { return false }
        let pt = pan.location(in: view)
        let hits = view.hitTest(pt, options: nil)
        guard let hit = hits.first else { return false }
        let local = clothNode.convertPosition(hit.localCoordinates, from: hit.node)
        let u = Float(local.x / sheetW + 0.5)
        let v = Float(local.y / sheetH + 0.5)
        let corners: [(Float, Float)] = [(1, 0), (0, 0), (1, 1), (0, 1)]
        return corners.contains { hypot((u - $0.0) * 1.35, v - $0.1) < 0.30 }
    }

    @objc func handleTap(_ gesture: UITapGestureRecognizer) {
        guard let view = scnView else { return }
        let pt = gesture.location(in: view)
        let hits = view.hitTest(pt, options: [.searchMode: SCNHitTestSearchMode.closest.rawValue])
        guard let hit = hits.first else {
            onDismissPopover?()
            return
        }

        if targetUnfold < 0.5 {
            onToggleUnfold?()
            return
        }

        let local = clothNode.convertPosition(hit.localCoordinates, from: hit.node)
        let u = CGFloat(local.x / sheetW + 0.5)
        let v = CGFloat(1.0 - (local.y / sheetH + 0.5))

        var best: SavvyFabricPin?
        var bestDist: CGFloat = 0.08
        for pin in pins {
            let d = hypot((pin.u - u) * 1.4, pin.v - v)
            if d < bestDist {
                bestDist = d
                best = pin
            }
        }

        if let pin = best {
            ripples.append(Ripple(u: Float(pin.u), v: Float(1 - pin.v), start: CACurrentMediaTime(), strength: 0.025))
            onSelectPin?(pin, pt)
        } else {
            onDismissPopover?()
        }
    }

    private var panStartPt: CGPoint = .zero
    private var isPeeling = false

    @objc func handlePan(_ gesture: UIPanGestureRecognizer) {
        guard let view = scnView, currentUnfold > 0.9 else { return }
        let pt = gesture.location(in: view)
        switch gesture.state {
        case .began:
            let hits = view.hitTest(pt, options: nil)
            guard let hit = hits.first else { return }
            let local = clothNode.convertPosition(hit.localCoordinates, from: hit.node)
            let u = Float(local.x / sheetW + 0.5)
            let v = Float(local.y / sheetH + 0.5)
            let corners: [(Float, Float, Float)] = [(1, 0, .pi * 0.75), (0, 0, .pi * 0.25), (1, 1, -.pi * 0.75), (0, 1, -.pi * 0.25)]
            for (cu, cv, ang) in corners where hypot((u - cu) * 1.35, v - cv) < 0.30 {
                isPeeling = true
                peelCornerU = cu
                peelCornerV = cv
                peelAngle = ang
                panStartPt = pt
                targetPeel = 0.22
                break
            }
        case .changed:
            guard isPeeling else { return }
            let dx = Float(pt.x - panStartPt.x)
            let dy = Float(pt.y - panStartPt.y)
            let inwardX = peelCornerU == 1 ? -dx : dx
            let inwardY = peelCornerV == 0 ? -dy : dy
            targetPeel = min(0.95, max(0.12, Double(inwardX + inwardY) / Double(view.bounds.width * 0.42)))
        case .ended, .cancelled:
            if isPeeling {
                isPeeling = false
                targetPeel = 0
                ripples.append(Ripple(u: peelCornerU, v: peelCornerV, start: CACurrentMediaTime(), strength: 0.032))
                onPeelRelease?(pt)
            }
        default:
            break
        }
    }
}

private struct SavvyFabricSceneView: UIViewRepresentable {
    let coordinator: SavvyClothCoordinator

    func makeCoordinator() -> SavvyClothCoordinator { coordinator }

    func makeUIView(context: Context) -> SCNView {
        let view = SCNView()
        view.scene = coordinator.scene
        view.backgroundColor = .clear
        view.isOpaque = false
        view.allowsCameraControl = false
        view.antialiasingMode = .multisampling4X
        view.delegate = coordinator
        view.isPlaying = true
        coordinator.scnView = view

        let tap = UITapGestureRecognizer(target: coordinator, action: #selector(SavvyClothCoordinator.handleTap(_:)))
        let pan = UIPanGestureRecognizer(target: coordinator, action: #selector(SavvyClothCoordinator.handlePan(_:)))
        pan.delegate = coordinator
        view.addGestureRecognizer(tap)
        view.addGestureRecognizer(pan)
        return view
    }

    func updateUIView(_ uiView: SCNView, context: Context) {}
}

// MARK: - SwiftUI Fabric Map View (Embedded in Saved Screen & Fullscreen)

@MainActor
struct SavvyFabricMapView: View {
    let places: [Place]
    var embedded: Bool = false
    var showsCloseButton: Bool = false
    var autoUnfold: Bool = false
    var onOpenPlace: ((Place) -> Void)? = nil
    var onExpand: (() -> Void)? = nil

    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.appLanguageSettings) private var language

    @State private var isUnfolded = false
    @State private var selectedPin: SavvyFabricPin?
    @State private var showPopover = false
    @State private var pinScreenPos: CGPoint = .zero
    @State private var pinVisible = false
    @State private var pinScale: CGFloat = 1.0
    @State private var coordinator: SavvyClothCoordinator?

    private var resolvedPins: [SavvyFabricPin] { SavvyFabricPin.fromPlaces(places) }

    private func copy(_ en: String, _ zh: String) -> String {
        language.localized(english: en, traditionalChinese: zh)
    }

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            ZStack {
                Color(hex: "160E22").ignoresSafeArea()

                if let coordinator {
                    SavvyFabricSceneView(coordinator: coordinator)
                        .ignoresSafeArea()
                        .onChange(of: size) { _, newSize in
                            coordinator.viewportSize = newSize
                        }
                }

                // Projected Pin + Cel-Shaded Sakuga Popover
                if pinVisible, let pin = selectedPin {
                    let flipDown = embedded && pinScreenPos.y < size.height * 0.45
                    ZStack(alignment: flipDown ? .top : .bottom) {
                        if showPopover {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(pin.name)
                                    .font(.system(size: 14, weight: .bold, design: .rounded))
                                    .foregroundStyle(SaveBrandUI.ink)
                                Text(pin.subtitle)
                                    .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                                    .foregroundStyle(SaveBrandUI.brand)
                                Text(pin.description)
                                    .font(.system(size: 12, design: .rounded))
                                    .foregroundStyle(SaveBrandUI.muted)
                                    .lineLimit(2)
                                if let placeID = pin.placeID,
                                   let place = places.first(where: { $0.id == placeID }),
                                   let onOpenPlace {
                                    Button {
                                        onOpenPlace(place)
                                    } label: {
                                        Text(copy("Open place →", "查看地點 →"))
                                            .font(.system(size: 12, weight: .bold, design: .rounded))
                                            .foregroundStyle(SaveBrandUI.actionInk)
                                            .padding(.horizontal, 10)
                                            .padding(.vertical, 5)
                                            .background(SaveBrandUI.brand, in: Capsule())
                                    }
                                    .savvyPressFeedback(prominent: true)
                                    .padding(.top, 2)
                                }
                            }
                            .padding(11)
                            .frame(width: 224, alignment: .leading)
                            .background(SaveBrandUI.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .stroke(SaveBrandUI.ink, lineWidth: 2.5)
                            )
                            .background(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .fill(SaveBrandUI.soft)
                                    .offset(x: 4, y: 4)
                            )
                            .offset(y: flipDown ? 38 : -38)
                            .transition(.scale(scale: 0.92).combined(with: .opacity))
                        }

                        Button {
                            withAnimation(.spring(response: 0.34, dampingFraction: 0.62)) {
                                showPopover.toggle()
                                pinScale = 1.24
                            }
                            fireSakugaBurst(at: pinScreenPos, in: size)
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.16) {
                                withAnimation(.spring(response: 0.34, dampingFraction: 0.62)) { pinScale = 1.0 }
                            }
                        } label: {
                            Image(systemName: "mappin.circle.fill")
                                .font(.system(size: 28))
                                .foregroundStyle(SaveBrandUI.soft, SaveBrandUI.brand)
                                .shadow(color: .black.opacity(0.45), radius: 5, y: 2)
                                .scaleEffect(pinScale)
                        }
                        .buttonStyle(.plain)
                    }
                    .position(
                        x: min(max(pinScreenPos.x, 118), max(118, size.width - 118)),
                        y: min(max(pinScreenPos.y - 12, 26), max(26, size.height - 26))
                    )
                }

                // Top Chrome
                VStack {
                    HStack(spacing: 8) {
                        if showsCloseButton {
                            Button { dismiss() } label: {
                                Image(systemName: "xmark")
                                    .font(.system(size: 13, weight: .bold))
                                    .foregroundStyle(SaveBrandUI.ink)
                                    .frame(width: 34, height: 34)
                                    .background(SaveBrandUI.surface, in: Circle())
                                    .overlay(Circle().stroke(SaveBrandUI.ink, lineWidth: 2.2))
                            }
                            .savvyPressFeedback()
                        }

                        if embedded, let onExpand {
                            Button(action: onExpand) {
                                Image(systemName: "arrow.up.left.and.arrow.down.right")
                                    .font(.system(size: 12, weight: .bold))
                                    .foregroundStyle(SaveBrandUI.ink)
                                    .frame(width: 32, height: 32)
                                    .background(SaveBrandUI.surface, in: Circle())
                                    .overlay(Circle().stroke(SaveBrandUI.ink, lineWidth: 2))
                            }
                            .savvyPressFeedback()
                        }

                        Spacer()

                        if isUnfolded {
                            Button {
                                toggleFold(in: size)
                            } label: {
                                HStack(spacing: 5) {
                                    Image(systemName: "arrow.down.right.and.arrow.up.left")
                                        .font(.system(size: 11, weight: .bold))
                                    Text(copy("Fold", "收摺"))
                                        .font(.system(size: 13, weight: .bold, design: .rounded))
                                }
                                .foregroundStyle(SaveBrandUI.ink)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .background(SaveBrandUI.surface, in: Capsule())
                                .overlay(Capsule().stroke(SaveBrandUI.ink, lineWidth: 2.2))
                            }
                            .savvyPressFeedback(prominent: true)
                            .transition(.opacity.combined(with: .move(edge: .top)))
                        }
                    }
                    .padding(.horizontal, embedded ? 12 : 20)
                    .padding(.top, embedded ? 12 : 16)

                    Spacer()

                    Text(isUnfolded
                         ? copy("Tap pins · Drag any corner to peel", "點地標・拖曳角落掀開布料")
                         : copy("Tap fabric map to unfold", "輕點布料地圖展開"))
                        .font(.system(size: 12, weight: .medium, design: .rounded))
                        .foregroundStyle(SaveBrandUI.soft.opacity(0.78))
                        .padding(.bottom, embedded ? 10 : 34)
                }
            }
            .onAppear {
                let pins = resolvedPins
                selectedPin = pins.first
                let coord = SavvyClothCoordinator(pins: pins, title: copy("Saved Places", "我的收藏"))
                coord.viewportSize = size
                coord.onPinScreenUpdate = { pt, visible in
                    pinScreenPos = pt
                    pinVisible = visible
                }
                coord.onToggleUnfold = {
                    toggleFold(in: size)
                }
                coord.onSelectPin = { pin, pt in
                    withAnimation(.spring(response: 0.34, dampingFraction: 0.62)) {
                        selectedPin = pin
                        coord.selectedPin = pin
                        showPopover = true
                        pinScale = 1.25
                    }
                    fireSakugaBurst(at: pt, in: size)
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.16) {
                        withAnimation(.spring(response: 0.34, dampingFraction: 0.62)) { pinScale = 1.0 }
                    }
                }
                coord.onDismissPopover = {
                    withAnimation(.easeOut(duration: 0.16)) { showPopover = false }
                }
                coord.onPeelRelease = { pt in
                    fireSakugaBurst(at: pt, in: size)
                }
                coordinator = coord
                if autoUnfold {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                        if !isUnfolded {
                            toggleFold(in: size)
                        }
                    }
                }
            }
        }
    }

    private func toggleFold(in size: CGSize) {
        withAnimation(.spring(response: 0.52, dampingFraction: 0.86)) {
            isUnfolded.toggle()
            if !isUnfolded { showPopover = false }
        }
        coordinator?.targetUnfold = isUnfolded ? 1.0 : 0.0
        fireSakugaBurst(at: CGPoint(x: size.width * 0.5, y: size.height * 0.5), in: size, isUnfold: true)
    }

    private func fireSakugaBurst(at localPoint: CGPoint, in size: CGSize, isUnfold: Bool = false) {
        guard !reduceMotion,
              let scene = UIApplication.shared.connectedScenes.first as? UIWindowScene,
              let window = scene.windows.first(where: \.isKeyWindow) else { return }
        let overlay = SakugaCanvasView.overlay(in: window)
        let owner = UUID()
        let pt = CGPoint(x: window.bounds.midX + (localPoint.x - size.width * 0.5),
                         y: window.bounds.midY + (localPoint.y - size.height * 0.5))
        if isUnfold {
            overlay.particles.impact(owner, rect: CGRect(x: pt.x - 80, y: pt.y - 50, width: 160, height: 100), primary: true)
            overlay.particles.puff(owner, x: pt.x - 70, y: pt.y, size: 14, n: 4)
            overlay.particles.puff(owner, x: pt.x + 70, y: pt.y, size: 14, n: 4)
        } else {
            overlay.particles.burst(owner, x: pt.x, y: pt.y)
            overlay.particles.puff(owner, x: pt.x, y: pt.y, size: 14, n: 4)
        }
        overlay.start()
    }
}
#endif
