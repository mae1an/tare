import SwiftUI
import TareCore

struct RootView: View {
    @ObservedObject var model: Model
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var calm

    var body: some View {
        let palette = Palette(dark: scheme == .dark)
        HStack(spacing: 0) {
            ScaleBody(model: model, palette: palette, calm: calm)
            if model.showList {
                Receipt(model: model, palette: palette, calm: calm)
                    .frame(width: 262)
                    .padding(.trailing, 30)
                    .transition(calm ? .opacity : .move(edge: .trailing).combined(with: .opacity))
            }
        }
        .frame(minWidth: 780, maxWidth: .infinity, minHeight: 620, maxHeight: .infinity)
        .background(palette.shell)
        .foregroundStyle(palette.ink)
        .ignoresSafeArea()
        .animation(calm ? nil : .spring(response: 0.4, dampingFraction: 0.85), value: model.showList)
        .sheet(isPresented: $model.touring) { Onboarding(model: model, page: min(max((model.options.tour ?? 1) - 1, 0), 1)) }
        .sheet(isPresented: $model.calibrating) { CalibrationSheet(model: model) }
        .confirmationDialog("Tear off the receipt?", isPresented: $model.askClear) {
            Button("Tear Off", role: .destructive) { model.clearList() }
            Button("Cancel", role: .cancel) {}
        } message: { Text("Every weight on it is deleted. This can’t be undone.") }
    }
}

// MARK: The scale

private struct ScaleBody: View {
    @ObservedObject var model: Model
    var palette: Palette
    var calm: Bool

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                UnitPicker(model: model, palette: palette)
                Spacer()
                if model.pointerLocked { Text("Pointer held, Esc frees it").font(.system(size: 12, weight: .medium)) }
                Extras(model: model, palette: palette)
            }
            .frame(height: 30)
            .padding(.leading, 62)

            Dial(model: model, palette: palette, calm: calm)
                .aspectRatio(1, contentMode: .fit)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(.top, 14)

            VStack(spacing: 4) {
                Text(message.text)
                    .font(.system(size: 21, weight: .bold))
                    .foregroundStyle(message.alert ? palette.alert : palette.ink)
                Text(hint).font(.system(size: 13.5, weight: .medium))
            }
            .multilineTextAlignment(.center)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .padding(.vertical, 14)

            HStack(spacing: 26) {
                Knob(title: "Zero", symbol: "scalemass", key: "Space", palette: palette) { model.tare() }.disabled(!model.feels)
                PadMap(model: model, palette: palette)
                Knob(title: "Next", symbol: "arrow.counterclockwise", key: "R", palette: palette) { model.next() }
            }
        }
        .padding(.init(top: 14, leading: 30, bottom: 26, trailing: 30))
    }

    private var message: (text: String, alert: Bool) {
        if let n = model.notice { return (n, false) }
        switch model.info.force {
        case .looking: return ("One moment…", false)
        case .noPad: return ("No trackpad found", true)
        case .no: return model.touching ? ("It sees the touch, but can’t feel the weight", true) : ("This trackpad can’t weigh", true)
        case .yes: break
        }
        return switch model.step {
        case .asleep: ("Rest a finger on a side spot", false)
        case .ready: ("Now set the object down", false)
        case .weighing: ("Weighing, keep your finger there", false)
        case .done: ("Got it", false)
        case .alone: ("Take it off and start with a finger", true)
        case .again: ("Lift the object and set it down again", true)
        case .lost: ("Too quick, keep your finger down", true)
        }
    }

    private var hint: String {
        switch model.info.force {
        case .looking: return " "
        case .noPad, .no: return "Connect a Magic Trackpad 2 or later and Tare will use it."
        case .yes: break
        }
        switch model.step {
        case .asleep: return "Finger first, then the object. 10 g and up."
        case .ready: return "Keep the finger down until the dial turns red."
        case .weighing: return "Let go of the object, not the trackpad."
        case .done:
            let coins = Int((model.grams / 8.5).rounded())
            return "Lift everything." + (coins > 1 ? " That’s about \(coins) two-euro coins." : "")
        case .alone: return "With no finger down, the trackpad cancels an object’s weight."
        case .again: return "It only feels what lands while your finger is down."
        case .lost: return "One second after you let go of the object is enough."
        }
    }
}

