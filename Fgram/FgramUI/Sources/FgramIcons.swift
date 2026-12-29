import UIKit

public enum FgramIcons {
    /// Traced silhouette coordinates of the Fgram swift/swallow emblem normalized around (0, 0) in [-0.5, 0.5].
    public static let swiftContourPoints: [CGPoint] = [
        CGPoint(x: -0.43077, y: -0.48780),
        CGPoint(x: -0.32676, y: -0.47346),
        CGPoint(x: -0.19978, y: -0.44458),
        CGPoint(x: -0.02475, y: -0.38433),
        CGPoint(x: 0.09362, y: -0.32371),
        CGPoint(x: 0.18615, y: -0.25430),
        CGPoint(x: 0.22758, y: -0.20409),
        CGPoint(x: 0.26722, y: -0.12159),
        CGPoint(x: 0.32389, y: -0.13773),
        CGPoint(x: 0.39060, y: -0.13773),
        CGPoint(x: 0.42288, y: -0.12895),
        CGPoint(x: 0.50000, y: -0.08608),
        CGPoint(x: 0.46951, y: -0.08016),
        CGPoint(x: 0.42862, y: -0.06259),
        CGPoint(x: 0.38128, y: -0.02116),
        CGPoint(x: 0.35778, y: 0.01112),
        CGPoint(x: 0.28497, y: 0.15818),
        CGPoint(x: 0.20696, y: 0.26506),
        CGPoint(x: 0.13164, y: 0.34326),
        CGPoint(x: 0.06851, y: 0.39778),
        CGPoint(x: -0.00108, y: 0.44996),
        CGPoint(x: -0.06205, y: 0.48763),
        CGPoint(x: 0.01237, y: 0.37339),
        CGPoint(x: 0.06151, y: 0.27511),
        CGPoint(x: 0.09613, y: 0.15674),
        CGPoint(x: 0.09900, y: 0.12446),
        CGPoint(x: 0.09290, y: 0.11783),
        CGPoint(x: 0.04555, y: 0.11765),
        CGPoint(x: -0.02116, y: 0.13791),
        CGPoint(x: -0.43974, y: 0.36137),
        CGPoint(x: -0.18113, y: 0.15674),
        CGPoint(x: -0.12482, y: 0.09864),
        CGPoint(x: -0.14024, y: 0.09182),
        CGPoint(x: -0.29304, y: 0.09182),
        CGPoint(x: -0.49892, y: 0.10438),
        CGPoint(x: -0.07353, y: 0.00556),
        CGPoint(x: -0.00395, y: -0.02636),
        CGPoint(x: 0.03515, y: -0.05990),
        CGPoint(x: 0.01524, y: -0.10079),
        CGPoint(x: -0.03121, y: -0.16750),
        CGPoint(x: -0.09433, y: -0.24211),
        CGPoint(x: -0.16679, y: -0.31456),
        CGPoint(x: -0.30237, y: -0.41553),
    ]

    public static func swiftBezierPath(in rect: CGRect, flipY: Bool = false) -> UIBezierPath {
        let pts = self.swiftContourPoints
        let path = UIBezierPath()
        guard pts.count >= 3 else { return path }

        let scale = min(rect.width, rect.height)
        let cx = rect.midX
        let cy = rect.midY
        func map(_ p: CGPoint) -> CGPoint {
            let yVal = flipY ? -p.y : p.y
            return CGPoint(x: cx + p.x * scale, y: cy + yVal * scale)
        }

        let mapped = pts.map(map)
        let firstMid = CGPoint(x: (mapped[0].x + mapped[1].x) * 0.5, y: (mapped[0].y + mapped[1].y) * 0.5)
        path.move(to: firstMid)
        for i in 1 ... mapped.count {
            let curr = mapped[i % mapped.count]
            let next = mapped[(i + 1) % mapped.count]
            let mid = CGPoint(x: (curr.x + next.x) * 0.5, y: (curr.y + next.y) * 0.5)
            path.addQuadCurve(to: mid, controlPoint: curr)
        }
        path.close()
        return path
    }

    public static func settingsRowIcon() -> UIImage {
        let size = CGSize(width: 29.0, height: 29.0)
        let renderer = UIGraphicsImageRenderer(size: size)
        return renderer.image { _ in
            let rect = CGRect(origin: .zero, size: size)
            let bg = UIBezierPath(roundedRect: rect, cornerRadius: 7.0)
            UIColor(white: 0.08, alpha: 1.0).setFill()
            bg.fill()

            let birdPath = self.swiftBezierPath(in: rect.insetBy(dx: 5.0, dy: 5.0))
            UIColor.white.setFill()
            birdPath.fill()
        }.withRenderingMode(.alwaysOriginal)
    }

    public static func monochromeTemplateIcon() -> UIImage {
        let size = CGSize(width: 28.0, height: 28.0)
        let renderer = UIGraphicsImageRenderer(size: size)
        return renderer.image { _ in
            let rect = CGRect(origin: .zero, size: size).insetBy(dx: 3.0, dy: 3.0)
            let birdPath = self.swiftBezierPath(in: rect)
            UIColor.white.setFill()
            birdPath.fill()
        }.withRenderingMode(.alwaysTemplate)
    }
}
