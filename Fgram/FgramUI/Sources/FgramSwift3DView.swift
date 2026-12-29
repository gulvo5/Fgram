import SceneKit
import UIKit

/// Interactive sculpted 3D swallow/swift emblem built with SceneKit PBR materials from screenshot 2.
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

        let shapeBounds = CGRect(x: -5.2, y: -5.2, width: 10.4, height: 10.4)
        let birdPath = FgramIcons.swiftBezierPath(in: shapeBounds, flipY: true)
        birdPath.flatness = 0.02

        let geometry = SCNShape(path: birdPath, extrusionDepth: 1.55)
        geometry.chamferRadius = 0.34
        geometry.chamferMode = .both

        let faceMaterial = SCNMaterial()
        faceMaterial.lightingModel = .physicallyBased
        faceMaterial.diffuse.contents = UIColor(red: 0.075, green: 0.075, blue: 0.085, alpha: 1.0)
        faceMaterial.metalness.contents = NSNumber(value: 0.88)
        faceMaterial.roughness.contents = NSNumber(value: 0.19)
        faceMaterial.clearCoat.contents = NSNumber(value: 0.85)
        faceMaterial.clearCoatRoughness.contents = NSNumber(value: 0.12)

        let bevelMaterial = SCNMaterial()
        bevelMaterial.lightingModel = .physicallyBased
        bevelMaterial.diffuse.contents = UIColor(red: 0.82, green: 0.82, blue: 0.86, alpha: 1.0)
        bevelMaterial.metalness.contents = NSNumber(value: 0.96)
        bevelMaterial.roughness.contents = NSNumber(value: 0.14)

        geometry.materials = [faceMaterial, faceMaterial, bevelMaterial, bevelMaterial, bevelMaterial]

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

        // Monochrome studio 3-point lighting rig
        let keyLight = SCNNode()
        keyLight.light = SCNLight()
        keyLight.light?.type = .directional
        keyLight.light?.intensity = 1500
        keyLight.light?.color = UIColor.white
        keyLight.eulerAngles = SCNVector3(-0.65, 0.55, 0)
        scene.rootNode.addChildNode(keyLight)

        let rimLight = SCNNode()
        rimLight.light = SCNLight()
        rimLight.light?.type = .directional
        rimLight.light?.intensity = 1150
        rimLight.light?.color = UIColor(white: 0.94, alpha: 1.0)
        rimLight.eulerAngles = SCNVector3(0.55, -0.95, 0)
        scene.rootNode.addChildNode(rimLight)

        let topFill = SCNNode()
        topFill.light = SCNLight()
        topFill.light?.type = .omni
        topFill.light?.intensity = 900
        topFill.light?.color = UIColor(white: 0.9, alpha: 1.0)
        topFill.position = SCNVector3(0, 8, 9)
        scene.rootNode.addChildNode(topFill)

        let ambient = SCNNode()
        ambient.light = SCNLight()
        ambient.light?.type = .ambient
        ambient.light?.intensity = 420
        ambient.light?.color = UIColor(white: 0.65, alpha: 1.0)
        scene.rootNode.addChildNode(ambient)

        let camera = SCNNode()
        camera.camera = SCNCamera()
        camera.camera?.fieldOfView = 34
        camera.position = SCNVector3(0, 0, 17.5)
        scene.rootNode.addChildNode(camera)

        self.sceneView.scene = scene

        // Subtle continuous ambient hover/banking
        let rockRight = SCNAction.rotateTo(x: CGFloat(-0.08), y: CGFloat(0.32), z: CGFloat(0.03), duration: 2.6)
        rockRight.timingMode = .easeInEaseOut
        let rockLeft = SCNAction.rotateTo(x: CGFloat(-0.14), y: CGFloat(-0.28), z: CGFloat(-0.03), duration: 2.6)
        rockLeft.timingMode = .easeInEaseOut
        let floatUp = SCNAction.moveBy(x: 0, y: 0.24, z: 0, duration: 2.2)
        floatUp.timingMode = .easeInEaseOut
        let floatDown = SCNAction.moveBy(x: 0, y: -0.24, z: 0, duration: 2.2)
        floatDown.timingMode = .easeInEaseOut

        self.modelNode.runAction(.repeatForever(.sequence([rockRight, rockLeft])), forKey: "idleTilt")
        self.modelNode.runAction(.repeatForever(.sequence([floatUp, floatDown])), forKey: "idleFloat")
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
            let rockRight = SCNAction.rotateTo(x: CGFloat(-0.08), y: CGFloat(0.32), z: CGFloat(0.03), duration: 2.6)
            rockRight.timingMode = .easeInEaseOut
            let rockLeft = SCNAction.rotateTo(x: CGFloat(-0.14), y: CGFloat(-0.28), z: CGFloat(-0.03), duration: 2.6)
            rockLeft.timingMode = .easeInEaseOut
            self.modelNode.runAction(.sequence([settle, .repeatForever(.sequence([rockRight, rockLeft]))]), forKey: "idleTilt")
        default:
            break
        }
    }
}
