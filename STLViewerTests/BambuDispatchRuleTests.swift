import XCTest
@testable import STLViewer

final class BambuDispatchRuleTests:XCTestCase {
    func testDestinationCanChangeDuringPreparationButNeverAfterStartOrAcrossWindows() {
        for phase in [BambuPrintManager.Phase.connecting,.ready,.cancelled,.failed] {
            XCTAssertTrue(BambuPrintManager.permitsDestinationChange(active:true,ownsPresentation:true,passedStart:false,phase:phase))
            XCTAssertFalse(BambuPrintManager.permitsDestinationChange(active:true,ownsPresentation:false,passedStart:false,phase:phase))
            XCTAssertFalse(BambuPrintManager.permitsDestinationChange(active:true,ownsPresentation:true,passedStart:true,phase:phase))
        }
        for phase in [BambuPrintManager.Phase.checking,.sending,.accepted,.confirmed,.unknown] {
            XCTAssertFalse(BambuPrintManager.permitsDestinationChange(active:true,ownsPresentation:true,passedStart:false,phase:phase))
        }
    }
    func testLocalLoaderFailureIsNotReportedAsPrinterDisconnection() {
        XCTAssertTrue(BambuLocalNetworkRuntime.failureMessage(for:208).contains("lokale Druckmodul"))
        XCTAssertFalse(BambuLocalNetworkRuntime.failureMessage(for:208).contains("Druckerverbindung"))
        XCTAssertTrue(BambuLocalNetworkRuntime.failureMessage(for:207).contains("lokale Druckmodul"))
        XCTAssertTrue(BambuLocalNetworkRuntime.failureMessage(for:19).contains("Druckerverbindung"))
    }
    func testPrinterSelectionUsesSlicedMachineEvenWhenPreviousPrinterHasDifferentModel() throws {
        let printers=[BambuPrinter(id:"x1",name:"Test X1",model:"X1 Carbon",online:true),BambuPrinter(id:"x2",name:"Test X2",model:"X2D",online:true)]
        XCTAssertEqual(BambuDispatchDescriptor.preferredPrinter(for:"Bambu Lab X2D",among:printers,preferredID:"x1"),"x2")
        XCTAssertEqual(BambuDispatchDescriptor.preferredPrinter(for:"Bambu Lab X1 Carbon",among:printers,preferredID:"x2"),"x1")
        XCTAssertEqual(BambuDispatchDescriptor.preferredPrinter(for:"Bambu Lab H2C",among:printers,preferredID:"x1"),"")
        let catalog=try JSONDecoder().decode([SliceProfile].self,from:Data(contentsOf:XCTUnwrap(Bundle.main.url(forResource:"catalog",withExtension:"json",subdirectory:"SlicingProfiles"))))
        let profile=SliceProfile.preferred(for:"X1 Carbon",profiles:catalog,previous:"bambu-lab-x2d-0-4-nozzle")
        XCTAssertEqual(profile,"bambu-lab-x1-carbon-0-4-nozzle")
        XCTAssertEqual(try SliceProfile.machine(for:profile).nozzles,[0.4])
    }
    func testNativeRulesMatchColourFamiliesAndKeepAMSBinding() throws {
        let rules=try BambuDispatchRules()
        XCTAssertEqual(try rules.call("filament-colors.js","filamentColorFamily",["#FF0000"]) as? String,"red")
        let raw:[String:Any]=["ams":["ams":[["id":"7","info":"00000100","tray":[["id":"0","tray_type":"PLA","tray_color":"FF0000FF","tray_info_idx":"GFA00"]]]]]]
        let slots=try XCTUnwrap(try rules.call("filament-mapping.js","amsSlots",[raw]) as? [[String:Any]])
        XCTAssertEqual(slots.count,1);XCTAssertEqual(slots[0]["extruderId"] as? Int,1)
        XCTAssertEqual(slots[0]["amsId"] as? Int,7)
    }
    func testProfileConfirmationIsBoundToFileAndPhysicalSlot() throws {
        let rules=try BambuDispatchRules()
        let filament:[String:Any]=["id":"0","type":"PLA","color":"#FF0000","filamentId":"GFA00","settingId":"saved-profile"]
        let slot:[String:Any]=["id":"0:0","amsId":0,"slotId":0,"material":"PLA","color":"FF0000","filamentId":"GFA01","settingId":"loaded-profile","extruderId":0,"label":"AMS 1 · Fach 1"]
        let hash=String(repeating:"a",count:64)
        let signature=try XCTUnwrap(try rules.call("filament-mapping.js","savedProfileSignature",[hash,filament,slot]) as? String)
        XCTAssertEqual(signature.count,64)
        var spec:[String:Any]=["filaments":[filament],"slots":[slot],"assignments":[["filamentId":"0","slotId":"0:0"]],"fresh":true,"savedArtifactSHA256":hash]
        let first=try XCTUnwrap(try rules.call("filament-mapping.js","previewFilamentMapping",[spec]) as? [String:Any])
        XCTAssertEqual(first["valid"] as? Bool,false)
        spec["assignments"]=[["filamentId":"0","slotId":"0:0","savedProfileSignature":signature]]
        let confirmed=try XCTUnwrap(try rules.call("filament-mapping.js","previewFilamentMapping",[spec]) as? [String:Any])
        XCTAssertEqual(confirmed["valid"] as? Bool,true)
        spec["savedArtifactSHA256"]=String(repeating:"b",count:64)
        let changed=try XCTUnwrap(try rules.call("filament-mapping.js","previewFilamentMapping",[spec]) as? [String:Any])
        XCTAssertEqual(changed["valid"] as? Bool,false)
    }
    func testH2CNozzleRequestUsesFreshCandidatesAndRejectsBadReply() throws {
        let rules=try BambuDispatchRules()
        let context:[String:Any]=["dynamic":true,"filaments":[["channel":0,"direction":2,"group":3,"diameter":0.4,"volume":"Standard"]]]
        let result:[String:Any]=["machineModel":"Bambu Lab H2C","requiresNozzleMapping":true,"nozzleContext":context]
        let raw:[String:Any]=["device":["nozzle":["exist":65536,"info":[["id":16,"diameter":0.4,"type":"HS","stat":0]]]]]
        let request=try XCTUnwrap(try rules.call("nozzle-mapping.js","nozzleMappingRequest",[result,[],[],raw]) as? [String:Any])
        XCTAssertEqual((request["body"] as? [String:Any])?["version"] as? Int,1)
        let reply:[String:Any]=["result":"success","version":1,"mapping":[-1,-1,-1,16]]
        XCTAssertEqual(try rules.call("nozzle-mapping.js","parseNozzleMapping",[reply,request]) as? [Int],[-1,-1,-1,16])
        XCTAssertThrowsError(try rules.call("nozzle-mapping.js","parseNozzleMapping",[["result":"success","version":1,"mapping":[0,0,0,17]],request]))
        XCTAssertThrowsError(try rules.call("nozzle-mapping.js","nozzleMappingRequest",[result,[],[],["device":["nozzle":["exist":0,"info":[]]]]]))
    }
}
