import XCTest
import SceneKit
import simd
@testable import DartsCore

final class GaitTests: XCTestCase {
    private let n = 2000
    /// The biggest change between neighbouring samples, once round the cycle and over the join.
    private func jump(_ f: (Float) -> Float) -> Float { (0..<n).map { abs(f(Float(($0 + 1) % n) / Float(n)) - f(Float($0) / Float(n))) }.max()! }

    /// Hips used to drop 2 cm in one frame as each foot landed and left.
    func testRunNeverSnaps() {
        for (stance, run) in [(0.60, 0), (0.45, 0.5), (0.29, 0.92), (0.22, 1)] as [(Float, Float)] {
            XCTAssertLessThan(jump { Gait.bob($0, stance: stance) }, 0.01)
            XCTAssertLessThan(jump { Gait.foot($0, stance: stance, run: run).along }, 0.01)
            XCTAssertLessThan(jump { Gait.foot($0, stance: stance, run: run).lift }, 0.01)
            XCTAssertLessThan(jump { Gait.foot($0, stance: stance, run: run).tip }, 0.02)
            XCTAssertEqual(Gait.bob(stance / 2, stance: stance), -0.5, accuracy: 0.001, "lowest over a planted foot")
        }
    }
    func testCrawlPlantsAndLifts() {
        XCTAssertLessThan(jump { Gait.crawl($0).along }, 0.01); XCTAssertLessThan(jump { Gait.crawl($0).lift }, 0.01)
        // A planted limb goes back exactly as far as the body goes forward
        let a = Gait.crawl(0.1), b = Gait.crawl(0.3)
        XCTAssertEqual(a.along - b.along, 0.2 * Gait.crawlStride, accuracy: 0.001); XCTAssertEqual(a.lift + b.lift, 0)
        XCTAssertGreaterThan(Gait.crawl(0.775).lift, 0.05)
    }
    /// The crawl is animated from velocity, which a downed Contender never used to have.
    func testDownedCrawlHasVelocity() {
        let m = Match(MatchConfig(mode: .range)), c = m.player
        c.life = .downed; c.downTime = 45
        var go = Command(); go.move = V2(0, 1)
        m.step(player: go); let from = c.pos
        for _ in 0..<30 { m.step(player: go) }
        XCTAssertEqual(simd_length(flat(c.vel)), 1.1, accuracy: 0.01)
        XCTAssertEqual(flatDistance(c.pos, from), 0.55, accuracy: 0.02)
        XCTAssertEqual(c.pos.y, m.groundY(c.pos, maxY: c.pos.y + 0.5).y, accuracy: 0.01)
        m.step(player: Command())
        XCTAssertEqual(simd_length(flat(c.vel)), 0)
    }
}

final class ProjectionTests: XCTestCase {
    /// Draws a wall with SceneKit and turns its depth back into metres as Post.metal does.
    /// This read half the true distance, so a running Contender fell outside the box that carries their motion and was smeared with the world's.
    func testDepthReadsBackInMetres() throws {
        guard let dev = MTLCreateSystemDefaultDevice(), let q = dev.makeCommandQueue() else { throw XCTSkip("no Metal device") }
        let near: Float = 0.04, far: Float = 900, px = 16
        func texture(_ f: MTLPixelFormat) -> MTLTexture { let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: f, width: px, height: px, mipmapped: false); d.usage = .renderTarget; d.storageMode = .private; return dev.makeTexture(descriptor: d)! }
        for metres in [1, 3.1, 40] as [Float] {
            let scene = SCNScene(), eye = SCNNode(), wall = SCNNode(geometry: SCNPlane(width: 500, height: 500)), r = SCNRenderer(device: dev, options: nil)
            wall.simdPosition.z = -metres; scene.rootNode.addChildNode(wall); eye.camera = SCNCamera(); scene.rootNode.addChildNode(eye)
            eye.camera!.zNear = Double(near); eye.camera!.zFar = Double(far); eye.camera!.projectionTransform = SCNMatrix4(projection(p00: 1.7, p11: 1.7, near: near, far: far))
            r.scene = scene; r.pointOfView = eye; r.usesReverseZ = true
            let pass = MTLRenderPassDescriptor(), depth = texture(.depth32Float), out = dev.makeBuffer(length: px * px * 4, options: .storageModeShared)!, cb = q.makeCommandBuffer()!
            pass.colorAttachments[0].texture = texture(.rgba16Float); pass.colorAttachments[0].loadAction = .clear
            pass.depthAttachment.texture = depth; pass.depthAttachment.loadAction = .clear; pass.depthAttachment.clearDepth = 0; pass.depthAttachment.storeAction = .store
            r.render(atTime: 0, viewport: CGRect(x: 0, y: 0, width: px, height: px), commandBuffer: cb, passDescriptor: pass)
            let b = cb.makeBlitCommandEncoder()!
            b.copy(from: depth, sourceSlice: 0, sourceLevel: 0, sourceOrigin: MTLOrigin(), sourceSize: MTLSize(width: px, height: px, depth: 1), to: out, destinationOffset: 0, destinationBytesPerRow: px * 4, destinationBytesPerImage: px * px * 4)
            b.endEncoding(); cb.commit(); cb.waitUntilCompleted()
            let d = out.contents().assumingMemoryBound(to: Float.self)[px * px / 2 + px / 2]
            XCTAssertEqual(near * far / (d * (far - near) + near), metres, accuracy: metres * 0.01)
        }
    }
}
