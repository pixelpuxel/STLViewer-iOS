import Foundation

/// Private QA only. Select an online idle bound device using the production
/// read-only client, then run original SDK --check. Never accepts GO or a job.
@main struct ReadOnlyAccountHarness {
    @MainActor static func main() async {
        do {
            let args=CommandLine.arguments
            guard args.count==7,args[6]=="--check",let line=readLine(),line.utf8.count<1024*1024,let original=readLine(),
                  let object=try JSONSerialization.jsonObject(with:Data(line.utf8)) as? [String:Any],
                  let data=object["data"] as? [String:Any],let token=data["token"] as? String,
                  let user=data["user"] as? [String:Any],let uid=user["uid"] as? String else {exit(2)}
            let session=BambuSession(account:"",token:token,region:.global),api=BambuCloudAPI()
            let auth=try await api.transportLogin(session,expectedUserID:uid)
            let printers=try await api.printers(session)
            let supported=Set(["X1 Carbon","X1C","BL-P001","Bambu Lab X1 Carbon","H2C","H2D","X2D","Bambu Lab H2C","Bambu Lab H2D","Bambu Lab X2D"])
            let candidates=printers.filter {$0.online && supported.contains($0.model)}
            guard candidates.contains(where:{$0.id==original}) else {exit(3)}
            var chosen=original,ready=0,reported=0
            for printer in candidates {
                let live=BambuLivePrinter();live.start(credentials:session,userID:uid,printer:printer)
                for _ in 0..<40 {if live.status?.state != nil || live.error != nil {break};try await Task.sleep(nanoseconds:100_000_000)}
                let state=live.status?.state
                if state != nil {reported+=1}
                if ["IDLE","FINISH"].contains(state ?? "") {
                    chosen=printer.id;ready+=1
                    let status=live.status
                    let device=status?.raw["device"] as? [String:Any],nozzle=device?["nozzle"] as? [String:Any],info=nozzle?["info"] as? [[String:Any]] ?? []
                    let diameter=status?.raw["nozzle_diameter"]
                    let diameterPresent=(diameter as? NSNumber)?.doubleValue != nil || (diameter as? String).flatMap(Double.init) != nil
                    print("SV_TRANSPORT_PHASE QA_NATIVE_INVENTORY model=\(printer.model) amsFresh=\(status?.inventoryIsFresh()==true) slots=\(status?.slots.count ?? 0) nozzleFresh=\(status?.nozzleInventoryAt != nil) nozzles=\(info.count) x1Diameter=\(diameterPresent)")
                    live.stop();break
                }
                live.stop()
            }
            print("SV_TRANSPORT_PHASE QA_NATIVE_STATUS reported=\(reported) idle=\(ready)")
            fflush(stdout)
            let input=Pipe();var bytes=auth;bytes.append(Data(("\n"+chosen+"\n").utf8))
            try input.fileHandleForWriting.write(contentsOf:bytes);try input.fileHandleForWriting.close()
            let output=dup(STDOUT_FILENO)
            let result=await Task.detached {
                let strings=Array(args.dropFirst(2));let pointers=strings.map {strdup($0)}
                defer {pointers.forEach {free($0)}}
                var arguments=pointers+[nil]
                return args[1].withCString {root in arguments.withUnsafeMutableBufferPointer {argv in
                    sv_bambu_runtime_run(root,pointers[0],argv.baseAddress,input.fileHandleForReading.fileDescriptor,output,0)
                }}
            }.value
            try? input.fileHandleForReading.close();close(output)
            print("APP_RUNTIME_RETURNED=\(result) REASON=\(sv_bambu_runtime_failure_reason()) OPCODE=\(sv_bambu_runtime_failure_opcode()) IP=\(String(sv_bambu_runtime_failure_ip(),radix:16))")
            exit(result)
        } catch {print("SV_TRANSPORT_PHASE QA_NATIVE_STATUS_ERROR");exit(4)}
    }
}
