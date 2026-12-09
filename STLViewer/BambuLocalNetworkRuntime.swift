import Foundation

/// One isolated original-SDK invocation. Auth is requested only after the SDK
/// has loaded; account data goes through an owned pipe and never an argument,
/// log, temporary file, URL, or environment variable.
@MainActor final class BambuLocalNetworkRuntime {
    enum Event {
        case loading(Int),ready,stage(Int,Int),nozzles(Data),result(Int),authenticationRejected(Int)
    }
    private var input:FileHandle?
    private(set) var busy=false
    private(set) var goSent=false
    private var cancelled=false
    private var dispatchToken:UUID?

    nonisolated static func failureMessage(for code:Int32)->String {
        if code==208 {return "Das lokale Druckmodul konnte nicht gelesen werden (208). Bitte STL Viewer aktualisieren und erneut verbinden."}
        if (201...208).contains(code) || (-205 ... -200).contains(code) {return "Das lokale Druckmodul konnte nicht gestartet werden (\(code)). Bitte die App neu öffnen und erneut verbinden."}
        return "Die Druckerverbindung wurde beendet (\(code))."
    }

    nonisolated static func prepareRoot(bundle:Bundle = .main) throws ->URL {
        guard let payload=bundle.url(forResource:"RuntimePayload",withExtension:nil),
              let manifest=try JSONSerialization.jsonObject(with:Data(contentsOf:payload.appendingPathComponent("manifest.json"))) as? [String:Any],
              manifest["protocol"] as? Int==5,let files=manifest["files"] as? [String:String],files.count>=10 else {throw ViewerError.invalid("Das lokale Druckmodul fehlt in diesem Build.")}
        var root=try FileManager.default.url(for:.applicationSupportDirectory,in:.userDomainMask,appropriateFor:nil,create:true).appendingPathComponent("BambuRuntime",isDirectory:true)
        try FileManager.default.createDirectory(at:root,withIntermediateDirectories:true,attributes:[.protectionKey:FileProtectionType.complete])
        var values=URLResourceValues();values.isExcludedFromBackup=true;try root.setResourceValues(values)
        let required=try files.keys.reduce(Int64(64*1024*1024)) {total,path in
            total+Int64(try payload.appendingPathComponent(path).resourceValues(forKeys:[.fileSizeKey]).fileSize ?? 0)
        }
        try LocalStorageBudget.check(at:root,bytes:required)
        for (path,expected) in files {
            guard !path.hasPrefix("/"),!path.split(separator:"/").contains(".."),expected.count==64 else {throw ViewerError.invalid("Das lokale Druckmodul ist ungültig.")}
            let dest=root.appendingPathComponent(path)
            if let bytes=try? Data(contentsOf:dest,options:.mappedIfSafe),BambuPrintPackage.digest(bytes)==expected {if ["runtime/cloud-bridge","lib64/ld-linux-x86-64.so.2"].contains(path) {try FileManager.default.setAttributes([.posixPermissions:0o700],ofItemAtPath:dest.path)};continue}
            let bytes=try Data(contentsOf:payload.appendingPathComponent(path),options:.mappedIfSafe)
            guard BambuPrintPackage.digest(bytes)==expected else {throw ViewerError.invalid("Das lokale Druckmodul ist beschädigt.")}
            try FileManager.default.createDirectory(at:dest.deletingLastPathComponent(),withIntermediateDirectories:true)
            try bytes.write(to:dest,options:[.atomic,.completeFileProtection])
            if ["runtime/cloud-bridge","lib64/ld-linux-x86-64.so.2"].contains(path) {try FileManager.default.setAttributes([.posixPermissions:0o700],ofItemAtPath:dest.path)}
        }
        try FileManager.default.createDirectory(at:root.appendingPathComponent("tmp"),withIntermediateDirectories:true)
        return root
    }
    func send(_ lines:[String]) throws {
        guard !cancelled,let input,lines.allSatisfy({!$0.contains("\n") && !$0.contains("\r") && !$0.contains("\0")}) else {throw ViewerError.invalid("Der Versand wurde abgebrochen.")}
        try input.write(contentsOf:Data((lines.joined(separator:"\n")+"\n").utf8))
    }
    func sendGo(_ lines:[String],token:UUID) throws {
        guard busy,!goSent,lines.first=="GO5" else {throw ViewerError.invalid("Dieser Druckauftrag wurde bereits übergeben.")}
        // Set before the write: a partial write can already have reached the SDK.
        dispatchToken=token;goSent=true
        try send(lines)
    }
    func cancel() {
        cancelled=true
        if goSent,let token=dispatchToken,let input {try? input.write(contentsOf:Data("CANCEL \(token.uuidString.lowercased())\n".utf8))}
        else {try? input?.close();input=nil}
    }
    func run(root:URL,userID:String,region:BambuRegion,printerID:String,
             authenticate:@escaping @MainActor () async throws ->Data,
             receive:@escaping @MainActor (Event) async throws ->Void) async throws ->Int32 {
        guard !busy,!userID.isEmpty,printerID.range(of:#"^[A-Za-z0-9_-]{1,80}$"#,options:.regularExpression) != nil else {throw ViewerError.invalid("Die aktuelle Druckerzuordnung fehlt.")}
        busy=true;goSent=false;cancelled=false;dispatchToken=nil
        defer {busy=false;input=nil}
        let account=BambuPrintPackage.digest(Data(userID.utf8))
        let config="/accounts/\(account)/config"
        try FileManager.default.createDirectory(at:root.appendingPathComponent(String(config.dropFirst())),withIntermediateDirectories:true,attributes:[.protectionKey:FileProtectionType.complete])
        let incoming=Pipe(),outgoing=Pipe();input=incoming.fileHandleForWriting
        let stream=AsyncStream<Data> {continuation in
            outgoing.fileHandleForReading.readabilityHandler={handle in
                let data=handle.availableData
                if data.isEmpty {handle.readabilityHandler=nil;continuation.finish()}
                else {continuation.yield(data)}
            }
        }
        var handlerError:Error?
        let reader=Task {
            var pending=Data(),total=0,authenticated=false
            do {
                for await chunk in stream {
                    total += chunk.count;pending.append(chunk)
                    guard total<=4*1024*1024,pending.count<=256*1024 else {throw ViewerError.invalid("Die Antwort des Druckmoduls ist zu groß.")}
                    while let newline=pending.firstIndex(of:10) {
                        let line=String(decoding:pending[..<newline],as:UTF8.self);pending.removeSubrange(...newline)
                        let fields=line.split(separator:" ").map(String.init)
                        if fields.count==2,fields[0]=="SV_TRANSPORT_PHASE",let phase=Int(fields[1]) {
                            try await receive(.loading(phase))
                            if phase==4,!authenticated,!cancelled {
                                let data=try await authenticate()
                                guard !cancelled,let json=String(data:data,encoding:.utf8),!json.contains("\n") else {throw ViewerError.invalid("Die Anmeldung wurde geändert.")}
                                try send([json,printerID]);authenticated=true
                            }
                        } else if line=="DW_READY_V5" {try await receive(.ready)}
                        else if fields.count==3,fields[0]=="DW_STAGE",let stage=Int(fields[1]),let code=Int(fields[2]) {try await receive(.stage(stage,code))}
                        else if fields.count==2,fields[0]=="DW_RESULT",let result=Int(fields[1]) {try await receive(.result(result))}
                        else if fields.count==2,fields[0]=="DW_AUTH_HTTP",let result=Int(fields[1]) {try await receive(.authenticationRejected(result))}
                        else if fields.count==2,fields[0]=="DW_NOZZLE_REPLY_HEX" {
                            let hex=fields[1];guard hex.count<=128*1024,hex.count%2==0 else {throw ViewerError.invalid("Ungültige Düsenantwort.")}
                            var data=Data();var index=hex.startIndex
                            while index<hex.endIndex {let end=hex.index(index,offsetBy:2);guard let byte=UInt8(hex[index..<end],radix:16) else {throw ViewerError.invalid("Ungültige Düsenantwort.")};data.append(byte);index=end}
                            try await receive(.nozzles(data))
                        }
                    }
                }
            } catch {handlerError=error;cancel()}
        }
        let result=await Task.detached(priority:.utility) {
            let strings=["/runtime/cloud-bridge","/runtime/libbambu_networking.so",config,"/runtime/cert"]
            let pointers=strings.map {strdup($0)};defer {pointers.forEach {free($0)}}
            var arguments=pointers+[nil]
            return root.path.withCString {path in arguments.withUnsafeMutableBufferPointer {argv in
                sv_bambu_runtime_run(path,pointers[0],argv.baseAddress,incoming.fileHandleForReading.fileDescriptor,outgoing.fileHandleForWriting.fileDescriptor,region == .china ? 1:0)
            }}
        }.value
        try? incoming.fileHandleForReading.close();try? outgoing.fileHandleForWriting.close()
        await reader.value
        try? incoming.fileHandleForWriting.close();try? outgoing.fileHandleForReading.close()
        if let handlerError {throw handlerError}
        return result
    }
}
