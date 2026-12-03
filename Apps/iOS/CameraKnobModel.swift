import SceneKit
import ShakeUI
import SwiftUI
import simd

#if os(iOS)
private typealias KnobColor = UIColor
private typealias KnobScalar = Float
#else
private typealias KnobColor = NSColor
private typealias KnobScalar = CGFloat
#endif

struct CameraKnobModel: View, Animatable {
    var rotation: Double
    var pressDepth: Double

    var animatableData: AnimatablePair<Double, Double> {
        get { AnimatablePair(rotation, pressDepth) }
        set {
            rotation = newValue.first
            pressDepth = newValue.second
        }
    }

    var body: some View {
        KnobSurface(rotation: rotation, pressDepth: pressDepth)
    }
}

#if os(iOS)
private struct KnobSurface: UIViewRepresentable {
    let rotation: Double
    let pressDepth: Double

    func makeUIView(context: Context) -> CameraKnobSceneView { CameraKnobSceneView() }

    func updateUIView(_ view: CameraKnobSceneView, context: Context) {
        view.update(rotation: rotation, pressDepth: pressDepth)
    }
}

#else
private struct KnobSurface: NSViewRepresentable {
    let rotation: Double
    let pressDepth: Double

    func makeNSView(context: Context) -> CameraKnobSceneView { CameraKnobSceneView() }

    func updateNSView(_ view: CameraKnobSceneView, context: Context) {
        view.update(rotation: rotation, pressDepth: pressDepth)
    }
}
#endif

private final class CameraKnobSceneView: SCNView {
    private let zoomRing = SCNNode()
    private let shutter = SCNNode()

