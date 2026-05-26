import AppKit
import MetalKit
import SpineBridge
import SwiftUI

struct SpinePlayback: Equatable {
    let animation: String
    let loop: Bool
    let nextAnimation: String?
    let token: Int
    let repetitions: Int

    init(animation: String, loop: Bool, nextAnimation: String?, token: Int, repetitions: Int = 1) {
        self.animation = animation
        self.loop = loop
        self.nextAnimation = nextAnimation
        self.token = token
        self.repetitions = repetitions
    }
}

@MainActor
final class ShimejiHitTester {
    private var test: ((CGPoint) -> Bool)?

    func bind(_ view: NativeSpineView) {
        test = { [weak view] point in
            view?.containsOpaquePixel(at: point) == true
        }
    }

    func contains(_ point: CGPoint) -> Bool {
        test?(point) == true
    }
}

struct SpineAnimationView: NSViewRepresentable {
    let assets: SpineAssets
    let playback: SpinePlayback
    let spriteHeight: CGFloat
    let flipped: Bool
    let hitTester: ShimejiHitTester

    init(
        assets: SpineAssets,
        playback: SpinePlayback,
        spriteHeight: CGFloat,
        flipped: Bool,
        hitTester: ShimejiHitTester
    ) {
        self.assets = assets
        self.playback = playback
        self.spriteHeight = spriteHeight
        self.flipped = flipped
        self.hitTester = hitTester
    }

    func makeNSView(context: Context) -> NativeSpineView {
        let view = NativeSpineView(assets: assets, playback: playback, spriteHeight: spriteHeight, flipped: flipped)
        hitTester.bind(view)
        return view
    }

    func updateNSView(_ view: NativeSpineView, context: Context) {
        view.setPlayback(playback)
        view.spriteFlipped = flipped
    }
}

final class NativeSpineView: MTKView, MTKViewDelegate {
    private let spine: NativeSpineDrawable
    private let commandQueue: MTLCommandQueue
    private let pipeline: MTLRenderPipelineState
    private let sampler: MTLSamplerState
    private let pages: [String: SpineTexturePage]
    private let spriteHeight: CGFloat
    private var playback: SpinePlayback
    private var lastDraw = CACurrentMediaTime()
    private var hitMeshes: [SpineHitMesh] = []
    var spriteFlipped: Bool

    init(assets: SpineAssets, playback: SpinePlayback, spriteHeight: CGFloat, flipped: Bool) {
        let device = MTLCreateSystemDefaultDevice()!
        self.spine = NativeSpineDrawable(assets: assets, playback: playback)
        self.commandQueue = device.makeCommandQueue()!
        self.pipeline = NativeSpineView.pipeline(device: device)
        self.sampler = NativeSpineView.sampler(device: device)
        self.pages = NativeSpineView.texturePages(device: device, assets: assets, names: spine.pageNames)
        self.spriteHeight = spriteHeight
        self.playback = playback
        self.spriteFlipped = flipped
        super.init(frame: .zero, device: device)
        colorPixelFormat = .bgra8Unorm
        clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        framebufferOnly = true
        isPaused = false
        enableSetNeedsDisplay = false
        layer?.isOpaque = false
        delegate = self
    }

