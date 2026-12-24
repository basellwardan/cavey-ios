import SwiftUI

enum Theme {
    static let gold = Color(red: 0.87, green: 0.73, blue: 0.50)
    static let cream = Color(red: 0.97, green: 0.93, blue: 0.86)
    static let red = Color(red: 0.93, green: 0.27, blue: 0.27)
    static let ink = Color(red: 0.13, green: 0.08, blue: 0.03)
    static let secondary = cream.opacity(0.62)

    static let backdrop = LinearGradient(stops: [
        .init(color: Color(red: 24 / 255, green: 14 / 255, blue: 7 / 255), location: 0),
        .init(color: Color(red: 42 / 255, green: 25 / 255, blue: 11 / 255), location: 0.28),
        .init(color: Color(red: 74 / 255, green: 48 / 255, blue: 17 / 255), location: 0.60),
        .init(color: Color(red: 95 / 255, green: 63 / 255, blue: 20 / 255), location: 0.80),
        .init(color: Color(red: 75 / 255, green: 49 / 255, blue: 16 / 255), location: 1),
    ], startPoint: .top, endPoint: .bottom)
}

extension PlanKind {
    var title: String { self == .study ? "Study" : "Gaming" }
    var symbol: String { self == .study ? "book.fill" : "gamecontroller.fill" }

    func caption(_ plan: Plan, at now: Date) -> String {
        if plan.isRunning(at: now) { return self == .study ? "Studying now" : "Playing now" }
        if plan.remaining(at: now) == 0 { return self == .study ? "No study time" : "No gaming time" }
        return self == .study ? "Study time left" : "Gaming time left"
    }
}

/// The lounge photo glowing through a brown and gold gradient.
/// `lamps` brings the photo up from darkness during the opening animation.
struct LoungeBackground: View {
    var lamps: Double = 1

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width, h = geo.size.height
            let photoHeight = w * 2000 / 1011
            ZStack(alignment: .top) {
                Theme.backdrop
                Image("Lounge")
                    .resizable()
                    .frame(width: w, height: photoHeight)
                    .offset(y: h * 0.20 - photoHeight * 0.21)
                    .frame(width: w, height: h, alignment: .top)
                    .clipped()
                    .mask {
                        LinearGradient(stops: [
                            .init(color: .clear, location: 0.22), .init(color: .black, location: 0.36),
                            .init(color: .black, location: 0.56), .init(color: .clear, location: 0.74),
                        ], startPoint: .top, endPoint: .bottom)
                    }
                    .opacity(0.94 * lamps)
                Color(red: 18 / 255, green: 11 / 255, blue: 5 / 255).opacity(1 - min(1, lamps * 1.1))
            }
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }
}

/// The CAVEY wordmark, built from its four separate stone pieces so it can assemble.
struct CaveyLogo: View {
    var assembled = true
    var swept = true
    var reduceMotion = false

    private struct Piece: Identifiable {
        let id: String
        let x, y, angle, delay: Double
    }

    private let pieces = [
        Piece(id: "LogoPiece0", x: -96, y: 10, angle: -16, delay: 0),
        Piece(id: "LogoPiece3", x: 110, y: -6, angle: 9, delay: 0.09),
        Piece(id: "LogoPiece2", x: -6, y: -120, angle: 10, delay: 0.24),
        Piece(id: "LogoPiece1", x: 6, y: 110, angle: -8, delay: 0.32),
    ]

    var body: some View {
        ZStack {
            ForEach(pieces) { piece in
                let away = !assembled && !reduceMotion
                Image(piece.id)
                    .resizable()
                    .scaledToFit()
                    .rotationEffect(.degrees(away ? piece.angle : 0))
                    .offset(x: away ? piece.x : 0, y: away ? piece.y : 0)
                    .blur(radius: away ? 16 : 0)
                    .opacity(assembled ? 1 : 0)
                    .animation(.spring(duration: 0.85, bounce: 0.24).delay(piece.delay), value: assembled)
            }
        }
        .overlay {
            GeometryReader { geo in
                LinearGradient(colors: [.white.opacity(0), .white.opacity(0.85), .white.opacity(0)],
                               startPoint: .leading, endPoint: .trailing)
                    .frame(width: geo.size.width * 0.32, height: geo.size.height * 2.4)
                    .rotationEffect(.degrees(20))
                    .offset(x: swept ? geo.size.width * 1.25 : -geo.size.width * 0.6, y: -geo.size.height * 0.7)
            }
            .mask { Image("Logo").resizable().scaledToFit() }
            .allowsHitTesting(false)
        }
        .aspectRatio(920 / 240, contentMode: .fit)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Cavey")
    }
}

/// A glass field row used on the sign-in screen and in sheets.
struct GlassField<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        HStack(spacing: 12) { content }
            .font(.system(size: 17))
            .foregroundStyle(Theme.cream)
            .padding(.horizontal, 18)
            .frame(height: 54)
            .glassEffect(.regular.tint(.black.opacity(0.18)).interactive(), in: .capsule)
    }
}

struct ErrorLine: View {
    let text: String

    var body: some View {
        Label(text, systemImage: "exclamationmark.circle.fill")
            .font(.system(size: 14, weight: .medium))
            .foregroundStyle(Color(red: 1, green: 0.62, blue: 0.55))
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}