/// A turning dial under a fixed pointer, like an old spring scale.
private struct Dial: View {
    @ObservedObject var model: Model
    var palette: Palette
    var calm: Bool

    var body: some View {
        GeometryReader { geo in
            let d = min(geo.size.width, geo.size.height)
            let done = model.steady
            let text = model.unit.format(model.grams)
            ZStack {
                plate(d, text, palette.face, palette.ink)
                // The red dial opens over the plain one, so its marks never vanish.
                plate(d, text, Palette.tomato, .white)
                    .mask { Circle().inset(by: done ? 0 : d / 2) }
                    .animation(calm ? nil : .spring(response: 0.45, dampingFraction: 0.86), value: done)
            }
            .frame(width: d, height: d)
            .position(x: geo.size.width / 2, y: geo.size.height / 2)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Weight")
            .accessibilityValue("\(text) \(model.unit.name)")
        }
    }

    private func plate(_ d: CGFloat, _ text: String, _ face: Color, _ ink: Color) -> some View {
        ZStack {
            Circle().fill(face)
            TimelineView(.animation(minimumInterval: 1 / 60, paused: !model.awake)) { line in
                Canvas { ctx, size in
                    _ = line.date
                    draw(&ctx, size, ink: ink)
                }
            }
            VStack(spacing: -d * 0.015) {
                Text(text)
                    .font(.system(size: d * min(0.30, 1.28 / CGFloat(max(text.count, 4))), weight: .heavy).width(.condensed))
                    .monospacedDigit()
                Text(model.unit.symbol)
                    .font(.system(size: d * 0.075, weight: .bold).width(.condensed))
            }
            .lineLimit(1)
            .fixedSize()
            .foregroundStyle(ink)
            .opacity(model.feels ? 1 : 0.4)
        }
    }

    private func draw(_ ctx: inout GraphicsContext, _ size: CGSize, ink: Color) {
        let r = size.width / 2, c = CGPoint(x: r, y: r)
        let turn = model.unit.dialTurn, step = turn / 100
        let v = model.unit.value(Float(model.dial))
        func at(_ angle: Double, _ radius: Double) -> CGPoint { CGPoint(x: c.x + cos(angle) * radius, y: c.y + sin(angle) * radius) }

        // Marks stop short of a full turn, so the lowest and highest never overlap.
        var minor = Path(), major = Path()
        for i in Int(((v - turn * 0.47) / step).rounded(.up))...Int((v + turn * 0.47) / step) where i >= 0 {
            let a = (Double(i) * step - v) / turn * 2 * .pi - .pi / 2
            if i % 5 == 0 {
                major.move(to: at(a, r * 0.95)); major.addLine(to: at(a, r * (i % 10 == 0 ? 0.865 : 0.895)))
            } else {
                minor.move(to: at(a, r * 0.95)); minor.addLine(to: at(a, r * 0.918))
            }
            if i % 10 == 0 {
                var label = ctx
                let p = at(a, r * 0.785)
                label.translateBy(x: p.x, y: p.y)
                label.rotate(by: .radians(a + .pi / 2))
                label.draw(Text(String(Int((Double(i) * step).rounded()))).font(.system(size: r * 0.082, weight: .bold).width(.condensed)).foregroundColor(ink), at: .zero)
            }
        }
        ctx.stroke(minor, with: .color(ink.opacity(0.65)), lineWidth: max(r * 0.006, 1))
        ctx.stroke(major, with: .color(ink), style: .init(lineWidth: r * 0.015, lineCap: .round))

        var pointer = Path()
        pointer.move(to: CGPoint(x: r - r * 0.05, y: -r * 0.03))
        pointer.addLine(to: CGPoint(x: r + r * 0.05, y: -r * 0.03))
        pointer.addLine(to: CGPoint(x: r, y: r * 0.155))
        pointer.closeSubpath()
        ctx.fill(pointer, with: .color(ink == .white ? .white : Palette.tomato))
    }
}

/// The trackpad from above: where to put the finger, and what it feels.
private struct PadMap: View {
    @ObservedObject var model: Model
    var palette: Palette