    required init(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func setPlayback(_ playback: SpinePlayback) {
        if self.playback != playback {
            self.playback = playback
            spine.setPlayback(playback)
        }
    }

    func containsOpaquePixel(at point: CGPoint) -> Bool {
        let p = SIMD2<Float>(Float(point.x), Float(bounds.height - point.y))
        for mesh in hitMeshes.reversed() {
            if mesh.contains(point: p, pages: pages) {
                return true
            }
        }
        return false
    }

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {
    }

    func draw(in view: MTKView) {
        let now = CACurrentMediaTime()
        let delta = min(Float(now - lastDraw), 1.0 / 30.0)
        lastDraw = now

        let frame = spine.frame(delta: delta, size: bounds.size, spriteHeight: spriteHeight, flipped: spriteFlipped)
        hitMeshes = frame.hitMeshes

        guard let descriptor = currentRenderPassDescriptor,
              let drawable = currentDrawable,
              let buffer = commandQueue.makeCommandBuffer(),
              let encoder = buffer.makeRenderCommandEncoder(descriptor: descriptor) else {
            return
        }

        encoder.setRenderPipelineState(pipeline)
        encoder.setFragmentSamplerState(sampler, index: 0)

        for command in frame.commands {
            let page = pages[command.pageName]!
            var vertices = command.vertices.map { vertex in
                MetalSpineVertex(
                    position: SIMD2<Float>(
                        vertex.position.x / Float(bounds.width) * 2 - 1,
                        1 - vertex.position.y / Float(bounds.height) * 2
                    ),
                    uv: vertex.uv,
                    color: vertex.color
                )
            }
            encoder.setVertexBytes(&vertices, length: MemoryLayout<MetalSpineVertex>.stride * vertices.count, index: 0)
            encoder.setFragmentTexture(page.texture, index: 0)
            encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: vertices.count)
        }

        encoder.endEncoding()
        buffer.present(drawable)
        buffer.commit()
    }

    private static func pipeline(device: MTLDevice) -> MTLRenderPipelineState {
        let source = """
        #include <metal_stdlib>
        using namespace metal;

        struct VertexIn {
            float2 position;
            float2 uv;
            float4 color;
        };

        struct VertexOut {
            float4 position [[position]];
            float2 uv;
            float4 color;
        };

        vertex VertexOut vertex_main(const device VertexIn *vertices [[buffer(0)]], uint id [[vertex_id]]) {
            VertexIn input = vertices[id];
            VertexOut output;
            output.position = float4(input.position, 0, 1);
            output.uv = input.uv;
            output.color = input.color;
            return output;
        }

        fragment float4 fragment_main(VertexOut input [[stage_in]], texture2d<float> texture [[texture(0)]], sampler textureSampler [[sampler(0)]]) {
            return texture.sample(textureSampler, input.uv) * input.color;
        }
        """
        let library = try! device.makeLibrary(source: source, options: nil)
        let descriptor = MTLRenderPipelineDescriptor()
        descriptor.vertexFunction = library.makeFunction(name: "vertex_main")
        descriptor.fragmentFunction = library.makeFunction(name: "fragment_main")
        descriptor.colorAttachments[0].pixelFormat = .bgra8Unorm
        descriptor.colorAttachments[0].isBlendingEnabled = true
        descriptor.colorAttachments[0].rgbBlendOperation = .add
        descriptor.colorAttachments[0].alphaBlendOperation = .add
        descriptor.colorAttachments[0].sourceRGBBlendFactor = .sourceAlpha
        descriptor.colorAttachments[0].destinationRGBBlendFactor = .oneMinusSourceAlpha
        descriptor.colorAttachments[0].sourceAlphaBlendFactor = .one
        descriptor.colorAttachments[0].destinationAlphaBlendFactor = .oneMinusSourceAlpha
        return try! device.makeRenderPipelineState(descriptor: descriptor)
    }

    private static func sampler(device: MTLDevice) -> MTLSamplerState {
        let descriptor = MTLSamplerDescriptor()
        descriptor.minFilter = .linear
        descriptor.magFilter = .linear
        descriptor.sAddressMode = .clampToEdge
        descriptor.tAddressMode = .clampToEdge
        return device.makeSamplerState(descriptor: descriptor)!
    }

    private static func texturePages(device: MTLDevice, assets: SpineAssets, names: [String]) -> [String: SpineTexturePage] {
        let loader = MTKTextureLoader(device: device)
        return Dictionary(uniqueKeysWithValues: names.map { name in
            let url = assets.textureDirectory.appending(path: name)
            let texture = try! loader.newTexture(URL: url, options: [.SRGB: false])
            let bitmap = NSBitmapImageRep(data: try! Data(contentsOf: url))!
            return (name, SpineTexturePage(texture: texture, bitmap: bitmap))
        })
    }
}

