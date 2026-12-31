//
//  PaneMinimap.swift
//  rootshell
//
//  A split tab's layout in miniature, for the pane swipe and the tab sidebar.
//

import SwiftUI

extension SplitTree where ViewType == SplitPaneView {
    struct MinimapPane {
        let pane: SplitPaneView
        let frame: CGRect
        let floats: Bool
    }

    /// Where each pane goes in `map`, for a host `hostSize` big, back to front.
    /// By the split ratios, not the panes' frames: a zoom hides the others.
    func minimapPanes(hostSize: CGSize, map: CGRect) -> [MinimapPane] {
        var result: [MinimapPane] = []
        func add(_ node: Node, in area: CGRect, floats: Bool) {
            for slot in node.spatial(within: area.size).slots {
                guard case .leaf(let pane) = slot.node else { continue }
                let frame = PaneSwipeMotion.miniature(
                    of: slot.bounds.offsetBy(dx: area.minX, dy: area.minY), in: hostSize, map: map)
                result.append(MinimapPane(pane: pane, frame: frame, floats: floats))
            }
        }
        let area = CGRect(origin: .zero, size: hostSize)
        if let root { add(root, in: area, floats: false) }
        for layer in floating {
            add(layer.node, in: SplitTreeHostingView.floatingFrame(layer.frame, in: area), floats: true)
        }
        return result
    }
}

/// Each pane in the background its program set, with its agent's status.
struct PaneMinimap: View {
    let tab: TabModel
    let height: CGFloat
    let showsStatus: Bool
    let accentTint: Color

    /// A typical window's shape; the ratios inside it are the tab's own.
    static let aspect: CGFloat = 1.5

    var body: some View {
        let size = CGSize(width: (height * Self.aspect).rounded(), height: height)
        let host = CGSize(width: 1200, height: 1200 / Self.aspect)
        let panes = tab.splitLayout.minimapPanes(hostSize: host, map: CGRect(origin: .zero, size: size))
        ZStack(alignment: .topLeading) {
            ForEach(panes, id: \.pane.uuid) { item in
                let presentation = item.pane.presentation
                let isFocused = item.pane === tab.focusedPane
                let shape = RoundedRectangle(cornerRadius: 2, style: .continuous)
                shape
                    .fill(presentation.programBackground.map { Color(uiColor: $0) }
                          ?? (item.floats ? Color(uiColor: .secondarySystemBackground) : Color.primary.opacity(0.1)))
                    .overlay {
                        shape.strokeBorder(isFocused ? accentTint : Color.primary.opacity(0.25), lineWidth: isFocused ? 1 : 0.5)
                    }
                    .overlay {
                        if showsStatus, let status = presentation.attentionStatus, min(item.frame.width, item.frame.height) >= 7 {
                            AttentionStatusDotView(status: status, size: 5)
                        }
                    }
                    .frame(width: item.frame.width, height: item.frame.height)
                    .offset(x: item.frame.minX, y: item.frame.minY)
            }
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .accessibilityHidden(true)
    }
}
