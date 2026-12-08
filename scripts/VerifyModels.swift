import Foundation
import simd
@main struct VerifyModels {
    static func main() throws {
        let model=try ModelLoader.obj("v 0 0 0 1 0 0\nv 2 0 0 0 1 0\nv 0 2 0 0 0 1\nf -3 -2 -1",materials:[:])
        precondition(model.triangleCount==1 && model.parts[0].colors[0].x==1)
        let base=URL(fileURLWithPath:FileManager.default.currentDirectoryPath).deletingLastPathComponent().appendingPathComponent("Exports/DruckWerk/T-Stuecke-2026-11-04/Einzelplatten/kurz-rot-schwarz-03")
        let project=try ModelLoader.load(url:base.appendingPathComponent("T-Stueck-kurz-rot-schwarz-03-Projekt.3mf"))
        precondition(project.triangleCount>1000 && project.parts.count>1)
        print("BAMBU_PROJECT triangles=\(project.triangleCount) parts=\(project.parts.count) dimensions=\(project.dimensions)")
        let sliced=try ModelLoader.load(url:base.appendingPathComponent("T-Stueck-kurz-rot-schwarz-03-Gesliced.3mf"))
        precondition(!sliced.plates.isEmpty)
        let archive=try ModelArchive(data:Data(contentsOf:base.appendingPathComponent("T-Stueck-kurz-rot-schwarz-03-Gesliced.3mf")))
        let path=sliced.plates.first!,toolpath=try GCodeReader.read(String(decoding:archive.read(path),as:UTF8.self))
        precondition(toolpath.layers>1)
        print("BAMBU_GCODE layers=\(toolpath.layers) groups=\(toolpath.parts.count) segments=\(toolpath.parts.reduce(0){$0+$1.vertices.count/2})")
        let tri:[SIMD3<Float>]=[SIMD3(0,0,0),SIMD3(2,0,0),SIMD3(0,2,0)]
        let split=try PaintSelector.decode("481",triangle:tri)
        precondition(split.count==2 && split[0].state==2 && split[1].state==1)
        let circle=try GCodeReader.read("M83\nG1 X10 Y0\nG2 I-5 J0 E1")
        precondition(circle.parts[0].vertices.count>20)
        print("NATIVE_IMPORT_VERIFICATION=PASS")
    }
}