    init() {
        super.init(frame: .zero, options: nil)
        let model = SCNScene()
        scene = model
        backgroundColor = .clear
        model.background.contents = KnobColor.clear
        #if os(iOS)
        isOpaque = false
        isUserInteractionEnabled = false
        #endif
        antialiasingMode = .multisampling4X
        rendersContinuously = false

        configureCamera(in: model)
        configureLights(in: model)

        // let ringMaterial = Self.plastic(KnobColor(red: 0.815, green: 0.777, blue: 0.727, alpha: 1))
        let ringMaterial = Self.plastic(KnobColor(Alloy.shade))
        zoomRing.addChildNode(Self.lathe(Self.ringProfile, material: ringMaterial, knurled: true))
        zoomRing.addChildNode(Self.alignmentTab())
        model.rootNode.addChildNode(zoomRing)

        // let gasket = Self.plastic(KnobColor(red: 0.105, green: 0.087, blue: 0.073, alpha: 1))
        let gasket = Self.plastic(KnobColor(Alloy.dial))
        model.rootNode.addChildNode(Self.lathe([
            Station(0.677, 0.044), Station(0.703, 0.042),
            Station(0.715, 0.047), Station(0.728, 0.064), Station(0.738, 0.070)
        ], material: gasket))

        // let cap = Self.plastic(KnobColor(red: 0.87, green: 0.843, blue: 0.814, alpha: 1))
        let cap = Self.plastic(KnobColor(Alloy.surface))
        shutter.addChildNode(Self.lathe(Self.shutterProfile, material: cap))
        model.rootNode.addChildNode(shutter)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    #if os(macOS)
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    #endif

    func update(rotation: Double, pressDepth: Double) {
        SCNTransaction.begin()
        SCNTransaction.animationDuration = 0
        zoomRing.eulerAngles.y = -KnobScalar(rotation * .pi / 180)
        shutter.position.y = -KnobScalar(pressDepth) * 0.028
        SCNTransaction.commit()
    }

    private func configureCamera(in scene: SCNScene) {
        let camera = SCNCamera()
        camera.usesOrthographicProjection = true
        camera.orthographicScale = 1.22
        camera.zNear = 0.1
        camera.zFar = 20
        camera.wantsHDR = false

        let viewpoint = SCNNode()
        viewpoint.camera = camera
        viewpoint.position = SCNVector3(0, 5, 0.34)
        viewpoint.look(at: SCNVector3(0, 0.104, 0), up: SCNVector3(0, 0, -1), localFront: SCNVector3(0, 0, -1))
        scene.rootNode.addChildNode(viewpoint)
        pointOfView = viewpoint
    }

    private func configureLights(in scene: SCNScene) {
        let ambient = SCNLight()
        ambient.type = .ambient
        ambient.intensity = 460
        // ambient.color = KnobColor(red: 1.0, green: 0.984, blue: 0.969, alpha: 1)
        ambient.color = KnobColor.white
        let ambientNode = SCNNode()
        ambientNode.light = ambient
        scene.rootNode.addChildNode(ambientNode)

        let key = directionalLight(from: SCNVector3(-2.9, 5.3, -3.1), intensity: 780)
        key.light?.castsShadow = true
        key.light?.shadowMode = .forward
        // key.light?.shadowColor = KnobColor(red: 0.13, green: 0.095, blue: 0.067, alpha: 0.48)
        key.light?.shadowColor = KnobColor(Alloy.dial).withAlphaComponent(0.48)
        key.light?.shadowRadius = 4
        key.light?.shadowSampleCount = 12
        key.light?.shadowMapSize = CGSize(width: 1024, height: 1024)
        key.light?.shadowBias = 0.008
        key.light?.orthographicScale = 1.6
        key.light?.zFar = 12
        scene.rootNode.addChildNode(key)

        let fill = directionalLight(from: SCNVector3(3, 2.4, 4.8), intensity: 180)
        // fill.light?.color = KnobColor(red: 0.98, green: 0.965, blue: 0.941, alpha: 1)
        fill.light?.color = KnobColor(Alloy.litFace)
        scene.rootNode.addChildNode(fill)
    }

    private func directionalLight(from position: SCNVector3, intensity: CGFloat) -> SCNNode {
        let light = SCNLight()
        light.type = .directional
        light.intensity = intensity
        let node = SCNNode()
        node.light = light
        node.position = position
        node.look(at: SCNVector3Zero)
        return node
    }

    private static func plastic(_ diffuse: KnobColor) -> SCNMaterial {
        let material = SCNMaterial()
        material.lightingModel = .blinn
        material.diffuse.contents = diffuse
        material.ambient.contents = diffuse
        material.specular.contents = KnobColor(white: 0.13, alpha: 1)
        material.shininess = 0.20
        return material
    }

    private static func alignmentTab() -> SCNNode {
        var outline = Path()
        outline.move(to: CGPoint(x: -0.038, y: 0.084))
        outline.addLine(to: CGPoint(x: 0.038, y: 0.084))
        outline.addLine(to: CGPoint(x: 0.038, y: -0.031))
        outline.addQuadCurve(to: CGPoint(x: 0, y: -0.072), control: CGPoint(x: 0.038, y: -0.072))
        outline.addQuadCurve(to: CGPoint(x: -0.038, y: -0.031), control: CGPoint(x: -0.038, y: -0.072))
        outline.closeSubpath()
        #if os(iOS)
        let outlinePath = UIBezierPath(cgPath: outline.cgPath)
        #else
        let outlinePath = NSBezierPath(cgPath: outline.cgPath)
        #endif
        let piece = SCNShape(path: outlinePath, extrusionDepth: 0.030)
        piece.chamferRadius = 0.004
        piece.materials = [plastic(KnobColor(white: 0.99, alpha: 1))]

        let tab = SCNNode(geometry: piece)
        tab.eulerAngles.x = -.pi / 2
        tab.position = SCNVector3(0, 0.187, -0.910)
        return tab
    }

    // The cross sections use the outer radius as one unit.
    private struct Station {
        let radius: Float
        let height: Float
        let toothRise: Float
        let toothReach: Float

        init(_ radius: Float, _ height: Float, _ toothRise: Float = 0, _ toothReach: Float = 0) {
            self.radius = radius
            self.height = height
            self.toothRise = toothRise
            self.toothReach = toothReach
        }
    }

    private static let ringProfile = [
        Station(0.724, 0.050),
        Station(0.728, 0.071),
        Station(0.737, 0.102),
        Station(0.748, 0.128),
        Station(0.760, 0.140, 0.003),
        Station(0.776, 0.146, 0.013),
        Station(0.816, 0.156, 0.023),
        Station(0.939, 0.156, 0.025),
        Station(0.972, 0.147, 0.024, 0.003),
        Station(0.984, 0.131, 0.018, 0.007),
        Station(0.992, 0.108, 0.006, 0.008),
        Station(0.989, 0.074, 0, 0.007),
        Station(0.981, 0.044, 0, 0.004),
        Station(0.964, 0.024)
    ]

    private static let shutterProfile = [
        Station(0.0, 0.091),
        Station(0.52, 0.090),
        Station(0.650, 0.088),
        Station(0.677, 0.084),
        Station(0.692, 0.076),
        Station(0.703, 0.064),
        Station(0.707, 0.050),
        Station(0.706, 0.037)
    ]

    private static func lathe(_ profile: [Station], material: SCNMaterial, knurled: Bool = false) -> SCNNode {
        let toothShape: [Float] = [0, 0.15, 0.68, 1, 0.94, 0.40, 0.07, 0]
        let segments = knurled ? 156 * toothShape.count : 160
        let positions: [SIMD3<Float>] = profile.flatMap { station in
            (0..<segments).map { index in
                let angle = 2 * Float.pi * Float(index) / Float(segments)
                let crest = knurled ? toothShape[index % toothShape.count] : 0
                let radius = station.radius + crest * station.toothReach
                return SIMD3(radius * cos(angle), station.height + crest * station.toothRise, radius * sin(angle))
            }
        }
        var normals: [SCNVector3] = []
        normals.reserveCapacity(positions.count)
        var triangles: [UInt32] = []
        triangles.reserveCapacity((profile.count - 1) * segments * 6)

        for row in profile.indices {
            for column in 0..<segments {
                let next = (column + 1) % segments
                let previous = (column + segments - 1) % segments
                let radial = positions[min(row + 1, profile.count - 1) * segments + column]
                    - positions[max(row - 1, 0) * segments + column]
                let local = row * segments
                let tangent = positions[local + next] - positions[local + previous]
                let cross = simd_cross(tangent, radial)
                let normal = simd_length_squared(cross) > 0.000000001 ? simd_normalize(cross) : SIMD3(0, 1, 0)
                normals.append(SCNVector3(KnobScalar(normal.x), KnobScalar(normal.y), KnobScalar(normal.z)))

                if row + 1 < profile.count {
                    let a = UInt32(local + column)
                    let b = UInt32(local + next)
                    let c = a + UInt32(segments)
                    let d = b + UInt32(segments)
                    triangles.append(contentsOf: [a, b, c, b, d, c])
                }
            }
        }
        let vertices = positions.map { SCNVector3(KnobScalar($0.x), KnobScalar($0.y), KnobScalar($0.z)) }
        let geometry = SCNGeometry(
            sources: [SCNGeometrySource(vertices: vertices), SCNGeometrySource(normals: normals)],
            elements: [SCNGeometryElement(indices: triangles, primitiveType: .triangles)]
        )
        geometry.materials = [material]
        return SCNNode(geometry: geometry)
    }
}
