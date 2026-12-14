import XCTest
import UIKit
final class ViewerUITests:XCTestCase {
    func testMissingOriginalExplainsReslicingWithoutOpeningFilePicker() {
        continueAfterFailure=false
        let app=XCUIApplication();app.launch()
        let file=app.buttons["recentFile.Profilwechsel-Test-Platte-1.gcode"].firstMatch
        XCTAssertTrue(file.waitForExistence(timeout:20));reveal(file,in:app);file.tap()
        let slice=app.buttons["openSlicer"];XCTAssertTrue(slice.waitForExistence(timeout:20));slice.tap()
        let explanation=app.alerts["Zum Neuslicen fehlt das 3D-Modell"]
        XCTAssertTrue(explanation.waitForExistence(timeout:60))
        XCTAssertTrue(explanation.buttons["Originalmodell auswählen"].exists)
        XCTAssertFalse(app.navigationBars["Modell lokal slicen"].exists)
        let proof=XCTAttachment(screenshot:app.screenshot());proof.name="Fehlendes-Ausgangsmodell-erklaert-statt-Dateidialog";proof.lifetime = .keepAlways;add(proof)
        explanation.buttons["Abbrechen"].tap()
        XCTAssertTrue(app.buttons["sendToBambuPrinter"].exists)
        XCTAssertTrue(app.staticTexts["G-CODE"].exists)
    }
    func testReopenedGCodeAlwaysOffersSlicingAndExplicitMachineSelection() {
        continueAfterFailure=false
        let app=XCUIApplication();app.launchArguments=["--ui-printer-selection-test","-slicer.profile","bambu-lab-x2d-0-4-nozzle","-slicer.printer","fixture-x2"];app.launch()
        let file=app.buttons["recentFile.Profilwechsel-Test-Platte-1.gcode"].firstMatch
        XCTAssertTrue(file.waitForExistence(timeout:20));reveal(file,in:app);file.tap()
        let slicer=app.buttons["openSlicer"];XCTAssertTrue(slicer.waitForExistence(timeout:20));slicer.tap()
        let machine=app.buttons["sliceMachine"];XCTAssertTrue(machine.waitForExistence(timeout:20));machine.tap()
        app.buttons["Bambu Lab H2C"].tap()
        XCTAssertTrue(app.buttons["sliceProfile"].label.contains("H2C"))
        machine.tap();app.buttons["Bambu Lab X1 Carbon"].tap()
        XCTAssertTrue(app.buttons["sliceProfile"].label.contains("X1 Carbon"))
        let proof=XCTAttachment(screenshot:app.screenshot());proof.name="Druckermodell-beim-Neuslicen-waehlen";proof.lifetime = .keepAlways;add(proof)
        let slice=app.buttons["Lokal slicen"];reveal(slice,in:app);slice.tap()
        XCTAssertTrue(app.navigationBars["Modell lokal slicen"].waitForNonExistence(timeout:120))
        let send=app.buttons["sendToBambuPrinter"];XCTAssertTrue(send.waitForExistence(timeout:20));send.tap()
        let destination=app.buttons["printDestination"];XCTAssertTrue(destination.waitForExistence(timeout:20));XCTAssertTrue(destination.label.contains("Test X1"))
        let again=app.buttons["resliceForPrinter"];XCTAssertTrue(again.exists);XCTAssertTrue(again.isEnabled)
        XCTAssertFalse(app.staticTexts["printerProfileMismatch"].exists)
        again.tap();XCTAssertTrue(machine.waitForExistence(timeout:20))
        XCTAssertTrue(machine.label.contains("X1 Carbon"))
        // Offline fixtures only: no connect, upload or printer start.
    }
    func testLargeExpanded3MFCanOpenAndReopenFromLibrary() {
        continueAfterFailure=false
        let app=XCUIApplication();app.launch()
        for attempt in 0..<2 {
            let file=app.buttons["recentFile.Grosses-Archiv-Test.3mf"].firstMatch
            XCTAssertTrue(file.waitForExistence(timeout:20));reveal(file,in:app);file.tap()
            XCTAssertTrue(app.staticTexts["3MF"].waitForExistence(timeout:90))
            XCTAssertTrue(app.otherElements["viewport"].exists)
            XCTAssertFalse(app.alerts["Datei konnte nicht verarbeitet werden"].exists)
            let image=XCTAttachment(screenshot:app.screenshot());image.name="Grosses-Archiv-\(attempt)";image.lifetime = .keepAlways;add(image)
            if attempt==0 {app.terminate();app.launch()}
        }
    }
    func testWrongMachineCanBeReslicedForSelectedPrinter() {
        continueAfterFailure=false
        let app=XCUIApplication()
        app.launchArguments=["--ui-printer-selection-test","-slicer.profile","bambu-lab-x2d-0-4-nozzle"]
        app.launch()
        let file=app.buttons["recentFile.Profilwechsel-Test-Platte-1.gcode"].firstMatch
        XCTAssertTrue(file.waitForExistence(timeout:20));reveal(file,in:app);file.tap()
        let send=app.buttons["sendToBambuPrinter"]
        XCTAssertTrue(send.waitForExistence(timeout:20));send.tap()
        let destination=app.buttons["printDestination"]
        XCTAssertTrue(destination.waitForExistence(timeout:20))
        XCTAssertTrue(destination.label.contains("Test X2"),app.debugDescription)
        destination.tap();app.buttons["Test X1 · X1 Carbon"].tap()
        let mismatch=app.staticTexts["printerProfileMismatch"]
        reveal(mismatch,in:app)
        XCTAssertTrue(mismatch.waitForExistence(timeout:10))
        XCTAssertFalse(app.buttons["connectPrintModule"].isEnabled)
        let repair=app.buttons["resliceForPrinter"];reveal(repair,in:app)
        let before=XCTAttachment(screenshot:app.screenshot());before.name="Profilkonflikt-mit-Neuslicen";before.lifetime = .keepAlways;add(before)
        repair.tap()
        let profile=app.buttons["sliceProfile"]
        XCTAssertTrue(profile.waitForExistence(timeout:25))
        XCTAssertTrue(profile.label.contains("X1 Carbon"),app.debugDescription)
        let slice=app.buttons["Lokal slicen"];reveal(slice,in:app);slice.tap()
        XCTAssertTrue(app.navigationBars["An Drucker senden"].waitForExistence(timeout:120))
        XCTAssertTrue(destination.waitForExistence(timeout:15));XCTAssertTrue(destination.label.contains("Test X1"))
        XCTAssertTrue(app.buttons["connectPrintModule"].isEnabled)
        XCTAssertFalse(mismatch.exists)
        let after=XCTAttachment(screenshot:app.screenshot());after.name="Neu-fuer-X1C-geslict";after.lifetime = .keepAlways;add(after)
        // No connection, upload or physical printer command is triggered.
    }
    func testPreviouslyReceivedBambuCodeCanBeEnteredWithoutResending() {
        continueAfterFailure=false
        let app=XCUIApplication();app.launch()
        app.buttons["Einstellungen"].tap();app.buttons["Bambu-Konto & Drucker"].tap()
        let email=app.textFields["Bambu-E-Mail"]
        XCTAssertTrue(email.waitForExistence(timeout:15));email.tap();email.typeText("qa@example.invalid")
        let dismissKeyboard=app.buttons["dismissBambuKeyboard"]
        XCTAssertTrue(dismissKeyboard.waitForExistence(timeout:10));dismissKeyboard.tap()
        let existing=app.buttons["Vorhandenen Code eingeben"]
        reveal(existing,in:app);XCTAssertTrue(existing.isHittable);existing.tap()
        let code=app.textFields["Bestätigungscode aus der E-Mail"]
        XCTAssertTrue(code.waitForExistence(timeout:10));XCTAssertFalse(app.buttons["Code bestätigen"].isEnabled)
        code.tap();code.typeText("123456")
        XCTAssertTrue(dismissKeyboard.waitForExistence(timeout:10));dismissKeyboard.tap()
        XCTAssertTrue(app.buttons["Code bestätigen"].isEnabled)
        XCTAssertFalse(app.secureTextFields["Bambu-Passwort"].exists)
        let proof=XCTAttachment(screenshot:app.screenshot());proof.name="Vorhandenen-Bambu-Code-eingeben";proof.lifetime = .keepAlways;add(proof)
        // No real email, login request or printer command is triggered.
    }
    private func reveal(_ element:XCUIElement,in app:XCUIApplication) {
        let scroll=app.collectionViews.firstMatch.exists ? app.collectionViews.firstMatch:app.scrollViews.firstMatch
        for _ in 0..<12 {
            if element.isHittable {return}
            let above=element.exists && element.frame.midY<scroll.frame.minY
            // Scroll in the padding: dragging through the centre can grab the
            // layer slider rather than scroll the tools containing the export.
            let start=scroll.coordinate(withNormalizedOffset:CGVector(dx:0.98,dy:above ? 0.25:0.8))
            let end=scroll.coordinate(withNormalizedOffset:CGVector(dx:0.98,dy:above ? 0.65:0.4))
            start.press(forDuration:0.1,thenDragTo:end,withVelocity:.slow,thenHoldForDuration:0.2)
        }
    }
    func testSTLOBJSlicingSettingsAndCloudPage() {
        continueAfterFailure=false
        let app=XCUIApplication();app.launch()
        app.buttons["Einstellungen"].tap()
        app.buttons["Slicer-Einstellungen"].tap()
        let picker=app.buttons.matching(NSPredicate(format:"label CONTAINS %@","Referenzprofil")).firstMatch
        XCTAssertTrue(picker.waitForExistence(timeout:20));picker.tap()
        app.buttons["Bambu Lab H2C 0.4 nozzle"].tap()
        let makeDefault=app.buttons["Als Standard für STL/OBJ verwenden"]
        XCTAssertTrue(makeDefault.waitForExistence(timeout:15));makeDefault.tap()
        let search=app.textFields["slicerSearch"]
        search.tap();search.typeText("layer_height")
        let height=app.buttons["slicerOption.layer_height"]
        XCTAssertTrue(height.waitForExistence(timeout:15));height.tap()
        let editor=app.textViews["slicerOptionValue"]
        XCTAssertTrue(editor.waitForExistence(timeout:10));editor.tap()
        editor.press(forDuration:1.2)
        if app.menuItems["Alles auswählen"].exists {app.menuItems["Alles auswählen"].tap();editor.typeText("0.1")}
        else {let old=editor.value as? String ?? "";editor.typeText(String(repeating:XCUIKeyboardKey.delete.rawValue,count:old.count)+"0.1")}
        let save=app.buttons["saveSlicerOption"]
        if !save.isHittable {app.swipeUp()};save.tap()
        XCTAssertTrue(editor.waitForNonExistence(timeout:10),app.debugDescription)
        let cancelSearch=app.buttons.matching(NSPredicate(format:"label CONTAINS[c] %@ OR label CONTAINS[c] %@","abbrechen","cancel")).firstMatch
        if cancelSearch.exists {cancelSearch.tap()}
        XCTAssertTrue(makeDefault.waitForExistence(timeout:10),app.debugDescription)
        let settingsProof=XCTAttachment(screenshot:app.screenshot());settingsProof.name="Slicer-Einstellungen-gespeichert";settingsProof.lifetime = .keepAlways;add(settingsProof)
        app.navigationBars.buttons.element(boundBy:0).tap()
        app.buttons["Bambu-Konto & Drucker"].tap()
        XCTAssertTrue(app.textFields["Bambu-E-Mail"].waitForExistence(timeout:10))
        let cloud=XCTAttachment(screenshot:app.screenshot());cloud.name="Bambu-Konto-Anmeldung";cloud.lifetime = .keepAlways;add(cloud)
        app.navigationBars.buttons.element(boundBy:0).tap();app.buttons["Fertig"].tap()
        for (name,ext) in [("STL-Slicing-Test","stl"),("OBJ-Slicing-Test","obj")] {
            let file=app.buttons["recentFile.\(name).\(ext)"]
            XCTAssertTrue(file.waitForExistence(timeout:15));reveal(file,in:app);file.tap()
            let open=app.buttons["openSlicer"]
            XCTAssertTrue(open.waitForExistence(timeout:15));reveal(open,in:app)
            let buttonProof=XCTAttachment(screenshot:app.screenshot());buttonProof.name="\(ext)-Slicing-Button";buttonProof.lifetime = .keepAlways;add(buttonProof)
            open.tap()
            XCTAssertTrue(app.navigationBars["Modell lokal slicen"].waitForExistence(timeout:15))
            let slice=app.buttons["Lokal slicen"]
            XCTAssertTrue(slice.waitForExistence(timeout:20));reveal(slice,in:app)
            let config=XCTAttachment(screenshot:app.screenshot());config.name="\(ext)-Slicing-Einstellungen";config.lifetime = .keepAlways;add(config)
            slice.tap()
            XCTAssertTrue(app.navigationBars["Modell lokal slicen"].waitForNonExistence(timeout:120),app.debugDescription)
            XCTAssertTrue(app.staticTexts["G-CODE"].waitForExistence(timeout:20))
            let package=app.buttons["exportPrintPackage"]
            reveal(package,in:app);XCTAssertTrue(package.isHittable,app.debugDescription)
            let output=XCTAttachment(screenshot:app.screenshot());output.name="\(ext)-Geslicter-Druckpfad";output.lifetime = .keepAlways;add(output)
        }
    }
    func testRealOnDeviceSlicingAndSavedPreview() {
        continueAfterFailure=false
        let app=XCUIApplication();app.launch()
        let source=app.buttons.matching(NSPredicate(format:"label CONTAINS %@ AND NOT label CONTAINS %@","Stuetzen-Slicing-Test","-Platte-")).firstMatch
        XCTAssertTrue(source.waitForExistence(timeout:15));source.tap()
        XCTAssertTrue(app.otherElements["viewport"].waitForExistence(timeout:20))
        let open=app.buttons["openSlicer"]
        for _ in 0..<4 {if open.isHittable {break};app.scrollViews.firstMatch.swipeUp()}
        XCTAssertTrue(open.isHittable);open.tap()
        XCTAssertTrue(app.navigationBars["Modell lokal slicen"].waitForExistence(timeout:15),app.debugDescription)
        let slice=app.buttons["Lokal slicen"]
        for _ in 0..<4 {if slice.isHittable {break};app.swipeUp()}
        XCTAssertTrue(slice.waitForExistence(timeout:15))
        if !slice.isHittable {app.swipeUp()}
        let configuration=XCTAttachment(screenshot:app.screenshot());configuration.name="Lokales-Slicing-Konfiguration";configuration.lifetime = .keepAlways;add(configuration)
        slice.tap()
        XCTAssertTrue(app.navigationBars["Modell lokal slicen"].waitForNonExistence(timeout:120),app.debugDescription)
        let name="Stuetzen-Slicing-Test-Platte-1"
        XCTAssertTrue(app.staticTexts[name].firstMatch.waitForExistence(timeout:20))
        XCTAssertTrue(app.staticTexts["G-CODE"].exists)
        app.buttons["renderingSettings"].tap()
        let toggle=app.switches["showSupports"]
        reveal(toggle,in:app)
        XCTAssertTrue(toggle.isHittable,app.debugDescription)
        let viewport=app.otherElements["viewport"],before=app.otherElements["viewport"].value as? String
        toggle.tap();app.buttons["Fertig"].tap();XCTAssertNotEqual(viewport.value as? String,before)
        let rendered=XCTAttachment(screenshot:app.screenshot());rendered.name="Lokal-geslicter-G-Code";rendered.lifetime = .keepAlways;add(rendered)
        app.terminate();app.launch()
        let saved=app.buttons.matching(NSPredicate(format:"label CONTAINS %@",name)).firstMatch
        XCTAssertTrue(saved.waitForExistence(timeout:15));saved.tap()
        XCTAssertTrue(app.staticTexts["G-CODE"].waitForExistence(timeout:20))
        XCTAssertTrue(app.otherElements["viewport"].exists)
        let reopened=XCTAttachment(screenshot:app.screenshot());reopened.name="Slicing-nach-Neustart";reopened.lifetime = .keepAlways;add(reopened)
    }
    /// Synthetic, locally seeded multi-plate Bambu-style archive; no printer commands sent.
    func testSlicedFileOffersPinnedPrintButtonAndReopensWithTransport() {
        continueAfterFailure=false
        let app=XCUIApplication();app.launch()
        let source=app.buttons["recentFile.STL-Slicing-Test.stl"].firstMatch
        XCTAssertTrue(source.waitForExistence(timeout:15));reveal(source,in:app);source.tap()
        let slicer=app.buttons["openSlicer"];XCTAssertTrue(slicer.waitForExistence(timeout:15));slicer.tap()
        let slice=app.buttons["Lokal slicen"];XCTAssertTrue(slice.waitForExistence(timeout:20));reveal(slice,in:app);slice.tap()
        XCTAssertTrue(app.navigationBars["Modell lokal slicen"].waitForNonExistence(timeout:120))
        let print=app.buttons["sendToBambuPrinter"]
        XCTAssertTrue(print.waitForExistence(timeout:20));XCTAssertTrue(print.isHittable)
        let pinned=XCTAttachment(screenshot:app.screenshot());pinned.name="Sichtbarer-Druckversand-Button";pinned.lifetime = .keepAlways;add(pinned)
        print.tap();XCTAssertTrue(app.navigationBars["An Drucker senden"].waitForExistence(timeout:15))
        let account=app.buttons["Bambu-Konto verbinden"]
        XCTAssertTrue(account.waitForExistence(timeout:15));account.tap()
        XCTAssertTrue(app.textFields["Bambu-E-Mail"].waitForExistence(timeout:10))
        app.navigationBars.buttons.element(boundBy:0).tap();app.buttons["Fertig"].tap()
        app.terminate();app.launch()
        let saved=app.buttons["recentFile.STL-Slicing-Test-Platte-1.gcode"].firstMatch
        XCTAssertTrue(saved.waitForExistence(timeout:15));reveal(saved,in:app);saved.tap()
        XCTAssertTrue(print.waitForExistence(timeout:20));XCTAssertTrue(print.isHittable)
        let restored=XCTAttachment(screenshot:app.screenshot());restored.name="Druckversand-nach-erneutem-Oeffnen";restored.lifetime = .keepAlways;add(restored)
    }
    func testImportedSlicedArchiveOffersPrintPreparationAndSavedTransport() {
        continueAfterFailure=false
        let app=XCUIApplication();app.launch()
        let source=app.buttons["recentFile.Transport-Test.3mf"].firstMatch
        XCTAssertTrue(source.waitForExistence(timeout:15));reveal(source,in:app);source.tap()
        let prepare=app.buttons["prepareBambuTransport"]
        XCTAssertTrue(prepare.waitForExistence(timeout:20));XCTAssertTrue(prepare.isHittable);prepare.tap()
        XCTAssertTrue(app.navigationBars["An Drucker senden"].waitForExistence(timeout:20))
        XCTAssertTrue(app.buttons["Bambu-Konto verbinden"].exists)
        let prepared=XCTAttachment(screenshot:app.screenshot());prepared.name="Importierte-3MF-Druckaufbereitung";prepared.lifetime = .keepAlways;add(prepared)
        app.buttons["Fertig"].tap();app.terminate();app.launch()
        let saved=app.buttons["recentFile.Transport-Test-Druckpaket.3mf"].firstMatch
        XCTAssertTrue(saved.waitForExistence(timeout:15));reveal(saved,in:app);saved.tap()
        XCTAssertTrue(app.buttons["sendToBambuPrinter"].waitForExistence(timeout:20))
    }
    func testFilamentColoursAndSupportsRenderAndControlsAreReachable() {
        continueAfterFailure=false
        let app=XCUIApplication();app.launch()
        let file=app.buttons["recentFile.Farbige-Druckpfade.gcode"]
        XCTAssertTrue(file.waitForExistence(timeout:15));reveal(file,in:app);file.tap()
        let viewport=app.otherElements["viewport"]
        XCTAssertTrue(viewport.waitForExistence(timeout:20))
        func colours()->(Int,Int,Int) {
            guard let cg=viewport.screenshot().image.cgImage else {return (0,0,0)}
            var bytes=[UInt8](repeating:0,count:cg.width*cg.height*4)
            guard let ctx=CGContext(data:&bytes,width:cg.width,height:cg.height,bitsPerComponent:8,bytesPerRow:cg.width*4,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue) else {return (0,0,0)}
            ctx.draw(cg,in:CGRect(x:0,y:0,width:cg.width,height:cg.height))
            var red=0,blue=0,orange=0
            for i in stride(from:0,to:bytes.count,by:4) {
                let r=bytes[i],g=bytes[i+1],b=bytes[i+2]
                if r>180 && g<105 && b<130 {red += 1}
                if b>160 && r<120 && g<180 {blue += 1}
                if r>200 && g>110 && g<200 && b<80 {orange += 1}
            }
            return (red,blue,orange)
        }
        XCTAssertTrue(NSPredicate {_,_ in let c=colours();return c.0>30 && c.1>30 && c.2>30}.evaluate(with:nil) || XCTWaiter.wait(for:[expectation(for:NSPredicate {_,_ in let c=colours();return c.0>30 && c.1>30 && c.2>30},evaluatedWith:nil)],timeout:15) == .completed)
        let before=viewport.value as? String
        let screenshot=XCTAttachment(screenshot:app.screenshot());screenshot.name="Zwei-Filamente-und-orange-Stuetzen";screenshot.lifetime = .keepAlways;add(screenshot)
        app.buttons["renderingSettings"].tap()
        XCTAssertTrue(app.navigationBars["Farben & Darstellung"].waitForExistence(timeout:10))
        XCTAssertTrue(app.descendants(matching:.any)["filamentColor.0"].exists)
        XCTAssertTrue(app.descendants(matching:.any)["filamentColor.1"].exists)
        let supports=app.switches["showSupports"]
        reveal(supports,in:app);XCTAssertTrue(supports.isHittable);supports.tap()
        app.buttons["Fertig"].tap()
        XCTAssertNotEqual(viewport.value as? String,before)
        XCTAssertTrue(XCTWaiter.wait(for:[expectation(for:NSPredicate {_,_ in colours().2<20},evaluatedWith:nil)],timeout:10) == .completed)
        let hidden=XCTAttachment(screenshot:app.screenshot());hidden.name="Filamentfarben-ohne-Stuetzen";hidden.lifetime = .keepAlways;add(hidden)
    }
    func testSupportToggleAndGCodeExport() {
        continueAfterFailure=false
        func capture(_ app:XCUIApplication,_ name:String) {
            let attachment=XCTAttachment(screenshot:app.screenshot());attachment.name=name;attachment.lifetime = .keepAlways;add(attachment)
        }
        let app=XCUIApplication();app.launch()
        let saved=app.buttons.matching(NSPredicate(format:"label CONTAINS %@","Stuetzen-Test")).firstMatch
        XCTAssertTrue(saved.waitForExistence(timeout:15));saved.tap()
        XCTAssertTrue(app.otherElements["viewport"].waitForExistence(timeout:20))
        let picker=app.buttons.matching(NSPredicate(format:"label CONTAINS %@","Ansicht / Druckplatte")).firstMatch
        XCTAssertTrue(picker.exists);picker.tap()
        app.buttons["plate_1.gcode"].tap()
        app.buttons["renderingSettings"].tap()
        let toggle=app.switches["showSupports"]
        if !toggle.isHittable {app.swipeUp()}
        XCTAssertTrue(toggle.waitForExistence(timeout:15))
        let viewport=app.otherElements["viewport"]
        XCTAssertTrue(NSPredicate(format:"value == %@","3 sichtbare Pfadgruppen").evaluate(with:viewport))
        capture(app,"Stuetzen-eingeblendet")
        toggle.tap()
        XCTAssertTrue(NSPredicate(format:"value == %@","2 sichtbare Pfadgruppen").evaluate(with:viewport))
        app.buttons["Fertig"].tap()
        capture(app,"Stuetzen-ausgeblendet")
        let export=app.buttons["G-Code exportieren"]
        if !export.isHittable {app.swipeUp()}
        XCTAssertTrue(export.waitForExistence(timeout:10));export.tap()
        XCTAssertTrue(app.buttons["Sichern"].waitForExistence(timeout:10),app.debugDescription)
        let folder=app.cells.matching(NSPredicate(format:"label BEGINSWITH %@","STL Viewer,")).firstMatch
        if folder.exists {folder.tap()}
        XCTAssertTrue(app.buttons["Sichern"].isEnabled)
        capture(app,"G-Code-Dateiexport")
        app.buttons["Sichern"].tap()
        if app.buttons["Ersetzen"].waitForExistence(timeout:2) {app.buttons["Ersetzen"].tap()}
        XCTAssertTrue(app.textFields["DOCPicker.filenameTextField"].waitForNonExistence(timeout:15))
    }
    /// Seed Documents/Senden-an-Test.stl with scripts/seed-share-test.py first.
    /// Signing must be enabled: the real extension needs App Group entitlements.
    func testSTLShareFromFiles() {
        shareFromFiles(filename:"Senden-an-Test.stl",title:"Senden-an-Test",count:"1 Dreieck · 1 Teil",textured:false)
    }
    func testTexturedZIPShareFromFiles() {
        shareFromFiles(filename:"Textur-Test.zip",title:"Textur-Test",count:"2 Dreiecke · 1 Teil",textured:true)
    }
    private func shareFromFiles(filename:String,title:String,count:String,textured:Bool) {
        continueAfterFailure=false
        let app=XCUIApplication(),files=XCUIApplication(bundleIdentifier:"com.apple.DocumentsApp")
        files.terminate();app.launch();files.launch()
        if files.tabBars.buttons["Durchsuchen"].exists {files.tabBars.buttons["Durchsuchen"].tap()}
        else if files.buttons["Durchsuchen"].exists {files.buttons["Durchsuchen"].firstMatch.tap()}
        let folder=files.cells["STL Viewer, Container"]
        if !folder.exists {
            let locationName=UIDevice.current.userInterfaceIdiom == .pad ? "Auf meinem iPad":"Auf meinem iPhone"
            let location=files.staticTexts[locationName]
            if !location.exists && files.navigationBars.buttons["BackButton"].exists {files.navigationBars.buttons["BackButton"].tap()}
            if !location.exists && files.buttons["ToggleSideBar"].exists {files.buttons["ToggleSideBar"].tap()}
            if location.exists {location.tap()}
        }
        XCTAssertTrue(folder.waitForExistence(timeout:15));folder.tap()
        let file=files.cells.matching(NSPredicate(format:"label BEGINSWITH %@",filename)).firstMatch
        XCTAssertTrue(file.waitForExistence(timeout:15));file.press(forDuration:1.2)
        let share=files.buttons["Teilen"]
        XCTAssertTrue(share.waitForExistence(timeout:10));share.tap()
        let sheet=XCUIApplication(bundleIdentifier:"com.apple.SharingUIService")
        let target=sheet.cells.matching(NSPredicate(format:"label == %@","STL Viewer")).firstMatch
        XCTAssertTrue(target.waitForExistence(timeout:15))
        func capture(_ app:XCUIApplication,_ name:String) {
            let shot=XCTAttachment(screenshot:app.screenshot());shot.name=title+"-"+name;shot.lifetime = .keepAlways;add(shot)
        }
        capture(sheet,"Teilen-Dialog");target.tap()
        XCTAssertTrue(app.wait(for:.runningForeground,timeout:20),"Die Haupt-App muss automatisch geöffnet werden")
        XCTAssertTrue(app.otherElements["viewport"].waitForExistence(timeout:20))
        XCTAssertTrue(app.staticTexts[title].exists);XCTAssertTrue(app.staticTexts[count].exists)
        waitForRenderedSTL(in:app,textured:textured);capture(app,"Direkt-geoeffnet")
        app.terminate();app.launch()
        let saved=app.buttons.matching(NSPredicate(format:"label CONTAINS %@",title)).firstMatch
        XCTAssertTrue(saved.waitForExistence(timeout:15));saved.tap()
        XCTAssertTrue(app.otherElements["viewport"].waitForExistence(timeout:20))
        XCTAssertTrue(app.staticTexts[title].exists)
        waitForRenderedSTL(in:app,textured:textured);capture(app,"Nach-Neustart")
    }
    func testSTLOpenWithFromFiles() {
        continueAfterFailure=false
        let app=XCUIApplication(),files=XCUIApplication(bundleIdentifier:"com.apple.DocumentsApp")
        files.terminate();app.launch();files.launch()
        if files.tabBars.buttons["Durchsuchen"].exists {files.tabBars.buttons["Durchsuchen"].tap()}
        else if files.buttons["Durchsuchen"].exists {files.buttons["Durchsuchen"].firstMatch.tap()}
        let folder=files.cells["STL Viewer, Container"]
        if !folder.exists {
            let location=files.staticTexts[UIDevice.current.userInterfaceIdiom == .pad ? "Auf meinem iPad":"Auf meinem iPhone"]
            if !location.exists && files.navigationBars.buttons["BackButton"].exists {files.navigationBars.buttons["BackButton"].tap()}
            if !location.exists && files.buttons["ToggleSideBar"].exists {files.buttons["ToggleSideBar"].tap()}
            if location.exists {location.tap()}
        }
        XCTAssertTrue(folder.waitForExistence(timeout:15));folder.tap()
        let file=files.cells.matching(NSPredicate(format:"label BEGINSWITH %@","Senden-an-Test.stl")).firstMatch
        XCTAssertTrue(file.waitForExistence(timeout:15));file.press(forDuration:1.2)
        XCTAssertTrue(files.buttons["Öffnen mit"].waitForExistence(timeout:10));files.buttons["Öffnen mit"].tap()
        print("OPEN_WITH_TREE="+files.debugDescription)
        let target=files.descendants(matching:.any).matching(NSPredicate(format:"label == %@","STL Viewer")).firstMatch
        XCTAssertTrue(target.waitForExistence(timeout:15),"STL Viewer muss als STL-Dokumentbetrachter angeboten werden")
        let menu=XCTAttachment(screenshot:files.screenshot());menu.name="STL-Oeffnen-mit";menu.lifetime = .keepAlways;add(menu)
        target.tap()
        XCTAssertTrue(app.wait(for:.runningForeground,timeout:20))
        XCTAssertTrue(app.staticTexts["Senden-an-Test"].waitForExistence(timeout:20))
        waitForRenderedSTL(in:app)
        let shot=XCTAttachment(screenshot:app.screenshot());shot.name="STL-Oeffnen-mit-geoeffnet";shot.lifetime = .keepAlways;add(shot)
    }
    func testReopenSavedTexture() {
        let app=XCUIApplication();app.launch()
        let saved=app.buttons.matching(NSPredicate(format:"label CONTAINS %@","Textur-Test")).firstMatch
        XCTAssertTrue(saved.waitForExistence(timeout:15));saved.tap()
        XCTAssertTrue(app.otherElements["viewport"].waitForExistence(timeout:20))
        app.buttons["Oben"].tap()
        waitForRenderedSTL(in:app,textured:true)
        let rendered=XCTAttachment(screenshot:app.screenshot());rendered.name="Textur-Rendering";rendered.lifetime = .keepAlways;add(rendered)
    }
    private func waitForRenderedSTL(in app:XCUIApplication,textured:Bool=false) {
        // SceneKit's first Metal frame can arrive after the accessibility tree.
        // Inspect only the viewport: the cyan test triangle must actually render.
        let rendered=NSPredicate {_,_ in
            guard let image=app.otherElements["viewport"].screenshot().image.cgImage else {return false}
            var pixels=[UInt8](repeating:0,count:64*64*4)
            return pixels.withUnsafeMutableBytes {buffer in
                guard let context=CGContext(data:buffer.baseAddress,width:64,height:64,bitsPerComponent:8,bytesPerRow:64*4,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue) else {return false}
                context.draw(image,in:CGRect(x:0,y:0,width:64,height:64))
                let bytes=buffer.bindMemory(to:UInt8.self)
                let cyan=stride(from:0,to:bytes.count,by:4).filter {bytes[$0]<160 && bytes[$0+1]>170 && bytes[$0+2]>140}.count
                if textured {
                    let red=stride(from:0,to:bytes.count,by:4).filter {bytes[$0]>150 && Int(bytes[$0])>Int(bytes[$0+1])+35 && Int(bytes[$0])>Int(bytes[$0+2])+20}.count
                    let green=stride(from:0,to:bytes.count,by:4).filter {bytes[$0+1]>150 && Int(bytes[$0+1])>Int(bytes[$0])+35 && Int(bytes[$0+1])>Int(bytes[$0+2])+20}.count
                    let blue=stride(from:0,to:bytes.count,by:4).filter {bytes[$0+2]>150 && Int(bytes[$0+2])>Int(bytes[$0])+35 && Int(bytes[$0+2])>Int(bytes[$0+1])+20}.count
                    return red>15 && green>15 && blue>15
                }
                return cyan>30
            }
        }
        expectation(for:rendered,evaluatedWith:nil)
        waitForExpectations(timeout:20)
    }
    func testAppStoreScreenshotsAndPrivacyLink() {
        let app=XCUIApplication();app.launchArguments=["--demo"];app.launch()
        XCTAssertTrue(app.otherElements["viewport"].waitForExistence(timeout:45))
        func capture(_ name:String) {
            let shot=XCTAttachment(screenshot:app.screenshot());shot.name=name;shot.lifetime = .keepAlways;add(shot)
        }
        capture("Store-01-Modell")
        app.buttons["Vollbild"].tap()
        XCTAssertTrue(app.buttons["Werkzeuge anzeigen"].waitForExistence(timeout:10))
        capture("Store-02-Vollbild")
        app.buttons["Werkzeuge anzeigen"].tap()
        app.buttons["renderingSettings"].tap()
        app.switches["wireframe"].tap()
        app.buttons["Fertig"].tap()
        app.buttons["Oben"].tap()
        capture("Store-03-Drahtgitter")
        app.buttons["Informationen und Bedienung"].tap()
        let privacy=app.descendants(matching:.any).matching(NSPredicate(format:"label == %@","Datenschutzerklärung")).firstMatch
        for _ in 0..<4 {if privacy.isHittable {break};app.swipeUp()}
        XCTAssertTrue(privacy.waitForExistence(timeout:10))
        capture("Review-Datenschutzlink")
    }
    func testDemoGesturesFullscreenAndImporterPresentation() {
        let app=XCUIApplication();app.launchArguments=["--demo"];app.launch()
        XCTAssertTrue(app.staticTexts["Cyber-Knoten"].waitForExistence(timeout:30))
        let viewport=app.otherElements["viewport"]
        XCTAssertTrue(viewport.exists)
        let start=viewport.coordinate(withNormalizedOffset:CGVector(dx:0.4,dy:0.45))
        start.press(forDuration:0.05,thenDragTo:viewport.coordinate(withNormalizedOffset:CGVector(dx:0.65,dy:0.6)))
        viewport.pinch(withScale:1.3,velocity:1)
        app.buttons["Vollbild"].tap()
        XCTAssertTrue(app.buttons["Werkzeuge anzeigen"].exists)
        let full=XCTAttachment(screenshot:app.screenshot());full.name="Vollbild";full.lifetime = .keepAlways;add(full)
        app.buttons["Werkzeuge anzeigen"].tap()
        app.buttons["Oben"].tap()
        let model=XCTAttachment(screenshot:app.screenshot());model.name="3D-Ansicht";model.lifetime = .keepAlways;add(model)
        app.buttons["Dateien öffnen"].tap()
        // The document picker is a remote system service; its inner controls are not
        // reliably exposed in the host application's accessibility hierarchy.
        if UIDevice.current.userInterfaceIdiom == .pad {
            XCTAssertTrue(app.otherElements["PopoverDismissRegion"].firstMatch.waitForExistence(timeout:15))
        } else {
            expectation(for:NSPredicate(format:"hittable == false"),evaluatedWith:app.buttons["Dateien öffnen"])
            waitForExpectations(timeout:15)
        }
        let picker=XCTAttachment(screenshot:app.screenshot());picker.name="Dateiimport";picker.lifetime = .keepAlways;add(picker)
    }
}
