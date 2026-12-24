import SwiftUI

/// The three-quarter ring from the reference design: a hairline track, a bright
/// arc that fades in along its length, the share left inside, the time below.
struct PlanGauge: View {
    let plan: Plan?
    let kind: PlanKind
    var revealed = true

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let now = context.date
            let left = plan?.remaining(at: now) ?? 0
            let fraction = plan?.fraction(at: now) ?? 0
            let low = plan?.isLow(at: now) ?? false
            let shown = revealed ? max(fraction, low ? 0.04 : 0) : 0

            ZStack {
                GaugeArc(fraction: shown, color: low ? Theme.red : .white)
                    .animation(.smooth(duration: 1.2), value: shown)
                Text(plan == nil ? "…" : "\(Int((fraction * 100).rounded()))%")
                    .font(.system(size: 14))
                    .foregroundStyle(low ? Theme.red : Theme.cream.opacity(0.65))
                    .contentTransition(.numericText())
                VStack(spacing: 1) {
                    Text(plan == nil ? "–" : TimeText.short(left))
                        .font(.system(size: 19, weight: .medium))
                        .foregroundStyle(Theme.cream)
                        .contentTransition(.numericText(countsDown: true))
                        .animation(.smooth, value: left)
                    Text(plan.map { kind.caption($0, at: now) } ?? kind.title)
                        .font(.system(size: 14))
                        .foregroundStyle(plan?.isRunning(at: now) == true ? Theme.gold : Theme.secondary)
                }
                .monospacedDigit()
                .fixedSize()
                .offset(y: 50)
            }
            .frame(width: 110, height: 110)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(kind.title)
            .accessibilityValue("\(TimeText.short(left)) left")
        }
    }
}

private struct GaugeArc: View, Animatable {
    var fraction: Double
    var color: Color

    var animatableData: Double {
        get { fraction }
        set { fraction = newValue }
    }

    var body: some View {
        let end = 0.75 * fraction
        ZStack {
            Circle()
                .trim(from: 0, to: 0.75)
                .stroke(Theme.cream.opacity(0.18), style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
            if fraction > 0.001 {
                Circle()
                    .trim(from: 0, to: end)
                    .stroke(
                        AngularGradient(colors: [color.opacity(0.05), color.opacity(0.55), color], center: .center,
                                        startAngle: .degrees(-6), endAngle: .degrees(360 * end)),
                        style: StrokeStyle(lineWidth: 4, lineCap: .round)
                    )
                    .shadow(color: color.opacity(0.35), radius: 6)
            }
        }
        .rotationEffect(.degrees(135))
    }
}