private final class NativeSpineDrawable {
    private let atlas: UnsafeMutablePointer<spAtlas>
    private let binary: UnsafeMutablePointer<spSkeletonBinary>
    private let data: UnsafeMutablePointer<spSkeletonData>
    private let skeleton: UnsafeMutablePointer<spSkeleton>
    private let stateData: UnsafeMutablePointer<spAnimationStateData>
    private let state: UnsafeMutablePointer<spAnimationState>
    private let clipper: UnsafeMutablePointer<spSkeletonClipping>
    private let metadata: SpineSkeletonMetadata
    private let mixInfoTrackIndexes: [Int]
    private var appliedMixBaseAnimation: String?
    private var layoutBounds: SpineBounds

    init(assets: SpineAssets, playback: SpinePlayback) {
        spBone_setYDown(1)
        let atlas = assets.atlas.path.withCString { spAtlas_createFromFile($0, nil)! }
        let binary = spSkeletonBinary_create(atlas)!
        let data = assets.skeleton.path.withCString { spSkeletonBinary_readSkeletonDataFile(binary, $0)! }
        let skeleton = spSkeleton_create(data)!
        let stateData = spAnimationStateData_create(data)!
        NativeSpineDrawable.configureMixes(assets.metadata, stateData: stateData)
        let state = spAnimationState_create(stateData)!
        let clipper = spSkeletonClipping_create()!
        self.atlas = atlas
        self.binary = binary
        self.data = data
        self.skeleton = skeleton
        self.stateData = stateData
        self.state = state
        self.clipper = clipper
        self.metadata = assets.metadata
        self.mixInfoTrackIndexes = Array(Set(assets.metadata.mixInfos.map(\.trackIndex))).sorted()
        layoutBounds = SpineBounds(min: .zero, max: SIMD2<Float>(1, 1))
        layoutBounds = bounds(forAnimation: "idle")
        spAnimationState_clearTracks(state)
        spSkeleton_setToSetupPose(skeleton)
        setPlayback(playback)
    }

    var pageNames: [String] {
        var names: [String] = []
        var page = atlas.pointee.pages
        while let current = page {
            names.append(String(cString: current.pointee.name))
            page = current.pointee.next
        }
        return names
    }

    deinit {
        spSkeletonClipping_dispose(clipper)
        spAnimationState_dispose(state)
        spAnimationStateData_dispose(stateData)
        spSkeleton_dispose(skeleton)
        spSkeletonData_dispose(data)
        spSkeletonBinary_dispose(binary)
        spAtlas_dispose(atlas)
    }

    func setPlayback(_ playback: SpinePlayback) {
        if let currentAnimation = currentAnimationName(trackIndex: 0),
           mixDuration(from: currentAnimation, to: playback.animation) == 0 {
            spAnimationState_clearTrack(state, 0)
        }
        spSkeleton_setToSetupPose(skeleton)
        playback.animation.withCString { animation in
            spAnimationState_setAnimationByName(state, 0, animation, playback.loop ? 1 : 0)
            if !playback.loop {
                for _ in 1..<playback.repetitions {
                    spAnimationState_addAnimationByName(state, 0, animation, 0, 0)
                }
            }
        }
        if let nextAnimation = playback.nextAnimation {
            _ = nextAnimation.withCString {
                spAnimationState_addAnimationByName(state, 0, $0, 1, 0)
            }
        }
        appliedMixBaseAnimation = nil
        syncMixInfos()
        applyPose()
    }

