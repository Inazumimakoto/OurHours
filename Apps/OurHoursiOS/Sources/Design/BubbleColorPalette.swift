import OurHoursCore
import SwiftUI

extension BubbleColorTheme {
    var tintColor: Color {
        switch self {
        case .clear: Color.white.opacity(0.45)
        case .skyBlue: Color(red: 0.28, green: 0.68, blue: 0.99)
        case .sakuraPink: Color(red: 1.00, green: 0.56, blue: 0.76)
        case .lavender: Color(red: 0.66, green: 0.50, blue: 0.98)
        case .mint: Color(red: 0.24, green: 0.84, blue: 0.68)
        case .honeyYellow: Color(red: 1.00, green: 0.79, blue: 0.22)
        case .coral: Color(red: 1.00, green: 0.48, blue: 0.38)
        case .peachCream: Color(red: 1.00, green: 0.68, blue: 0.52)
        case .matcha: Color(red: 0.44, green: 0.72, blue: 0.30)
        case .sodaPop: Color(red: 0.14, green: 0.84, blue: 0.95)
        case .berryRose: Color(red: 0.88, green: 0.24, blue: 0.54)
        case .sunsetGlow: Color(red: 1.00, green: 0.46, blue: 0.42)
        case .oceanDeep: Color(red: 0.12, green: 0.52, blue: 0.88)
        case .moonlight: Color(red: 0.36, green: 0.42, blue: 0.88)
        case .champagneGold: Color(red: 0.96, green: 0.76, blue: 0.24)
        case .auroraPrism: Color(red: 0.46, green: 0.86, blue: 1.00)
        case .snowCrystal: Color(red: 0.92, green: 0.96, blue: 1.00)
        case .santaRuby: Color(red: 0.90, green: 0.18, blue: 0.28)
        case .chocoMocha: Color(red: 0.64, green: 0.41, blue: 0.28)
        case .crimsonDawn: Color(red: 0.95, green: 0.28, blue: 0.34)
        case .easterPastel: Color(red: 0.98, green: 0.72, blue: 0.88)
        case .milkyWay: Color(red: 0.24, green: 0.34, blue: 0.78)
        case .passportBlue: Color(red: 0.16, green: 0.44, blue: 0.82)
        case .dreamyAurora: Color(red: 0.56, green: 0.74, blue: 0.98)
        case .roseQuartz: Color(red: 0.98, green: 0.62, blue: 0.74)
        case .midnightGalaxy: Color(red: 0.22, green: 0.20, blue: 0.56)
        case .pearlIridescent: Color(red: 0.90, green: 0.92, blue: 0.98)
        }
    }

    var deepTintColor: Color {
        switch self {
        case .clear: Color(red: 0.74, green: 0.84, blue: 0.98)
        case .skyBlue: Color(red: 0.10, green: 0.45, blue: 0.85)
        case .sakuraPink: Color(red: 0.85, green: 0.26, blue: 0.56)
        case .lavender: Color(red: 0.46, green: 0.28, blue: 0.82)
        case .mint: Color(red: 0.09, green: 0.60, blue: 0.46)
        case .honeyYellow: Color(red: 0.88, green: 0.55, blue: 0.08)
        case .coral: Color(red: 0.88, green: 0.24, blue: 0.20)
        case .peachCream: Color(red: 0.92, green: 0.46, blue: 0.30)
        case .matcha: Color(red: 0.22, green: 0.48, blue: 0.16)
        case .sodaPop: Color(red: 0.04, green: 0.56, blue: 0.82)
        case .berryRose: Color(red: 0.60, green: 0.10, blue: 0.36)
        case .sunsetGlow: Color(red: 0.74, green: 0.24, blue: 0.64)
        case .oceanDeep: Color(red: 0.05, green: 0.26, blue: 0.62)
        case .moonlight: Color(red: 0.17, green: 0.20, blue: 0.58)
        case .champagneGold: Color(red: 0.76, green: 0.50, blue: 0.08)
        case .auroraPrism: Color(red: 0.54, green: 0.38, blue: 0.94)
        case .snowCrystal: Color(red: 0.68, green: 0.82, blue: 0.96)
        case .santaRuby: Color(red: 0.62, green: 0.07, blue: 0.16)
        case .chocoMocha: Color(red: 0.40, green: 0.22, blue: 0.13)
        case .crimsonDawn: Color(red: 0.74, green: 0.10, blue: 0.20)
        case .easterPastel: Color(red: 0.56, green: 0.84, blue: 0.76)
        case .milkyWay: Color(red: 0.12, green: 0.16, blue: 0.52)
        case .passportBlue: Color(red: 0.08, green: 0.22, blue: 0.54)
        case .dreamyAurora: Color(red: 0.66, green: 0.46, blue: 0.90)
        case .roseQuartz: Color(red: 0.78, green: 0.32, blue: 0.50)
        case .midnightGalaxy: Color(red: 0.08, green: 0.07, blue: 0.28)
        case .pearlIridescent: Color(red: 0.74, green: 0.68, blue: 0.90)
        }
    }

