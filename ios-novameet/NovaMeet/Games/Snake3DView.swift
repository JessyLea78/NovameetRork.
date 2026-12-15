import SwiftUI
import SceneKit
import UIKit

/// Rendering quality, lowered on Low Power Mode, a hot device or a small amount of memory.
nonisolated enum Render3DQuality {
    case high, low
    static var current: Render3DQuality {
        let info = ProcessInfo.processInfo
        if info.isLowPowerModeEnabled { return .low }
        if info.thermalState == .serious || info.thermalState == .critical { return .low }
        if info.physicalMemory < 3 * 1024 * 1024 * 1024 { return .low }
        return .high
    }
}

/// Neon 3D arena for Snake (SceneKit). Game logic stays in SwiftUI; this view only mirrors the cells.
struct Snake3DBoard: UIViewRepresentable {
    let size: Int
    let snake: [(x: Int, y: Int)]
    let food: (x: Int, y: Int)
    let eaten: Int
    let crashed: Bool
    let stepInterval: Double
    let paused: Bool

    func makeCoordinator() -> SnakeScene { SnakeScene(size: size) }

    func makeUIView(context: Context) -> SCNView {
        let quality = Render3DQuality.current
        let v = SCNView(frame: .zero, options: nil)
        v.scene = context.coordinator.scene
        v.pointOfView = context.coordinator.cameraNode
        v.backgroundColor = UIColor(red: 7/255, green: 10/255, blue: 20/255, alpha: 1)
        v.antialiasingMode = quality == .high ? .multisampling4X : .none
        v.preferredFramesPerSecond = quality == .high ? 60 : 30
        v.isJitteringEnabled = false
        v.allowsCameraControl = false
        v.isUserInteractionEnabled = false
        v.rendersContinuously = false
        v.isPlaying = true
        context.coordinator.configure(quality: quality)
        return v
    }

    func updateUIView(_ v: SCNView, context: Context) {
        v.isPlaying = !paused || crashed
        context.coordinator.sync(snake: snake, food: food, eaten: eaten, crashed: crashed, duration: stepInterval)
    }

    static func dismantleUIView(_ v: SCNView, coordinator: SnakeScene) {
        v.isPlaying = false
        v.scene?.rootNode.childNodes.forEach { $0.removeAllActions(); $0.removeAllParticleSystems() }
        v.scene = nil
    }
}

final class SnakeScene: NSObject {
    let scene = SCNScene()
    let cameraNode = SCNNode()
    private let n: Int
    private var segments: [SCNNode] = []
    private let foodNode = SCNNode()
    private let foodHalo = SCNNode()
    private var lastEaten = 0
    private var wasCrashed = false
    private var quality: Render3DQuality = .high
    private let headMaterial = SnakeScene.emissive(UIColor.white, glow: UIColor(red: 0.6, green: 0.95, blue: 1, alpha: 1))

    private static let cyan = UIColor(red: 0, green: 191/255, blue: 1, alpha: 1)
    private static let blue = UIColor(red: 58/255, green: 123/255, blue: 1, alpha: 1)
    private static let violet = UIColor(red: 176/255, green: 38/255, blue: 1, alpha: 1)
    private static let pink = UIColor(red: 1, green: 46/255, blue: 166/255, alpha: 1)
    private static let mint = UIColor(red: 51/255, green: 242/255, blue: 153/255, alpha: 1)

    init(size: Int) {
        n = size
        super.init()
        build()
    }

    func configure(quality: Render3DQuality) {
        self.quality = quality
        guard let cam = cameraNode.camera else { return }
        if quality == .high {
            cam.wantsHDR = true
            cam.bloomIntensity = 1.4
            cam.bloomThreshold = 0.55
            cam.bloomBlurRadius = 10
            cam.vignettingIntensity = 0.5
            cam.vignettingPower = 0.6
        } else {
            cam.wantsHDR = false
        }
        scene.rootNode.childNode(withName: "key", recursively: false)?.light?.castsShadow = quality == .high
    }

    private func position(_ x: Int, _ y: Int, h: Float = 0.45) -> SCNVector3 {
        let half = Float(n) / 2 - 0.5
        return SCNVector3(Float(x) - half, h, Float(y) - half)
    }

    private static func emissive(_ color: UIColor, glow: UIColor, strength: CGFloat = 1) -> SCNMaterial {
        let m = SCNMaterial()
        m.lightingModel = .physicallyBased
        m.diffuse.contents = color
        m.emission.contents = glow
        m.emission.intensity = strength
        m.metalness.contents = 0.25
        m.roughness.contents = 0.3
        // Lacquered finish: a glossy clear coat on top of the neon body.
        m.clearCoat.contents = 0.8
        m.clearCoatRoughness.contents = 0.12
        return m
    }

