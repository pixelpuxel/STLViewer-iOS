import XCTest
@testable import STLViewer

private final class CloudProtocol:URLProtocol {
    static var responses:[(Int,String)]=[]
    static var paths:[String]=[]
    static var holdNext=false
    static var held:CloudProtocol?
    override class func canInit(with request:URLRequest)->Bool {true}
    override class func canonicalRequest(for request:URLRequest)->URLRequest {request}
    override func startLoading() {
        Self.paths.append(request.url!.path)
        if Self.holdNext {Self.holdNext=false;Self.held=self;return}
        complete()
    }
    func complete() {
        let response=Self.responses.removeFirst()
        client?.urlProtocol(self,didReceive:HTTPURLResponse(url:request.url!,statusCode:response.0,httpVersion:nil,headerFields:["Content-Type":"application/json"])!,cacheStoragePolicy:.notAllowed)
        client?.urlProtocol(self,didLoad:Data(response.1.utf8));client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}
private final class MemoryBambuCredentials:BambuCredentialStorage {
    var saved:BambuSession?
    func load() throws ->BambuSession? {saved}
    func save(_ session:BambuSession) throws {saved=session}
    func clear() throws {saved=nil}
}
final class BambuCloudTests:XCTestCase {
    private func api(_ responses:[(Int,String)])->BambuCloudAPI {
        CloudProtocol.responses=responses;CloudProtocol.paths=[];CloudProtocol.holdNext=false;CloudProtocol.held=nil
        let config=URLSessionConfiguration.ephemeral;config.protocolClasses=[CloudProtocol.self]
        return BambuCloudAPI(session:URLSession(configuration:config))
    }
    @MainActor func testSuccessfulLoginListsPrintersAndLogoutRemovesCredentials() async {
        let storage=MemoryBambuCredentials()
        let client=api([(200,"{\"accessToken\":\"test-session-only\"}"),(200,"{\"devices\":[{\"dev_id\":\"qa-id\",\"name\":\"Werkstatt\",\"dev_product_name\":\"H2D\",\"online\":true}]}"),(200,"{\"uid\":\"u_12345\"}")])
        let store=BambuCloudStore(api:client,storage:storage)
        await store.login(account:"qa@example.invalid",password:"test-only",code:"",region:.global)
        XCTAssertNil(store.error);XCTAssertEqual(store.printers.first?.model,"H2D");XCTAssertEqual(store.printers.first?.online,true);XCTAssertNotNil(storage.saved);XCTAssertEqual(store.userID,"12345")
        store.disconnect();XCTAssertNil(storage.saved);XCTAssertNil(store.credentials);XCTAssertNil(store.userID);XCTAssertTrue(store.printers.isEmpty)
    }
    @MainActor func testEmailChallengeCannotPretendToBeConnected() async {
        let storage=MemoryBambuCredentials(),client=api([(200,"{\"loginType\":\"verifyCode\"}"),(200,"{\"message\":\"success\"}")])
        let store=BambuCloudStore(api:client,storage:storage)
        await store.login(account:"qa@example.invalid",password:"test-only",code:"",region:.global)
        XCTAssertTrue(store.verification);XCTAssertNil(store.credentials);XCTAssertNil(storage.saved)
        XCTAssertEqual(CloudProtocol.paths.last,"/v1/user-service/user/sendemail/code")
    }
    @MainActor func testRejectedDeviceRequestDoesNotPersistUnverifiedSession() async {
        let storage=MemoryBambuCredentials(),client=api([(200,"{\"accessToken\":\"test-session-only\"}"),(403,"{}")])
        let store=BambuCloudStore(api:client,storage:storage)
        await store.login(account:"qa@example.invalid",password:"test-only",code:"",region:.global)
        XCTAssertNotNil(store.error);XCTAssertNil(storage.saved);XCTAssertNil(store.credentials)
    }
    @MainActor func testExpiredSessionClearsSavedToken() async {
        let storage=MemoryBambuCredentials();storage.saved=BambuSession(account:"qa@example.invalid",token:"test-session-only",region:.global)
        let store=BambuCloudStore(api:api([(401,"{}")]),storage:storage)
        await store.refresh();XCTAssertNil(store.credentials);XCTAssertNil(storage.saved);XCTAssertTrue(store.printers.isEmpty);XCTAssertNotNil(store.error)
    }
    @MainActor func testMissingAccountIdentityDoesNotPersistSessionOrExposePrinterList() async {
        let storage=MemoryBambuCredentials()
        let store=BambuCloudStore(api:api([(200,"{\"accessToken\":\"test-session-only\"}"),(200,"{\"devices\":[]}"),(200,"{\"uid\":\"invalid/topic\"}")]),storage:storage)
        await store.login(account:"qa@example.invalid",password:"test-only",code:"",region:.global)
        XCTAssertNotNil(store.error);XCTAssertNil(storage.saved);XCTAssertNil(store.userID);XCTAssertTrue(store.printers.isEmpty)
    }
    @MainActor func testLogoutDuringRefreshCannotRestorePrintersOrFetchOldIdentity() async throws {
        let storage=MemoryBambuCredentials();storage.saved=BambuSession(account:"qa@example.invalid",token:"test-session-only",region:.global)
        let store=BambuCloudStore(api:api([(200,"{\"devices\":[{\"dev_id\":\"old-device\",\"name\":\"Vorheriges Konto\"}]}")]),storage:storage)
        CloudProtocol.holdNext=true
        let refreshing=Task {await store.refresh()}
        for _ in 0..<100 {if CloudProtocol.held != nil {break};try await Task.sleep(nanoseconds:10_000_000)}
        let held=try XCTUnwrap(CloudProtocol.held)
        store.disconnect();held.complete();await refreshing.value
        XCTAssertNil(store.credentials);XCTAssertNil(store.userID);XCTAssertNil(storage.saved);XCTAssertTrue(store.printers.isEmpty)
        XCTAssertEqual(CloudProtocol.paths,["/v1/iot-service/api/user/bind"])
        CloudProtocol.held=nil
    }
    @MainActor func testAuthenticatedTokenClaimsAvoidRequiringPreferenceEndpoint() async throws {
        let storage=MemoryBambuCredentials()
        let payload=Data("{\"uid\":\"u_6789\"}".utf8).base64EncodedString().replacingOccurrences(of:"=",with:"")
        let token="test."+payload+".not-a-real-signature"
        let login=String(decoding:try JSONSerialization.data(withJSONObject:["accessToken":token]),as:UTF8.self)
        let store=BambuCloudStore(api:api([(200,login),(200,"{\"devices\":[]}")]),storage:storage)
        await store.login(account:"qa@example.invalid",password:"test-only",code:"",region:.global)
        XCTAssertNil(store.error);XCTAssertEqual(store.userID,"6789");XCTAssertNotNil(storage.saved)
        XCTAssertEqual(CloudProtocol.paths,["/v1/user-service/user/login","/v1/iot-service/api/user/bind"])
    }
    @MainActor func testPrinterSessionCannotOutliveLogoutAndAccountSwitch() async throws {
        let client=api([(200,"{\"accessToken\":\"first-test-session\"}"),(200,"{\"devices\":[]}"),(200,"{\"uid\":\"123\"}"),
                        (200,"{\"accessToken\":\"second-test-session\"}"),(200,"{\"devices\":[]}"),(200,"{\"uid\":\"456\"}")])
        let store=BambuCloudStore(api:client,storage:MemoryBambuCredentials())
        await store.login(account:"first@example.invalid",password:"test-only",code:"",region:.global)
        let previous=try XCTUnwrap(store.credentials)
        XCTAssertTrue(store.owns(previous,userID:"123"))
        store.disconnect();XCTAssertFalse(store.owns(previous,userID:"123"))
        await store.login(account:"second@example.invalid",password:"test-only",code:"",region:.global)
        XCTAssertFalse(store.owns(previous,userID:"123"))
        XCTAssertTrue(store.owns(try XCTUnwrap(store.credentials),userID:"456"))
        XCTAssertFalse(store.owns(try XCTUnwrap(store.credentials),userID:"123"))
    }
}
