import XCTest
@testable import STLViewer

final class BambuDispatchRuleTests:XCTestCase {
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