    private func build() {
        let f = Float(n)
        // Camera: tilted perspective over the arena.
        let cam = SCNCamera()
        cam.fieldOfView = 44
        cam.zNear = 0.5
        cam.zFar = 120
        // Soft neon bloom and a light vignette.
        cam.wantsHDR = true
        cam.bloomIntensity = 0.9
        cam.bloomThreshold = 0.7
        cam.bloomBlurRadius = 10
        cam.vignettingIntensity = 0.6
        cam.vignettingPower = 0.8
        cameraNode.camera = cam
        cameraNode.position = SCNVector3(0, f * 1.35, f * 0.85)
        cameraNode.look(at: SCNVector3(0, 0, f * 0.04))
        scene.rootNode.addChildNode(cameraNode)

        // Lights.
        let ambient = SCNNode()
        ambient.light = SCNLight()
        ambient.light?.type = .ambient
        ambient.light?.intensity = 320
        ambient.light?.color = UIColor(red: 0.55, green: 0.6, blue: 1, alpha: 1)
        scene.rootNode.addChildNode(ambient)
        let key = SCNNode()
        key.name = "key"
        key.light = SCNLight()
        key.light?.type = .directional
        key.light?.intensity = 900
        key.light?.castsShadow = true
        key.light?.shadowMode = .deferred
        key.light?.shadowColor = UIColor.black.withAlphaComponent(0.55)
        key.light?.shadowRadius = 3
        key.eulerAngles = SCNVector3(-Float.pi / 2.6, Float.pi / 5, 0)
        scene.rootNode.addChildNode(key)
        // Coloured rim lights for depth: violet from behind, pink from the side.
        for (color, pos) in [(UIColor(red: 0.69, green: 0.15, blue: 1, alpha: 1), SCNVector3(0, f * 0.4, -f * 0.7)),
                             (UIColor(red: 1, green: 0.18, blue: 0.65, alpha: 1), SCNVector3(f * 0.7, f * 0.3, f * 0.2))] {
            let rim = SCNNode()
            rim.light = SCNLight()
            rim.light?.type = .omni
            rim.light?.intensity = 380
            rim.light?.color = color
            rim.light?.attenuationStartDistance = CGFloat(f) * 0.2
            rim.light?.attenuationEndDistance = CGFloat(f) * 1.6
            rim.position = pos
            scene.rootNode.addChildNode(rim)
        }

        // Arena floor with a neon grid texture.
        let floor = SCNBox(width: CGFloat(f), height: 0.3, length: CGFloat(f), chamferRadius: 0.1)
        let fm = SCNMaterial()
        fm.lightingModel = .physicallyBased
        fm.diffuse.contents = UIColor(red: 16/255, green: 21/255, blue: 40/255, alpha: 1)
        fm.emission.contents = SnakeScene.gridImage(cells: n)
        fm.emission.intensity = 0.9
        fm.roughness.contents = 0.45
        fm.metalness.contents = 0.35
        floor.materials = [fm]
        let floorNode = SCNNode(geometry: floor)
        floorNode.position = SCNVector3(0, -0.15, 0)
        scene.rootNode.addChildNode(floorNode)

        // Glowing walls.
        let wallMat = SnakeScene.emissive(SnakeScene.blue.withAlphaComponent(0.9), glow: SnakeScene.cyan, strength: 1.2)
        for i in 0..<4 {
            let horizontal = i < 2
            let wall = SCNBox(width: horizontal ? CGFloat(f + 0.6) : 0.3, height: 0.7, length: horizontal ? 0.3 : CGFloat(f + 0.6), chamferRadius: 0.12)
            wall.materials = [wallMat]
            let node = SCNNode(geometry: wall)
            let off = f / 2 + 0.15
            switch i {
            case 0: node.position = SCNVector3(0, 0.2, -off)
            case 1: node.position = SCNVector3(0, 0.2, off)
            case 2: node.position = SCNVector3(-off, 0.2, 0)
            default: node.position = SCNVector3(off, 0.2, 0)
            }
            scene.rootNode.addChildNode(node)
        }

        // Food: a pink gem floating and spinning, with a soft halo.
        let gem = SCNSphere(radius: 0.36)
        gem.segmentCount = 24
        gem.materials = [SnakeScene.emissive(SnakeScene.pink, glow: SnakeScene.pink, strength: 1.6)]
        foodNode.geometry = gem
        foodNode.runAction(.repeatForever(.sequence([
            .moveBy(x: 0, y: 0.18, z: 0, duration: 0.6),
            .moveBy(x: 0, y: -0.18, z: 0, duration: 0.6),
        ])))
        let halo = SCNTorus(ringRadius: 0.5, pipeRadius: 0.04)
        halo.materials = [SnakeScene.emissive(SnakeScene.pink, glow: SnakeScene.pink, strength: 1.2)]
        foodHalo.geometry = halo
        foodHalo.runAction(.repeatForever(.rotateBy(x: 0, y: .pi * 2, z: .pi / 3, duration: 2.4)))
        foodNode.addChildNode(foodHalo)
        scene.rootNode.addChildNode(foodNode)
    }

