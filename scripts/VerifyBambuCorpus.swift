import Foundation
import simd
import Darwin
@main struct VerifyBambuCorpus {
    static func main() throws {
        setbuf(stdout,nil)
        var results:[[String:Any]]=[]
        var rejected=0,failed=0
        for path in CommandLine.arguments.dropFirst() {
            let url=URL(fileURLWithPath:path)
            do {
                let model=try ModelLoader.load(url:url)
                precondition(!model.parts.isEmpty)
                let colors=Set(model.parts.flatMap {part in part.colors.isEmpty ? [part.color] : part.colors})
                var layers=0,segments=0
                if let plate=model.plates.first {
                    let archive=try ModelArchive(data:Data(contentsOf:url))
                    let code=try GCodeReader.read(String(decoding:archive.read(plate),as:UTF8.self))
                    precondition(code.layers>1 && !code.parts.isEmpty)
                    layers=code.layers;segments=code.parts.reduce(0){$0+$1.vertices.count/2}
                }
                let result:[String:Any]=["file":url.lastPathComponent,"triangles":model.triangleCount,"parts":model.parts.count,"colors":colors.count,"plates":model.plates.count,"layers":layers,"segments":segments,"warnings":model.warnings]
                results.append(result)
                print(String(decoding:try JSONSerialization.data(withJSONObject:result,options:[.sortedKeys]),as:UTF8.self))
            } catch {
                if error.localizedDescription.contains("zu viele Flächen") || error.localizedDescription.contains("mehr als drei Millionen Drucksegmente") {
                    rejected += 1;print("RESOURCE_LIMIT \(url.lastPathComponent): \(error.localizedDescription)")
                } else {failed += 1;print("FAILED \(url.lastPathComponent): \(error)")}
            }
        }
        print("BAMBU_CORPUS_PASSED=\(results.count) RESOURCE_LIMIT=\(rejected) FAILED=\(failed)")
        precondition(failed==0 && !results.isEmpty)
    }
}
