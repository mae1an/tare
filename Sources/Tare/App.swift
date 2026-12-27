import SwiftUI
import TareCore

@main
struct TareApp: App {
    @NSApplicationDelegateAdaptor(Delegate.self) private var delegate
    @StateObject private var model = Model.shared

    var body: some Scene {
        Window("Tare", id: "tare") {
            RootView(model: model)
                .background(WindowReader { delegate.adopt($0) })
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 860, height: 700)
        .commands {
            CommandGroup(replacing: .newItem) {}
            CommandGroup(replacing: .appInfo) { Button("About Tare") { delegate.about() } }
            CommandGroup(replacing: .help) { Button("Show the Tour") { model.touring = true } }
            CommandMenu("Scale") {
                Button("Zero (Space)") { model.tare() }.disabled(!model.feels)
                Button("Next Object (R)") { model.next() }
                Button("Copy Weight") { model.copyWeight() }.keyboardShortcut("c", modifiers: [.command, .shift])
                Divider()
                Picker("Unit", selection: Binding(get: { model.unit }, set: { model.setUnit($0) })) {
                    ForEach(WeightUnit.allCases, id: \.self) { Text($0.name).tag($0) }
                }
                Button("Calibrate… (C)") { model.startCalibration() }.disabled(!model.feels)
                Divider()
                Toggle("Sound When Weighed", isOn: $model.sound)
                Toggle("Hold Pointer While Weighing", isOn: $model.autoLock)
                Toggle("Keep on Top", isOn: $model.onTop)
                Divider()
                if model.choices.count > 1 {
                    Picker("Trackpad", selection: Binding(get: { model.pickedPad }, set: { model.pick(pad: $0) })) {
                        Text("Automatic").tag(Int?.none)
                        ForEach(model.choices) { Text($0.name).tag(Int?.some($0.id)) }
                    }
                }
                Menu("Simulation") {
                    Button("A Good Weighing") { model.setDemo(.force) }
                    Button("Fruit With No Finger") { model.setDemo(.alone) }
                    Button("Trackpad With No Force Sensor") { model.setDemo(DemoKind.none) }
                    Divider()
                    Button("Back to the Real Trackpad") { model.setDemo(nil) }.disabled(model.demo == nil)
                }
            }
            CommandMenu("Receipt") {
                Button(model.showList ? "Hide Receipt (H)" : "Show Receipt (H)") { model.showList.toggle() }
                Button("Export CSV…") { model.export() }.keyboardShortcut("e").disabled(model.list.isEmpty)
                Button("Tear Off…") { model.askClear = true }.disabled(model.list.isEmpty)
                Divider()
                Button("Open Data Folder") { NSWorkspace.shared.open(model.folder) }
            }
        }
    }
}

@MainActor
final class Delegate: NSObject, NSApplicationDelegate {
    private weak var window: NSWindow?

    func applicationDidFinishLaunching(_: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .leftMouseDown, .rightMouseDown, .otherMouseDown, .scrollWheel, .pressure, .magnify, .rotate, .swipe, .smartMagnify]) { event in
            MainActor.assumeIsolated { Self.filter(event) } ? nil : event
        }
    }

    /// True when the event is used up.
    private static func filter(_ e: NSEvent) -> Bool {
        let model = Model.shared
        // A heavy object makes the trackpad click; nobody meant that click.
        guard e.type == .keyDown else { return model.pointerLocked }
        guard e.window === model.window, model.window?.attachedSheet == nil,
              e.modifierFlags.intersection([.command, .option, .control]).isEmpty else { return false }
        let typing = model.window?.firstResponder is NSTextView
        if e.keyCode == 53 {
            if typing { model.window?.makeFirstResponder(nil); return true }
            // Otherwise Esc keeps its usual job, such as leaving full screen.
            return model.pointerLocked && model.perform("esc")
        }
        guard !typing, !e.isARepeat, let key = e.charactersIgnoringModifiers else { return false }
        return model.perform(key)
    }

    func adopt(_ w: NSWindow) {
        guard window !== w else { return }
        window = w
        Model.shared.window = w
        w.tabbingMode = .disallowed
        // A name field must not grab the keyboard at launch.
        DispatchQueue.main.async { w.makeFirstResponder(nil) }
        let o = Model.shared.options
        if o.dark { DispatchQueue.main.async { NSApp.appearance = NSAppearance(named: .darkAqua) } }
        if let s = o.size { w.setContentSize(s) }
        if let path = o.shot {
            // Kept out of Stage Manager, which would hand back a thumbnail.
            w.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
            w.level = .floating
            w.orderFrontRegardless()
            DispatchQueue.main.asyncAfter(deadline: .now() + o.shotAt) { Self.shoot(w, path) }
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_: NSApplication) -> Bool { true }

    func applicationWillTerminate(_: Notification) { Model.shared.freePointer() }

    func about() {
        let credits = NSMutableAttributedString(string: "Your trackpad is a scale.\n\nThe weighing method is adapted from grampad by Ravi Paribrajak (MIT licence), after an idea from TrackWeight by KrishKrosh. Touch layout from OpenMultitouchSupport.")
        credits.addAttributes([.font: NSFont.systemFont(ofSize: 11), .foregroundColor: NSColor.labelColor], range: NSRange(location: 0, length: credits.length))
        NSApp.orderFrontStandardAboutPanel(options: [.credits: credits])
    }

    /// `--shot`: a picture of the app's own window, for checking the interface.
    private static func shoot(_ w: NSWindow, _ path: String) {
        typealias Fn = @convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<CGImage>?
        defer { NSApp.terminate(nil) }
        guard let p = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImage"),
              let image = unsafeBitCast(p, to: Fn.self)(.null, 8, UInt32((w.attachedSheet ?? w).windowNumber), 1)?.takeRetainedValue(),
              let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
        else { return NSLog("Tare: no picture") }
        try? png.write(to: URL(fileURLWithPath: path))
    }
}

struct WindowReader: NSViewRepresentable {
    var found: (NSWindow) -> Void
    final class Probe: NSView {
        var found: ((NSWindow) -> Void)?
        override func viewDidMoveToWindow() { if let window { found?(window) } }
    }
    func makeNSView(context: Context) -> Probe { let v = Probe(); v.found = found; return v }
    func updateNSView(_: Probe, context: Context) {}
}