    func frame(delta: Float, size: CGSize, spriteHeight: CGFloat, flipped: Bool) -> SpineFrame {
        spSkeleton_update(skeleton, delta)
        spAnimationState_update(state, delta)
        syncMixInfos()
        applyPose()

        let pieces = pieces()
        let scale = Float(spriteHeight) / layoutBounds.height
        let x = Float(size.width) / 2 - layoutBounds.center.x * scale
        let y = Float(size.height - SpineAnimationLayout.baseBottomInset) - layoutBounds.max.y * scale

        let commands = pieces.map { piece in
            piece.renderCommand(scale: scale, offset: SIMD2<Float>(x, y), width: Float(size.width), flipped: flipped)
        }
        return SpineFrame(commands: commands, hitMeshes: commands.map(\.hitMesh), root: SIMD2<Float>(x, y))
    }

    private func applyPose() {
        spAnimationState_apply(state, skeleton)
        spSkeleton_updateWorldTransform(skeleton)
    }

    private static func configureMixes(_ metadata: SpineSkeletonMetadata, stateData: UnsafeMutablePointer<spAnimationStateData>) {
        stateData.pointee.defaultMix = metadata.defaultMix
        for mix in metadata.mixes {
            mix.fromAnimation.withCString { fromAnimation in
                mix.toAnimation.withCString { toAnimation in
                    spAnimationStateData_setMixByName(stateData, fromAnimation, toAnimation, mix.duration)
                }
            }
        }
    }

    private func syncMixInfos() {
        guard !metadata.mixInfos.isEmpty,
              let current = spAnimationState_getCurrent(state, 0) else {
            return
        }

        let baseAnimation = String(cString: current.pointee.animation.pointee.name)
        if appliedMixBaseAnimation == baseAnimation {
            return
        }
        appliedMixBaseAnimation = baseAnimation

        for trackIndex in mixInfoTrackIndexes {
            if let info = metadata.mixInfos.first(where: { $0.trackIndex == trackIndex && $0.baseAnimationKeys.contains(baseAnimation) }) {
                if info.isContinue && currentAnimationName(trackIndex: trackIndex) == info.mixAnimationKey {
                    continue
                }
                info.mixAnimationKey.withCString {
                    _ = spAnimationState_setAnimationByName(state, Int32(trackIndex), $0, info.isLoop ? 1 : 0)
                }
            } else {
                spAnimationState_clearTrack(state, Int32(trackIndex))
            }
        }
    }

    private func currentAnimationName(trackIndex: Int) -> String? {
        guard let current = spAnimationState_getCurrent(state, Int32(trackIndex)) else {
            return nil
        }
        return String(cString: current.pointee.animation.pointee.name)
    }

    private func mixDuration(from fromAnimation: String, to toAnimation: String) -> Float {
        metadata.mixes.first { $0.fromAnimation == fromAnimation && $0.toAnimation == toAnimation }?.duration ?? metadata.defaultMix
    }

    func currentMixDuration(trackIndex: Int) -> Float {
        spAnimationState_getCurrent(state, Int32(trackIndex))?.pointee.mixDuration ?? 0
    }

    func animationDuration(_ animation: String) -> Float {
        animation.withCString { spSkeletonData_findAnimation(data, $0)!.pointee.duration }
    }

    func animationDurations() -> [String: Float] {
        Dictionary(uniqueKeysWithValues: (0..<Int(data.pointee.animationsCount)).map { index in
            let animation = data.pointee.animations[index]!
            return (String(cString: animation.pointee.name), animation.pointee.duration)
        })
    }

    private func bounds(forAnimation animation: String) -> SpineBounds {
        _ = animation.withCString {
            spAnimationState_setAnimationByName(state, 0, $0, 1)
        }
        applyPose()
        return bounds(for: pieces())
    }

    private func bounds(for pieces: [SpinePiece]) -> SpineBounds {
        pieces.reduce(into: SpineBounds(min: pieces[0].vertices[0], max: pieces[0].vertices[0])) { bounds, piece in
            piece.vertices.forEach { bounds.include($0) }
        }
    }

