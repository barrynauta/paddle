import XCTest
@testable import paddle

/// Gate.press and Gate.menu: what may be pressed or chosen without the user's yes.
final class PressGateTests: XCTestCase {
    let web = URL(string: "https://example.org/page")

    func free(_ role: String, _ label: String?, subrole: String? = nil, url: URL? = nil, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertNil(Gate.press(role: role, subrole: subrole, label: label, url: url), "\(role) \(label ?? "nil")", file: file, line: line)
    }
    func needsYes(_ role: String, _ label: String?, subrole: String? = nil, url: URL? = nil, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertNotNil(Gate.press(role: role, subrole: subrole, label: label, url: url), "\(role) \(label ?? "nil")", file: file, line: line)
    }

    func testButtonsThatActNeedYes() {
        for l in ["Send", "Delete", "Allow", "Always Allow", "OK", "Don't Save", "Replace", "Discard", "Install",
                  "Merge", "Approve", "Accept", "Log Out", "Logout", "Shut Down", "Move to Bin", "Reply", "Reply All",
                  "Forward", "Comment", "Mute mic", "Save", "Buy now", "Pay", "Checkout", "Publish", "Post", "Submit",
                  "Share", "Transfer", "Sign", "Confirm", "Upload", "Unsubscribe", "Leave meeting", "End call", "Join"] {
            needsYes("AXButton", l)
            XCTAssertNotNil(Gate.menu(label: l), l)
        }
    }

    func testTextInsideARowCellOrTabCounts() {
        for role in ["AXRow", "AXCell", "AXTab"] {
            XCTAssertNotNil(Gate.press(role: role, subrole: nil, label: nil, url: nil, inner: "Delete account"), role)
            XCTAssertNotNil(Gate.press(role: role, subrole: nil, label: nil, url: nil, inner: "Verwijderen"), role)
            XCTAssertNil(Gate.press(role: role, subrole: nil, label: nil, url: nil, inner: "Invoice March"), role)
        }
    }

    func testTheToolTextDoesNotPromiseForward() {
        XCTAssertNotNil(Gate.press(role: "AXButton", subrole: nil, label: "Forward", url: nil))
        XCTAssertFalse(Tools.list(dialog: false).description.contains("Back, Forward"))
    }

    func testOtherLanguagesNeedYesOnButtons() {
        for l in ["Trimite", "Șterge", "Envoyer", "Supprimer", "Verzenden", "Annuleren", "Abbrechen", "Cancelar", "Weiter"] {
            needsYes("AXButton", l)
        }
    }

    func testActionWordsInOtherLanguagesNeedYesOnLinksRowsAndTabs() {
        for l in ["Verwijderen", "Verzenden", "Versturen", "Betalen", "Bevestigen", "Doorsturen", "Afmelden",
                  "Supprimer", "Envoyer", "Payer", "Confirmer", "Partager", "Répondre",
                  "Löschen", "Senden", "Bezahlen", "Bestätigen", "Weiterleiten", "Abmelden",
                  "Eliminar", "Enviar", "Pagar", "Comprar", "Elimina", "Invia", "Acquista",
                  "Șterge", "Trimite", "Plătește", "Cumpără"] {
            needsYes("AXLink", l, url: web)
            needsYes("AXRow", l)
            needsYes("AXCell", l)
            needsYes("AXTab", l)
            needsYes("AXPopUpButton", l)
        }
    }

