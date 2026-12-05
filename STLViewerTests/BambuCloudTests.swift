import XCTest
@testable import STLViewer

private final class CloudProtocol:URLProtocol {
    static var responses:[(Int,String)]=[]
    static var paths:[String]=[]
    override class func canInit(with request:URLRequest)->Bool {true}
    override class func canonicalRequest(for request:URLRequest)->URLRequest {request}
    override func startLoading() {
        Self.paths.append(request.url!.path)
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
        CloudProtocol.responses=responses;CloudProtocol.paths=[]
        let config=URLSessionConfiguration.ephemeral;config.protocolClasses=[CloudProtocol.self]
        return BambuCloudAPI(session:URLSession(configuration:config))
    }
    @MainActor func testSuccessfulLoginListsPrintersAndLogoutRemovesCredentials() async {
        let storage=MemoryBambuCredentials()
        let client=api([(200,"{\"accessToken\":\"test-session-only\"}"),(200,"{\"devices\":[{\"dev_id\":\"qa-id\",\"name\":\"Werkstatt\",\"dev_product_name\":\"H2D\",\"online\":true}]}")])
        let store=BambuCloudStore(api:client,storage:storage)
        await store.login(account:"qa@example.invalid",password:"test-only",code:"",region:.global)
        XCTAssertNil(store.error);XCTAssertEqual(store.printers.first?.model,"H2D");XCTAssertEqual(store.printers.first?.online,true);XCTAssertNotNil(storage.saved)
        store.disconnect();XCTAssertNil(storage.saved);XCTAssertNil(store.credentials);XCTAssertTrue(store.printers.isEmpty)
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
}