    private func pieces() -> [SpinePiece] {
        var pieces: [SpinePiece] = []
        let quadIndices: [UInt16] = [0, 1, 2, 2, 3, 0]

        if skeleton.pointee.color.a == 0 {
            return pieces
        }

        for index in 0..<Int(skeleton.pointee.slotsCount) {
            let slot = skeleton.pointee.drawOrder[index]!
            guard let attachment = slot.pointee.attachment else {
                spSkeletonClipping_clipEnd(clipper, slot)
                continue
            }

            if slot.pointee.color.a == 0 || slot.pointee.bone.pointee.active == 0 {
                spSkeletonClipping_clipEnd(clipper, slot)
                continue
            }

            switch attachment.pointee.type {
            case SP_ATTACHMENT_REGION:
                let region = UnsafeMutableRawPointer(attachment).assumingMemoryBound(to: spRegionAttachment.self)
                var vertices = [Float](repeating: 0, count: 8)
                CookieSpine_computeRegionWorldVertices(region, slot, &vertices)
                appendPiece(
                    pageName: pageName(CookieSpine_regionAtlasRegion(region)),
                    vertices: vertices,
                    uvs: (0..<8).map { CookieSpine_regionUV(region, Int32($0)) },
                    indices: quadIndices,
                    color: color(slot: slot, attachment: region.pointee.color),
                    pieces: &pieces
                )
            case SP_ATTACHMENT_MESH:
                let mesh = UnsafeMutableRawPointer(attachment).assumingMemoryBound(to: spMeshAttachment.self)
                var vertices = [Float](repeating: 0, count: Int(mesh.pointee.super.worldVerticesLength))
                CookieSpine_computeMeshWorldVertices(mesh, slot, &vertices)
                appendPiece(
                    pageName: pageName(CookieSpine_meshAtlasRegion(mesh)),
                    vertices: vertices,
                    uvs: (0..<vertices.count).map { CookieSpine_meshUV(mesh, Int32($0)) },
                    indices: (0..<Int(mesh.pointee.trianglesCount)).map { CookieSpine_meshTriangle(mesh, Int32($0)) },
                    color: color(slot: slot, attachment: mesh.pointee.color),
                    pieces: &pieces
                )
            case SP_ATTACHMENT_CLIPPING:
                let clipping = UnsafeMutableRawPointer(attachment).assumingMemoryBound(to: spClippingAttachment.self)
                spSkeletonClipping_clipStart(clipper, slot, clipping)
            default:
                break
            }

            spSkeletonClipping_clipEnd(clipper, slot)
        }

        spSkeletonClipping_clipEnd2(clipper)
        return pieces
    }

    private func appendPiece(pageName: String, vertices: [Float], uvs: [Float], indices: [UInt16], color: SIMD4<Float>, pieces: inout [SpinePiece]) {
        if color.w == 0 {
            return
        }

        if spSkeletonClipping_isClipping(clipper) != 0 {
            var clippedVertices = vertices
            var clippedUVs = uvs
            var clippedIndices = indices
            spSkeletonClipping_clipTriangles(clipper, &clippedVertices, Int32(clippedVertices.count), &clippedIndices, Int32(clippedIndices.count), &clippedUVs, 2)
            pieces.append(SpinePiece(
                pageName: pageName,
                vertices: stride(from: 0, to: CookieSpine_clippedVerticesCount(clipper), by: 2).map {
                    SIMD2<Float>(CookieSpine_clippedVertex(clipper, Int32($0)), CookieSpine_clippedVertex(clipper, Int32($0 + 1)))
                },
                uvs: stride(from: 0, to: CookieSpine_clippedUVsCount(clipper), by: 2).map {
                    SIMD2<Float>(CookieSpine_clippedUV(clipper, Int32($0)), CookieSpine_clippedUV(clipper, Int32($0 + 1)))
                },
                indices: (0..<CookieSpine_clippedTrianglesCount(clipper)).map { CookieSpine_clippedTriangle(clipper, $0) },
                color: color
            ))
        } else {
            pieces.append(SpinePiece(
                pageName: pageName,
                vertices: stride(from: 0, to: vertices.count, by: 2).map { SIMD2<Float>(vertices[$0], vertices[$0 + 1]) },
                uvs: stride(from: 0, to: uvs.count, by: 2).map { SIMD2<Float>(uvs[$0], uvs[$0 + 1]) },
                indices: indices,
                color: color
            ))
        }
    }

