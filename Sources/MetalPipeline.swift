import Foundation
import Metal
import CoreVideo
import AVFoundation

final class MetalPipeline {
    private let device: MTLDevice
    private let commandQueue: MTLCommandQueue
    private let pipeline: MTLComputePipelineState
    private var textureCache: CVMetalTextureCache?

    init?() {
        guard let device = MTLCreateSystemDefaultDevice(),
              let queue = device.makeCommandQueue(),
              let library = device.makeDefaultLibrary(),
              let function = library.makeFunction(name: "applyLogLuma") else { return nil }
        do { pipeline = try device.makeComputePipelineState(function: function) }
        catch { return nil }
        self.device = device
        self.commandQueue = queue
        CVMetalTextureCacheCreate(kCFAllocatorDefault, nil, device, nil, &textureCache)
    }

    func process(_ sampleBuffer: CMSampleBuffer, settings: CameraSettings) {
        guard settings.logProfile != .bypass,
              let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer),
              let textureCache,
              let cacheTexture = makeTexture(from: pixelBuffer, cache: textureCache),
              let commandBuffer = commandQueue.makeCommandBuffer(),
              let encoder = commandBuffer.makeComputeCommandEncoder() else { return }
        var mode = settings.logProfile.metalMode
        var bypass: UInt32 = settings.logProfile == .bypass ? 1 : 0
        encoder.setComputePipelineState(pipeline)
        encoder.setTexture(CVMetalTextureGetTexture(cacheTexture), index: 0)
        encoder.setBytes(&mode, length: MemoryLayout<Int32>.size, index: 0)
        encoder.setBytes(&bypass, length: MemoryLayout<UInt32>.size, index: 1)
        let width = pipeline.threadExecutionWidth
        let threads = MTLSize(width: width, height: 1, depth: 1)
        let groups = MTLSize(width: (CVPixelBufferGetWidthOfPlane(pixelBuffer, 0) + width - 1) / width,
                             height: CVPixelBufferGetHeightOfPlane(pixelBuffer, 0),
                             depth: 1)
        encoder.dispatchThreadgroups(groups, threadsPerThreadgroup: threads)
        encoder.endEncoding()
        commandBuffer.commit()
        commandBuffer.waitUntilCompleted()
        CVMetalTextureCacheFlush(textureCache, 0)
    }

    private func makeTexture(from pixelBuffer: CVPixelBuffer, cache: CVMetalTextureCache) -> CVMetalTexture? {
        var texture: CVMetalTexture?
        let status = CVMetalTextureCacheCreateTextureFromImage(
            kCFAllocatorDefault, cache, pixelBuffer, nil, .r8Unorm,
            CVPixelBufferGetWidthOfPlane(pixelBuffer, 0),
            CVPixelBufferGetHeightOfPlane(pixelBuffer, 0), 0, &texture)
        return status == kCVReturnSuccess ? texture : nil
    }
}
