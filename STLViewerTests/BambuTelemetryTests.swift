import XCTest
@testable import STLViewer

final class BambuTelemetryTests:XCTestCase {
    func testFragmentedAndCoalescedFramesPreserveTopicAndAcknowledgeQoS1() throws {
        let payload=Data("{\"print\":{\"gcode_state\":\"IDLE\"}}".utf8)
        let publication=try BambuMQTT.packet(0x32,BambuMQTT.string("device/test-device/report")+Data([0x12,0x34])+payload)
        let bytes=Data([0x20,2,0,0])+publication+Data([0xd0,0])
        var decoder=BambuMQTT.Decoder(),packets:[BambuMQTT.Packet]=[]
        for byte in bytes {packets+=try decoder.append(Data([byte]))}
        XCTAssertEqual(packets.count,3)
        let decoded=try BambuMQTT.publication(packets[1])
        XCTAssertEqual(decoded.topic,"device/test-device/report");XCTAssertEqual(decoded.body,payload)
        XCTAssertEqual(decoded.ack,Data([0x40,2,0x12,0x34]))
        var joined=BambuMQTT.Decoder();XCTAssertEqual(try joined.append(bytes).count,3)
    }
    func testInvalidLengthsAndUnsupportedQoSCannotCrashOrGrowUnbounded() throws {
        var decoder=BambuMQTT.Decoder()
        XCTAssertThrowsError(try decoder.append(Data([0x30,0x80,0x80,0x80,0x80])))
        decoder=BambuMQTT.Decoder()
        XCTAssertThrowsError(try decoder.append(Data(repeating:0,count:2*1024*1024+1)))
        XCTAssertThrowsError(try BambuMQTT.publication(.init(header:0x30,payload:Data([0xff,0xff]))))
        XCTAssertThrowsError(try BambuMQTT.publication(.init(header:0x34,payload:Data([0,1,65,0,1]))))
        XCTAssertThrowsError(try BambuMQTT.string(String(repeating:"A",count:65536)))
    }
    func testConnectUsesAccountIdentityAndStatusRequestContainsNoPrintStart() throws {
        let bytes=try BambuMQTT.connect(client:"test-client",user:"u_123",token:"test-only-session")
        var decoder=BambuMQTT.Decoder();let packets=try decoder.append(bytes)
        XCTAssertEqual(packets.first?.header,0x10)
        XCTAssertEqual(packets.first?.payload.prefix(10),Data([0,4,77,81,84,84,4,0xc2,0,60]))
        let request=try BambuMQTT.statusRequest(serial:"test-device")
        let packet=try XCTUnwrap(decoder.append(request).first)
        let publication=try BambuMQTT.publication(packet)
        XCTAssertEqual(publication.topic,"device/test-device/request")
        let json=try XCTUnwrap(JSONSerialization.jsonObject(with:publication.body) as? [String:Any])
        XCTAssertNil(json["print"])
        XCTAssertEqual((json["pushing"] as? [String:Any])?["command"] as? String,"pushall")
    }
    func testPartialTelemetryKeepsJobAndDoesNotFreshenAMSInventory() throws {
        let first=Date(timeIntervalSince1970:100),later=first.addingTimeInterval(30)
        var status=BambuPrinterStatus()
        status.merge(["gcode_state":"RUNNING","subtask_name":"Druckplatte","mc_percent":25,"ams":["version":1,"ams":[["id":"0","info":"100","tray":[["id":"1","tray_type":"PLA","tray_color":"FFFFFFFF"]]]]]],now:first)
        XCTAssertEqual(status.slots.first?.extruder,1)
        XCTAssertEqual(status.slots.first?.id,"0:1")
        status.merge(["command":"push_status","msg":1,"gcode_state":"PAUSE","nozzle_temper":215,"ams":["version":2]],now:later)
        XCTAssertEqual(status.state,"PAUSE");XCTAssertEqual(status.job,"Druckplatte");XCTAssertEqual(status.progress,25)
        XCTAssertEqual(status.nozzleTemperature,215);XCTAssertEqual(status.slots.count,1)
        XCTAssertEqual(status.inventoryAt,first);XCTAssertEqual(status.receivedAt,later)
        XCTAssertFalse(status.inventoryIsFresh(now:first.addingTimeInterval(61)))
        status.merge(["command":"push_status","msg":1,"ams":["tray_exist_bits":"0"]],now:later)
        XCTAssertNil(status.inventoryAt,"Topology deltas require a fresh complete inventory.")
    }
    func testNewTrayArrayReplacesRatherThanMergingSlotsAndChangedUnknownVersionInvalidates() throws {
        var status=BambuPrinterStatus()
        status.merge(["ams":["version":1,"ams":[["id":"0","tray":[["id":"0","tray_type":"PLA"]]]]]])
        XCTAssertEqual(status.slots.count,1)
        status.merge(["command":"push_status","msg":1,"ams":["ams":[["id":"0","tray":[]]]]])
        XCTAssertTrue(status.slots.isEmpty);XCTAssertNotNil(status.inventoryAt)
        status.merge(["ams":["version":3,"tray_now":"0"]])
        XCTAssertNil(status.inventoryAt)
    }
    func testUnrelatedDeviceTemperatureDoesNotRefreshNozzleInventory() throws {
        var status=BambuPrinterStatus();let first=Date(timeIntervalSince1970:100)
        status.merge(["device":["nozzle":["exist":1,"info":[["id":0,"diameter":0.4,"type":"standard_flow","stat":1]]]]],now:first)
        status.merge(["device":["extruder":["temperature":210]]],now:first.addingTimeInterval(30))
        XCTAssertEqual(status.nozzleInventoryAt,first)
        XCTAssertNotNil((status.raw["device"] as? [String:Any])?["nozzle"])
    }
}
