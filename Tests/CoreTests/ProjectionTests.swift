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
}
