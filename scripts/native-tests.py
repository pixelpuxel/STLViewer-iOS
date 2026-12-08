from pathlib import Path
import re,subprocess
root=Path(__file__).resolve().parents[1]
(root/'build').mkdir(exist_ok=True)
s=(root/'STLViewerTests/ModelTests.swift').read_text().replace('import XCTest','').replace('@testable import STLViewer','').replace('final class ModelTests:XCTestCase','final class ModelTests')
helpers='''import Foundation
struct XCTSkip:Error {init(_ message:String) {}}
func XCTAssertEqual<T:Equatable>(_ a:T,_ b:T) {precondition(a==b,"Expected equality: \\(a) != \\(b)")}
func XCTAssertEqual(_ a:Float,_ b:Float,accuracy:Float) {precondition(abs(a-b)<=accuracy)}
func XCTAssertNotEqual<T:Equatable>(_ a:T,_ b:T) {precondition(a != b)}
func XCTAssertGreaterThan<T:Comparable>(_ a:T,_ b:T) {precondition(a>b)}
func XCTAssertFalse(_ a:Bool) {precondition(!a)}
func XCTAssertTrue(_ a:Bool) {precondition(a)}
func XCTAssertThrowsError<T>(_ expression:@autoclosure () throws -> T) {do {_ = try expression()} catch {return};preconditionFailure("Expected an error")}
'''
names=re.findall(r'func (test\w+)\(',s)
runner='\n@main struct NativeTests {static func main() throws {let tests=ModelTests();\n'+'\n'.join('try tests.'+n+'(); print("PASS '+n+'")' for n in names)+'\nprint("NATIVE_TESTS_PASSED='+str(len(names))+'")}}'
(root/'build/NativeRegression.swift').write_text(helpers+s+runner)
files=['Archive','Model','GCode','ThreeMF','PaintSelector','SharedImport','OBJReader','ImportFileName']
command=['xcrun','swiftc','-O','-import-objc-header','STLViewer/Bridge.h','-lz']+[f'STLViewer/{f}.swift' for f in files]+['build/NativeRegression.swift','-o','build/native-regression']
subprocess.run(command,cwd=root,check=True)
subprocess.run(['build/native-regression'],cwd=root,check=True)
