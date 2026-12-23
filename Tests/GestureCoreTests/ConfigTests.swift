import XCTest
@testable import GestureCore

final class ConfigTests: XCTestCase {
    private func temporaryFile(_ name: String) -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString)-\(name)")
    }

    func testGesturesAreReadAsPeopleWriteThem() {
        let written: [String: Gesture] = [
            "3-finger-swipe-left": .swipe(3, .left), "three finger swipe left": .swipe(3, .left),
            "Swipe left with 3 fingers": .swipe(3, .left), "4 Finger Double-Tap": .doubleTap(4), "4 fingers doubletap": .doubleTap(4),
            "rest 2 fingers, tap left": .restTap(2, .left), "tiptap left 2": .restTap(2, .left), "TipTap Right (1 Finger Fix)": .restTap(1, .right),
            "2 finger swipe from the top edge": .edgeSwipe(.top), "tap the top left with 1 finger": .zoneTap(.topLeft),
        ]
        for (text, gesture) in written {
            XCTAssertEqual(Gesture(parsing: text), gesture, text)
        }
        for gesture in Gesture.all {
            XCTAssertEqual(Gesture(parsing: gesture.rawValue), gesture)
        }
        XCTAssertNil(Gesture(parsing: "wave"))
        XCTAssertNil(Gesture(parsing: "9-finger-tap"))
    }

    func testShortcutsAreReadAsPeopleWriteThem() {
        let written = [
            "cmd+shift+4": "shift+cmd+4", "⇧⌘4": "shift+cmd+4", "ctrl+tab": "ctrl+tab", "Command+W": "cmd+w", "⌃⇧⇥": "ctrl+shift+tab",
            "cmd+backspace": "cmd+delete", "cmd++": "cmd+=", "f5": "f5", "alt+left": "opt+left", "⌘ + k": "cmd+k",
        ]
        for (text, expected) in written {
            XCTAssertEqual(KeyCombo(parsing: text)?.text, expected, text)
        }
        XCTAssertNil(KeyCombo(parsing: "cmd+nokey"))
        XCTAssertNil(KeyCombo(parsing: ""))
        for code in UInt16(0)...127 {
            XCTAssertEqual(KeyCombo(parsing: KeyCombo(keyCode: code, modifiers: [.command]).text), KeyCombo(keyCode: code, modifiers: [.command]))
        }
    }

    func testAConfigComesBackAsItWasSaved() throws {
        let store = ConfigStore(file: temporaryFile("config.json"))
        let actions: [Action] = [
            .shortcut(KeyCombo(keyCode: 13, modifiers: [.command])), .window(.leftHalf), .system(.missionControl), .click(.middle),
            .open("com.apple.Safari"), .type("Hi\nthere"), .shell("ls -la"), .appleScript("beep"), .runShortcut("Tidy up"), .wait(0.5), .nothing,
        ]
        var config = Config(gestures: actions.enumerated().map { index, action in Rule(Gesture.all[index], app: index == 2 ? "com.apple.finder" : nil, actions: [action]) })
        config.gestures[0].repeatEvery = 0.2
        config.gestures[1].enabled = false
        config.gestures[3].modifiers = [.command, .shift]
        config.settings.swipeDistance = 20
        config.enabled = false
        try store.update { $0 = config }
        XCTAssertEqual(try store.load(), config)
    }

    func testAHandWrittenConfigNeedsOnlyWhatMatters() throws {
        let config = try ConfigStore.decode(Data(#"{"gestures": [{"gesture": "three finger tap", "actions": [{"shortcut": "⌘W"}]}]}"#.utf8))
        XCTAssertEqual(config, Config(gestures: [Rule(.tap(3), actions: [.shortcut(KeyCombo(keyCode: 13, modifiers: [.command]))])]))
        XCTAssertThrowsError(try ConfigStore.decode(Data(#"{"gestures": [{"gesture": "3-finger-tap", "actions": [{"window": "sideways"}]}]}"#.utf8))) {
            XCTAssertTrue($0.localizedDescription.contains("left-half"), $0.localizedDescription)
        }
    }

    func testAnAppsGestureAndHeldKeysComeFirst() {
        func action(_ code: UInt16) -> [Action] { [.shortcut(KeyCombo(keyCode: code))] }
        let config = Config(gestures: [
            Rule(.tap(3), actions: action(0)),
            Rule(.tap(3), app: "a", actions: action(1)),
            Rule(.tap(3), modifiers: [.command], actions: action(2)),
            Rule(.tap(3), app: "a", modifiers: [.command], actions: action(3)),
            Rule(.tap(3), app: "b", actions: action(4), enabled: false),
        ])
        XCTAssertEqual(config.rule(for: .tap(3), app: nil, held: [])?.actions, action(0))
        XCTAssertEqual(config.rule(for: .tap(3), app: "a", held: [])?.actions, action(1))
        XCTAssertEqual(config.rule(for: .tap(3), app: "c", held: [.command])?.actions, action(2))
        XCTAssertEqual(config.rule(for: .tap(3), app: "a", held: [.command])?.actions, action(3))
        XCTAssertEqual(config.rule(for: .tap(3), app: "b", held: [.shift])?.actions, action(0))
        XCTAssertNil(config.rule(for: .tap(4), app: "a", held: []))
    }

    func testABetterTouchToolPresetIsImported() throws {
        let preset = """
            {"BTTPresetName": "Default", "BTTPresetContent": [
              {"BTTAppBundleIdentifier": "BT.G", "BTTTriggers": [
                {"BTTTriggerType": 100, "BTTTriggerClass": "BTTTriggerTypeTouchpadAll", "BTTPredefinedActionType": -1, "BTTShortcutToSend": "59,56,48", "BTTEnabled": 1},
                {"BTTTriggerType": 108, "BTTTriggerClass": "BTTTriggerTypeTouchpadAll", "BTTActionsToExecute": [{"BTTPredefinedActionType": 21}, {"BTTPredefinedActionType": 137, "BTTTerminalCommand": "say hi"}]},
                {"BTTTriggerType": 133, "BTTTriggerClass": "BTTTriggerTypeTouchpadAll"},
                {"BTTTriggerType": 204, "BTTTriggerClass": "BTTTriggerTypeTouchpadAll", "BTTPredefinedActionType": 21},
                {"BTTTriggerType": 202, "BTTTriggerClass": "BTTTriggerTypeTouchpadAll"},
                {"BTTTriggerType": 104, "BTTTriggerClass": "BTTTriggerTypeMagicMouse", "BTTPredefinedActionType": 1}
              ]},
              {"BTTAppBundleIdentifier": "com.apple.finder", "BTTTriggers": [
                {"BTTTriggerType": 104, "BTTTriggerClass": "BTTTriggerTypeTouchpadAll", "BTTPredefinedActionType": 1, "BTTEnabled": 0, "BTTRequiredModifierKeys": 1179648}
              ]}
            ]}
            """
        let file = temporaryFile("preset.bttpreset")
        try preset.write(to: file, atomically: true, encoding: .utf8)
        let found = try BetterTouchToolImport(file: file)
        XCTAssertEqual(found.rules, [
            Rule(.swipe(3, .left), actions: [.shortcut(KeyCombo(keyCode: 48, modifiers: [.control, .shift]))]),
            Rule(.swipe(4, .up), actions: [.window(.maximize), .shell("say hi")]),
            Rule(.tap(3), app: "com.apple.finder", modifiers: [.command, .shift], actions: [.click(.middle)], enabled: false),
        ])
        XCTAssertEqual(found.skipped.map(\.gesture), ["Rest 2 fingers, tap right", "Drawing"])
        XCTAssertEqual(found.others, 1)
    }
}
