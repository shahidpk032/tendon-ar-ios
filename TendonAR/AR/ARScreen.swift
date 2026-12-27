import SwiftUI
import ARKit

/// Full-screen camera with the Android AR layout: light top panel (reading / detail / step), centre cross,
/// light bottom bar (Set A / Set B / Back, then Mark / Photo / Re-align / Done). No ads on this screen.
struct ARScreen: View {
    @StateObject private var ar = ARController()
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ZStack {
            ARViewContainer(view: ar.sceneView).ignoresSafeArea()
            Reticle(color: Color(ar.reticleColor)).ignoresSafeArea().allowsHitTesting(false)
            VStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(ar.readText).font(.taBold(28)).foregroundColor(Color(ar.readColor))
                    if !ar.subText.isEmpty {
                        Text(ar.subText).font(.taRegular(Theme.small)).foregroundColor(.taMuted).lineSpacing(2)
                    }
                    Text(ar.stepText).font(.taRegular(Theme.small))
                        .foregroundColor(ar.stepWarn && ar.aligned ? Color(PlanPainter.red) : .taMuted)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(Theme.pad)
                .background(Color.taPaper.opacity(245 / 255).ignoresSafeArea(edges: .top))
                Spacer()
                if let t = ar.toast { ToastView(text: t).padding(.bottom, Theme.pad) }
                HStack(spacing: Theme.gap) {
                    if ar.aligned {
                        FieldButton(title: "Mark", primary: true) { ar.mark() }
                        FieldButton(title: "Photo") { ar.photo() }
                        FieldButton(title: "Re-align") { ar.realign() }
                        FieldButton(title: "Done") { dismiss() }
                    } else {
                        // Only the step you are on is the main button.
                        FieldButton(title: "Set A", primary: !ar.hasA) { ar.setA() }
                        FieldButton(title: "Set B", primary: ar.hasA) { ar.setB() }
                        FieldButton(title: "Back") { dismiss() }
                    }
                }
                .padding(Theme.pad)
                .background(Color.taPaper.opacity(245 / 255).ignoresSafeArea(edges: .bottom))
            }
        }
        .onAppear { ar.prepare() }
        .onDisappear { ar.pause() }
        .alert("AR not available", isPresented: Binding(get: { ar.failure != nil }, set: { _ in })) {
            Button("OK") { ar.failure = nil; dismiss() }
        } message: { Text(ar.failure ?? "") }
        .alert("Check alignment", isPresented: Binding(get: { ar.alignWarning != nil }, set: { if !$0 { ar.alignWarning = nil } })) {
            Button("OK") { ar.alignWarning = nil }
        } message: { Text(ar.alignWarning ?? "") }
        .statusBarHidden(false)
    }
}

struct ARViewContainer: UIViewRepresentable {
    let view: ARSCNView
    func makeUIView(context: Context) -> ARSCNView { view }
    func updateUIView(_ uiView: ARSCNView, context: Context) {}
}

/// Android ReticleView: circle with four ticks, dark halo under a coloured stroke.
struct Reticle: View {
    let color: Color
    var body: some View {
        Canvas { ctx, size in
            let cx = size.width / 2, cy = size.height / 2
            let r: CGFloat = 22, g: CGFloat = 6
            var path = Path()
            path.addEllipse(in: CGRect(x: cx - r, y: cy - r, width: 2 * r, height: 2 * r))
            path.move(to: CGPoint(x: cx - r - 10, y: cy)); path.addLine(to: CGPoint(x: cx - g, y: cy))
            path.move(to: CGPoint(x: cx + g, y: cy)); path.addLine(to: CGPoint(x: cx + r + 10, y: cy))
            path.move(to: CGPoint(x: cx, y: cy - r - 10)); path.addLine(to: CGPoint(x: cx, y: cy - g))
            path.move(to: CGPoint(x: cx, y: cy + g)); path.addLine(to: CGPoint(x: cx, y: cy + r + 10))
            ctx.stroke(path, with: .color(Color.black.opacity(140 / 255)), style: StrokeStyle(lineWidth: 5, lineCap: .round))
            ctx.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
        }
    }
}