    var body: some View {
        Button { model.showInfo.toggle() } label: {
            TimelineView(.animation(minimumInterval: 1 / 60, paused: !model.awake)) { line in
                Canvas { ctx, size in
                    _ = line.date
                    draw(&ctx, size)
                }
            }
            .frame(width: 100 * CGFloat(model.info.aspect), height: 100)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("What this trackpad can measure (I)")
        .accessibilityLabel("What this trackpad can measure")
        .popover(isPresented: $model.showInfo, arrowEdge: .top) { InfoPanel(model: model) }
    }

    private func draw(_ ctx: inout GraphicsContext, _ size: CGSize) {
        let box = CGRect(origin: .zero, size: size).insetBy(dx: 1.5, dy: 1.5)
        let pad = Path(roundedRect: box, cornerRadius: 13)
        ctx.fill(pad, with: .color(palette.face.opacity(0.45)))
        ctx.stroke(pad, with: .color(palette.ink), lineWidth: 2.5)
        ctx.clip(to: pad)
        func spot(_ x: Double, _ y: Double, _ r: Double) -> Path {
            Path(ellipseIn: CGRect(x: box.minX + x * box.width - r, y: box.minY + y * box.height - r, width: 2 * r, height: 2 * r))
        }
        func note(_ t: String, _ x: Double, _ y: Double) {
            ctx.draw(Text(t).font(.system(size: 11, weight: .bold)).foregroundColor(palette.ink), at: CGPoint(x: box.minX + x * box.width, y: box.minY + y * box.height))
        }
        let dash = StrokeStyle(lineWidth: 2, lineCap: .round, dash: [4, 5])
        if model.feels, [.asleep, .alone, .lost].contains(model.step) {
            for x in [0.11, 0.89] { ctx.fill(spot(x, 0.5, 8.5), with: .color(Palette.tomato)) }
            note("finger", 0.32, 0.5)
            note("or here", 0.67, 0.5)
        } else if model.feels, [.ready, .again].contains(model.step) {
            ctx.stroke(spot(0.5, 0.5, 31), with: .color(palette.ink), style: dash)
            note("object", 0.5, 0.5)
        }
        let busy = model.step == .weighing || model.steady
        if busy, let at = model.load {
            ctx.fill(spot(Double(at.x), Double(at.y), 12 + 26 * (1 - exp(-Double(max(model.grams, 0)) / 160))), with: .color(Palette.tomato))
        }
        for c in model.contacts where c.isNearEdge || !busy {
            ctx.fill(spot(Double(c.x), Double(c.y), 7 + 9 * (1 - exp(-Double(max(c.grams, 0)) / 70))), with: .color(palette.ink))
        }
    }
}

// MARK: Controls

private struct Knob: View {
    var title: String, symbol: String, key: String
    var palette: Palette
    var action: () -> Void
    @Environment(\.isEnabled) private var on

    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                Image(systemName: symbol)
                    .font(.system(size: 21, weight: .bold))
                    .frame(width: 62, height: 62)
                    .foregroundStyle(palette.shell)
                    .background(palette.ink, in: Circle())
                Text(title).font(.system(size: 13, weight: .bold))
            }
        }
        .buttonStyle(Press())
        .opacity(on ? 1 : 0.4)
        .help("\(title) (\(key))")
    }
}

private struct Press: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.93 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
            .contentShape(Rectangle())
    }
}

private struct UnitPicker: View {
    @ObservedObject var model: Model
    var palette: Palette

    var body: some View {
        HStack(spacing: 2) {
            ForEach(WeightUnit.allCases, id: \.self) { u in
                let on = model.unit == u
                Button { model.setUnit(u) } label: {
                    Text(u.symbol)
                        .font(.system(size: 13, weight: .bold))
                        .padding(.horizontal, 11).padding(.vertical, 5)
                        .foregroundStyle(on ? palette.shell : palette.ink)
                        .background(on ? palette.ink : .clear, in: Capsule())
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .help("\(u.name) (U switches)")
                .accessibilityLabel(u.name)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
    }
}

private struct Extras: View {
    @ObservedObject var model: Model
    var palette: Palette

    var body: some View {
        HStack(spacing: 4) {
            icon("slider.horizontal.3", "Calibrate (C)") { model.startCalibration() }.disabled(!model.feels)
            icon(model.pointerLocked ? "cursorarrow.slash" : "cursorarrow", "Hold or free the pointer (L)") { model.togglePointer() }
            icon("arrow.up.left.and.arrow.down.right", "Full screen (F)") { model.toggleFullScreen() }
            icon("scroll", "Show or hide the receipt (H)") { model.showList.toggle() }
        }
    }

    private func icon(_ name: String, _ help: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: name).font(.system(size: 14, weight: .semibold)).frame(width: 30, height: 28).contentShape(Rectangle())
        }
        .buttonStyle(Press())
        .help(help)
        .accessibilityLabel(help)
    }
}

// MARK: The receipt

/// Paper with a torn lower edge.
private struct TornPaper: Shape {
    func path(in r: CGRect) -> Path {
        let n = 20, w = r.width / CGFloat(n), h: CGFloat = 7
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.maxY - h))
        for i in 0..<n {
            let x = r.maxX - CGFloat(i) * w
            p.addLine(to: CGPoint(x: x - w / 2, y: r.maxY))
            p.addLine(to: CGPoint(x: x - w, y: r.maxY - h))
        }
        p.closeSubpath()
        return p
    }
}

