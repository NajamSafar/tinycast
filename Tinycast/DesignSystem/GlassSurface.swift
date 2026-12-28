import SwiftUI

/// What a surface floats over, which macOS 15 needs to know to blur the right thing.
enum GlassBackdrop {
    /// The desktop and other windows: the surface is its window's own background.
    case desktop
    /// Views in the same window.
    case content
}

/// Liquid Glass on macOS 26 and later. macOS 15 has none, so materials stand in for it there.
private struct GlassSurface<S: Shape>: ViewModifier {
    let shape: S
    let backdrop: GlassBackdrop
    let tint: Color?
    let isInteractive: Bool
    let isVisible: Bool

    @ViewBuilder
    func body(content: Content) -> some View {
        if #available(macOS 26, *) {
            content.glassEffect(
                isVisible ? Glass.regular.tint(tint).interactive(isInteractive) : .identity, in: shape)
        } else {
            content.background {
                if isVisible { fallback }
            }
        }
    }

    @ViewBuilder private var fallback: some View {
        switch backdrop {
        case .desktop:
            GlassEffectView()
                .clipShape(shape)
                .overlay { tintFill }
        case .content:
            shape
                .fill(isInteractive ? Material.ultraThin : Material.regular)
                .overlay { tintFill }
                .overlay { shape.stroke(Theme.Colors.border, lineWidth: Theme.Size.hairline / 2) }
        }
    }

    @ViewBuilder private var tintFill: some View {
        if let tint { shape.fill(tint) }
    }
}

extension View {
    func glassSurface(
        in shape: some Shape, over backdrop: GlassBackdrop, tint: Color? = nil,
        isInteractive: Bool = false, isVisible: Bool = true
    ) -> some View {
        modifier(
            GlassSurface(
                shape: shape, backdrop: backdrop, tint: tint, isInteractive: isInteractive,
                isVisible: isVisible))
    }

    func frosted(in shape: some Shape) -> some View {
        glassSurface(in: shape, over: .content, isInteractive: true)
    }
}

/// Lets neighbouring glass shapes merge. macOS 15 surfaces cannot, so it only groups them there.
struct GlassGroup<Content: View>: View {
    let spacing: CGFloat
    @ViewBuilder let content: Content

    var body: some View {
        if #available(macOS 26, *) {
            GlassEffectContainer(spacing: spacing) { content }
        } else {
            content
        }
    }
}
