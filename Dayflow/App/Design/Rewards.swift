import SwiftUI

/// Particles thrown each time `trigger` goes up. Does nothing when Reduce Motion is on.
struct Confetti: View {
    var trigger: Int
    var count = 16
    var speed: Double = 90
    var gravity: Double = 160
    var life: Double = 0.8
    @State private var started: Date?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let colors = [Theme.accent, Theme.accent.opacity(0.7), .gray, .gray.opacity(0.6)]

    var body: some View {
        TimelineView(.animation(paused: started == nil)) { time in
            Canvas { ctx, size in
                guard let started else { return }
                let t = time.date.timeIntervalSince(started)
                guard t < life else { return }
                for i in 0..<count { draw(i, at: t, in: size, ctx) }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .onChange(of: trigger) { old, new in if new > old, !reduceMotion { started = Date() } }
        .task(id: started) {
            guard started != nil else { return }
            try? await Task.sleep(for: .seconds(life))
            if !Task.isCancelled { started = nil }
        }
    }

    private func draw(_ i: Int, at t: Double, in size: CGSize, _ context: GraphicsContext) {
        // Repeatable scatter: each particle gets its own fixed angle and pace.
        let a = noise(i, 1), b = noise(i, 2)
        let angle = (Double(i) + a) / Double(count) * 2 * .pi
        let v = speed * (0.55 + 0.75 * b)
        let x = size.width / 2 + cos(angle) * v * t
        let y = size.height / 2 + sin(angle) * v * t + gravity * t * t / 2
        var ctx = context
        ctx.opacity = 1 - pow(t / life, 2)
        ctx.translateBy(x: x, y: y)
        ctx.rotate(by: .radians(t * 8 * (a - 0.5)))
        let w = 3 + 3 * b
        ctx.fill(Path(roundedRect: CGRect(x: -w / 2, y: -w / 2, width: w, height: i % 2 == 0 ? w : w * 1.7), cornerRadius: i % 3 == 0 ? w / 2 : 1),
                 with: .color(Self.colors[i % Self.colors.count]))
    }
    private func noise(_ i: Int, _ salt: Int) -> Double {
        let v = sin(Double(i * 127 + salt * 311)) * 43758.5453
        return v - v.rounded(.down)
    }
}

struct CheckButton: View {
    var isDone: Bool
    var tint: Color = Theme.accent
    var size: CGFloat = 24
    var action: () -> Void
    @State private var bursts = 0

    var body: some View {
        Button {
            if !isDone { bursts += 1 }
            action()
        } label: {
            ZStack {
                Circle().strokeBorder(tint.opacity(isDone ? 0 : 0.7), lineWidth: 2)
                Circle().fill(tint).scaleEffect(isDone ? 1 : 0.01).opacity(isDone ? 1 : 0)
                Image(systemName: "checkmark").font(.system(size: size * 0.46, weight: .bold)).foregroundStyle(Theme.onAccent)
                    .scaleEffect(isDone ? 1 : 0.2).opacity(isDone ? 1 : 0)
            }
            .frame(width: size, height: size)
            .contentShape(Rectangle().inset(by: -10))
        }
        .buttonStyle(.plain)
        .animation(.spring(response: 0.35, dampingFraction: 0.5), value: isDone)
        .overlay { Confetti(trigger: bursts).frame(width: 160, height: 160) }
        .accessibilityLabel(isDone ? "Mark not done" : "Mark done")
    }
}

struct ProgressRing: View {
    var done: Int
    var total: Int
    var size: CGFloat = 64
    private var fraction: Double { total == 0 ? 0 : Double(done) / Double(total) }

    var body: some View {
        ZStack {
            Circle().stroke(.primary.opacity(0.09), lineWidth: size * 0.12)
            Circle().trim(from: 0, to: fraction)
                .stroke(Theme.accent, style: StrokeStyle(lineWidth: size * 0.12, lineCap: .round))
                .rotationEffect(.degrees(-90))
            if total > 0, done == total {
                Image(systemName: "checkmark").font(.system(size: size * 0.32, weight: .bold)).foregroundStyle(Theme.accent).transition(.scale)
            } else if size >= 40 {
                Text("\(done)/\(total)").font(.system(size: size * 0.25, weight: .semibold, design: .rounded)).monospacedDigit().contentTransition(.numericText())
            }
        }
        .frame(width: size, height: size)
        .animation(.spring(response: 0.6, dampingFraction: 0.75), value: fraction)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(done) of \(total) tasks done")
    }
}

struct DayCompleteBanner: View {
    var done: Int
    var streak: Int
    var points: Int
    var focusMinutes: Int
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Day complete").font(.title2.weight(.bold))
            Text(summary).font(.subheadline).opacity(0.9)
        }
        .foregroundStyle(Theme.onAccent)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(20)
        .background(Theme.accent, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .accessibilityElement(children: .combine)
    }
    private var summary: String {
        var parts = ["\(done) \(done == 1 ? "task" : "tasks") finished"]
        if points > 0 { parts.append("\(points) points") }
        if focusMinutes > 0 { parts.append("\(DayMath.durationLabel(focusMinutes)) of planned work") }
        if streak > 1 { parts.append("\(streak)-day streak") }
        return parts.joined(separator: ", ") + "."
    }
}