private struct Receipt: View {
    @ObservedObject var model: Model
    var palette: Palette
    var calm: Bool

    var body: some View {
        VStack(spacing: 0) {
            Capsule().fill(palette.ink).frame(height: 9).padding(.horizontal, -8).zIndex(1)
            VStack(alignment: .leading, spacing: 0) {
                Text("TARE").font(.system(size: 26, weight: .black, design: .monospaced))
                Text(model.demo == nil ? "weighed on a trackpad" : "SIMULATION, NOT REAL").padding(.bottom, 10)
                Strip(model: model).frame(height: 46)
                rule
                if model.list.isEmpty {
                    Text(model.info.force == .no ? "nothing: no force sensor" : "nothing weighed yet").padding(.vertical, 12).transition(.identity)
                } else {
                    // The paper grows with its lines, then scrolls once it reaches the bottom.
                    ViewThatFits(in: .vertical) {
                        lines
                        ScrollView { lines }
                    }
                    .transition(.identity)
                }
                rule
                HStack {
                    Text("TOTAL")
                    Spacer()
                    Text("\(model.unit.format(model.list.reduce(0) { $0 + $1.grams })) \(model.unit.symbol)")
                }
                .font(.system(size: 15, weight: .bold, design: .monospaced))
                .contentTransition(.identity)
                .padding(.vertical, 10)
            }
            .font(.system(size: 12, weight: .medium, design: .monospaced))
            .padding(.init(top: 22, leading: 18, bottom: 14, trailing: 18))
            .foregroundStyle(Palette.print)
            .background(Palette.paper, in: TornPaper())
            .environment(\.colorScheme, .light)
            .offset(y: -4)
            .animation(calm ? nil : .easeOut(duration: 0.45), value: model.list.count)

            if !model.list.isEmpty || model.demo != nil {
                HStack(spacing: 18) {
                    if !model.list.isEmpty {
                        Button("Export CSV") { model.export() }
                        Button("Tear off") { model.askClear = true }
                    }
                    if model.demo != nil { Button("End simulation") { model.setDemo(nil) } }
                }
                .buttonStyle(Press())
                .font(.system(size: 13, weight: .bold))
                .padding(.top, 10)
            }
            Spacer(minLength: 0)
        }
        .padding(.init(top: 26, leading: 0, bottom: 24, trailing: 0))
    }

    private var lines: some View {
        VStack(spacing: 0) { ForEach(model.list) { Line(model: model, item: $0).transition(.identity) } }.padding(.vertical, 6)
    }

    private var rule: some View {
        Line2().stroke(Palette.print, style: .init(lineWidth: 1, dash: [4, 3])).frame(height: 1)
    }
    private struct Line2: Shape {
        func path(in r: CGRect) -> Path { Path { $0.move(to: r.origin); $0.addLine(to: CGPoint(x: r.maxX, y: r.minY)) } }
    }
}

