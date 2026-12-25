import SwiftUI

/**
 Pages side by side, one at a time: a swipe turns to the next or the one before, and the page follows the finger. Only
 the page in front is built, so a swipe costs no more than a tap on its name. A part that has a sideways movement of its
 own, such as a calendar that turns its months, keeps it with `ownsSwipes`. The owner turns the page, for a swipe as for a
 tap: first `forward`, then, a moment later and animated, `selection`, so the page in front knows which way to leave.
 */
struct SwipePages<Choice: Hashable, Page: View>: View {
    let choices: [Choice]
    let selection: Choice
    let forward: Bool
    let zones: SwipeZones
    let select: (Choice) -> Void
    /// Built by the owner, so the page is not made again for every point the finger moves.
    let page: Page

    /// How a drag began decides what it is: a swipe between pages, or the page scrolling.
    private struct Swipe: Equatable {
        var isSideways: Bool?
        var offset: CGFloat = 0
    }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @GestureState(resetTransaction: Transaction(animation: .snappy(duration: 0.28))) private var swipe = Swipe()

    init(_ choices: [Choice], selection: Choice, forward: Bool, zones: SwipeZones, select: @escaping (Choice) -> Void,
         @ViewBuilder page: () -> Page) {
        self.choices = choices
        self.selection = selection
        self.forward = forward
        self.zones = zones
        self.select = select
        self.page = page()
    }

    var body: some View {
        ZStack {
            page
                .id(selection)
                .transition(reduceMotion ? .opacity : .asymmetric(
                    insertion: .move(edge: forward ? .trailing : .leading),
                    removal: .move(edge: forward ? .leading : .trailing)))
        }
        .offset(x: swipe.offset)
        .contentShape(Rectangle())
        .simultaneousGesture(
            DragGesture(minimumDistance: 14, coordinateSpace: .global)
                .updating($swipe) { drag, swipe, _ in
                    if swipe.isSideways == nil { swipe.isSideways = isSideways(drag) }
                    guard swipe.isSideways == true else { return }
                    // Past the first or the last page it only gives a little.
                    let width = drag.translation.width
                    swipe.offset = next(width < 0 ? 1 : -1) == nil ? width * 0.18 : width * 0.85
                }
                .onEnded { drag in
                    guard isSideways(drag), abs(drag.translation.width) > 60 || abs(drag.predictedEndTranslation.width) > 160,
                          drag.translation.width * drag.predictedEndTranslation.width > 0,
                          let choice = next(drag.translation.width < 0 ? 1 : -1) else { return }
                    select(choice)
                }
        )
        .clipped()
    }

    private func isSideways(_ drag: DragGesture.Value) -> Bool {
        abs(drag.translation.width) > abs(drag.translation.height) * 1.6 && !zones.contains(drag.startLocation)
    }

    private func next(_ step: Int) -> Choice? {
        guard let index = choices.firstIndex(of: selection), choices.indices.contains(index + step) else { return nil }
        return choices[index + step]
    }
}

/// Where a sideways swipe belongs to something on the page. Not observed: it is only read when a drag begins.
final class SwipeZones {
    private var frames: [String: CGRect] = [:]

    func contains(_ point: CGPoint) -> Bool { frames.values.contains { $0.contains(point) } }
    fileprivate func set(_ frame: CGRect?, for name: String) { frames[name] = frame }
}

extension View {
    /// This part turns by itself when it is swiped, and the page stays.
    func ownsSwipes(_ zones: SwipeZones, as name: String) -> some View {
        onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { zones.set($0, for: name) }
            .onDisappear { zones.set(nil, for: name) }
    }
}
