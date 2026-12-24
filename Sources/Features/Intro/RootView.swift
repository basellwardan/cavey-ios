import SwiftUI

/// Holds the one background and the one logo that every screen shares, so the
/// opening animation can flow straight into whichever screen comes next.
struct RootView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var assembled = false
    @State private var swept = false
    @State private var lamps = 0.0
    @State private var landed = false

    var body: some View {
        ZStack {
            LoungeBackground(lamps: lamps)

            switch model.stage {
            case .intro: EmptyView()
            case .signedOut: SignInView().transition(.opacity.combined(with: .offset(y: 40)))
            case .member: HomeView().transition(.opacity)
            case .admin: AdminView().transition(.opacity)
            }

            GeometryReader { geo in
                CaveyLogo(assembled: assembled, swept: swept, reduceMotion: reduceMotion)
                    .frame(width: logoWidth)
                    .scaleEffect(landed ? 1 : 1.04)
                    .shadow(color: .black.opacity(0.35), radius: 14, y: 6)
                    .position(x: geo.size.width / 2, y: geo.size.height * logoHeight)
                    // The admin dashboard has its own logo in the navigation bar.
                    .opacity(model.stage == .admin ? 0 : 1)
            }
            .ignoresSafeArea()
            .allowsHitTesting(false)
            .accessibilityHidden(model.stage != .intro)
            .animation(.spring(duration: 0.5, bounce: 0.1), value: model.typing)
        }
        .sensoryFeedback(.impact(weight: .medium), trigger: landed)
        .task { await opening() }
    }

    private var logoWidth: CGFloat {
        switch model.stage {
        case .intro: 272
        case .signedOut: model.typing ? 112 : 216
        case .member, .admin: 104
        }
    }

    private var logoHeight: CGFloat {
        switch model.stage {
        case .intro: 0.46
        case .signedOut: model.typing ? 0.105 : 0.25
        case .member, .admin: 0.105
        }
    }

    /// Dark room, the stone pieces settle together, the lamps flicker on,
    /// light runs across the letters, then the logo rises into the first screen.
    private func opening() async {
        async let destination = model.restore()

        if reduceMotion || (Launch.screen != nil && Launch.screen != "intro") {
            withAnimation(.easeOut(duration: 0.4)) { (assembled, swept, landed, lamps) = (true, true, true, 1) }
            let next = await destination
            withAnimation(.easeOut(duration: 0.4)) { model.open(next) }
            return
        }

        await pause(0.25)
        assembled = true
        await pause(0.80)
        withAnimation(.spring(duration: 0.35, bounce: 0.4)) { landed = true }
        withAnimation(.easeOut(duration: 0.07)) { lamps = 0.55 }
        await pause(0.10)
        withAnimation(.easeIn(duration: 0.06)) { lamps = 0.18 }
        await pause(0.12)
        withAnimation(.easeOut(duration: 0.07)) { lamps = 0.7 }
        await pause(0.09)
        withAnimation(.easeInOut(duration: 1.0)) { lamps = 1 }
        withAnimation(.easeInOut(duration: 0.95)) { swept = true }
        await pause(1.05)

        let next = await destination
        withAnimation(.spring(duration: 0.9, bounce: 0.14)) { model.open(next) }
    }

    private func pause(_ seconds: Double) async { try? await Task.sleep(for: .seconds(seconds)) }
}