    private static func gridImage(cells: Int) -> UIImage {
        let px = 1024.0
        let r = UIGraphicsImageRenderer(size: CGSize(width: px, height: px))
        return r.image { ctx in
            UIColor.black.setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: px, height: px))
            let step = px / Double(cells)
            let c = ctx.cgContext
            c.setStrokeColor(UIColor(red: 0.2, green: 0.45, blue: 1, alpha: 0.35).cgColor)
            c.setLineWidth(2)
            for i in 0...cells {
                let p = Double(i) * step
                c.move(to: CGPoint(x: p, y: 0)); c.addLine(to: CGPoint(x: p, y: px))
                c.move(to: CGPoint(x: 0, y: p)); c.addLine(to: CGPoint(x: px, y: p))
            }
            c.strokePath()
        }
    }

    private func segmentMaterial(_ t: Double) -> SCNMaterial {
        // Luminous trail: bright cyan at the head, fading to violet at the tail.
        let r = CGFloat(0 + 0.69 * t), g = CGFloat(0.75 - 0.6 * t), b: CGFloat = 1
        let c = UIColor(red: r, green: g, blue: b, alpha: 1)
        return SnakeScene.emissive(c, glow: c, strength: CGFloat(1.2 - 0.8 * t))
    }

    private func makeSegment() -> SCNNode {
        let box = SCNBox(width: 0.86, height: 0.8, length: 0.86, chamferRadius: 0.28)
        return SCNNode(geometry: box)
    }

    func sync(snake: [(x: Int, y: Int)], food: (x: Int, y: Int), eaten: Int, crashed: Bool, duration: Double) {
        // Pool of segment nodes.
        while segments.count < snake.count {
            let node = makeSegment()
            if let tail = segments.last { node.position = tail.position } else if let h = snake.first { node.position = position(h.x, h.y) }
            scene.rootNode.addChildNode(node)
            segments.append(node)
        }
        while segments.count > snake.count { segments.removeLast().removeFromParentNode() }

        SCNTransaction.begin()
        SCNTransaction.animationDuration = crashed ? 0 : min(0.2, duration * 0.92)
        for (i, c) in snake.enumerated() {
            let node = segments[i]
            node.position = position(c.x, c.y)
            let t = snake.count > 1 ? Double(i) / Double(snake.count - 1) : 0
            node.geometry?.firstMaterial = i == 0 ? headMaterial : segmentMaterial(t)
            let scale = Float(i == 0 ? 1.08 : 1 - 0.38 * t)
            node.scale = SCNVector3(scale, scale, scale)
        }
        SCNTransaction.commit()
        foodNode.position = position(food.x, food.y, h: 0.55)

        if eaten > lastEaten, let head = snake.first {
            burst(at: position(head.x, head.y, h: 0.6), color: SnakeScene.pink)
            segments.first?.runAction(.sequence([.scale(to: 1.4, duration: 0.08), .scale(to: 1.08, duration: 0.14)]))
        }
        if eaten < lastEaten { wasCrashed = false }
        lastEaten = eaten
        if crashed && !wasCrashed, let head = snake.first {
            wasCrashed = true
            burst(at: position(head.x, head.y, h: 0.6), color: SnakeScene.cyan, big: true)
            let shake = SCNAction.sequence([
                .moveBy(x: 0.25, y: 0, z: 0, duration: 0.04), .moveBy(x: -0.5, y: 0, z: 0, duration: 0.06),
                .moveBy(x: 0.25, y: 0, z: 0, duration: 0.04),
            ])
            cameraNode.runAction(shake)
        }
        if !crashed { wasCrashed = false }
    }

    private func burst(at p: SCNVector3, color: UIColor, big: Bool = false) {
        let ps = SCNParticleSystem()
        ps.birthRate = CGFloat((quality == .high ? 900 : 300) * (big ? 2 : 1))
        ps.emissionDuration = 0.08
        ps.loops = false
        ps.particleLifeSpan = big ? 0.9 : 0.55
        ps.particleLifeSpanVariation = 0.2
        ps.particleVelocity = big ? 6 : 4
        ps.particleVelocityVariation = 2
        ps.spreadingAngle = 180
        ps.particleSize = 0.09
        ps.particleColor = color
        ps.blendMode = .additive
        ps.isAffectedByGravity = true
        ps.acceleration = SCNVector3(0, -6, 0)
        let fade = CAKeyframeAnimation()
        fade.values = [1, 1, 0]
        fade.keyTimes = [0, 0.6, 1]
        ps.propertyControllers = [.opacity: SCNParticlePropertyController(animation: fade)]
        let holder = SCNNode()
        holder.position = p
        scene.rootNode.addChildNode(holder)
        holder.addParticleSystem(ps)
        holder.runAction(.sequence([.wait(duration: 1.4), .removeFromParentNode()]))
    }
}
