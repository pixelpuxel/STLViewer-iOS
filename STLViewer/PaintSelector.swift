import Foundation
import simd

/// Decoder for Bambu/Prusa's nibble-encoded triangle subdivision format.
/// Format reference: BambuStudio TriangleSelector serialization; implementation is independent.
enum PaintSelector {
    struct Face {let points:[SIMD3<Float>];let state:Int}
    static func decode(_ text:String,triangle:[SIMD3<Float>]) throws -> [Face] {
        let digits=try text.reversed().map {c -> Int in guard let n=Int(String(c),radix:16) else {throw ViewerError.invalid("Ungültige 3MF-Malfarbe.")};return n}
        var cursor=0,result:[Face]=[]
        func next() throws -> Int {guard cursor<digits.count else {throw ViewerError.invalid("Unvollständige 3MF-Malflächen.")};defer {cursor += 1};return digits[cursor]}
        func visit(_ p:[SIMD3<Float>],depth:Int) throws {
            guard depth<40,result.count<65536 else {throw ViewerError.invalid("Die 3MF-Malfläche ist zu stark unterteilt.")}
            let code=try next(),split=code&3
            if split==0 {
                var state=code>>2
                if state==3 {var n=try next();while n==15 {state += 15;n=try next()};state += n}
                result.append(Face(points:p,state:state));return
            }
            let side=code>>2
            guard side<3 || split==3 else {throw ViewerError.invalid("Ungültige 3MF-Flächenteilung.")}
            let s=split==3 ? 0:side,a=p[s],b=p[(s+1)%3],c=p[(s+2)%3]
            let ab=(a+b)/2,bc=(b+c)/2,ca=(c+a)/2
            let children:[[SIMD3<Float>]]
            switch split {
            case 1:children=[[a,b,bc],[bc,c,a]]
            case 2:children=[[a,ab,ca],[ab,b,ca],[b,c,ca]]
            default:children=[[a,ab,ca],[ab,b,bc],[bc,c,ca],[ab,bc,ca]]
            }
            for child in children.reversed() {try visit(child,depth:depth+1)}
        }
        try visit(triangle,depth:0)
        guard cursor==digits.count else {throw ViewerError.invalid("Ungültige zusätzliche 3MF-Maldaten.")}
        return result
    }
}
