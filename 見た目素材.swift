import SpriteKit
import UIKit

// 発光テクスチャなどの見た目素材をコードで生成するヘルパー
enum Visual {
    static let glowDot = radialGlow(diameter: 32, color: .white)

    // 中心が明るく外へ柔らかく消える放射状グラデーション
    static func radialGlow(diameter: CGFloat, color: UIColor) -> SKTexture {
        let size = CGSize(width: diameter, height: diameter)
        let renderer = UIGraphicsImageRenderer(size: size)
        let image = renderer.image { ctx in
            let colors = [
                color.withAlphaComponent(1.0).cgColor,
                color.withAlphaComponent(0.55).cgColor,
                color.withAlphaComponent(0.0).cgColor,
            ] as CFArray
            let locations: [CGFloat] = [0.0, 0.25, 1.0]
            let space = CGColorSpaceCreateDeviceRGB()
            guard let gradient = CGGradient(colorsSpace: space, colors: colors, locations: locations) else { return }
            let c = CGPoint(x: diameter / 2, y: diameter / 2)
            ctx.cgContext.drawRadialGradient(
                gradient,
                startCenter: c, startRadius: 0,
                endCenter: c, endRadius: diameter / 2,
                options: []
            )
        }
        return SKTexture(image: image)
    }

    // トゲ（障害物）の星形パス
    static func spikePath(points: Int, outerRadius: CGFloat, innerRadius: CGFloat) -> CGPath {
        let path = CGMutablePath()
        let total = points * 2
        for i in 0..<total {
            let r = i.isMultiple(of: 2) ? outerRadius : innerRadius
            let a = CGFloat(i) / CGFloat(total) * 2 * .pi - .pi / 2
            let p = CGPoint(x: cos(a) * r, y: sin(a) * r)
            if i == 0 {
                path.move(to: p)
            } else {
                path.addLine(to: p)
            }
        }
        path.closeSubpath()
        return path
    }
}