private struct Line: View {
    var model: Model
    var item: Weighing
    @State private var name = ""
    @State private var hover = false
    @FocusState private var editing: Bool

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            VStack(alignment: .leading, spacing: 1) {
                TextField("Name", text: $name, prompt: Text("add a name").foregroundColor(Palette.print.opacity(0.62)))
                    .textFieldStyle(.plain)
                    .focused($editing)
                    .onSubmit { editing = false }
                    .onChange(of: editing) { now in if !now { model.rename(item.id, name) } }
                Text(item.date, format: Calendar.current.isDateInToday(item.date) ? .dateTime.hour().minute() : .dateTime.month(.abbreviated).day())
                    .font(.system(size: 10, design: .monospaced))
                    .opacity(0.75)
            }
            Button { model.remove(item.id) } label: {
                Image(systemName: "xmark").font(.system(size: 9, weight: .bold)).frame(width: 16, height: 16).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .opacity(hover ? 1 : 0)
            .help("Remove this line")
            .accessibilityLabel("Remove")
            Text("\(model.unit.format(item.grams)) \(model.unit.symbol)")
                .font(.system(size: 14, weight: .bold, design: .monospaced))
                .fixedSize()
        }
        .padding(.vertical, 5)
        .onHover { hover = $0 }
        .onAppear { name = item.name }
    }
}

/// The last twelve seconds, inked on the paper.
private struct Strip: View {
    @ObservedObject var model: Model

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 60, paused: !model.awake)) { line in
            Canvas { ctx, size in
                _ = line.date
                let now = CACurrentMediaTime(), points = model.trace
                let top = max(points.map(\.g).max() ?? 0, 50) * 1.1
                var path = Path()
                for (i, p) in points.enumerated() {
                    let at = CGPoint(x: size.width * (1 - (now - p.t) / Model.traceSeconds), y: size.height - 6 - CGFloat(max(p.g, 0) / top) * (size.height - 10))
                    if i == 0 { path.move(to: at) } else { path.addLine(to: at) }
                }
                ctx.stroke(path, with: .color(Palette.tomato), style: .init(lineWidth: 2, lineJoin: .round))
            }
        }
        .accessibilityHidden(true)
    }
}

// MARK: Info and calibration

private struct InfoPanel: View {
    var model: Model
    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            Text("What this trackpad measures").font(.headline)
            ForEach(model.info.facts, id: \.self) { Text($0).fixedSize(horizontal: false, vertical: true) }
            if model.factor != 1 { Text("Calibration: × \(String(format: "%.3f", model.factor))") }
            Divider()
            Text("Nothing heavy, wet or sharp. This is a fun instrument, not a certified scale: don’t use it for medicine or trade.")
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .font(.system(size: 13))
        .padding(16)
        .frame(width: 310, alignment: .leading)
    }
}

private struct CalibrationSheet: View {
    @ObservedObject var model: Model
    @State private var text = ""
    @State private var coin = Coin.all[0]
    @State private var count = 10
    @State private var error: String?
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Calibrate").font(.system(size: 20, weight: .bold))
            if model.steady {
                Text("Tare just read \(Text("\(WeightUnit.gram.format(model.grams)) g").bold()). What does the object really weigh?")
                HStack {
                    TextField("Real weight", text: $text, prompt: Text("85"))
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 20, weight: .semibold)).monospacedDigit()
                        .frame(width: 130)
                        .focused($focused)
                        .onSubmit(save)
                    Text("grams")
                }
                VStack(alignment: .leading, spacing: 8) {
                    Text("No kitchen scale? A stack of coins has a known weight.")
                    HStack {
                        Stepper("\(count)", value: $count, in: 2...40).monospacedDigit()
                        Picker("Coin", selection: $coin) { ForEach(Coin.all) { Text("× \($0.name)").tag($0) } }
                            .labelsHidden().frame(width: 130)
                        Button("Use \(WeightUnit.gram.format(Float(count) * coin.grams)) g") { text = WeightUnit.gram.format(Float(count) * coin.grams) }
                    }
                }
            } else {
                Text("First weigh something whose weight you know, then come back here. Ten two-euro coins weigh 85 g, ten US nickels 50 g.")
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let error { Text(error).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true) }
            HStack {
                if model.factor != 1 { Button("Clear Calibration") { model.resetCalibration() } }
                Spacer()
                Button(model.steady ? "Cancel" : "Close") { model.calibrating = false }.keyboardShortcut(.cancelAction)
                if model.steady { Button("Calibrate", action: save).keyboardShortcut(.defaultAction) }
            }
        }
        .font(.system(size: 13))
        .padding(22)
        .frame(width: 430)
        .onAppear { focused = true }
    }

    private func save() {
        do { try model.calibrate(known: Calibration.parse(text)) }
        catch { self.error = (error as? CalibrationError)?.message ?? error.localizedDescription }
    }
}
