import SwiftUI
import ARKit
import SceneKit

/// Masques et effets de réalité augmentée en temps réel (ARKit + SceneKit, suivi du visage TrueDepth).
/// Disponible uniquement sur les appareils pris en charge (`ARFaceTrackingConfiguration.isSupported`).
enum ARMask: String, CaseIterable, Identifiable {
    case neon, clown, glasses, cat, crown
    var id: String { rawValue }
    var title: String {
        switch self {
        case .neon: "Néon"
        case .clown: "Clown"
        case .glasses: "Lunettes"
        case .cat: "Chat"
        case .crown: "Couronne"
        }
    }
    var icon: String {
        switch self {
        case .neon: "waveform.path.ecg"
        case .clown: "face.smiling"
        case .glasses: "eyeglasses"
        case .cat: "cat.fill"
        case .crown: "crown.fill"
        }
    }
}

enum ARSupport {
    static var faceTracking: Bool { ARFaceTrackingConfiguration.isSupported }
}

struct ARMasksView: View {
    var onCapture: (UIImage) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var mask: ARMask = .neon
    @State private var controller = ARMasksController()

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            ARFaceSceneView(mask: mask, controller: controller).ignoresSafeArea()
            VStack {
                HStack {
                    Button { Haptics.tap(); dismiss() } label: {
                        Image(systemName: "xmark").font(.headline).foregroundStyle(.white)
                            .frame(width: 44, height: 44).background(.black.opacity(0.45), in: Circle())
                    }
                    .accessibilityLabel("Fermer")
                    Spacer()
                    Text("Masques AR").font(.subheadline.weight(.bold)).foregroundStyle(.white)
                        .padding(.horizontal, 12).padding(.vertical, 6).background(.black.opacity(0.45), in: Capsule())
                    Spacer()
                    Color.clear.frame(width: 44, height: 44)
                }
                .padding(.horizontal)
                Spacer()
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 14) {
                        ForEach(ARMask.allCases) { m in
                            Button { mask = m; Haptics.tap() } label: {
                                VStack(spacing: 5) {
                                    Image(systemName: m.icon).font(.system(size: 22, weight: .semibold)).foregroundStyle(.white)
                                        .frame(width: 54, height: 54).background(.black.opacity(0.45), in: Circle())
                                        .overlay(Circle().strokeBorder(mask == m ? Nova.cyan : .white.opacity(0.25), lineWidth: mask == m ? 3 : 1))
                                    Text(m.title).font(.caption2.weight(.semibold)).foregroundStyle(mask == m ? Nova.cyan : .white)
                                }
                            }
                            .buttonStyle(PressableStyle())
                        }
                    }
                    .padding(.horizontal, 20)
                }
                Button {
                    if let image = controller.snapshot() {
                        Haptics.tap()
                        onCapture(image)
                        dismiss()
                    }
                } label: {
                    ZStack {
                        Circle().strokeBorder(.white, lineWidth: 4).frame(width: 74, height: 74)
                        Circle().fill(.white).frame(width: 62, height: 62)
                    }
                }
                .buttonStyle(PressableStyle())
                .accessibilityLabel("Prendre la photo avec le masque")
                .padding(.bottom, 24)
            }
        }
        .preferredColorScheme(.dark)
    }
}

/// Donne accès à la vue AR pour la capture d'image.
final class ARMasksController {
    weak var view: ARSCNView?
    func snapshot() -> UIImage? { view?.snapshot() }
}

private struct ARFaceSceneView: UIViewRepresentable {
    let mask: ARMask
    let controller: ARMasksController

    func makeCoordinator() -> ARFaceCoordinator { ARFaceCoordinator() }

    func makeUIView(context: Context) -> ARSCNView {
        let view = ARSCNView()
        view.automaticallyUpdatesLighting = true
        view.rendersMotionBlur = false
        view.preferredFramesPerSecond = 60
        view.delegate = context.coordinator
        controller.view = view
        context.coordinator.device = view.device
        if ARFaceTrackingConfiguration.isSupported {
            let config = ARFaceTrackingConfiguration()
            config.isLightEstimationEnabled = true
            view.session.run(config, options: [.resetTracking, .removeExistingAnchors])
        }
        return view
    }

