import SwiftUI

/**
 A tab that stays as it was left while another is in front, so it opens at once instead of being built again. While it is
 behind it is out of sight and reach, and nothing on it moves or is worked out again for the sake of the others.
 */
struct KeptTab<Content: View>: View {
    let isFront: Bool
    @ViewBuilder let content: Content

    var body: some View {
        Page(isFront: isFront, content: content)
            .equatable()
            .opacity(isFront ? 1 : 0)
            .allowsHitTesting(isFront)
            .accessibilityHidden(!isFront)
    }

    private struct Page: View, Equatable {
        let isFront: Bool
        let content: Content

        /// Behind, it keeps what it shows; in front, it follows every change, as any view does.
        nonisolated static func == (old: Page, new: Page) -> Bool { !old.isFront && !new.isFront }

        var body: some View { content.environment(\.isFrontTab, isFront) }
    }
}

extension EnvironmentValues {
    /// Whether the view's tab is the one in front; false only on a kept tab that is behind another.
    @Entry var isFrontTab = true
}
