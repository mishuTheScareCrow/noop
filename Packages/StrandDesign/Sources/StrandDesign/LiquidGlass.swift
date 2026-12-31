import SwiftUI

// MARK: - Liquid Glass Surface Modifiers

public extension View {
    /// Applies native iOS 26 `.glassEffect()` on capsule controls (`FloatingTabBar`, `LiquidSyncStatusPill`),
    /// falling back to `.ultraThinMaterial` + a subtle 1px specular highlight border on older iOS / macOS.
    @ViewBuilder
    func strandGlassCapsule() -> some View {
        #if os(iOS)
        if #available(iOS 26, *) {
            self.glassEffect(.regular.interactive(), in: .capsule)
        } else {
            self
                .background(.ultraThinMaterial, in: Capsule())
                .overlay(
                    Capsule()
                        .strokeBorder(
                            LinearGradient(
                                colors: [Color.white.opacity(0.18), Color.white.opacity(0.05)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            lineWidth: 1
                        )
                )
        }
        #else
        self
            .background(.ultraThinMaterial, in: Capsule())
            .overlay(
                Capsule()
                    .strokeBorder(
                        LinearGradient(
                            colors: [Color.white.opacity(0.16), Color.white.opacity(0.05)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 1
                    )
            )
        #endif
    }

    /// Applies subtle Liquid Glass card framing without blurring or washing out biometric data rows.
    @ViewBuilder
    func strandGlassCard(cornerRadius: CGFloat = 18) -> some View {
        #if os(iOS)
        if #available(iOS 26, *) {
            self
                .background(StrandPalette.surfaceRaised.opacity(0.72), in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
                .glassEffect(.regular, in: .rect(cornerRadius: cornerRadius))
        } else {
            self
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
                .background(StrandPalette.surfaceRaised.opacity(0.55), in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .strokeBorder(
                            LinearGradient(
                                colors: [Color.white.opacity(0.14), StrandPalette.hairline],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            lineWidth: 1
                        )
                )
        }
        #else
        self
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .background(StrandPalette.surfaceRaised.opacity(0.60), in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(
                        LinearGradient(
                            colors: [Color.white.opacity(0.14), StrandPalette.hairline],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 1
                    )
            )
        #endif
    }

    /// Applies translucent Liquid Glass chrome to modal sheets while keeping text & controls sharp.
    @ViewBuilder
    func strandGlassSheetChrome() -> some View {
        if #available(iOS 16.4, macOS 13.3, *) {
            self.presentationBackground(.ultraThinMaterial)
        } else {
            self
        }
    }
}
