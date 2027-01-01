import SceneKit
import UIKit

/// Interactive graphite swift for the Fgram settings header.
final class FgramSwift3DView: UIView {
    private let sceneView: SCNView
    private let modelNode: SCNNode
    private var currentPitch: Float = -0.10
    private var currentYaw: Float = 0.24

    override init(frame: CGRect) {
        self.sceneView = SCNView(frame: frame)
        self.modelNode = SCNNode()
        super.init(frame: frame)
        self.setupScene()
        self.setupGestures()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    // Coordinates in a 100-point square. Keep the two tail tips and the beak sharp.
    private static func silhouette() -> UIBezierPath {
        func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            return CGPoint(x: x - 50, y: 50 - y)
        }

        let path = UIBezierPath()
        path.move(to: point(6, 1))
        path.addCurve(to: point(77, 38), controlPoint1: point(39, 5), controlPoint2: point(70, 17))
        path.addCurve(to: point(99, 41), controlPoint1: point(85, 35), controlPoint2: point(92, 35))
        path.addCurve(to: point(87, 50), controlPoint1: point(93, 42), controlPoint2: point(90, 45))
        path.addCurve(to: point(44, 98), controlPoint1: point(79, 71), controlPoint2: point(64, 86))
        path.addCurve(to: point(60, 64), controlPoint1: point(54, 83), controlPoint2: point(59.3, 70))
        path.addCurve(to: point(49, 64), controlPoint1: point(61, 60), controlPoint2: point(55, 61))
        path.addCurve(to: point(6, 86), controlPoint1: point(36, 70), controlPoint2: point(18, 81))
        path.addCurve(to: point(37, 60), controlPoint1: point(18, 76), controlPoint2: point(32, 66))
        path.addCurve(to: point(1, 61), controlPoint1: point(30, 58), controlPoint2: point(14, 60))
        path.addCurve(to: point(51, 46), controlPoint1: point(22, 55), controlPoint2: point(43, 53))
        path.addCurve(to: point(51, 42), controlPoint1: point(52.5, 44.7), controlPoint2: point(52, 43.7))
        path.addCurve(to: point(6, 1), controlPoint1: point(42, 26), controlPoint2: point(24, 11))
        path.close()
        path.flatness = 0.045
        return path
    }