    private func color(slot: UnsafeMutablePointer<spSlot>, attachment: spColor) -> SIMD4<Float> {
        SIMD4<Float>(
            skeleton.pointee.color.r * slot.pointee.color.r * attachment.r,
            skeleton.pointee.color.g * slot.pointee.color.g * attachment.g,
            skeleton.pointee.color.b * slot.pointee.color.b * attachment.b,
            skeleton.pointee.color.a * slot.pointee.color.a * attachment.a
        )
    }

    private func pageName(_ region: UnsafeMutablePointer<spAtlasRegion>) -> String {
        String(cString: region.pointee.page.pointee.name)
    }
}

private struct SpineTexturePage {
    let texture: MTLTexture
    let bitmap: NSBitmapImageRep
}

private struct SpineFrame {
    let commands: [SpineRenderCommand]
    let hitMeshes: [SpineHitMesh]
    let root: SIMD2<Float>
}

private struct SpinePiece {
    let pageName: String
    let vertices: [SIMD2<Float>]
    let uvs: [SIMD2<Float>]
    let indices: [UInt16]
    let color: SIMD4<Float>

    func renderCommand(scale: Float, offset: SIMD2<Float>, width: Float, flipped: Bool) -> SpineRenderCommand {
        let screenVertices = vertices.map { vertex in
            var point = vertex * scale + offset
            if flipped {
                point.x = width - point.x
            }
            return point
        }

        let drawVertices = indices.map { index in
            SpineDrawVertex(position: screenVertices[Int(index)], uv: uvs[Int(index)], color: color)
        }
        return SpineRenderCommand(
            pageName: pageName,
            vertices: drawVertices,
            hitMesh: SpineHitMesh(pageName: pageName, vertices: screenVertices, uvs: uvs, indices: indices)
        )
    }
}

private struct SpineRenderCommand {
    let pageName: String
    let vertices: [SpineDrawVertex]
    let hitMesh: SpineHitMesh
}

private struct SpineDrawVertex {
    let position: SIMD2<Float>
    let uv: SIMD2<Float>
    let color: SIMD4<Float>
}

private struct MetalSpineVertex {
    let position: SIMD2<Float>
    let uv: SIMD2<Float>
    let color: SIMD4<Float>
}

private struct SpineHitMesh {
    let pageName: String
    let vertices: [SIMD2<Float>]
    let uvs: [SIMD2<Float>]
    let indices: [UInt16]

    func contains(point: SIMD2<Float>, pages: [String: SpineTexturePage]) -> Bool {
        let page = pages[pageName]!
        for index in stride(from: 0, to: indices.count, by: 3) {
            let aIndex = Int(indices[index])
            let bIndex = Int(indices[index + 1])
            let cIndex = Int(indices[index + 2])
            if let weights = barycentric(point, vertices[aIndex], vertices[bIndex], vertices[cIndex]) {
                let uv = uvs[aIndex] * weights.x + uvs[bIndex] * weights.y + uvs[cIndex] * weights.z
                let x = min(max(Int(uv.x * Float(page.bitmap.pixelsWide)), 0), page.bitmap.pixelsWide - 1)
                let y = min(max(Int(uv.y * Float(page.bitmap.pixelsHigh)), 0), page.bitmap.pixelsHigh - 1)
                if page.bitmap.colorAt(x: x, y: y)!.alphaComponent > 0.08 {
                    return true
                }
            }
        }
        return false
    }

