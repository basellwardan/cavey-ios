import SwiftUI

/// The curved slider from the reference. Snack ordering isn't open yet, so
/// reaching the end says "Coming soon" and the handle glides back.
struct ArcSlider: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var angle = -ArcTrack.sweep
    @State private var arrived = false
    @State private var dragging = false
    @State private var shimmer = false

    private let bandWidth: CGFloat = 52

    var body: some View {
        GeometryReader { geo in
            let track = ArcTrack(width: geo.size.width, top: geo.size.height * 0.295)
            ZStack {
                ArcShape(track: track, from: -58, to: 58)
                    .stroke(LinearGradient(colors: [Theme.gold.opacity(0.20), Theme.gold.opacity(0.09), Theme.gold.opacity(0.02)],
                                           startPoint: .leading, endPoint: .trailing),
                            style: StrokeStyle(lineWidth: bandWidth))
                ForEach([-1.0, 1.0], id: \.self) { side in
                    ArcShape(track: track, from: -58, to: 58, inset: side * bandWidth / 2)
                        .stroke(LinearGradient(colors: [Theme.cream.opacity(0.10), Theme.cream.opacity(0.20), .clear],
                                               startPoint: .leading, endPoint: .trailing), lineWidth: 0.7)
                }
                ArcShape(track: track, from: -58, to: angle)
                    .stroke(LinearGradient(colors: [Theme.gold.opacity(0.10), Theme.gold.opacity(0.42)],
                                           startPoint: .leading, endPoint: .trailing),
                            style: StrokeStyle(lineWidth: bandWidth))

                label.position(x: geo.size.width / 2, y: geo.size.height * 0.70)

                ArcHandle(angle: angle, track: track, pressed: dragging)
                    .gesture(drag(track))
            }
            .coordinateSpace(.named("arc"))
        }
        .sensoryFeedback(.success, trigger: arrived) { $1 }
        .sensoryFeedback(.selection, trigger: dragging) { $1 }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(arrived ? "Coming soon" : "Order snacks")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { finish() }
        .onAppear {
            // Touch tests wait for the app to be still, so they run without the shimmer.
            if !reduceMotion, Launch.screen != "touch" {
                withAnimation(.linear(duration: 2.6).delay(1).repeatForever(autoreverses: false)) { shimmer = true }
            }
            if Launch.screen == "soon" { (angle, arrived) = (ArcTrack.sweep, true) }
        }
    }

    private var label: some View {
        ZStack {
            if arrived {
                Text("Coming soon")
                    .foregroundStyle(Theme.cream)
                    .transition(.blurReplace)
            } else {
                Text("Slide to order snacks")
                    .foregroundStyle(Theme.cream.opacity(0.55))
                    .overlay {
                        GeometryReader { geo in
                            LinearGradient(colors: [.clear, Theme.cream, .clear], startPoint: .leading, endPoint: .trailing)
                                .frame(width: 70)
                                .offset(x: shimmer ? geo.size.width + 40 : -110)
                        }
                        .mask { Text("Slide to order snacks") }
                    }
                    .opacity(1 - ArcTrack.progress(angle) * 0.7)
                    .transition(.blurReplace)
            }
        }
        .font(.system(size: 17))
        .fixedSize()
    }

    private func drag(_ track: ArcTrack) -> some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .named("arc"))
            .onChanged { value in
                guard !arrived else { return }
                dragging = true
                withAnimation(.interactiveSpring(duration: 0.18)) {
                    angle = track.angle(x: value.location.x, y: value.location.y)
                }
            }
            .onEnded { _ in
                guard dragging else { return }
                dragging = false
                if ArcTrack.progress(angle) > 0.85 { finish() } else { goBack() }
            }
    }

    private func finish() {
        guard !arrived else { return }
        withAnimation(.spring(duration: 0.4, bounce: 0.2)) {
            angle = ArcTrack.sweep
            arrived = true
        }
        Task {
            try? await Task.sleep(for: .seconds(Launch.screen == "touch" ? 8 : 2))
            withAnimation(.smooth(duration: 0.4)) { arrived = false }
            goBack()
        }
    }

    private func goBack() {
        withAnimation(.spring(duration: 0.75, bounce: 0.22)) { angle = -ArcTrack.sweep }
    }
}

private struct ArcShape: Shape {
    var track: ArcTrack
    var from: Double
    var to: Double
    var inset: Double = 0

    var animatableData: Double {
        get { to }
        set { to = newValue }
    }

    func path(in rect: CGRect) -> Path {
        Path { path in
            path.addArc(center: CGPoint(x: track.center.x, y: track.center.y), radius: track.radius + inset,
                        startAngle: .degrees(from - 90), endAngle: .degrees(to - 90), clockwise: false)
        }
    }
}

/// Animatable, so when it springs back it follows the curve instead of cutting across it.
/// Solid like the reference, and not glass: iOS draws glass far too large once it is rotated.
private struct ArcHandle: View, Animatable {
    var angle: Double
    let track: ArcTrack
    var pressed: Bool

    var animatableData: Double {
        get { angle }
        set { angle = newValue }
    }

    var body: some View {
        let point = track.point(at: angle)
        ZStack {
            Capsule().fill(Color(red: 0.40, green: 0.28, blue: 0.15)).offset(x: 2.5, y: 2)
            Capsule()
                .fill(LinearGradient(colors: [Color(red: 0.91, green: 0.79, blue: 0.62), Color(red: 0.72, green: 0.56, blue: 0.38)],
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
            Capsule()
                .strokeBorder(LinearGradient(colors: [.white.opacity(0.55), .white.opacity(0.08)],
                                             startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 0.8)
            Capsule()
                .strokeBorder(LinearGradient(colors: [.black.opacity(0.20), .white.opacity(0.30)],
                                             startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1)
                .padding(5)
            Capsule().fill(Theme.ink.opacity(0.55)).frame(width: 1.5, height: 9)
        }
        .frame(width: 34, height: 58)
        .scaleEffect(pressed ? 1.08 : 1)
        .animation(.spring(duration: 0.25), value: pressed)
        .shadow(color: .black.opacity(0.45), radius: 10, x: 2, y: 8)
        .rotationEffect(.degrees(angle))
        .padding(14)
        .contentShape(.rect)
        .position(x: point.x, y: point.y)
    }
}
