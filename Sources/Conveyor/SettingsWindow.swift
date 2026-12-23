import AppKit
import ConveyorCore
import SwiftUI

/// Bridges `ConveyorSettings` to SwiftUI. Every change is written straight to
/// user defaults, so there is no Save button and nothing to lose on a crash.
final class SettingsModel: ObservableObject {
    private let store: SettingsStore
    private weak var core: AppCore?

    @Published var gap: Double {
        didSet {
            store.update { $0.gap = CGFloat(gap) }
            core?.applyAll()
        }
    }

    @Published var scrollModifier: ScrollModifier {
        didSet { store.update { $0.scrollModifier = scrollModifier } }
    }

    @Published var autoFocus: Bool {
        didSet { store.update { $0.autoFocus = autoFocus } }
    }

    @Published var restoreOnQuit: Bool {
        didSet { store.update { $0.restoreOnQuit = restoreOnQuit } }
    }

    @Published var defaultPreset: WidthPreset {
        didSet { store.update { $0.defaultPreset = defaultPreset } }
    }

    var shortcutRows: [(String, String)] {
        [
            ("Next window", "⌃⌥→"),
            ("Previous window", "⌃⌥←"),
            ("Wider", "⌃⌥↑"),
            ("Narrower", "⌃⌥↓"),
            ("Full width", "⌃⌥F"),
            ("Quarter width", "⌃⌥1"),
            ("Third width", "⌃⌥2"),
            ("Half width", "⌃⌥3"),
            ("Two thirds", "⌃⌥4"),
            ("Centre this window", "⌃⌥0"),
            ("Scan again", "⌃⌥R"),
            ("Restore positions", "⇧⌃⌥R"),
        ]
    }

    init(core: AppCore) {
        self.core = core
        store = core.settingsStore
        let settings = core.settingsStore.settings
        gap = Double(settings.gap)
        scrollModifier = settings.scrollModifier
        autoFocus = settings.autoFocus
        restoreOnQuit = settings.restoreOnQuit
        defaultPreset = settings.defaultPreset
    }
}

struct SettingsView: View {
    @ObservedObject var model: SettingsModel

    var body: some View {
        Form {
            Section("Scrolling") {
                Picker("Scroll modifier", selection: $model.scrollModifier) {
                    ForEach(ScrollModifier.allCases, id: \.self) { modifier in
                        Text(verbatim: modifier == .none ? "None" : "\(modifier.symbol) \(modifier.title)")
                            .tag(modifier)
                    }
                }
                Text("Hold this key while scrolling, or use a three-finger page swipe, to move along the strip.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Windows") {
                HStack {
                    Text("Gap")
                    Slider(value: $model.gap, in: 0...40, step: 2)
                    Text(verbatim: "\(Int(model.gap)) pt")
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .frame(width: 48, alignment: .trailing)
                }
                Picker("Default width", selection: $model.defaultPreset) {
                    ForEach(WidthPreset.allCases, id: \.self) { preset in
                        Text(preset.title).tag(preset)
                    }
                }
                Toggle("Focus the window in the middle after scrolling", isOn: $model.autoFocus)
                Toggle("Put windows back when Conveyor quits", isOn: $model.restoreOnQuit)
            }

            Section("Shortcuts") {
                ForEach(model.shortcutRows, id: \.0) { row in
                    HStack {
                        Text(row.0)
                        Spacer()
                        Text(row.1)
                            .monospaced()
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .formStyle(.grouped)
        .frame(minWidth: 460, minHeight: 520)
    }
}

final class SettingsWindowController: NSWindowController {
    private let model: SettingsModel

    init(core: AppCore) {
        let model = SettingsModel(core: core)
        self.model = model
        let hosting = NSHostingController(rootView: SettingsView(model: model))
        let window = NSWindow(contentViewController: hosting)
        window.title = "Conveyor Settings"
        window.styleMask = [.titled, .closable]
        window.isReleasedWhenClosed = false
        window.center()
        super.init(window: window)
    }

    required init?(coder: NSCoder) {
        fatalError("SettingsWindowController is created in code only")
    }
}