    // Broad studio reflections keep the graphite face legible against light and black backgrounds.
    private static let satinFinish: UIImage = {
        let size = CGSize(width: 512, height: 512)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: size, format: format).image { renderer in
            let context = renderer.cgContext
            let stops: [CGFloat] = [0, 0.24, 0.43, 0.62, 0.82, 1]
            let shades: [CGFloat] = [0.26, 0.58, 0.31, 0.17, 0.39, 0.65]
            let colors = shades.map { UIColor(white: $0, alpha: 1).cgColor }
            context.setFillColor(UIColor(white: 0.32, alpha: 1).cgColor)
            context.fill(CGRect(origin: .zero, size: size))
            if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors as CFArray, locations: stops) {
                context.drawLinearGradient(gradient, start: CGPoint(x: 0, y: 56), end: CGPoint(x: 512, y: 456), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
            }
        }
    }()

    private func setupScene() {
        self.backgroundColor = .clear
        self.sceneView.backgroundColor = .clear
        self.sceneView.antialiasingMode = .multisampling4X
        self.sceneView.allowsCameraControl = false
        self.sceneView.autoenablesDefaultLighting = false
        self.sceneView.isOpaque = false
        self.sceneView.translatesAutoresizingMaskIntoConstraints = false
        self.addSubview(self.sceneView)
        NSLayoutConstraint.activate([
            self.sceneView.topAnchor.constraint(equalTo: self.topAnchor),
            self.sceneView.bottomAnchor.constraint(equalTo: self.bottomAnchor),
            self.sceneView.leadingAnchor.constraint(equalTo: self.leadingAnchor),
            self.sceneView.trailingAnchor.constraint(equalTo: self.trailingAnchor),
        ])

        let scene = SCNScene()

        // A wide inset bevel intersects itself at the wing tips. Use a slim continuous edge.
        let geometry = SCNShape(path: Self.silhouette(), extrusionDepth: 5.2)
        geometry.chamferRadius = 0

        let face = SCNMaterial()
        face.lightingModel = .blinn
        face.diffuse.contents = Self.satinFinish
        face.diffuse.mipFilter = .linear
        face.specular.contents = UIColor(white: 0.22, alpha: 1)
        face.shininess = 0.28

        let edge = SCNMaterial()
        edge.lightingModel = .blinn
        edge.diffuse.contents = UIColor(white: 0.62, alpha: 1)
        edge.specular.contents = UIColor(white: 0.32, alpha: 1)
        edge.shininess = 0.36
        geometry.materials = [face, face, edge]

        let meshNode = SCNNode(geometry: geometry)
        // Center bounding volume cleanly around local origin for smooth 3D rotation
        let (minVec, maxVec) = meshNode.boundingBox
        meshNode.pivot = SCNMatrix4MakeTranslation(
            (minVec.x + maxVec.x) * 0.5,
            (minVec.y + maxVec.y) * 0.5,
            (minVec.z + maxVec.z) * 0.5
        )
        self.modelNode.addChildNode(meshNode)
        self.modelNode.eulerAngles = SCNVector3(self.currentPitch, self.currentYaw, 0)
        scene.rootNode.addChildNode(self.modelNode)

        func addLight(_ type: SCNLight.LightType, intensity: CGFloat, angles: SCNVector3 = SCNVector3Zero) {
            let node = SCNNode()
            let light = SCNLight()
            light.type = type
            light.intensity = intensity
            light.color = UIColor.white
            node.light = light
            node.eulerAngles = angles
            scene.rootNode.addChildNode(node)
        }
        addLight(.ambient, intensity: 360)
        addLight(.directional, intensity: 720, angles: SCNVector3(-0.48, -0.55, 0))
        addLight(.directional, intensity: 390, angles: SCNVector3(0.35, 1.15, 0))

        let camera = SCNNode()
        camera.camera = SCNCamera()
        camera.camera?.fieldOfView = 20
        camera.camera?.zFar = 500
        camera.position = SCNVector3(0, 0, 341)
        scene.rootNode.addChildNode(camera)
        self.sceneView.scene = scene
        self.sceneView.pointOfView = camera

        if !UIAccessibility.isReduceMotionEnabled {
            self.startTilt()
            let rise = SCNAction.moveBy(x: 0, y: 1.4, z: 0, duration: 2.8)
            rise.timingMode = .easeInEaseOut
            self.modelNode.runAction(.repeatForever(.sequence([rise, rise.reversed()])), forKey: "idleFloat")
        }
    }

    private func startTilt(after settle: SCNAction? = nil) {
        let right = SCNAction.rotateTo(x: -0.08, y: 0.30, z: 0.025, duration: 3.2)
        let left = SCNAction.rotateTo(x: -0.14, y: -0.26, z: -0.025, duration: 3.2)
        right.timingMode = .easeInEaseOut
        left.timingMode = .easeInEaseOut
        let cycle = SCNAction.repeatForever(.sequence([right, left]))
        let action = settle.map { SCNAction.sequence([$0, cycle]) } ?? cycle
        self.modelNode.runAction(action, forKey: "idleTilt")
    }

    private func setupGestures() {
        let pan = UIPanGestureRecognizer(target: self, action: #selector(self.handlePan(_:)))
        self.addGestureRecognizer(pan)
    }

    @objc private func handlePan(_ gesture: UIPanGestureRecognizer) {
        let delta = gesture.translation(in: self)
        switch gesture.state {
        case .began:
            self.modelNode.removeAction(forKey: "idleTilt")
            self.currentPitch = self.modelNode.eulerAngles.x
            self.currentYaw = self.modelNode.eulerAngles.y
        case .changed:
            let yaw = max(-0.85, min(0.85, self.currentYaw + Float(delta.x) * 0.012))
            let pitch = max(-0.55, min(0.45, self.currentPitch + Float(delta.y) * 0.010))
            self.modelNode.eulerAngles = SCNVector3(pitch, yaw, 0)
        case .ended, .cancelled, .failed:
            let settle = SCNAction.rotateTo(x: -0.10, y: 0.24, z: 0, duration: 0.55)
            settle.timingMode = .easeOut
            if UIAccessibility.isReduceMotionEnabled {
                self.modelNode.runAction(settle, forKey: "idleTilt")
            } else {
                self.startTilt(after: settle)
            }
        default:
            break
        }
    }
}
