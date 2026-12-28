import XCTest
import SceneKit
import simd
@testable import DartsCore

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

    /// The mirror camera must cut the world off at the waterline and leave where things land on screen alone.
    func testMirrorCameraCutsAtTheWaterline() {
        let p = projection(p00: 1.2, p11: 1.7, near: 0.05, far: 900), eye = float4x4(SIMD4(1, 0, 0, 0), SIMD4(0, 0.8, -0.6, 0), SIMD4(0, 0.6, 0.8, 0), SIMD4(3, 4, 5, 1)), height: Float = -0.5      // the camera looks down at the water
        let twin = mirrored(eye, height: height), view = twin.inverse
        XCTAssertEqual(simd_determinant(twin), 1, accuracy: 1e-4)                    // still an ordinary camera
        XCTAssertEqual(twin.columns.3.y, 2 * height - 4, accuracy: 1e-5)
        let plane = view.inverse.transpose * SIMD4<Float>(0, 1, 0, -height), cut = projection(p, cutAt: plane)
        for w in [V3(3, height, -20), V3(-12, height, -60), V3(8, 6, -40), V3(0, -3, -30)] {
            let v = view * SIMD4(w, 1), a = p * v, b = cut * v
            XCTAssertEqual(a.x / a.w, b.x / b.w, accuracy: 1e-4); XCTAssertEqual(a.y / a.w, b.y / b.w, accuracy: 1e-4)
            if w.y == height { XCTAssertEqual(b.z, 0, accuracy: 1e-3) } else { XCTAssertEqual(b.z > 0, w.y > height) }
        }
    }
    func testOneMirrorAtATime() {
        let m = Maps.marlowPoint(), pond = m.pond!
        XCTAssertEqual(m.mirror(from: V3(pond.x + 10, 2, pond.z)), SIMD2(pond.y, 2))
        XCTAssertEqual(m.mirror(from: V3(0, 2, 120)), SIMD2(WorldMap.seaLevel, 1))
        XCTAssertEqual(m.mirror(from: V3(0, -3, 120)), .zero)
    }
}
