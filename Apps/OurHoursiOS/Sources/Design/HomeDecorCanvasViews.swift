import OurHoursCore
import SwiftUI

struct HomeAuraDecorView: View {
    let decor: HomeAuraDecor
    let isTogether: Bool
    var compact: Bool = false
    var animated: Bool = true

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if decor == .none {
            EmptyView()
        } else if !animated || reduceMotion {
            Canvas { context, size in
                drawAura(in: &context, size: size, time: 1.5)
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        } else {
            TimelineView(.animation(minimumInterval: 1 / 30, paused: false)) { timeline in
                let t = timeline.date.timeIntervalSinceReferenceDate
                Canvas { context, size in
                    drawAura(in: &context, size: size, time: t)
                }
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }

    private func drawAura(in context: inout GraphicsContext, size: CGSize, time: TimeInterval) {
        let minDim = min(size.width, size.height)
        let cx = size.width * 0.5
        let cy = size.height * 0.5

        switch decor {
        case .none:
            break

        case .stardustRing:
            let ringRadiusX = minDim * 0.45
            let ringRadiusY = minDim * 0.35
            let ringRect = CGRect(x: cx - ringRadiusX, y: cy - ringRadiusY, width: ringRadiusX * 2, height: ringRadiusY * 2)
            context.stroke(
                Path(ellipseIn: ringRect),
                with: .color(Color(red: 1.0, green: 0.90, blue: 0.58).opacity(compact ? 0.55 : 0.42)),
                style: StrokeStyle(lineWidth: compact ? 1.4 : 2.2, dash: [4, 6])
            )
            let count = 10
            for i in 0..<count {
                let angle = (Double(i) / Double(count)) * .pi * 2 + time * 0.28
                let px = cx + cos(angle) * ringRadiusX
                let py = cy + sin(angle) * ringRadiusY
                let pulse = 0.72 + 0.28 * sin(time * 2.1 + Double(i))
                let starR = minDim * (i.isMultiple(of: 2) ? 0.042 : 0.026) * pulse
                let star = fourPointStarPath(center: CGPoint(x: px, y: py), radius: starR)
                let col = i.isMultiple(of: 2)
                    ? Color(red: 1.0, green: 0.88, blue: 0.46)
                    : Color.white
                context.fill(star, with: .color(col.opacity(0.92)))
            }

        case .moonlitGlow:
            let glowR = minDim * 0.48
            context.fill(
                Path(ellipseIn: CGRect(x: cx - glowR, y: cy - glowR, width: glowR * 2, height: glowR * 2)),
                with: .radialGradient(
                    Gradient(colors: [
                        Color(red: 0.56, green: 0.64, blue: 1.0).opacity(compact ? 0.42 : 0.34),
                        Color(red: 0.78, green: 0.74, blue: 1.0).opacity(0.14),
                        .clear
                    ]),
                    center: CGPoint(x: cx, y: cy),
                    startRadius: glowR * 0.1,
                    endRadius: glowR
                )
            )
            let moonCenter = CGPoint(x: cx - minDim * 0.34, y: cy - minDim * 0.28)
            let moonR = minDim * 0.095
            var ctx = context
            ctx.translateBy(x: moonCenter.x, y: moonCenter.y)
            ctx.rotate(by: .degrees(-18 + sin(time * 0.7) * 5))
            var crescent = Path()
            crescent.move(to: CGPoint(x: 0, y: -moonR))
            crescent.addCurve(
                to: CGPoint(x: 0, y: moonR),
                control1: CGPoint(x: -moonR * 1.15, y: -moonR * 0.55),
                control2: CGPoint(x: -moonR * 1.15, y: moonR * 0.55)
            )
            crescent.addCurve(
                to: CGPoint(x: 0, y: -moonR),
                control1: CGPoint(x: -moonR * 0.42, y: moonR * 0.48),
                control2: CGPoint(x: -moonR * 0.42, y: -moonR * 0.48)
            )
            crescent.closeSubpath()
            ctx.fill(crescent, with: .color(Color(red: 1.0, green: 0.93, blue: 0.62)))
            ctx.stroke(crescent, with: .color(.white.opacity(0.85)), style: StrokeStyle(lineWidth: 0.9, lineJoin: .round))
            let starOffsets: [(Double, Double, Double)] = [
                (0.32, -0.26, 0.036), (0.38, 0.14, 0.028), (-0.32, 0.26, 0.032), (0.04, -0.38, 0.025)
            ]
            for (idx, (ox, oy, sr)) in starOffsets.enumerated() {
                let tw = 0.65 + 0.35 * sin(time * 2.4 + Double(idx) * 1.5)
                let star = fourPointStarPath(center: CGPoint(x: cx + minDim * ox, y: cy + minDim * oy), radius: minDim * sr * tw)
                context.fill(star, with: .color(Color(red: 1.0, green: 0.96, blue: 0.72).opacity(0.92)))
            }

        case .heartOrbit:
            let rx = minDim * 0.44
            let ry = minDim * 0.34
            context.stroke(
                Path(ellipseIn: CGRect(x: cx - rx, y: cy - ry, width: rx * 2, height: ry * 2)),
                with: .color(Color(red: 1.0, green: 0.62, blue: 0.78).opacity(0.42)),
                style: StrokeStyle(lineWidth: compact ? 1.5 : 2.2)
            )
            for i in 0..<6 {
                let angle = (Double(i) / 6.0) * .pi * 2 + time * 0.34
                let hx = cx + cos(angle) * rx
                let hy = cy + sin(angle) * ry
                let hSize = minDim * (i.isMultiple(of: 2) ? 0.08 : 0.06)
                let hp = heartPath(center: CGPoint(x: hx, y: hy), size: hSize)
                let col = i.isMultiple(of: 2)
                    ? Color(red: 1.0, green: 0.50, blue: 0.68)
                    : Color(red: 1.0, green: 0.74, blue: 0.84)
                context.fill(hp, with: .color(col.opacity(0.88)))
                context.stroke(hp, with: .color(.white.opacity(0.85)), style: StrokeStyle(lineWidth: 0.8))
            }

        case .rainbowHalo:
            let radius = minDim * 0.44
            let ringRect = CGRect(x: cx - radius, y: cy - radius * 0.86, width: radius * 2, height: radius * 1.72)
            let ringColors: [Color] = [
                Color(red: 1.0, green: 0.56, blue: 0.74),
                Color(red: 1.0, green: 0.86, blue: 0.46),
                Color(red: 0.48, green: 0.92, blue: 0.78),
                Color(red: 0.46, green: 0.78, blue: 1.0),
                Color(red: 0.76, green: 0.60, blue: 1.0),
                Color(red: 1.0, green: 0.56, blue: 0.74)
            ]
            context.stroke(
                Path(ellipseIn: ringRect),
                with: .conicGradient(
                    Gradient(colors: ringColors),
                    center: CGPoint(x: cx, y: cy),
                    angle: .radians(time * 0.32)
                ),
                style: StrokeStyle(lineWidth: compact ? 4.5 : 8.5)
            )
            let innerRect = ringRect.insetBy(dx: compact ? 4 : 8, dy: compact ? 4 : 8)
            context.stroke(
                Path(ellipseIn: innerRect),
                with: .color(Color.white.opacity(0.65)),
                style: StrokeStyle(lineWidth: compact ? 1.2 : 2.0)
            )

        case .auroraVeil:
            let w = minDim * 0.94
            let h = minDim * 0.52
            for waveIdx in 0..<2 {
                var path = Path()
                let stepCount = 24
                let baseY = cy + (waveIdx == 0 ? -h * 0.14 : h * 0.16)
                for s in 0...stepCount {
                    let frac = Double(s) / Double(stepCount)
                    let x = (cx - w * 0.5) + frac * w
                    let dy = sin(frac * .pi * 2.2 + time * (waveIdx == 0 ? 0.9 : -0.75) + Double(waveIdx)) * h * 0.22
                    let pt = CGPoint(x: x, y: baseY + dy)
                    if s == 0 {
                        path.move(to: pt)
                    } else {
                        path.addLine(to: pt)
                    }
                }
                let grad: GraphicsContext.Shading = .linearGradient(
                    Gradient(colors: [
                        Color(red: 0.34, green: 0.92, blue: 0.80).opacity(0.0),
                        Color(red: 0.34, green: 0.92, blue: 0.80).opacity(0.54),
                        Color(red: 0.54, green: 0.64, blue: 1.00).opacity(0.58),
                        Color(red: 1.00, green: 0.60, blue: 0.86).opacity(0.50),
                        Color(red: 1.00, green: 0.60, blue: 0.86).opacity(0.0)
                    ]),
                    startPoint: CGPoint(x: cx - w * 0.5, y: cy),
                    endPoint: CGPoint(x: cx + w * 0.5, y: cy)
                )
                context.stroke(
                    path,
                    with: grad,
                    style: StrokeStyle(lineWidth: compact ? 10 : 22, lineCap: .round, lineJoin: .round)
                )
            }

        case .goldenCrownRing:
            let rayCount = 14
            let innerR = minDim * 0.26
            let outerR = minDim * 0.47
            for i in 0..<rayCount {
                let angle = (Double(i) / Double(rayCount)) * .pi * 2 + time * 0.14
                var ray = Path()
                ray.move(to: CGPoint(x: cx + cos(angle) * innerR, y: cy + sin(angle) * innerR))
                ray.addLine(to: CGPoint(x: cx + cos(angle) * outerR, y: cy + sin(angle) * outerR))
                context.stroke(
                    ray,
                    with: .color(Color(red: 1.0, green: 0.86, blue: 0.42).opacity(i.isMultiple(of: 2) ? 0.55 : 0.30)),
                    style: StrokeStyle(lineWidth: compact ? 2.0 : 3.6, lineCap: .round)
                )
            }
            let haloR = minDim * 0.41
            context.stroke(
                Path(ellipseIn: CGRect(x: cx - haloR, y: cy - haloR * 0.86, width: haloR * 2, height: haloR * 1.72)),
                with: .color(Color(red: 1.0, green: 0.84, blue: 0.34).opacity(0.76)),
                style: StrokeStyle(lineWidth: compact ? 1.8 : 3.0)
            )
            for i in 0..<4 {
                let angle = Double(i) * (.pi * 0.5) + .pi * 0.25 + time * 0.22
                let pt = CGPoint(x: cx + cos(angle) * haloR, y: cy + sin(angle) * haloR * 0.86)
                context.fill(
                    fourPointStarPath(center: pt, radius: minDim * 0.044),
                    with: .color(Color(red: 1.0, green: 0.94, blue: 0.62))
                )
            }

        case .celestialHalo:
            let outerR = minDim * 0.46
            let innerR = minDim * 0.37
            let haloGrad: GraphicsContext.Shading = .linearGradient(
                Gradient(colors: [
                    Color(red: 0.64, green: 0.86, blue: 1.00).opacity(0.74),
                    Color(red: 0.94, green: 0.78, blue: 1.00).opacity(0.68),
                    Color(red: 1.00, green: 0.92, blue: 0.66).opacity(0.76)
                ]),
                startPoint: CGPoint(x: cx - outerR, y: cy - outerR),
                endPoint: CGPoint(x: cx + outerR, y: cy + outerR)
            )
            context.stroke(
                Path(ellipseIn: CGRect(x: cx - outerR, y: cy - outerR * 0.86, width: outerR * 2, height: outerR * 1.72)),
                with: haloGrad,
                style: StrokeStyle(lineWidth: compact ? 1.8 : 2.8)
            )
            context.stroke(
                Path(ellipseIn: CGRect(x: cx - innerR, y: cy - innerR * 0.86, width: innerR * 2, height: innerR * 1.72)),
                with: .color(Color.white.opacity(0.45)),
                style: StrokeStyle(lineWidth: compact ? 1.0 : 1.6, dash: [3, 5])
            )
            for i in 0..<6 {
                let angle = (Double(i) / 6.0) * .pi * 2 + time * 0.24
                let pt = CGPoint(x: cx + cos(angle) * outerR, y: cy + sin(angle) * outerR * 0.86)
                let col = i.isMultiple(of: 2) ? Color(red: 1.0, green: 0.94, blue: 0.66) : Color.white
                context.fill(fourPointStarPath(center: pt, radius: minDim * (i == 0 ? 0.052 : 0.032)), with: .color(col.opacity(0.95)))
            }
        }
    }
}

struct HomeSkyMotifDecorView: View {
    let decor: HomeSkyMotifDecor
    let isTogether: Bool
    var compact: Bool = false
    var animated: Bool = true

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if decor == .none {
            EmptyView()
        } else if !animated || reduceMotion {
            Canvas { context, size in
                drawSkyMotif(in: &context, size: size, time: 1.5)
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        } else {
            TimelineView(.animation(minimumInterval: 1 / 30, paused: false)) { timeline in
                let t = timeline.date.timeIntervalSinceReferenceDate
                Canvas { context, size in
                    drawSkyMotif(in: &context, size: size, time: t)
                }
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }

    private func drawSkyMotif(in context: inout GraphicsContext, size: CGSize, time: TimeInterval) {
        let w = size.width
        let h = size.height
        let topY: Double = compact ? max(6, h * 0.08) : 64

        switch decor {
        case .none:
            break

        case .pastelGarland:
            let sag = compact ? h * 0.20 : 34.0
            var cord = Path()
            cord.move(to: CGPoint(x: w * 0.04, y: topY))
            cord.addQuadCurve(
                to: CGPoint(x: w * 0.96, y: topY),
                control: CGPoint(x: w * 0.50, y: topY + sag * 2.0)
            )
            context.stroke(cord, with: .color(.white.opacity(0.86)), style: StrokeStyle(lineWidth: compact ? 1.4 : 2.0, lineCap: .round))

            let palette: [Color] = [
                Color(red: 1.0, green: 0.64, blue: 0.78),
                Color(red: 0.56, green: 0.84, blue: 1.0),
                Color(red: 1.0, green: 0.88, blue: 0.48),
                Color(red: 0.58, green: 0.90, blue: 0.78),
                Color(red: 0.78, green: 0.66, blue: 1.0)
            ]
            let count = compact ? 7 : 11
            let flagW = compact ? w * 0.068 : 20.0
            let flagH = compact ? h * 0.16 : 24.0
            for i in 0..<count {
                let u = (Double(i) + 0.65) / (Double(count) + 0.3)
                let omt = 1.0 - u
                let px = omt * omt * (w * 0.04) + 2 * omt * u * (w * 0.50) + u * u * (w * 0.96)
                let py = omt * omt * topY + 2 * omt * u * (topY + sag * 2.0) + u * u * topY
                let sway = sin(time * 1.4 + Double(i) * 0.7) * 5.0
                var ctx = context
                ctx.translateBy(x: px, y: py)
                ctx.rotate(by: .degrees(sway))
                var flag = Path()
                flag.move(to: CGPoint(x: -flagW * 0.5, y: 0))
                flag.addLine(to: CGPoint(x: flagW * 0.5, y: 0))
                flag.addLine(to: CGPoint(x: 0, y: flagH))
                flag.closeSubpath()
                ctx.fill(flag, with: .color(palette[i % palette.count].opacity(0.92)))
                ctx.stroke(flag, with: .color(.white.opacity(0.85)), style: StrokeStyle(lineWidth: 1.0, lineJoin: .round))
            }

        case .moonStarMobile:
            let anchors: [(xFrac: Double, len: Double, kind: Int)] = compact
                ? [(0.22, h * 0.24, 0), (0.50, h * 0.32, 1), (0.78, h * 0.22, 2)]
                : [(0.16, 48, 0), (0.34, 68, 1), (0.68, 54, 2), (0.84, 72, 0)]
            for (idx, item) in anchors.enumerated() {
                let ax = w * item.xFrac
                let swayX = sin(time * 1.1 + Double(idx) * 1.3) * (compact ? 2.5 : 5.0)
                let ay = topY + item.len
                var stringPath = Path()
                stringPath.move(to: CGPoint(x: ax, y: topY - 4))
                stringPath.addLine(to: CGPoint(x: ax + swayX, y: ay))
                context.stroke(stringPath, with: .color(.white.opacity(0.75)), style: StrokeStyle(lineWidth: 1.2))

                let endPt = CGPoint(x: ax + swayX, y: ay)
                let scale = compact ? 0.68 : 1.0
                if item.kind == 0 {
                    let star = fivePointStarPath(center: endPt, outerRadius: 10 * scale, innerRadius: 4.8 * scale)
                    context.fill(star, with: .color(Color(red: 1.0, green: 0.90, blue: 0.44)))
                    context.stroke(star, with: .color(.white), style: StrokeStyle(lineWidth: 1.1, lineJoin: .round))
                } else if item.kind == 1 {
                    let moonR = 11.5 * scale
                    let moon = Path(ellipseIn: CGRect(x: endPt.x - moonR, y: endPt.y - moonR, width: moonR * 2, height: moonR * 2))
                    context.fill(moon, with: .color(Color(red: 1.0, green: 0.94, blue: 0.62)))
                    context.stroke(moon, with: .color(Color(red: 0.95, green: 0.78, blue: 0.32)), style: StrokeStyle(lineWidth: 1.2))
                } else {
                    let cloud = Path(roundedRect: CGRect(x: endPt.x - 13 * scale, y: endPt.y - 7 * scale, width: 26 * scale, height: 14 * scale), cornerRadius: 7 * scale)
                    context.fill(cloud, with: .color(.white.opacity(0.92)))
                }
            }

        case .paperPlaneTrail:
            let yBase = topY + (compact ? h * 0.24 : 52)
            var trail = Path()
            trail.move(to: CGPoint(x: w * 0.06, y: yBase + (compact ? 8 : 26)))
            trail.addCurve(
                to: CGPoint(x: w * 0.84, y: yBase - (compact ? 6 : 18)),
                control1: CGPoint(x: w * 0.32, y: yBase - (compact ? 14 : 34)),
                control2: CGPoint(x: w * 0.56, y: yBase + (compact ? 16 : 36))
            )
            context.stroke(trail, with: .color(.white.opacity(0.75)), style: StrokeStyle(lineWidth: compact ? 1.4 : 2.0, lineCap: .round, dash: [5, 5]))

            let bob = sin(time * 1.4) * (compact ? 2.5 : 5.0)
            let planePt = CGPoint(x: w * 0.86, y: yBase - (compact ? 6 : 18) + bob)
            drawPaperAirplane(in: &context, center: planePt, scale: compact ? 0.65 : 1.0, angle: -0.22)

            if !compact {
                let leftPt = CGPoint(x: w * 0.16, y: yBase + 26 - bob * 0.6)
                drawPaperAirplane(in: &context, center: leftPt, scale: 0.76, angle: -0.35)
            }

        case .polaroidFloat:
            let frames: [(xFrac: Double, yOff: Double, deg: Double, col: Color)] = compact
                ? [
                    (0.24, h * 0.16, -9, Color(red: 1.0, green: 0.72, blue: 0.82)),
                    (0.76, h * 0.18, 10, Color(red: 0.64, green: 0.86, blue: 1.0))
                ]
                : [
                    (0.16, 48, -10, Color(red: 1.0, green: 0.72, blue: 0.82)),
                    (0.84, 54, 9, Color(red: 0.64, green: 0.86, blue: 1.0)),
                    (0.50, 32, -3, Color(red: 1.0, green: 0.88, blue: 0.54))
                ]
            let s = compact ? 0.64 : 1.0
            for (idx, frame) in frames.enumerated() {
                let floatY = sin(time * 1.1 + Double(idx) * 1.7) * (compact ? 2.0 : 5.0)
                var ctx = context
                ctx.translateBy(x: w * frame.xFrac, y: topY + frame.yOff + floatY)
                ctx.rotate(by: .degrees(frame.deg + sin(time * 0.8 + Double(idx)) * 2.5))
                let card = Path(roundedRect: CGRect(x: -17 * s, y: -20 * s, width: 34 * s, height: 40 * s), cornerRadius: 5 * s)
                ctx.fill(card, with: .color(.white.opacity(0.95)))
                ctx.stroke(card, with: .color(FoamTheme.ink.opacity(0.14)), style: StrokeStyle(lineWidth: 1))
                let photo = Path(roundedRect: CGRect(x: -13 * s, y: -16 * s, width: 26 * s, height: 24 * s), cornerRadius: 3 * s)
                ctx.fill(photo, with: .color(frame.col.opacity(0.85)))
                let hp = heartPath(center: CGPoint(x: 0, y: -4 * s), size: 9 * s)
                ctx.fill(hp, with: .color(.white.opacity(0.92)))
            }

        case .hotAirBalloon:
            let balloons: [(xFrac: Double, yOff: Double, scale: Double, color: Color)] = compact
                ? [(0.26, h * 0.18, 0.56, Color(red: 1.0, green: 0.58, blue: 0.66)), (0.75, h * 0.22, 0.48, Color(red: 0.44, green: 0.78, blue: 1.0))]
                : [(0.17, 52, 1.0, Color(red: 1.0, green: 0.58, blue: 0.66)), (0.83, 68, 0.84, Color(red: 0.44, green: 0.78, blue: 1.0))]
            for (idx, b) in balloons.enumerated() {
                let floatY = sin(time * 0.9 + Double(idx) * 1.9) * (compact ? 2.5 : 6.0)
                let center = CGPoint(x: w * b.xFrac, y: topY + b.yOff + floatY)
                let sc = b.scale
                let env = Path(ellipseIn: CGRect(x: center.x - 16 * sc, y: center.y - 20 * sc, width: 32 * sc, height: 34 * sc))
                context.fill(env, with: .color(b.color.opacity(0.92)))
                context.stroke(env, with: .color(.white.opacity(0.9)), style: StrokeStyle(lineWidth: 1.4))
                let stripe = Path(ellipseIn: CGRect(x: center.x - 6 * sc, y: center.y - 19 * sc, width: 12 * sc, height: 32 * sc))
                context.fill(stripe, with: .color(Color.white.opacity(0.45)))
                let basket = Path(roundedRect: CGRect(x: center.x - 6 * sc, y: center.y + 18 * sc, width: 12 * sc, height: 8 * sc), cornerRadius: 2 * sc)
                context.fill(basket, with: .color(Color(red: 0.74, green: 0.54, blue: 0.34)))
                for ropeX in [-4.0, 4.0] {
                    var rope = Path()
                    rope.move(to: CGPoint(x: center.x + ropeX * sc, y: center.y + 13 * sc))
                    rope.addLine(to: CGPoint(x: center.x + ropeX * 0.7 * sc, y: center.y + 18 * sc))
                    context.stroke(rope, with: .color(FoamTheme.ink.opacity(0.45)), style: StrokeStyle(lineWidth: 0.9))
                }
            }

        case .worldLanterns:
            let lanterns: [(xFrac: Double, yOff: Double, sc: Double)] = compact
                ? [(0.22, h * 0.24, 0.62), (0.50, h * 0.14, 0.70), (0.78, h * 0.22, 0.58)]
                : [(0.15, 64, 0.92), (0.31, 40, 0.74), (0.71, 44, 0.80), (0.85, 68, 0.96)]
            for (idx, l) in lanterns.enumerated() {
                let dy = sin(time * 0.85 + Double(idx) * 1.4) * (compact ? 2.5 : 6.0)
                let pt = CGPoint(x: w * l.xFrac, y: topY + l.yOff + dy)
                let sc = l.sc
                let haloR = 22.0 * sc
                context.fill(
                    Path(ellipseIn: CGRect(x: pt.x - haloR, y: pt.y - haloR, width: haloR * 2, height: haloR * 2)),
                    with: .radialGradient(
                        Gradient(colors: [Color(red: 1.0, green: 0.84, blue: 0.42).opacity(0.45), .clear]),
                        center: pt,
                        startRadius: 0,
                        endRadius: haloR
                    )
                )
                let body = Path(roundedRect: CGRect(x: pt.x - 9 * sc, y: pt.y - 12 * sc, width: 18 * sc, height: 22 * sc), cornerRadius: 6 * sc)
                context.fill(
                    body,
                    with: .linearGradient(
                        Gradient(colors: [Color(red: 1.0, green: 0.94, blue: 0.66), Color(red: 1.0, green: 0.64, blue: 0.34)]),
                        startPoint: CGPoint(x: pt.x, y: pt.y - 12 * sc),
                        endPoint: CGPoint(x: pt.x, y: pt.y + 10 * sc)
                    )
                )
                context.stroke(body, with: .color(.white.opacity(0.85)), style: StrokeStyle(lineWidth: 1.0))
            }

        case .shootingStarArc:
            let meteors: [(startFrac: Double, endFrac: Double, yBase: Double, arcHeight: Double, phaseOffset: Double)] = compact
                ? [(0.14, 0.58, topY + h * 0.34, 16, 0.0), (0.44, 0.88, topY + h * 0.24, 14, 1.8)]
                : [(0.10, 0.48, topY + 72, 28, 0.0), (0.48, 0.90, topY + 54, 24, 2.2), (0.24, 0.70, topY + 96, 32, 4.1)]
            for meteor in meteors {
                let startPt = CGPoint(x: w * meteor.startFrac, y: meteor.yBase)
                let endPt = CGPoint(x: w * meteor.endFrac, y: meteor.yBase - meteor.arcHeight * 0.4)
                let ctrlPt = CGPoint(x: (startPt.x + endPt.x) * 0.5, y: meteor.yBase - meteor.arcHeight)
                var trail = Path()
                trail.move(to: startPt)
                trail.addQuadCurve(to: endPt, control: ctrlPt)
                let trailGrad: GraphicsContext.Shading = .linearGradient(
                    Gradient(colors: [
                        Color.white.opacity(0.0),
                        Color(red: 0.62, green: 0.90, blue: 1.00).opacity(0.55),
                        Color(red: 1.00, green: 0.94, blue: 0.62).opacity(0.92)
                    ]),
                    startPoint: startPt,
                    endPoint: endPt
                )
                context.stroke(trail, with: trailGrad, style: StrokeStyle(lineWidth: compact ? 1.8 : 2.8, lineCap: .round))
                let headR = (compact ? 4.2 : 6.4) * (0.85 + 0.15 * sin(time * 2.4 + meteor.phaseOffset))
                context.fill(fourPointStarPath(center: endPt, radius: headR), with: .color(Color(red: 1.0, green: 0.95, blue: 0.66)))
            }
        }
    }
}

struct HomeParticleDecorView: View {
    let decor: HomeParticleDecor
    let isTogether: Bool
    var compact: Bool = false
    var animated: Bool = true

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private struct SeededParticle {
        let xNorm: Double
        let yPhase: Double
        let speed: Double
        let size: Double
        let driftAmp: Double
        let phase: Double
        let tintIndex: Int
    }

    private static let seeds: [SeededParticle] = [
        SeededParticle(xNorm: 0.08, yPhase: 0.12, speed: 0.038, size: 11, driftAmp: 12, phase: 0.4, tintIndex: 0),
        SeededParticle(xNorm: 0.17, yPhase: 0.48, speed: 0.032, size: 14, driftAmp: 15, phase: 1.3, tintIndex: 1),
        SeededParticle(xNorm: 0.26, yPhase: 0.78, speed: 0.044, size: 10, driftAmp: 10, phase: 2.1, tintIndex: 2),
        SeededParticle(xNorm: 0.34, yPhase: 0.28, speed: 0.035, size: 13, driftAmp: 14, phase: 3.0, tintIndex: 0),
        SeededParticle(xNorm: 0.44, yPhase: 0.62, speed: 0.041, size: 11, driftAmp: 12, phase: 3.9, tintIndex: 3),
        SeededParticle(xNorm: 0.55, yPhase: 0.18, speed: 0.036, size: 15, driftAmp: 13, phase: 4.5, tintIndex: 1),
        SeededParticle(xNorm: 0.64, yPhase: 0.84, speed: 0.030, size: 12, driftAmp: 16, phase: 5.2, tintIndex: 2),
        SeededParticle(xNorm: 0.72, yPhase: 0.40, speed: 0.043, size: 10, driftAmp: 11, phase: 0.8, tintIndex: 0),
        SeededParticle(xNorm: 0.82, yPhase: 0.68, speed: 0.034, size: 14, driftAmp: 14, phase: 2.7, tintIndex: 3),
        SeededParticle(xNorm: 0.91, yPhase: 0.24, speed: 0.039, size: 11, driftAmp: 12, phase: 1.9, tintIndex: 1),
        SeededParticle(xNorm: 0.12, yPhase: 0.88, speed: 0.033, size: 12, driftAmp: 13, phase: 4.1, tintIndex: 2),
        SeededParticle(xNorm: 0.49, yPhase: 0.92, speed: 0.037, size: 10, driftAmp: 10, phase: 5.7, tintIndex: 0),
        SeededParticle(xNorm: 0.78, yPhase: 0.09, speed: 0.040, size: 13, driftAmp: 15, phase: 3.3, tintIndex: 2),
        SeededParticle(xNorm: 0.88, yPhase: 0.54, speed: 0.031, size: 12, driftAmp: 11, phase: 4.8, tintIndex: 3)
    ]

    var body: some View {
        if decor == .none {
            EmptyView()
        } else if !animated || reduceMotion {
            Canvas { context, size in
                drawParticles(in: &context, size: size, time: 1.5)
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        } else {
            TimelineView(.animation(minimumInterval: compact ? (1.0 / 20.0) : (1.0 / 30.0), paused: false)) { timeline in
                let t = timeline.date.timeIntervalSinceReferenceDate
                Canvas { context, size in
                    drawParticles(in: &context, size: size, time: t)
                }
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }

    private func drawParticles(in context: inout GraphicsContext, size: CGSize, time: TimeInterval) {
        let items = compact ? Array(Self.seeds.prefix(8)) : Self.seeds
        let scale = compact ? 0.76 : 1.0
        let driftsDown = (decor == .sakuraPetals || decor == .prismConfetti)

        for item in items {
            let rawCycle = (item.yPhase + time * item.speed).truncatingRemainder(dividingBy: 1.0)
            let normY = driftsDown ? rawCycle : (1.0 - rawCycle)
            let edgeFade = min(1.0, min(normY * 6.0, (1.0 - normY) * 6.0))
            let px = item.xNorm * size.width + sin(time * 0.8 + item.phase) * item.driftAmp * scale
            let py = normY * size.height
            let s = item.size * scale
            let pt = CGPoint(x: px, y: py)

            switch decor {
            case .none:
                break
            case .twinkleStars:
                let tw = 0.65 + 0.35 * sin(time * 2.2 + item.phase)
                let col = item.tintIndex.isMultiple(of: 2)
                    ? Color(red: 1.0, green: 0.92, blue: 0.56)
                    : Color.white
                let path = fourPointStarPath(center: pt, radius: s * 0.65 * tw)
                context.fill(path, with: .color(col.opacity(0.86 * edgeFade)))

            case .floatingHearts:
                let col = item.tintIndex.isMultiple(of: 2)
                    ? Color(red: 1.0, green: 0.58, blue: 0.74)
                    : Color(red: 1.0, green: 0.74, blue: 0.84)
                let hp = heartPath(center: pt, size: s * 0.92)
                context.fill(hp, with: .color(col.opacity(0.68 * edgeFade)))

            case .sakuraPetals:
                var ctx = context
                ctx.translateBy(x: px, y: py)
                ctx.rotate(by: .radians(time * 0.8 + item.phase))
                let petal = Path(ellipseIn: CGRect(x: -s * 0.36, y: -s * 0.56, width: s * 0.72, height: s * 1.12))
                let col = item.tintIndex.isMultiple(of: 2)
                    ? Color(red: 1.0, green: 0.76, blue: 0.86)
                    : Color(red: 1.0, green: 0.86, blue: 0.92)
                ctx.fill(petal, with: .color(col.opacity(0.82 * edgeFade)))

            case .diarySparkles:
                let col = item.tintIndex.isMultiple(of: 2)
                    ? Color(red: 1.0, green: 0.86, blue: 0.48)
                    : Color.white
                let glowR = s * 0.85
                context.fill(
                    Path(ellipseIn: CGRect(x: px - glowR, y: py - glowR, width: glowR * 2, height: glowR * 2)),
                    with: .radialGradient(
                        Gradient(colors: [col.opacity(0.62 * edgeFade), .clear]),
                        center: pt,
                        startRadius: 0,
                        endRadius: glowR
                    )
                )
                context.fill(
                    Path(ellipseIn: CGRect(x: px - s * 0.2, y: py - s * 0.2, width: s * 0.4, height: s * 0.4)),
                    with: .color(.white.opacity(0.88 * edgeFade))
                )

            case .miniAirplanes:
                var ctx = context
                ctx.opacity = 0.78 * edgeFade
                drawPaperAirplane(in: &ctx, center: pt, scale: 0.44 * scale, angle: -0.35 + sin(time + item.phase) * 0.08)

            case .prismConfetti:
                let confettiColors: [Color] = [
                    Color(red: 1.0, green: 0.56, blue: 0.74),
                    Color(red: 1.0, green: 0.86, blue: 0.44),
                    Color(red: 0.48, green: 0.86, blue: 1.0),
                    Color(red: 0.54, green: 0.92, blue: 0.74)
                ]
                var ctx = context
                ctx.translateBy(x: px, y: py)
                ctx.rotate(by: .radians(time * 1.6 + item.phase))
                let ribbon = Path(roundedRect: CGRect(x: -s * 0.44, y: -s * 0.22, width: s * 0.88, height: s * 0.44), cornerRadius: 2)
                ctx.fill(ribbon, with: .color(confettiColors[item.tintIndex % confettiColors.count].opacity(0.84 * edgeFade)))

            case .diamondSparkles:
                let spin = time * 1.1 + item.phase
                var ctx = context
                ctx.translateBy(x: px, y: py)
                ctx.rotate(by: .radians(spin))
                let half = s * 0.56
                var diamond = Path()
                diamond.move(to: CGPoint(x: 0, y: -half))
                diamond.addLine(to: CGPoint(x: half * 0.72, y: 0))
                diamond.addLine(to: CGPoint(x: 0, y: half))
                diamond.addLine(to: CGPoint(x: -half * 0.72, y: 0))
                diamond.closeSubpath()
                let col = item.tintIndex.isMultiple(of: 2)
                    ? Color(red: 0.68, green: 0.94, blue: 1.00)
                    : Color.white
                ctx.fill(diamond, with: .color(col.opacity(0.84 * edgeFade)))
                ctx.stroke(diamond, with: .color(Color.white.opacity(0.92 * edgeFade)), style: StrokeStyle(lineWidth: 0.9))
            }
        }
    }
}

struct HomeTitleBadgeView: View {
    let badge: HomeTitleBadge
    let isTogether: Bool
    var compact: Bool = false

    var body: some View {
        if badge.isNone {
            EmptyView()
        } else {
            HStack(spacing: compact ? 4 : 5) {
                Image(systemName: badge.symbolName)
                    .font(.system(size: compact ? 10 : 12, weight: .bold))
                    .foregroundStyle(accentColor)
                Text(badge.displayTitle)
                    .font(FoamFont.bold(compact ? 10.5 : 12.5, relativeTo: .caption))
                    .foregroundStyle(FoamTheme.ink)
                    .lineLimit(1)
            }
            .padding(.horizontal, compact ? 9 : 12)
            .padding(.vertical, compact ? 4 : 5)
            .background(
                Capsule()
                    .fill(backgroundFill)
                    .overlay {
                        Capsule().strokeBorder(accentColor.opacity(0.45), lineWidth: 1.2)
                    }
            )
            .shadow(color: accentColor.opacity(0.18), radius: compact ? 3 : 6, y: 2)
        }
    }

    private var accentColor: Color {
        switch badge {
        case .none:
            return FoamTheme.ink
        case let .milestone(rank):
            switch rank {
            case .spark: return FoamTheme.warmAccent
            case .harmony: return Color(red: 0.88, green: 0.36, blue: 0.58)
            case .voyager: return Color(red: 0.36, green: 0.44, blue: 0.92)
            case .legend: return Color(red: 0.86, green: 0.58, blue: 0.12)
            }
        case let .mission(id):
            if let def = PairMissionCatalog.definition(for: id) {
                return def.category.accentColor
            }
            return FoamTheme.warmAccent
        }
    }

    private var backgroundFill: Color {
        if case .milestone(.legend) = badge {
            return Color(red: 1.0, green: 0.97, blue: 0.86).opacity(0.95)
        }
        return Color.white.opacity(0.92)
    }
}

// MARK: - Shared Canvas Geometry Helpers

private func fourPointStarPath(center: CGPoint, radius: Double) -> Path {
    var star = Path()
    star.move(to: CGPoint(x: center.x, y: center.y - radius))
    star.addQuadCurve(to: CGPoint(x: center.x + radius, y: center.y), control: CGPoint(x: center.x + radius * 0.24, y: center.y - radius * 0.24))
    star.addQuadCurve(to: CGPoint(x: center.x, y: center.y + radius), control: CGPoint(x: center.x + radius * 0.24, y: center.y + radius * 0.24))
    star.addQuadCurve(to: CGPoint(x: center.x - radius, y: center.y), control: CGPoint(x: center.x - radius * 0.24, y: center.y + radius * 0.24))
    star.addQuadCurve(to: CGPoint(x: center.x, y: center.y - radius), control: CGPoint(x: center.x - radius * 0.24, y: center.y - radius * 0.24))
    star.closeSubpath()
    return star
}

private func fivePointStarPath(center: CGPoint, outerRadius: Double, innerRadius: Double) -> Path {
    var path = Path()
    for i in 0..<10 {
        let r = i.isMultiple(of: 2) ? outerRadius : innerRadius
        let angle = -Double.pi * 0.5 + (Double(i) * Double.pi / 5.0)
        let pt = CGPoint(x: center.x + cos(angle) * r, y: center.y + sin(angle) * r)
        if i == 0 {
            path.move(to: pt)
        } else {
            path.addLine(to: pt)
        }
    }
    path.closeSubpath()
    return path
}

private func heartPath(center: CGPoint, size: Double) -> Path {
    let w = size
    let h = size * 0.92
    let topY = center.y - h * 0.22
    var path = Path()
    path.move(to: CGPoint(x: center.x, y: center.y + h * 0.44))
    path.addCurve(
        to: CGPoint(x: center.x - w * 0.5, y: topY),
        control1: CGPoint(x: center.x - w * 0.22, y: center.y + h * 0.26),
        control2: CGPoint(x: center.x - w * 0.5, y: center.y + h * 0.04)
    )
    path.addCurve(
        to: CGPoint(x: center.x, y: center.y - h * 0.14),
        control1: CGPoint(x: center.x - w * 0.5, y: center.y - h * 0.44),
        control2: CGPoint(x: center.x - w * 0.08, y: center.y - h * 0.46)
    )
    path.addCurve(
        to: CGPoint(x: center.x + w * 0.5, y: topY),
        control1: CGPoint(x: center.x + w * 0.08, y: center.y - h * 0.46),
        control2: CGPoint(x: center.x + w * 0.5, y: center.y - h * 0.44)
    )
    path.addCurve(
        to: CGPoint(x: center.x, y: center.y + h * 0.44),
        control1: CGPoint(x: center.x + w * 0.5, y: center.y + h * 0.04),
        control2: CGPoint(x: center.x + w * 0.22, y: center.y + h * 0.26)
    )
    path.closeSubpath()
    return path
}

private func drawPaperAirplane(in context: inout GraphicsContext, center: CGPoint, scale: Double, angle: Double) {
    var ctx = context
    ctx.translateBy(x: center.x, y: center.y)
    ctx.rotate(by: .radians(angle))
    ctx.scaleBy(x: scale, y: scale)

    var body = Path()
    body.move(to: CGPoint(x: 15, y: 0))
    body.addLine(to: CGPoint(x: -12, y: -9))
    body.addLine(to: CGPoint(x: -7, y: 0))
    body.addLine(to: CGPoint(x: -11, y: 9))
    body.closeSubpath()
    ctx.fill(body, with: .color(.white.opacity(0.94)))
    ctx.stroke(body, with: .color(Color(red: 0.46, green: 0.66, blue: 0.90).opacity(0.8)), style: StrokeStyle(lineWidth: 1.4, lineJoin: .round))

    var fold = Path()
    fold.move(to: CGPoint(x: 15, y: 0))
    fold.addLine(to: CGPoint(x: -7, y: 0))
    ctx.stroke(fold, with: .color(Color(red: 0.46, green: 0.66, blue: 0.90).opacity(0.7)), style: StrokeStyle(lineWidth: 1.2))
}
