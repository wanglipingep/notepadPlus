import SwiftUI

/// Draggable + resizable floating chrome (Catalyst sheets are modal/fixed).
/// Uses topLeading + offset (not `.position`) and `compositingGroup` so drag
/// does not leave a ghost/shadow trail.
struct FloatingPanelHost<Content: View>: View {
    @Binding var isPresented: Bool
    let title: String
    var showsScrim: Bool = true
    var initialSize: CGSize = CGSize(width: 960, height: 620)
    @ViewBuilder var content: () -> Content

    @State private var panelSize: CGSize
    @State private var panelOrigin = CGPoint(x: 80, y: 72)
    @State private var dragStartOrigin: CGPoint?
    @State private var resizeStartSize: CGSize?
    @State private var isInteracting = false

    private let minSize = CGSize(width: 640, height: 420)
    private let maxSize = CGSize(width: 1800, height: 1200)

    init(
        isPresented: Binding<Bool>,
        title: String,
        showsScrim: Bool = true,
        initialSize: CGSize = CGSize(width: 960, height: 620),
        @ViewBuilder content: @escaping () -> Content
    ) {
        _isPresented = isPresented
        self.title = title
        self.showsScrim = showsScrim
        self.initialSize = initialSize
        self.content = content
        _panelSize = State(initialValue: initialSize)
    }

    var body: some View {
        GeometryReader { geo in
            let origin = clampedOrigin(in: geo.size)
            ZStack(alignment: .topLeading) {
                if showsScrim {
                    Color.black.opacity(0.14)
                        .ignoresSafeArea()
                        .onTapGesture { isPresented = false }
                }

                panel(in: geo.size)
                    .frame(width: panelSize.width, height: panelSize.height, alignment: .topLeading)
                    .offset(x: origin.x, y: origin.y)
            }
        }
        .transition(.opacity)
        .animation(nil, value: panelOrigin)
        .animation(nil, value: panelSize)
    }

    private func panel(in container: CGSize) -> some View {
        ZStack(alignment: .bottomTrailing) {
            VStack(spacing: 0) {
                HStack(spacing: 10) {
                    Image(systemName: "line.3.horizontal")
                        .foregroundStyle(.secondary)
                    Text(title)
                        .font(.headline)
                    Spacer(minLength: 0)
                    Text("拖动标题栏 · 右下角缩放")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .frame(maxWidth: .infinity)
                .background(Color(uiColor: .secondarySystemBackground))
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 1)
                        .onChanged { value in
                            isInteracting = true
                            if dragStartOrigin == nil { dragStartOrigin = panelOrigin }
                            guard let start = dragStartOrigin else { return }
                            panelOrigin = CGPoint(
                                x: start.x + value.translation.width,
                                y: start.y + value.translation.height
                            )
                        }
                        .onEnded { _ in
                            dragStartOrigin = nil
                            panelOrigin = clampedOrigin(in: container)
                            isInteracting = false
                        }
                )

                Divider()
                content()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .frame(width: panelSize.width, height: panelSize.height)
            .background(Color(uiColor: .systemBackground))
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(Color.secondary.opacity(0.22), lineWidth: 1)
            )
            // Flatten layer before shadow — prevents the drag "ghost" trail.
            .compositingGroup()
            .shadow(
                color: .black.opacity(isInteracting ? 0.10 : 0.18),
                radius: isInteracting ? 6 : 14,
                y: isInteracting ? 3 : 8
            )

            Image(systemName: "arrow.up.left.and.arrow.down.right")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .padding(10)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 1)
                        .onChanged { value in
                            isInteracting = true
                            if resizeStartSize == nil { resizeStartSize = panelSize }
                            guard let start = resizeStartSize else { return }
                            let width = min(max(start.width + value.translation.width, minSize.width), maxSize.width)
                            let height = min(max(start.height + value.translation.height, minSize.height), maxSize.height)
                            panelSize = CGSize(width: width, height: height)
                        }
                        .onEnded { _ in
                            resizeStartSize = nil
                            panelOrigin = clampedOrigin(in: container)
                            isInteracting = false
                        }
                )
        }
    }

    private func clampedOrigin(in container: CGSize) -> CGPoint {
        let maxX = max(12, container.width - panelSize.width - 12)
        let maxY = max(12, container.height - panelSize.height - 12)
        return CGPoint(
            x: min(max(12, panelOrigin.x), maxX),
            y: min(max(12, panelOrigin.y), maxY)
        )
    }
}
