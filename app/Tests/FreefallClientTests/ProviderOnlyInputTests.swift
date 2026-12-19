import Foundation
import Testing
@testable import FreefallClient
@testable import FreefallCore

@Suite struct ProviderOnlyInputTests {
    @Test func actionsRequireApproval() {
        let commands: [Command] = [
            .open(target: "Safari"), .type(text: "hello"), .press(keys: ["return"]),
            .click(x: 20, y: 30, button: .left, count: 1), .double(x: 20, y: 30),
            .drag(x1: 1, y1: 2, x2: 3, y2: 4), .scroll(x: 1, y: 2, dx: 0, dy: 5),
            .move(x: 1, y: 2), .hold(key: "cmd"), .release(key: "all"),
            .holdMouse(button: .left), .releaseMouse,
            .pressElement(n: 1), .typeElement(n: 1, text: "hello"), .focusElement(n: 1),
            .copyRegion(x: 1, y: 2, w: 20, h: 20)
        ]
        for command in commands { #expect(ProviderInputPolicy.needsApproval(command)) }
        #expect(!ProviderInputPolicy.needsApproval(.inspect(x: 1, y: 2, w: 3, h: 4)))
        #expect(!ProviderInputPolicy.needsApproval(.pointAt(x: 1, y: 2, label: "")))
    }

    @Test func heldAndGlobalInputIsRefused() {
        for command in [Command.hold(key: "cmd"), .release(key: "all"), .holdMouse(button: .left),
                        .releaseMouse, .press(keys: ["cmd", "v"]), .press(keys: ["cmd"]),
                        .type(text: "hello\n"), .typeElement(n: 1, text: "hello\t")] {
            #expect(!ProviderInputPolicy.supported(command, mode: .background))
        }
        #expect(ProviderInputPolicy.supported(.type(text: "hello"), mode: .background))
        #expect(!ProviderInputPolicy.supported(.click(x: 1, y: 2, button: .left, count: 1), mode: .drive))
        #expect(ProviderInputPolicy.supported(.open(target: "Safari"), mode: .drive))
        #expect(!ProviderInputPolicy.supported(.open(target: "Safari"), mode: .guide))
        #expect(!ProviderInputPolicy.supported(.open(target: "Safari"), mode: .dryRun))
    }

    @Test func onlyDirectlyAddressableActionsAreEligible() {
        for command in [Command.move(x: 1, y: 1), .double(x: 2, y: 1), .click(x: 0, y: 1, button: .left, count: 2),
                        .drag(x1: 0, y1: 1, x2: 2, y2: 3), .scroll(x: 1, y: 1, dx: 0, dy: 2),
                        .press(keys: ["a"]), .pressElement(n: 1), .focusElement(n: 1), .typeElement(n: 1, text: "test")] {
            #expect(!ProviderInputPolicy.supported(command, mode: .background))
        }
        let executor = Executor(mode: .background, targetApp: "Finder", poster: RecordingPoster())
        #expect(executor.providerIntent(.type(text: "test")) == nil)
        #expect(executor.providerIntent(.press(keys: ["return"])) == nil)
        #expect(executor.providerIntent(.click(x: 0, y: 1, button: .left, count: 1)) == nil)
    }

    @Test func visibleTextEscapesInvisibleCharactersWithoutTruncation() {
        let text = "abc\u{202E}\n\u{0000}" + String(repeating: "x", count: 2000)
        let shown = ProviderInputPolicy.visible(text)
        #expect(shown.hasPrefix("abc\\u{202E}\\u{A}\\u{0}"))
        #expect(shown.hasSuffix(String(repeating: "x", count: 2000)))
    }
}