    var glowColor: Color {
        switch self {
        case .clear: Color.white.opacity(0.95)
        case .skyBlue: Color(red: 0.72, green: 0.92, blue: 1.00)
        case .sakuraPink: Color(red: 1.00, green: 0.84, blue: 0.93)
        case .lavender: Color(red: 0.88, green: 0.82, blue: 1.00)
        case .mint: Color(red: 0.72, green: 0.98, blue: 0.90)
        case .honeyYellow: Color(red: 1.00, green: 0.94, blue: 0.62)
        case .coral: Color(red: 1.00, green: 0.80, blue: 0.74)
        case .peachCream: Color(red: 1.00, green: 0.89, blue: 0.80)
        case .matcha: Color(red: 0.78, green: 0.93, blue: 0.68)
        case .sodaPop: Color(red: 0.64, green: 0.97, blue: 1.00)
        case .berryRose: Color(red: 0.98, green: 0.68, blue: 0.84)
        case .sunsetGlow: Color(red: 1.00, green: 0.82, blue: 0.46)
        case .oceanDeep: Color(red: 0.52, green: 0.84, blue: 1.00)
        case .moonlight: Color(red: 0.76, green: 0.80, blue: 1.00)
        case .champagneGold: Color(red: 1.00, green: 0.95, blue: 0.72)
        case .auroraPrism: Color(red: 0.86, green: 0.98, blue: 1.00)
        case .snowCrystal: Color.white
        case .santaRuby: Color(red: 1.00, green: 0.66, blue: 0.72)
        case .chocoMocha: Color(red: 0.86, green: 0.68, blue: 0.55)
        case .crimsonDawn: Color(red: 1.00, green: 0.86, blue: 0.56)
        case .easterPastel: Color(red: 1.00, green: 0.95, blue: 0.68)
        case .milkyWay: Color(red: 0.56, green: 0.88, blue: 1.00)
        case .passportBlue: Color(red: 0.58, green: 0.84, blue: 1.00)
        case .dreamyAurora: Color(red: 0.98, green: 0.88, blue: 1.00)
        case .roseQuartz: Color(red: 1.00, green: 0.88, blue: 0.94)
        case .midnightGalaxy: Color(red: 0.62, green: 0.56, blue: 1.00)
        case .pearlIridescent: Color(red: 1.00, green: 0.96, blue: 0.98)
        }
    }