    private func barycentric(_ point: SIMD2<Float>, _ a: SIMD2<Float>, _ b: SIMD2<Float>, _ c: SIMD2<Float>) -> SIMD3<Float>? {
        let denominator = (b.y - c.y) * (a.x - c.x) + (c.x - b.x) * (a.y - c.y)
        if abs(denominator) < 0.0001 {
            return nil
        }

        let u = ((b.y - c.y) * (point.x - c.x) + (c.x - b.x) * (point.y - c.y)) / denominator
        let v = ((c.y - a.y) * (point.x - c.x) + (a.x - c.x) * (point.y - c.y)) / denominator
        let w = 1 - u - v
        return u >= -0.001 && v >= -0.001 && w >= -0.001 ? SIMD3<Float>(u, v, w) : nil
    }
}

private struct SpineBounds {
    var min: SIMD2<Float>
    var max: SIMD2<Float>

    var height: Float {
        max.y - min.y
    }

    var center: SIMD2<Float> {
        (min + max) / 2
    }

    mutating func include(_ point: SIMD2<Float>) {
        min = SIMD2<Float>(Swift.min(min.x, point.x), Swift.min(min.y, point.y))
        max = SIMD2<Float>(Swift.max(max.x, point.x), Swift.max(max.y, point.y))
    }
}

enum SpineAnimationDiagnostics {
    struct RenderStats {
        let meshCount: Int
        let area: CGFloat
        let maxCoordinate: CGFloat
    }

    static func animationDuration(assets: SpineAssets, animation: String) -> TimeInterval {
        SpineAnimationMetrics.animationDurations(assets: assets)[animation]!
    }

    static func mixDuration(assets: SpineAssets, from: String, to: String) -> Float {
        let drawable = NativeSpineDrawable(
            assets: assets,
            playback: SpinePlayback(animation: from, loop: true, nextAnimation: nil, token: 0)
        )
        drawable.setPlayback(SpinePlayback(animation: to, loop: true, nextAnimation: nil, token: 1))
        return drawable.currentMixDuration(trackIndex: 0)
    }

    static func centerXsDuringTransition(assets: SpineAssets, from: String, to: String, spriteHeight: CGFloat, renderSize: CGSize, steps: Int, delta: Float) -> [CGFloat] {
        let drawable = NativeSpineDrawable(
            assets: assets,
            playback: SpinePlayback(animation: from, loop: true, nextAnimation: nil, token: 0)
        )
        _ = drawable.frame(delta: 0, size: renderSize, spriteHeight: spriteHeight, flipped: false)
        drawable.setPlayback(SpinePlayback(animation: to, loop: true, nextAnimation: nil, token: 1))
        return (0..<steps).map { _ in
            let frame = drawable.frame(delta: delta, size: renderSize, spriteHeight: spriteHeight, flipped: false)
            let xs = frame.hitMeshes.flatMap(\.vertices).map(\.x)
            return CGFloat((xs.min()! + xs.max()!) / 2)
        }
    }

    static func centerYsDuringTransition(assets: SpineAssets, from: String, to: String, spriteHeight: CGFloat, renderSize: CGSize, steps: Int, delta: Float) -> [CGFloat] {
        let drawable = NativeSpineDrawable(
            assets: assets,
            playback: SpinePlayback(animation: from, loop: true, nextAnimation: nil, token: 0)
        )
        _ = drawable.frame(delta: 0, size: renderSize, spriteHeight: spriteHeight, flipped: false)
        drawable.setPlayback(SpinePlayback(animation: to, loop: true, nextAnimation: nil, token: 1))
        return (0..<steps).map { _ in
            let frame = drawable.frame(delta: delta, size: renderSize, spriteHeight: spriteHeight, flipped: false)
            let ys = frame.hitMeshes.flatMap(\.vertices).map(\.y)
            return CGFloat((ys.min()! + ys.max()!) / 2)
        }
    }

