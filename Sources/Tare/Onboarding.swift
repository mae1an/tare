import SwiftUI

/// Two screens at first launch: finger first, then the object.
struct Onboarding: View {
    @ObservedObject var model: Model
    @State var page: Int
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var calm
    @State private var began = Date()

    private let titles = ["Finger first", "Then the object"]
    private let texts = [
        "Rest one fingertip on the left or right side of the trackpad. It keeps the trackpad awake, so press lightly and don’t move.",
        "Set the object in the middle and let go of it, but keep your finger down. When the dial turns red, it’s weighed.",
    ]

    var body: some View {
        let palette = Palette(dark: scheme == .dark)
        VStack(spacing: 0) {
            TimelineView(.animation(minimumInterval: 1 / 60, paused: calm)) { line in
                Canvas { ctx, size in draw(&ctx, size, calm ? 2.6 : line.date.timeIntervalSince(began).truncatingRemainder(dividingBy: 3.6), palette) }
            }
            .frame(height: 250)
            .padding(.horizontal, -28)
            .accessibilityHidden(true)
            VStack(spacing: 8) {
                Text(titles[page]).font(.system(size: 26, weight: .heavy))
                Text(texts[page])
                    .font(.system(size: 14, weight: .medium))
                    .multilineTextAlignment(.center)
                    .lineSpacing(2)
                    .frame(maxWidth: 350)
                    .frame(height: 62, alignment: .top)
            }
            HStack {
                Button(page == 0 ? "Skip" : "Back") { if page == 0 { model.endTour() } else { go(0) } }
                    .buttonStyle(.plain)
                    .font(.system(size: 14, weight: .semibold))
                    .keyboardShortcut(.cancelAction)
                Spacer()
                Text("\(page + 1) of 2").font(.system(size: 13, weight: .medium))
                Spacer()
                Button { if page == 0 { go(1) } else { model.endTour() } } label: {
                    Text(page == 0 ? "Next" : "Start")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(palette.shell)
                        .padding(.horizontal, 20).padding(.vertical, 9)
                        .background(palette.ink, in: Capsule())
                }
                .buttonStyle(.plain)
                .keyboardShortcut(.defaultAction)
            }
            .padding(.top, 16)
        }
        .padding(.init(top: 26, leading: 28, bottom: 24, trailing: 28))
        .frame(width: 460)
        .foregroundStyle(palette.ink)
        .background(palette.shell)
    }

    private func go(_ to: Int) { page = to; began = Date() }

    private func draw(_ ctx: inout GraphicsContext, _ size: CGSize, _ t: Double, _ palette: Palette) {
        func ease(_ from: Double, _ to: Double) -> Double { let x = min(max((t - from) / (to - from), 0), 1); return x * x * (3 - 2 * x) }
        func disc(_ x: Double, _ y: Double, _ r: Double) -> Path { Path(ellipseIn: CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r)) }
        let pad = CGRect(x: size.width / 2 - 136, y: 58, width: 272, height: 170)
        let shape = Path(roundedRect: pad, cornerRadius: 20)
        ctx.fill(shape, with: .color(palette.face.opacity(0.5)))
        ctx.stroke(shape, with: .color(palette.ink), lineWidth: 3.5)

        // A fingertip comes in from the left and rests on the side spot.
        let down = page == 0 ? ease(0.5, 1.2) : 1
        let spot = CGPoint(x: pad.minX + 34, y: pad.midY)
        ctx.stroke(disc(spot.x, spot.y, 24), with: .color(palette.ink), style: .init(lineWidth: 2, lineCap: .round, dash: [4, 5]))
        if page == 0 {
            ctx.stroke(disc(pad.maxX - 34, pad.midY, 24), with: .color(palette.ink), style: .init(lineWidth: 2, lineCap: .round, dash: [4, 5]))
            let wave = ease(1.2, 2.2)
            if wave > 0, wave < 1 { ctx.stroke(disc(spot.x, spot.y, 18 + 26 * wave), with: .color(palette.ink.opacity(1 - wave)), lineWidth: 3) }
        }
        var finger = Path()
        finger.move(to: CGPoint(x: spot.x - 90 * (1 - down) - 170, y: spot.y))
        finger.addLine(to: CGPoint(x: spot.x - 90 * (1 - down), y: spot.y))
        ctx.stroke(finger, with: .color(palette.ink), style: .init(lineWidth: 34, lineCap: .round))

        guard page == 1 else { return }
        // The object lands, and a small dial turns red.
        let land = ease(0.4, 1.0), done = ease(1.9, 2.2)
        let r = 42 + 26 * (1 - land)
        ctx.fill(disc(pad.midX, pad.midY - 34 * (1 - land), r), with: .color(Palette.tomato.opacity(min(land * 3, 1))))
        let dial = CGPoint(x: pad.maxX - 4, y: pad.minY + 2)
        ctx.fill(disc(dial.x, dial.y, 46), with: .color(palette.face))
        ctx.fill(disc(dial.x, dial.y, 46 * done), with: .color(Palette.tomato))
        ctx.stroke(disc(dial.x, dial.y, 46), with: .color(palette.ink), lineWidth: 3.5)
        let grams = Int(116 * ease(0.9, 1.7))
        ctx.draw(Text("\(grams) g").font(.system(size: 25, weight: .heavy).width(.condensed)).foregroundColor(done > 0.5 ? .white : palette.ink), at: dial)
    }
}