    var swatchGradient: LinearGradient {
        switch self {
        case .clear:
            return LinearGradient(
                colors: [Color.white.opacity(0.76), Color.white.opacity(0.18)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        case .sunsetGlow:
            return LinearGradient(
                colors: [
                    Color(red: 1.00, green: 0.84, blue: 0.42),
                    Color(red: 1.00, green: 0.44, blue: 0.40),
                    Color(red: 0.74, green: 0.24, blue: 0.64)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        case .moonlight:
            return LinearGradient(
                colors: [
                    Color(red: 0.78, green: 0.82, blue: 1.00),
                    Color(red: 0.36, green: 0.42, blue: 0.88),
                    Color(red: 0.16, green: 0.19, blue: 0.54)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        case .champagneGold:
            return LinearGradient(
                colors: [
                    Color(red: 1.00, green: 0.96, blue: 0.76),
                    Color(red: 0.96, green: 0.76, blue: 0.24),
                    Color(red: 0.76, green: 0.50, blue: 0.08)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        case .auroraPrism:
            return LinearGradient(
                colors: [
                    Color(red: 0.28, green: 0.90, blue: 1.00),
                    Color(red: 1.00, green: 0.54, blue: 0.82),
                    Color(red: 0.44, green: 0.94, blue: 0.70),
                    Color(red: 0.56, green: 0.42, blue: 0.96)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        case .crimsonDawn:
            return LinearGradient(
                colors: [
                    Color(red: 1.00, green: 0.88, blue: 0.56),
                    Color(red: 0.96, green: 0.30, blue: 0.36),
                    Color(red: 0.74, green: 0.10, blue: 0.20)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        case .easterPastel:
            return LinearGradient(
                colors: [
                    Color(red: 1.00, green: 0.94, blue: 0.66),
                    Color(red: 1.00, green: 0.74, blue: 0.88),
                    Color(red: 0.62, green: 0.94, blue: 0.84),
                    Color(red: 0.78, green: 0.74, blue: 1.00)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        case .milkyWay:
            return LinearGradient(
                colors: [
                    Color(red: 0.56, green: 0.90, blue: 1.00),
                    Color(red: 0.26, green: 0.36, blue: 0.82),
                    Color(red: 0.14, green: 0.15, blue: 0.48)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        case .passportBlue:
            return LinearGradient(
                colors: [
                    Color(red: 0.58, green: 0.86, blue: 1.00),
                    Color(red: 0.16, green: 0.44, blue: 0.82),
                    Color(red: 0.08, green: 0.22, blue: 0.54)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        case .dreamyAurora:
            return LinearGradient(
                colors: [
                    Color(red: 0.54, green: 0.94, blue: 0.88),
                    Color(red: 0.58, green: 0.72, blue: 1.00),
                    Color(red: 0.96, green: 0.64, blue: 0.90)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        case .roseQuartz:
            return LinearGradient(
                colors: [
                    Color(red: 1.00, green: 0.78, blue: 0.46),
                    Color(red: 1.00, green: 0.46, blue: 0.72),
                    Color(red: 0.76, green: 0.44, blue: 0.96)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        case .midnightGalaxy:
            return LinearGradient(
                colors: [
                    Color(red: 0.14, green: 0.78, blue: 0.98),
                    Color(red: 0.66, green: 0.18, blue: 0.80),
                    Color(red: 0.12, green: 0.14, blue: 0.52)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        case .pearlIridescent:
            return LinearGradient(
                colors: [
                    Color(red: 0.46, green: 0.92, blue: 1.00),
                    Color(red: 1.00, green: 0.64, blue: 0.88),
                    Color(red: 0.48, green: 0.98, blue: 0.76),
                    Color(red: 1.00, green: 0.92, blue: 0.48),
                    Color(red: 0.74, green: 0.62, blue: 1.00)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        default:
            return LinearGradient(
                colors: [glowColor, tintColor, deepTintColor],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        }
    }

    var bubbleGradientColors: [Color] {
        switch self {
        case .clear:
            return [Color.white.opacity(0.35), Color.white.opacity(0.14), Color(red: 0.82, green: 0.92, blue: 1.0).opacity(0.24)]
        case .sunsetGlow:
            return [
                Color(red: 1.00, green: 0.86, blue: 0.48).opacity(0.84),
                Color(red: 1.00, green: 0.48, blue: 0.42).opacity(0.86),
                Color(red: 0.76, green: 0.26, blue: 0.66).opacity(0.82)
            ]
        case .auroraPrism:
            return [
                Color(red: 0.34, green: 0.90, blue: 1.00).opacity(0.82),
                Color(red: 1.00, green: 0.56, blue: 0.84).opacity(0.82),
                Color(red: 0.48, green: 0.44, blue: 0.96).opacity(0.84)
            ]
        case .snowCrystal:
            return [
                Color.white.opacity(0.94),
                Color(red: 0.90, green: 0.95, blue: 1.00).opacity(0.88),
                Color(red: 0.70, green: 0.84, blue: 0.98).opacity(0.82)
            ]
        case .easterPastel:
            return [
                Color(red: 1.00, green: 0.95, blue: 0.70).opacity(0.84),
                Color(red: 1.00, green: 0.76, blue: 0.89).opacity(0.82),
                Color(red: 0.64, green: 0.92, blue: 0.84).opacity(0.84)
            ]
        case .milkyWay:
            return [
                Color(red: 0.54, green: 0.88, blue: 1.00).opacity(0.76),
                Color(red: 0.24, green: 0.34, blue: 0.78).opacity(0.86),
                Color(red: 0.12, green: 0.16, blue: 0.52).opacity(0.86)
            ]
        case .passportBlue:
            return [
                Color(red: 0.58, green: 0.86, blue: 1.00).opacity(0.82),
                Color(red: 0.16, green: 0.44, blue: 0.82).opacity(0.86),
                Color(red: 0.08, green: 0.22, blue: 0.54).opacity(0.88)
            ]
        case .dreamyAurora:
            return [
                Color(red: 0.58, green: 0.94, blue: 0.88).opacity(0.80),
                Color(red: 0.62, green: 0.74, blue: 1.00).opacity(0.84),
                Color(red: 0.94, green: 0.62, blue: 0.88).opacity(0.82)
            ]
        case .roseQuartz:
            return [
                Color(red: 1.00, green: 0.93, blue: 0.96).opacity(0.86),
                Color(red: 0.98, green: 0.68, blue: 0.80).opacity(0.84),
                Color(red: 0.82, green: 0.40, blue: 0.56).opacity(0.82)
            ]
        case .midnightGalaxy:
            return [
                Color(red: 0.62, green: 0.56, blue: 1.00).opacity(0.76),
                Color(red: 0.22, green: 0.20, blue: 0.56).opacity(0.88),
                Color(red: 0.08, green: 0.07, blue: 0.28).opacity(0.90)
            ]
        case .pearlIridescent:
            return [
                Color(red: 1.00, green: 0.96, blue: 0.98).opacity(0.92),
                Color(red: 0.90, green: 0.95, blue: 1.00).opacity(0.88),
                Color(red: 0.82, green: 0.78, blue: 0.94).opacity(0.84)
            ]
        default:
            return [
                glowColor.opacity(0.76),
                tintColor.opacity(0.82),
                deepTintColor.opacity(0.80)
            ]
        }
    }

    var isAnimatedPlusColor: Bool {
        switch self {
        case .roseQuartz, .midnightGalaxy, .pearlIridescent:
            true
        default:
            false
        }
    }

    var isAnimatedSpecialColor: Bool {
        switch self {
        case .roseQuartz, .midnightGalaxy, .pearlIridescent, .milkyWay, .dreamyAurora:
            true
        default:
            false
        }
    }

    func bubbleSphereFill(size: CGFloat, time: TimeInterval = 0) -> RadialGradient {
        guard isAnimatedSpecialColor, time != 0 else {
            return RadialGradient(
                colors: bubbleGradientColors,
                center: UnitPoint(x: 0.30, y: 0.28),
                startRadius: 0,
                endRadius: size * 0.82
            )
        }
        let speedX: Double
        let speedY: Double
        let ampX: Double
        let ampY: Double
        switch self {
        case .midnightGalaxy:
            speedX = 1.45; speedY = 1.15; ampX = 0.22; ampY = 0.20
        case .milkyWay:
            speedX = 1.20; speedY = 0.95; ampX = 0.20; ampY = 0.18
        case .dreamyAurora:
            speedX = 1.35; speedY = 1.10; ampX = 0.24; ampY = 0.20
        case .roseQuartz:
            speedX = 1.55; speedY = 1.25; ampX = 0.20; ampY = 0.18
        case .pearlIridescent:
            speedX = 1.65; speedY = 1.35; ampX = 0.24; ampY = 0.20
        default:
            speedX = 1.4; speedY = 1.2; ampX = 0.18; ampY = 0.16
        }
        let driftX = 0.42 + cos(time * speedX) * ampX
        let driftY = 0.38 + sin(time * speedY) * ampY
        return RadialGradient(
            colors: animatedSpecialGradientColors(time: time),
            center: UnitPoint(x: driftX, y: driftY),
            startRadius: 0,
            endRadius: size * 0.92
        )
    }

    func bubbleRimGradient(time: TimeInterval = 0) -> LinearGradient {
        guard isAnimatedSpecialColor, time != 0 else {
            return LinearGradient(
                colors: [
                    glowColor.opacity(0.92),
                    tintColor.opacity(0.32),
                    deepTintColor.opacity(0.72)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        }
        let angle = time * 1.6
        let dx = cos(angle) * 0.5
        let dy = sin(angle) * 0.5
        let colors = animatedSpecialGradientColors(time: time)
        return LinearGradient(
            colors: [
                colors[0].opacity(0.94),
                colors[1].opacity(0.72),
                colors[2].opacity(0.90)
            ],
            startPoint: UnitPoint(x: 0.5 + dx, y: 0.5 + dy),
            endPoint: UnitPoint(x: 0.5 - dx, y: 0.5 - dy)
        )
    }

    func bubbleSurfaceColors(size: CGFloat) -> RadialGradient {
        bubbleSphereFill(size: size)
    }

    private func animatedSpecialGradientColors(time: TimeInterval) -> [Color] {
        func cyclePalette(_ stops: [(Double, Double, Double)], phase: Double, opacity: Double) -> Color {
            let count = stops.count
            guard count > 0 else { return .clear }
            let wrapped = phase.truncatingRemainder(dividingBy: Double(count))
            let positive = wrapped < 0 ? wrapped + Double(count) : wrapped
            let idx = Int(positive) % count
            let nextIdx = (idx + 1) % count
            let t = positive - floor(positive)
            let smoothT = t * t * (3.0 - 2.0 * t)
            let a = stops[idx]
            let b = stops[nextIdx]
            return Color(
                red: a.0 + (b.0 - a.0) * smoothT,
                green: a.1 + (b.1 - a.1) * smoothT,
                blue: a.2 + (b.2 - a.2) * smoothT
            )
            .opacity(opacity)
        }

        switch self {
        case .roseQuartz:
            let cores: [(Double, Double, Double)] = [
                (1.00, 0.95, 0.97),
                (1.00, 0.93, 0.78),
                (0.96, 0.86, 1.00),
                (1.00, 0.87, 0.92)
            ]
            let mids: [(Double, Double, Double)] = [
                (0.99, 0.64, 0.80),
                (1.00, 0.76, 0.56),
                (0.84, 0.60, 0.98),
                (0.98, 0.52, 0.72)
            ]
            let deeps: [(Double, Double, Double)] = [
                (0.84, 0.42, 0.62),
                (0.92, 0.52, 0.48),
                (0.66, 0.40, 0.86),
                (0.86, 0.34, 0.56)
            ]
            let phase = time * 1.15
            return [
                cyclePalette(cores, phase: phase, opacity: 0.94),
                cyclePalette(mids, phase: phase + 0.55, opacity: 0.88),
                cyclePalette(deeps, phase: phase + 1.55, opacity: 0.86)
            ]
        case .midnightGalaxy:
            let cores: [(Double, Double, Double)] = [
                (0.48, 0.76, 1.00),
                (0.82, 0.54, 1.00),
                (0.46, 0.90, 0.94),
                (0.64, 0.58, 1.00)
            ]
            let mids: [(Double, Double, Double)] = [
                (0.24, 0.24, 0.66),
                (0.50, 0.22, 0.74),
                (0.16, 0.42, 0.78),
                (0.34, 0.24, 0.76)
            ]
            let deeps: [(Double, Double, Double)] = [
                (0.09, 0.09, 0.32),
                (0.24, 0.10, 0.44),
                (0.08, 0.18, 0.42),
                (0.14, 0.10, 0.38)
            ]
            let phase = time * 1.10
            return [
                cyclePalette(cores, phase: phase, opacity: 0.86),
                cyclePalette(mids, phase: phase + 0.65, opacity: 0.90),
                cyclePalette(deeps, phase: phase + 1.75, opacity: 0.94)
            ]
        case .pearlIridescent:
            let cores: [(Double, Double, Double)] = [
                (1.00, 0.98, 1.00),
                (0.88, 0.99, 1.00),
                (1.00, 0.97, 0.86),
                (0.92, 1.00, 0.95),
                (0.97, 0.92, 1.00)
            ]
            let mids: [(Double, Double, Double)] = [
                (0.64, 0.94, 1.00),
                (1.00, 0.76, 0.92),
                (0.66, 0.98, 0.86),
                (1.00, 0.93, 0.66),
                (0.82, 0.74, 1.00)
            ]
            let deeps: [(Double, Double, Double)] = [
                (0.76, 0.84, 0.98),
                (0.92, 0.72, 0.90),
                (0.66, 0.88, 0.88),
                (0.92, 0.84, 0.72),
                (0.78, 0.70, 0.96)
            ]
            let phase = time * 1.30
            return [
                cyclePalette(cores, phase: phase, opacity: 0.95),
                cyclePalette(mids, phase: phase + 0.75, opacity: 0.86),
                cyclePalette(deeps, phase: phase + 2.10, opacity: 0.84)
            ]
        case .milkyWay:
            let cores: [(Double, Double, Double)] = [
                (0.50, 0.84, 1.00),
                (0.66, 0.72, 1.00),
                (0.46, 0.92, 0.98),
                (0.76, 0.70, 1.00)
            ]
            let mids: [(Double, Double, Double)] = [
                (0.24, 0.36, 0.78),
                (0.36, 0.28, 0.76),
                (0.16, 0.44, 0.80),
                (0.28, 0.34, 0.78)
            ]
            let deeps: [(Double, Double, Double)] = [
                (0.11, 0.15, 0.46),
                (0.19, 0.13, 0.48),
                (0.09, 0.21, 0.50),
                (0.14, 0.16, 0.46)
            ]
            let phase = time * 0.95
            return [
                cyclePalette(cores, phase: phase, opacity: 0.84),
                cyclePalette(mids, phase: phase + 0.60, opacity: 0.88),
                cyclePalette(deeps, phase: phase + 1.60, opacity: 0.92)
            ]
        case .dreamyAurora:
            let cores: [(Double, Double, Double)] = [
                (0.64, 0.98, 0.90),
                (0.76, 0.86, 1.00),
                (1.00, 0.80, 0.94),
                (0.72, 0.96, 0.98)
            ]
            let mids: [(Double, Double, Double)] = [
                (0.48, 0.88, 0.92),
                (0.66, 0.68, 1.00),
                (0.98, 0.64, 0.88),
                (0.52, 0.94, 0.82)
            ]
            let deeps: [(Double, Double, Double)] = [
                (0.54, 0.62, 0.94),
                (0.84, 0.54, 0.90),
                (0.48, 0.78, 0.92),
                (0.72, 0.56, 0.92)
            ]
            let phase = time * 1.15
            return [
                cyclePalette(cores, phase: phase, opacity: 0.86),
                cyclePalette(mids, phase: phase + 0.70, opacity: 0.86),
                cyclePalette(deeps, phase: phase + 1.85, opacity: 0.84)
            ]
        default:
            return bubbleGradientColors
        }
    }
}

struct BubbleColorSwatches: View {
    let selection: BubbleColorTheme
    var colors: [BubbleColorTheme] = BubbleColorTheme.starterColors
    let onSelect: (BubbleColorTheme) -> Void

    var body: some View {
        ViewThatFits(in: .horizontal) {
            if colors.count <= 7 {
                swatchRow(colors)
            } else {
                chunkedRows
            }
            chunkedRows
        }
        .frame(maxWidth: .infinity)
    }

    private var chunkedRows: some View {
        let chunkSize = colors.count <= 8 ? 4 : 6
        let chunks = stride(from: 0, to: colors.count, by: chunkSize).map {
            Array(colors[$0..<min($0 + chunkSize, colors.count)])
        }
        return VStack(spacing: 2) {
            ForEach(Array(chunks.enumerated()), id: \.offset) { _, row in
                swatchRow(row)
            }
        }
    }

    private func swatchRow(_ rowColors: [BubbleColorTheme]) -> some View {
        HStack(spacing: 2) {
            ForEach(rowColors) { color in
                Button {
                    onSelect(color)
                } label: {
                    Circle()
                        .fill(color.swatchGradient)
                        .overlay {
                            if color == .clear || color == .auroraPrism || color == .dreamyAurora || color == .pearlIridescent {
                                Circle().strokeBorder(
                                    AngularGradient(
                                        colors: [
                                            Color(red: 0.45, green: 0.85, blue: 1.0),
                                            Color(red: 1.0, green: 0.60, blue: 0.84),
                                            Color(red: 0.52, green: 0.95, blue: 0.74),
                                            Color.white,
                                            Color(red: 0.45, green: 0.85, blue: 1.0)
                                        ],
                                        center: .center
                                    ),
                                    lineWidth: 2
                                )
                            } else {
                                Circle().strokeBorder(.white.opacity(0.90), lineWidth: 1.5)
                            }
                        }
                        .overlay(alignment: .topLeading) {
                            if color == .clear {
                                Circle()
                                    .fill(.white.opacity(0.95))
                                    .frame(width: 6, height: 6)
                                    .offset(x: 7, y: 7)
                            }
                        }
                        .overlay {
                            if selection == color {
                                Image(systemName: "checkmark")
                                    .font(.system(size: 13, weight: .bold))
                                    .foregroundStyle(color.prefersLightForeground ? Color.white : FoamTheme.ink)
                            }
                        }
                        .frame(width: 35, height: 35)
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(color.displayName)
                .accessibilityAddTraits(selection == color ? .isSelected : [])
            }
        }
    }
}

private extension BubbleColorTheme {
    var prefersLightForeground: Bool {
        switch self {
        case .oceanDeep, .moonlight, .santaRuby, .chocoMocha, .berryRose, .crimsonDawn, .milkyWay, .passportBlue, .midnightGalaxy:
            return true
        default:
            return false
        }
    }
}
