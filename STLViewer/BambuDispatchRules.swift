import Foundation
import CryptoKit
import JavaScriptCore
import Security

/// Bundled DruckWerk rules run locally in Apple's JavaScriptCore. There is no
/// Node process, service, network bridge, downloaded script, or shared account.
final class BambuDispatchRules {
    private let context:JSContext
    init(bundle:Bundle = .main) throws {
        guard let context=JSContext(),let folder=bundle.url(forResource:"BambuDispatchRules",withExtension:nil) else {
            throw ViewerError.invalid("Die lokalen Bambu-Zuordnungsregeln fehlen.")
        }
        self.context=context
        let hash:@convention(block)(String)->String={BambuPrintPackage.digest(Data($0.utf8))}
        let random:@convention(block)(Int)->String={count in
            guard (1...32).contains(count) else {return ""}
            var bytes=[UInt8](repeating:0,count:count)
            guard SecRandomCopyBytes(kSecRandomDefault,count,&bytes)==errSecSuccess else {return ""}
            return bytes.map {String(format:"%02x",$0)}.joined()
        }
        context.setObject(hash,forKeyedSubscript:"hostSHA256" as NSString)
        context.setObject(random,forKeyedSubscript:"hostRandomHex" as NSString)
        context.evaluateScript("""
        var modules={};
        const nativeCrypto={createHash(algorithm){
          if(algorithm!=='sha256')throw Error('Nicht unterstützter Hash.');
          let input='';return {update(value){input+=String(value);return this;},digest(format){if(format!=='hex')throw Error('Ungültiges Hashformat.');return hostSHA256(input);}};
        },randomBytes(count){const hex=hostRandomHex(count);if(hex.length!==count*2)throw Error('Zufallsquelle nicht verfügbar.');return {toString(format){if(format!=='hex')throw Error('Ungültiges Zufallsformat.');return hex;}};}};
        modules['slicer-profiles.js']={canonicalMachineModel(value){
          const aliases={'X1 Carbon':'Bambu Lab X1 Carbon','BL-P001':'Bambu Lab X1 Carbon','X1C':'Bambu Lab X1 Carbon','O1D':'Bambu Lab H2D','H2D':'Bambu Lab H2D','O1C':'Bambu Lab H2C','O1C2':'Bambu Lab H2C','H2C':'Bambu Lab H2C','N6':'Bambu Lab X2D','X2D':'Bambu Lab X2D'};
          return aliases[String(value).trim()]??String(value).trim();
        }};
        """)
        for name in ["filament-colors.js","filament-mapping.js","nozzle-mapping.js"] {
            var script=try String(contentsOf:folder.appendingPathComponent(name),encoding:.utf8)
            let imports=#"(?m)^import \{([^}]+)\} from '([^']+)';\s*"#
            let regex=try NSRegularExpression(pattern:imports)
            let matches=regex.matches(in:script,range:NSRange(script.startIndex...,in:script))
            for match in matches.reversed() {
                guard let names=Range(match.range(at:1),in:script),let path=Range(match.range(at:2),in:script),let range=Range(match.range,in:script) else {continue}
                let module=String(script[path]),symbols=String(script[names])
                let expression:String
                if module=="node:crypto" {expression="nativeCrypto"}
                else if ["./filament-colors.js","./slicer-profiles.js"].contains(module) {expression="modules['\(module.dropFirst(2))']"}
                else {throw ViewerError.invalid("Nicht unterstützter Import in den lokalen Druckregeln.")}
                script.replaceSubrange(range,with:"const {\(symbols)}=\(expression);\n")
            }
            let exports=try NSRegularExpression(pattern:#"export function (\w+)\("#)
            let names=exports.matches(in:script,range:NSRange(script.startIndex...,in:script)).compactMap {Range($0.range(at:1),in:script).map {String(script[$0])}}
            script=script.replacingOccurrences(of:"export function ",with:"function ")
            context.evaluateScript("modules['\(name)']=(()=>{\n\(script)\nreturn {\(names.joined(separator:","))};})();")
            try checkException()
        }
    }
    func call(_ module:String,_ function:String,_ arguments:[Any]) throws ->Any {
        guard ["filament-colors.js","filament-mapping.js","nozzle-mapping.js"].contains(module),
              let value=context.objectForKeyedSubscript("modules")?.objectForKeyedSubscript(module)?.objectForKeyedSubscript(function),!value.isUndefined else {
            throw ViewerError.invalid("Die lokale Druckregel ist nicht verfügbar.")
        }
        context.exception=nil
        guard let result=value.call(withArguments:arguments) else {try checkException();throw ViewerError.invalid("Die Druckzuordnung konnte nicht geprüft werden.")}
        try checkException()
        return result.isNull || result.isUndefined ? NSNull():result.toObject() ?? NSNull()
    }
    private func checkException() throws {
        if let exception=context.exception {
            let message=exception.objectForKeyedSubscript("message")?.toString() ?? "Ungültige lokale Druckzuordnung."
            context.exception=nil
            throw ViewerError.invalid(message)
        }
    }
}
