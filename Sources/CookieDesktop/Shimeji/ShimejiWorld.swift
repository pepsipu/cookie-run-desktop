import AppKit
import Darwin

struct ShimejiWorld {
    enum SurfaceKind: Equatable {
        case floor
        case windowTop
        case windowBottom
    }

    struct Surface: Equatable {
        let y: CGFloat
        let frame: CGRect
        let kind: SurfaceKind
    }

    let screen: CGRect
    let windows: [CGRect]

    static func current() -> ShimejiWorld {
        let screen = NSScreen.main!.visibleFrame
        return ShimejiWorld(screen: screen, windows: windowFrames())
    }

    func clamped(_ origin: CGPoint, bodyFrame: CGRect) -> CGPoint {
        let body = bodyRect(at: origin, bodyFrame: bodyFrame)
        let x = min(max(body.minX, screen.minX), screen.maxX - body.width)
        let y = min(max(body.minY, screen.minY), screen.maxY - body.height)
        return CGPoint(x: x - bodyFrame.minX, y: y - bodyFrame.minY)
    }

    func landing(from current: CGPoint, to proposed: CGPoint, bodyFrame: CGRect) -> Surface? {
        let currentBody = bodyRect(at: current, bodyFrame: bodyFrame)
        let proposedBody = bodyRect(at: proposed, bodyFrame: bodyFrame)
        return fallHits(from: currentBody, to: proposedBody)
            .min { $0.progress < $1.progress }?
            .surface
    }

    func support(at origin: CGPoint, bodyFrame: CGRect) -> Surface? {
        let body = bodyRect(at: origin, bodyFrame: bodyFrame)
        return surfaces(for: body).first { surface in
            abs(surface.y - body.minY) <= 1
        }
    }

    func originY(on surface: Surface, bodyFrame: CGRect) -> CGFloat {
        surface.y - bodyFrame.minY
    }

    func randomOriginX(bodyFrame: CGRect) -> CGFloat {
        CGFloat.random(in: (screen.minX - bodyFrame.minX)...(screen.maxX - bodyFrame.maxX))
    }

    func hasSameGeometry(as other: ShimejiWorld) -> Bool {
        screen == other.screen && sortedWindows == other.sortedWindows
    }

    private var floor: Surface {
        Surface(y: screen.minY, frame: screen, kind: .floor)
    }

    private var sortedWindows: [CGRect] {
        windows.sorted { lhs, rhs in
            if lhs.minX != rhs.minX { return lhs.minX < rhs.minX }
            if lhs.minY != rhs.minY { return lhs.minY < rhs.minY }
            if lhs.width != rhs.width { return lhs.width < rhs.width }
            return lhs.height < rhs.height
        }
    }

    private func fallHits(from currentBody: CGRect, to proposedBody: CGRect) -> [FallHit] {
        topSurfaces(for: proposedBody).compactMap { surface in
            fallHit(surface: surface, from: currentBody.minY, to: proposedBody.minY)
        } + bottomSurfaces(for: proposedBody).compactMap { surface in
            fallHit(surface: surface, from: currentBody.minY, to: proposedBody.minY)
        }
    }

    private func fallHit(surface: Surface, from startY: CGFloat, to endY: CGFloat) -> FallHit? {
        if startY != endY && surface.y <= startY && surface.y >= endY {
            return FallHit(progress: (startY - surface.y) / (startY - endY), surface: surface)
        }
        return nil
    }

    private func surfaces(for body: CGRect) -> [Surface] {
        topSurfaces(for: body) + bottomSurfaces(for: body)
    }

    private func topSurfaces(for body: CGRect) -> [Surface] {
        [floor] + windowSurfaces(for: body, kind: .windowTop)
    }

    private func bottomSurfaces(for body: CGRect) -> [Surface] {
        windowSurfaces(for: body, kind: .windowBottom)
    }

    private func windowSurfaces(for body: CGRect, kind: SurfaceKind) -> [Surface] {
        windows.indices.flatMap { index in
            let window = windows[index]
            let y = kind == .windowTop ? window.maxY : window.minY
            if y + body.height > screen.maxY {
                return [Surface]()
            }

            return visibleSegments(of: window, edgeY: y, behind: index)
                .map { segment in
                    Surface(
                        y: y,
                        frame: CGRect(x: segment.minX, y: window.minY, width: segment.width, height: window.height),
                        kind: kind
                    )
                }
                .filter { containsContactBand(of: body, on: $0.frame) }
        }
    }

    private func visibleSegments(of window: CGRect, edgeY: CGFloat, behind index: Int) -> [Segment] {
        windows[..<index].reduce([Segment(minX: window.minX, maxX: window.maxX)]) { segments, frontWindow in
            if frontWindow.minY < edgeY && edgeY < frontWindow.maxY {
                return segments.flatMap { $0.subtracting(Segment(minX: frontWindow.minX, maxX: frontWindow.maxX)) }
            }
            return segments
        }
    }

    private func containsContactBand(of body: CGRect, on frame: CGRect) -> Bool {
        let inset = body.width * 0.3
        let minX = body.minX + inset
        let maxX = body.maxX - inset
        return maxX >= frame.minX && minX <= frame.maxX
    }

    private func bodyRect(at origin: CGPoint, bodyFrame: CGRect) -> CGRect {
        CGRect(
            x: origin.x + bodyFrame.minX,
            y: origin.y + bodyFrame.minY,
            width: bodyFrame.width,
            height: bodyFrame.height
        )
    }

    private struct FallHit {
        let progress: CGFloat
        let surface: Surface
    }

    private struct Segment {
        let minX: CGFloat
        let maxX: CGFloat

        var width: CGFloat {
            maxX - minX
        }

        func subtracting(_ other: Segment) -> [Segment] {
            let overlapMin = max(minX, other.minX)
            let overlapMax = min(maxX, other.maxX)
            if overlapMin >= overlapMax {
                return [self]
            }

            return [
                Segment(minX: minX, maxX: overlapMin),
                Segment(minX: overlapMax, maxX: maxX),
            ].filter { $0.width > 0 }
        }
    }

    private static func windowFrames() -> [CGRect] {
        let ownerPID = getpid()
        let screenTop = NSScreen.main!.frame.maxY
        let windows = CGWindowListCopyWindowInfo(.optionOnScreenOnly, kCGNullWindowID) as! [[String: Any]]

        return windows.compactMap { window in
            let layer = window[kCGWindowLayer as String] as! Int
            let pid = window[kCGWindowOwnerPID as String] as! pid_t
            let bounds = window[kCGWindowBounds as String] as! NSDictionary
            var rect = CGRect.zero
            CGRectMakeWithDictionaryRepresentation(bounds, &rect)

            if layer != 0 || pid == ownerPID || rect.width <= 0 || rect.height <= 0 {
                return nil
            }

            return CGRect(x: rect.minX, y: screenTop - rect.maxY, width: rect.width, height: rect.height)
        }
    }
}
