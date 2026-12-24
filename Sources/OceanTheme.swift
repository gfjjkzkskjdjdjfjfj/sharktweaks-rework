// SPDX-License-Identifier: GPL-3.0-only
// Ocean visual system for SharkTweaksRework.
// Quiet deep-water surfaces, one azure accent, and a few rich gradient moments
// (hero card, primary action, tool icon tiles).
import SwiftUI

enum OceanTheme {
    static let abyss = Color(red: 0.020, green: 0.063, blue: 0.102)
    static let deep = Color(red: 0.031, green: 0.110, blue: 0.176)
    static let shelf = Color(red: 0.043, green: 0.153, blue: 0.243)
    static let surface = Color(red: 0.047, green: 0.137, blue: 0.220)
    static let surfaceRaised = Color(red: 0.063, green: 0.184, blue: 0.298)
    static let azure = Color(red: 0.169, green: 0.549, blue: 0.898)
    static let aqua = Color(red: 0.353, green: 0.831, blue: 0.933)
    static let foam = Color(red: 0.925, green: 0.969, blue: 1.0)
    static let mist = Color(red: 0.671, green: 0.808, blue: 0.902)
    static let muted = Color(red: 0.467, green: 0.616, blue: 0.729)
    static let hairline = Color.white.opacity(0.09)
    static let destructive = Color(red: 0.941, green: 0.451, blue: 0.451)

    static let primaryGradient = LinearGradient(
        colors: [
            Color(red: 0.106, green: 0.443, blue: 0.812),
            Color(red: 0.125, green: 0.639, blue: 0.765)
        ],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )

    static let tileGradient = LinearGradient(
        colors: [
            Color(red: 0.114, green: 0.388, blue: 0.635).opacity(0.95),
            Color(red: 0.082, green: 0.247, blue: 0.412).opacity(0.95)
        ],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )

    static let heroGradient = LinearGradient(
        colors: [
            Color(red: 0.047, green: 0.184, blue: 0.333),
            Color(red: 0.031, green: 0.129, blue: 0.243),
            Color(red: 0.035, green: 0.192, blue: 0.267)
        ],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )

    static let surfaceGradient = LinearGradient(
        colors: [surfaceRaised.opacity(0.55), surface.opacity(0.92)],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )
}

// MARK: - Backdrop

struct OceanBackdrop: View {
    var body: some View {
        GeometryReader { geo in
            ZStack {
                LinearGradient(
                    colors: [
                        OceanTheme.abyss,
                        OceanTheme.deep,
                        Color(red: 0.027, green: 0.137, blue: 0.208)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
                RadialGradient(
                    colors: [OceanTheme.azure.opacity(0.26), .clear],
                    center: .topTrailing,
                    startRadius: 8,
                    endRadius: max(geo.size.width, geo.size.height) * 0.72
                )
                RadialGradient(
                    colors: [OceanTheme.aqua.opacity(0.12), .clear],
                    center: .bottomLeading,
                    startRadius: 16,
                    endRadius: max(geo.size.width, geo.size.height) * 0.78
                )
                OceanWaveShape(phase: 0.2, amplitude: 26, baseline: 0.80)
                    .fill(
                        LinearGradient(
                            colors: [OceanTheme.azure.opacity(0.14), OceanTheme.aqua.opacity(0.02)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                OceanWaveShape(phase: 1.8, amplitude: 34, baseline: 0.88)
                    .fill(
                        LinearGradient(
                            colors: [OceanTheme.aqua.opacity(0.08), OceanTheme.abyss.opacity(0.42)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
            }
        }
        .ignoresSafeArea()
    }
}

struct OceanWaveShape: Shape {
    var phase: CGFloat
    var amplitude: CGFloat
    var baseline: CGFloat

    func path(in rect: CGRect) -> Path {
        var path = Path()
        let baseY = rect.height * baseline
        path.move(to: CGPoint(x: 0, y: rect.height))
        var x: CGFloat = 0
        while x <= rect.width + 4 {
            let progress = x / max(rect.width, 1)
            let y = baseY + sin(progress * .pi * 2.6 + phase) * amplitude
            path.addLine(to: CGPoint(x: x, y: y))
            x += 4
        }
        path.addLine(to: CGPoint(x: rect.width, y: rect.height))
        path.closeSubpath()
        return path
    }
}

// MARK: - Screen & section styling

private struct OceanScreenModifier: ViewModifier {
    func body(content: Content) -> some View {
        content
            .scrollContentBackground(.hidden)
            .background(OceanBackdrop())
            .preferredColorScheme(.dark)
            .tint(OceanTheme.aqua)
            .toolbarBackground(OceanTheme.abyss.opacity(0.94), for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbarColorScheme(.dark, for: .navigationBar)
    }
}

extension View {
    /// Hides the default grouped background, installs the ocean backdrop and a
    /// dark, quiet navigation bar for a presented Form/List.
    func oceanScreen() -> some View {
        modifier(OceanScreenModifier())
    }

    /// Makes a Form/List Section read as a deep-water card.
    func oceanSection() -> some View {
        listRowBackground(OceanTheme.surface)
            .listRowSeparatorTint(Color.white.opacity(0.07))
    }
}

// MARK: - Buttons

struct OceanPrimaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(.body, design: .rounded).weight(.semibold))
            .foregroundStyle(OceanTheme.foam)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 14)
            .padding(.horizontal, 18)
            .background(OceanTheme.primaryGradient, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.18), lineWidth: 0.8)
            )
            .shadow(color: Color.black.opacity(0.25), radius: 10, x: 0, y: 6)
            .opacity(configuration.isPressed ? 0.86 : 1)
            .scaleEffect(configuration.isPressed ? 0.985 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

struct OceanSecondaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(.subheadline, design: .rounded).weight(.medium))
            .foregroundStyle(OceanTheme.foam)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
            .padding(.horizontal, 16)
            .background(OceanTheme.surfaceGradient, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(OceanTheme.hairline, lineWidth: 0.8)
            )
            .opacity(configuration.isPressed ? 0.78 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

// MARK: - Shared components

/// Soft radial "sonar" signature used on the home hero.
struct OceanSonarMark: View {
    var size: CGFloat = 84

    var body: some View {
        ZStack {
            ForEach(0..<3, id: \.self) { ring in
                Circle()
                    .strokeBorder(OceanTheme.aqua.opacity(0.42 - Double(ring) * 0.1), lineWidth: 1)
                    .frame(width: size * (1 - CGFloat(ring) * 0.26), height: size * (1 - CGFloat(ring) * 0.26))
            }
            Circle()
                .fill(OceanTheme.aqua.opacity(0.16))
                .frame(width: size * 0.34, height: size * 0.34)
            Image(systemName: "water.waves")
                .font(.system(size: size * 0.24, weight: .semibold))
                .foregroundStyle(OceanTheme.foam)
        }
        .frame(width: size, height: size)
    }
}

struct OceanIconTile: View {
    let systemName: String
    var size: CGFloat = 36

    var body: some View {
        Image(systemName: systemName)
            .font(.system(size: size * 0.44, weight: .medium))
            .foregroundStyle(OceanTheme.foam)
            .frame(width: size, height: size)
            .background(OceanTheme.tileGradient, in: RoundedRectangle(cornerRadius: size * 0.3, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: size * 0.3, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.14), lineWidth: 0.7)
            )
    }
}