    static func maxCoordinateMagnitudeDuringTransition(assets: SpineAssets, from: String, to: String, spriteHeight: CGFloat, renderSize: CGSize, steps: Int, delta: Float) -> CGFloat {
        let drawable = NativeSpineDrawable(
            assets: assets,
            playback: SpinePlayback(animation: from, loop: true, nextAnimation: nil, token: 0)
        )
        _ = drawable.frame(delta: 0, size: renderSize, spriteHeight: spriteHeight, flipped: false)
        drawable.setPlayback(SpinePlayback(animation: to, loop: true, nextAnimation: nil, token: 1))

        var magnitude: Float = 0
        for _ in 0..<steps {
            let frame = drawable.frame(delta: delta, size: renderSize, spriteHeight: spriteHeight, flipped: false)
            for vertex in frame.hitMeshes.flatMap(\.vertices) {
                guard vertex.x.isFinite, vertex.y.isFinite else {
                    return .infinity
                }
                magnitude = max(magnitude, abs(vertex.x), abs(vertex.y))
            }
        }
        return CGFloat(magnitude)
    }

    static func renderStats(assets: SpineAssets, from: String, to: String, spriteHeight: CGFloat, renderSize: CGSize, steps: Int, delta: Float) -> [RenderStats] {
        let drawable = NativeSpineDrawable(
            assets: assets,
            playback: SpinePlayback(animation: from, loop: true, nextAnimation: nil, token: 0)
        )
        _ = drawable.frame(delta: 0, size: renderSize, spriteHeight: spriteHeight, flipped: false)
        drawable.setPlayback(SpinePlayback(animation: to, loop: true, nextAnimation: nil, token: 1))
        return (0..<steps).map { _ in
            stats(for: drawable.frame(delta: delta, size: renderSize, spriteHeight: spriteHeight, flipped: false))
        }
    }

    private static func stats(for frame: SpineFrame) -> RenderStats {
        var area: Float = 0
        var maxCoordinate: Float = 0
        for mesh in frame.hitMeshes {
            for vertex in mesh.vertices {
                maxCoordinate = max(maxCoordinate, abs(vertex.x), abs(vertex.y))
            }
            for index in stride(from: 0, to: mesh.indices.count, by: 3) {
                let a = mesh.vertices[Int(mesh.indices[index])]
                let b = mesh.vertices[Int(mesh.indices[index + 1])]
                let c = mesh.vertices[Int(mesh.indices[index + 2])]
                area += abs((b.x - a.x) * (c.y - a.y) - (b.y - a.y) * (c.x - a.x)) / 2
            }
        }
        return RenderStats(meshCount: frame.hitMeshes.count, area: CGFloat(area), maxCoordinate: CGFloat(maxCoordinate))
    }

    static func rootPositions(assets: SpineAssets, animations: [String], spriteHeight: CGFloat, renderSize: CGSize) -> [CGPoint] {
        let drawable = NativeSpineDrawable(
            assets: assets,
            playback: SpinePlayback(animation: animations[0], loop: true, nextAnimation: nil, token: 0)
        )
        return animations.enumerated().map { index, animation in
            drawable.setPlayback(SpinePlayback(animation: animation, loop: true, nextAnimation: nil, token: index))
            let frame = drawable.frame(delta: 0, size: renderSize, spriteHeight: spriteHeight, flipped: false)
            return CGPoint(x: CGFloat(frame.root.x), y: CGFloat(frame.root.y))
        }
    }

}

enum SpineAnimationMetrics {
    static func animationDurations(assets: SpineAssets) -> [String: TimeInterval] {
        let drawable = NativeSpineDrawable(
            assets: assets,
            playback: SpinePlayback(animation: "idle", loop: true, nextAnimation: nil, token: 0)
        )
        return drawable.animationDurations().mapValues(TimeInterval.init)
    }
}

enum SpineAnimationLayout {
    static let baseBottomInset: CGFloat = 40
}