    func testNavigationIsFree() {
        for l in ["Back", "Next", "Previous", "Cancel", "Close", "Close Window", "Show more", "Show less",
                  "Zoom In", "Zoom Out", "Search", "Find", "Expand", "Collapse", "Reload", "Copy", "Select All",
                  "Minimize", "New Tab", "Close tab", "Next…", "  back  "] {
            free("AXButton", l)
        }
        free("AXButton", nil, subrole: "AXCloseButton")
        free("AXButton", nil, subrole: "AXMinimizeButton")
        free("AXTab", "General")
        free("AXRadioButton", "Inbox", subrole: "AXTabButton")
        free("AXDisclosureTriangle", nil)
        free("AXPopUpButton", "Sort by")
        free("AXMenuButton", "View")
        free("AXRow", "Invoice March")
        free("AXCell", "Rapport mars")
        free("AXLink", "Pricing", url: web)
        free("AXLink", "Docs", url: URL(string: "https://example.org/docs#install"))
        free("AXLink", "Search", url: URL(string: "https://example.org/?q=x#top"))
    }

    func testSettingsAndUnknownsNeedYes() {
        needsYes("AXButton", nil)
        needsYes("AXButton", "")
        needsYes("AXCheckBox", "Remember me")
        needsYes("AXCheckBox", "Mute mic", subrole: "AXToggle")
        needsYes("AXRadioButton", "Everyone")
        needsYes("AXStaticText", "Hello")
        needsYes("AXSlider", "Volume")
        needsYes("AXTextField", "Name")
        needsYes("AXTab", "Delete account")
    }

    func testLinksThatDoNotGoToAWebPage() {
        needsYes("AXLink", "Details", url: nil)
        needsYes("AXLink", "Details", url: URL(string: "javascript:void(0)"))
        needsYes("AXLink", "Open", url: URL(string: "shortcuts://run-shortcut?name=x"))
        needsYes("AXLink", "Call", url: URL(string: "tel:+3220000000"))
        needsYes("AXLink", "Mail", url: URL(string: "mailto:x@example.org"))
        needsYes("AXLink", "Unsubscribe", url: web)
    }

    func testScriptOnlyLinksNeedYes() {
        for u in ["https://mail.example/#", "https://mail.example#", "https://mail.example/#delete", "http://x.example/#a"] {
            needsYes("AXLink", "Details", url: URL(string: u))
            needsYes("AXLink", nil, url: URL(string: u))
        }
    }

    func testFileLinksGetTheOpenCheck() {
        let dir = TempDir()
        free("AXLink", "Report", url: URL(fileURLWithPath: dir.file("report.pdf")))
        needsYes("AXLink", "Report", url: URL(fileURLWithPath: dir.file("run.command")))
        needsYes("AXLink", "Report", url: URL(fileURLWithPath: dir.file("tool", executable: true)))
        needsYes("AXLink", "Notes", url: URL(fileURLWithPath: "/System/Applications/Calculator.app"))
        needsYes("AXLink", "Gone", url: URL(fileURLWithPath: dir.url.appendingPathComponent("missing.pdf").path))
    }

    func testMenus() {
        XCTAssertNil(Gate.menu(label: "Find…"))
        XCTAssertNil(Gate.menu(label: "Copy"))
        XCTAssertNil(Gate.menu(label: "Close Window"))
        XCTAssertNotNil(Gate.menu(label: "Export as PDF…"))
        XCTAssertNotNil(Gate.menu(label: "Empty Bin"))
        XCTAssertNotNil(Gate.menu(label: "Forward"))
        XCTAssertNotNil(Gate.menu(label: "New Tab", inTerminal: true))
        XCTAssertNotNil(Gate.menu(label: "Copy", inTerminal: true))
        XCTAssertNil(Gate.menu(label: "New Tab", inTerminal: false))
    }

    func testNormalizedAndRiskyWords() {
        XCTAssertEqual(Gate.normalized("  Find…  "), "find")
        XCTAssertEqual(Gate.normalized("Export..."), "export")
        XCTAssertFalse(Gate.hasRiskyWord(nil))
        XCTAssertFalse(Gate.hasRiskyWord("Sender address"))  // whole words only
        XCTAssertFalse(Gate.hasRiskyWord("Calendar"))
        XCTAssertTrue(Gate.hasRiskyWord("Move to Bin"))
    }
}