    func updateUIView(_ view: ARSCNView, context: Context) {
        context.coordinator.setMask(mask)
    }

    static func dismantleUIView(_ view: ARSCNView, coordinator: ARFaceCoordinator) {
        view.session.pause()
    }
}

/// Construit et anime les masques sur le visage suivi (rappels SceneKit hors thread principal).
nonisolated final class ARFaceCoordinator: NSObject, ARSCNViewDelegate, @unchecked Sendable {
    var device: MTLDevice?
    private let lock = NSLock()
    private var current: ARMask = .neon
    private var faceNodes: [SCNNode] = []
    private var faceGeometries: [ARSCNFaceGeometry] = []

    func setMask(_ mask: ARMask) {
        lock.lock(); defer { lock.unlock() }
        guard mask != current else { return }
        current = mask
        for node in faceNodes { build(mask, in: node) }
    }

    func renderer(_ renderer: SCNSceneRenderer, nodeFor anchor: ARAnchor) -> SCNNode? {
        guard anchor is ARFaceAnchor, let device = renderer.device else { return nil }
        let geometry = ARSCNFaceGeometry(device: device)
        let node = SCNNode(geometry: geometry)
        lock.lock()
        faceNodes.append(node)
        if let geometry { faceGeometries.append(geometry) }
        let mask = current
        lock.unlock()
        build(mask, in: node)
        return node
    }

    func renderer(_ renderer: SCNSceneRenderer, didUpdate node: SCNNode, for anchor: ARAnchor) {
        guard let face = anchor as? ARFaceAnchor else { return }
        (node.geometry as? ARSCNFaceGeometry)?.update(from: face.geometry)
        let jaw = Float(truncating: face.blendShapes[.jawOpen] ?? 0)
        let smile = Float(truncating: face.blendShapes[.mouthSmileLeft] ?? 0)
        let t = CACurrentMediaTime()
        // Réactions en temps réel : la bouche ouverte et le sourire animent les effets.
        if let nose = node.childNode(withName: "nose", recursively: false) {
            let s = 1 + CGFloat(smile) * 0.5
            nose.scale = SCNVector3(s, s, s)
        }
        if let crown = node.childNode(withName: "crown", recursively: false) {
            crown.eulerAngles.y = Float(t.truncatingRemainder(dividingBy: 6.283))
        }
        if node.name == "neon" || (node.geometry?.firstMaterial?.name == "neon") {
            let hue = CGFloat((t * 0.25).truncatingRemainder(dividingBy: 1))
            node.geometry?.firstMaterial?.diffuse.contents = UIColor(hue: hue, saturation: 0.9, brightness: 1, alpha: 0.55 + CGFloat(jaw) * 0.4)
        }
        if let ears = node.childNode(withName: "ears", recursively: false) {
            let wiggle = Float(sin(t * 6)) * 0.06 * jaw
            ears.eulerAngles.z = wiggle
        }
    }

    // MARK: - Masques

    private func build(_ mask: ARMask, in node: SCNNode) {
        for child in node.childNodes { child.removeFromParentNode() }
        node.name = mask.rawValue
        let material = SCNMaterial()
        switch mask {
        case .neon:
            material.name = "neon"
            material.diffuse.contents = UIColor.cyan.withAlphaComponent(0.55)
            material.fillMode = .lines
            material.isDoubleSided = true
            material.lightingModel = .constant
            node.geometry?.firstMaterial = material
        case .clown:
            material.diffuse.contents = UIColor.clear
            node.geometry?.firstMaterial = material
            let nose = SCNNode(geometry: SCNSphere(radius: 0.018))
            nose.geometry?.firstMaterial?.diffuse.contents = UIColor.red
            nose.name = "nose"
            nose.position = SCNVector3(0, -0.015, 0.1)
            node.addChildNode(nose)
            for x: Float in [-0.05, 0.05] {
                let cheek = SCNNode(geometry: SCNSphere(radius: 0.012))
                cheek.geometry?.firstMaterial?.diffuse.contents = UIColor.systemPink.withAlphaComponent(0.8)
                cheek.position = SCNVector3(x, -0.03, 0.085)
                node.addChildNode(cheek)
            }
            let hair = SCNNode()
            for (i, color) in [UIColor.systemOrange, .systemPink, .systemTeal, .systemYellow].enumerated() {
                let puff = SCNNode(geometry: SCNSphere(radius: 0.035))
                puff.geometry?.firstMaterial?.diffuse.contents = color
                puff.position = SCNVector3(Float(i - 2) * 0.05 + 0.025, 0.115, 0.02)
                hair.addChildNode(puff)
            }
            node.addChildNode(hair)
        case .glasses:
            node.geometry?.firstMaterial = Self.invisible()
            for x: Float in [-0.033, 0.033] {
                let ring = SCNNode(geometry: SCNTorus(ringRadius: 0.024, pipeRadius: 0.003))
                ring.geometry?.firstMaterial?.diffuse.contents = UIColor.black
                ring.eulerAngles.x = .pi / 2
                ring.position = SCNVector3(x, 0.02, 0.1)
                node.addChildNode(ring)
                let lens = SCNNode(geometry: SCNPlane(width: 0.046, height: 0.046))
                lens.geometry?.firstMaterial?.diffuse.contents = UIColor.systemTeal.withAlphaComponent(0.25)
                lens.position = SCNVector3(x, 0.02, 0.1)
                node.addChildNode(lens)
            }
            let bridge = SCNNode(geometry: SCNBox(width: 0.02, height: 0.004, length: 0.004, chamferRadius: 0))
            bridge.geometry?.firstMaterial?.diffuse.contents = UIColor.black
            bridge.position = SCNVector3(0, 0.025, 0.1)
            node.addChildNode(bridge)
        case .cat:
            node.geometry?.firstMaterial = Self.invisible()
            let ears = SCNNode()
            ears.name = "ears"
            for x: Float in [-0.06, 0.06] {
                let ear = SCNNode(geometry: SCNCone(topRadius: 0, bottomRadius: 0.025, height: 0.06))
                ear.geometry?.firstMaterial?.diffuse.contents = UIColor.systemOrange
                ear.position = SCNVector3(x, 0.12, 0.0)
                ear.eulerAngles.z = x > 0 ? -0.25 : 0.25
                ears.addChildNode(ear)
            }
            node.addChildNode(ears)
            let nose = SCNNode(geometry: SCNSphere(radius: 0.008))
            nose.geometry?.firstMaterial?.diffuse.contents = UIColor.systemPink
            nose.name = "nose"
            nose.position = SCNVector3(0, -0.012, 0.1)
            node.addChildNode(nose)
            for side: Float in [-1, 1] {
                for i in 0..<3 {
                    let whisker = SCNNode(geometry: SCNCylinder(radius: 0.0007, height: 0.06))
                    whisker.geometry?.firstMaterial?.diffuse.contents = UIColor.white
                    whisker.position = SCNVector3(side * 0.06, -0.02 - Float(i) * 0.008, 0.085)
                    whisker.eulerAngles.z = .pi / 2 + side * (Float(i) - 1) * 0.15
                    node.addChildNode(whisker)
                }
            }
        case .crown:
            node.geometry?.firstMaterial = Self.invisible()
            let crown = SCNNode()
            crown.name = "crown"
            crown.position = SCNVector3(0, 0.12, 0)
            let band = SCNNode(geometry: SCNTube(innerRadius: 0.07, outerRadius: 0.075, height: 0.03))
            band.geometry?.firstMaterial?.diffuse.contents = UIColor(red: 1, green: 0.8, blue: 0.2, alpha: 1)
            band.geometry?.firstMaterial?.metalness.contents = 0.9
            crown.addChildNode(band)
            for i in 0..<6 {
                let a = Float(i) / 6 * 2 * .pi
                let spike = SCNNode(geometry: SCNCone(topRadius: 0, bottomRadius: 0.012, height: 0.04))
                spike.geometry?.firstMaterial?.diffuse.contents = UIColor(red: 1, green: 0.8, blue: 0.2, alpha: 1)
                spike.position = SCNVector3(cos(a) * 0.072, 0.03, sin(a) * 0.072)
                crown.addChildNode(spike)
            }
            node.addChildNode(crown)
        }
    }

    private static func invisible() -> SCNMaterial {
        let m = SCNMaterial()
        m.diffuse.contents = UIColor.clear
        m.colorBufferWriteMask = []
        m.writesToDepthBuffer = true
        return m
    }
}
