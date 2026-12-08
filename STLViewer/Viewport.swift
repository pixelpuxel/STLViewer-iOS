import SwiftUI
import SceneKit
import simd

struct Viewport: UIViewRepresentable {
    let model: LoadedModel
    let color: Color
    let wireframe: Bool
    let layer: Int
    var showSupports = true
    var filamentColors:[Int:Color] = [:]
    var highlightSupports = true
    let reset: Int
    let viewAngle: String
    let light: Bool
    func makeCoordinator() -> Coordinator {Coordinator()}
    func makeUIView(context:Context)->SCNView {
        let view=SCNView();view.backgroundColor = .clear;view.antialiasingMode = .multisampling4X
        view.allowsCameraControl=true;view.defaultCameraController.interactionMode = .orbitTurntable
        view.defaultCameraController.inertiaEnabled=true;view.autoenablesDefaultLighting=false
        view.accessibilityLabel="3D-Ansicht. Mit einem Finger oder Apple Pencil drehen, mit zwei Fingern verschieben, zum Zoomen auf- und zuziehen."
        view.accessibilityIdentifier="viewport"
        view.isAccessibilityElement=true
        for gesture in view.gestureRecognizers ?? [] where gesture is UIPanGestureRecognizer {
            gesture.allowedTouchTypes=[NSNumber(value:UITouch.TouchType.direct.rawValue),NSNumber(value:UITouch.TouchType.pencil.rawValue)]
        }
        return view
    }
    func updateUIView(_ view:SCNView,context:Context) {
        let c=context.coordinator
        let identity=model.id.uuidString
        if c.identity != identity {
            c.identity=identity;c.color=nil;c.layer = -1;c.reset = -1;c.parts=[]
            let scene=SCNScene(),pivot=SCNNode();pivot.name="model"
            let bounds=model.bounds,center=(bounds.0+bounds.1)/2,extent=max(1,simd_reduce_max(bounds.1-bounds.0)),scale:Float=8/extent
            for part in model.parts {
                guard !part.vertices.isEmpty else {continue}
                let points=part.vertices.map {p -> SCNVector3 in let n=(p-center)*scale;return SCNVector3(n.x,n.z,-n.y)}
                let source=SCNGeometrySource(vertices:points)
                let element=SCNGeometryElement(indices:Array(0..<Int32(points.count)),primitiveType:part.lines ? .line:.triangles)
                var sources=[source]
                if !part.lines {
                    var normals:[SCNVector3]=[];normals.reserveCapacity(points.count)
                    for i in stride(from:0,to:points.count,by:3) {
                        let a=SIMD3(points[i].x,points[i].y,points[i].z),b=SIMD3(points[i+1].x,points[i+1].y,points[i+1].z),c=SIMD3(points[i+2].x,points[i+2].y,points[i+2].z)
                        let cross=simd_cross(b-a,c-a),n=simd_length_squared(cross)>0 ? simd_normalize(cross):SIMD3(0,1,0)
                        normals.append(contentsOf:Array(repeating:SCNVector3(n.x,n.y,n.z),count:3))
                    }
                    sources.append(SCNGeometrySource(normals:normals))
                }
                if part.colors.count == points.count {
                    let data=part.colors.withUnsafeBytes {Data($0)}
                    sources.append(SCNGeometrySource(data:data,semantic:.color,vectorCount:points.count,usesFloatComponents:true,componentsPerVector:4,bytesPerComponent:4,dataOffset:0,dataStride:16))
                }
                if part.textureCoordinates.count == points.count,part.textureImage != nil {
                    // Wavefront V grows upwards; UIKit image rows start at the top.
                    let coordinates=part.textureCoordinates.map {SIMD2<Float>($0.x,1-$0.y)}
                    let data=coordinates.withUnsafeBytes {Data($0)}
                    sources.append(SCNGeometrySource(data:data,semantic:.texcoord,vectorCount:points.count,usesFloatComponents:true,componentsPerVector:2,bytesPerComponent:4,dataOffset:0,dataStride:8))
                }
                let geometry=SCNGeometry(sources:sources,elements:[element]),material=SCNMaterial()
                material.lightingModel=part.lines ? .constant:.physicallyBased
                material.diffuse.contents=part.colors.isEmpty ? UIColor(red:CGFloat(part.color.x),green:CGFloat(part.color.y),blue:CGFloat(part.color.z),alpha:1):UIColor.white
                if let image=part.textureImage {
                    material.lightingModel = .lambert
                    material.specular.contents=UIColor.black
                    material.diffuse.contents=UIImage(cgImage:image)
                    material.multiply.contents=UIColor(red:CGFloat(part.color.x),green:CGFloat(part.color.y),blue:CGFloat(part.color.z),alpha:CGFloat(part.color.w))
                    material.diffuse.wrapS=part.textureClamped ? .clamp:.repeat
                    material.diffuse.wrapT=part.textureClamped ? .clamp:.repeat
                    material.diffuse.mipFilter = .linear
                }
                material.metalness.contents=0.12;material.roughness.contents=0.42;material.isDoubleSided=true
                geometry.materials=[material]
                let node=SCNNode(geometry:geometry);node.name=String(part.layer);node.categoryBitMask=part.isSupport ? 2:1;pivot.addChildNode(node);c.parts.append((node,part))
            }
            scene.rootNode.addChildNode(pivot)
            let camera=SCNNode();camera.name="camera";camera.camera=SCNCamera();camera.camera?.zNear=0.01;camera.camera?.zFar=1000
            camera.position=SCNVector3(9,7,12);camera.look(at:SCNVector3Zero);scene.rootNode.addChildNode(camera)
            let ambient=SCNNode();ambient.light=SCNLight();ambient.light?.type = .ambient;ambient.light?.intensity=450;scene.rootNode.addChildNode(ambient)
            let key=SCNNode();key.light=SCNLight();key.light?.type = .omni;key.light?.intensity=1500;key.position=SCNVector3(6,10,10);scene.rootNode.addChildNode(key)
            let rim=SCNNode();rim.light=SCNLight();rim.light?.type = .omni;rim.light?.color=UIColor(red:0.4,green:0.7,blue:1,alpha:1);rim.light?.intensity=800;rim.position=SCNVector3(-8,3,-4);scene.rootNode.addChildNode(rim)
            view.scene=scene;view.pointOfView=camera;view.defaultCameraController.target=SCNVector3Zero
            c.pivot=pivot
        }
        let recolorVertices = c.filamentColors != filamentColors || c.color == nil
        let hadOverrides = !c.filamentColors.isEmpty
        if c.color != color || c.wireframe != wireframe || c.filamentColors != filamentColors || c.highlightSupports != highlightSupports {
            c.color=color;c.wireframe=wireframe;c.filamentColors=filamentColors;c.highlightSupports=highlightSupports
            for (node,part) in c.parts {
                guard let material=node.geometry?.firstMaterial else {continue}
                if model.format == "STL" {material.diffuse.contents=UIColor(color)}
                if part.lines {
                    let base=part.color
                    let original=Color(red:Double(base.x),green:Double(base.y),blue:Double(base.z))
                    material.diffuse.contents=UIColor(part.isSupport && highlightSupports ? .orange:(part.filament.flatMap {filamentColors[$0]} ?? original))
                }
                if recolorVertices,(!filamentColors.isEmpty || hadOverrides),!part.lines,part.vertexFilaments.count==part.colors.count,!part.colors.isEmpty,let geometry=node.geometry {
                    let resolved=filamentColors.mapValues {value -> SIMD4<Float> in
                        var r:CGFloat=0,g:CGFloat=0,b:CGFloat=0,a:CGFloat=0
                        UIColor(value).getRed(&r,green:&g,blue:&b,alpha:&a)
                        return SIMD4(Float(r),Float(g),Float(b),Float(a))
                    }
                    let colours=part.colors.enumerated().map {index,original -> SIMD4<Float> in
                        resolved[part.vertexFilaments[index]] ?? original
                    }
                    let data=colours.withUnsafeBytes {Data($0)}
                    let source=SCNGeometrySource(data:data,semantic:.color,vectorCount:colours.count,usesFloatComponents:true,componentsPerVector:4,bytesPerComponent:4,dataOffset:0,dataStride:16)
                    let updated=SCNGeometry(sources:geometry.sources.filter {$0.semantic != .color}+[source],elements:geometry.elements)
                    updated.materials=geometry.materials;node.geometry=updated
                }
                material.fillMode=wireframe ? .lines:.fill
            }
        }
        if c.layer != layer || c.showSupports != showSupports {
            c.layer=layer;c.showSupports=showSupports
            for node in c.pivot?.childNodes ?? [] {node.isHidden=(Int(node.name ?? "0") ?? 0)>layer || (!showSupports && (node.categoryBitMask == 2))}
        }
        view.accessibilityValue="\(model.parts.filter {$0.isVisible(layer:layer,showSupports:showSupports)}.count) sichtbare Pfadgruppen"
        view.backgroundColor=light ? UIColor(red:0.91,green:0.93,blue:0.94,alpha:1):UIColor(red:0.035,green:0.055,blue:0.075,alpha:1)
        if c.reset != reset || c.angle != viewAngle {
            c.reset=reset;c.angle=viewAngle
            if let camera=view.scene?.rootNode.childNode(withName:"camera",recursively:false) {
                let position:SCNVector3=viewAngle == "Oben" ? SCNVector3(0,16,0.01):viewAngle == "Vorne" ? SCNVector3(0,0,16):viewAngle == "Seite" ? SCNVector3(16,0,0):SCNVector3(9,7,12)
                camera.position=position;camera.eulerAngles=SCNVector3Zero;camera.look(at:SCNVector3Zero);view.pointOfView=camera
            }
        }
    }
    final class Coordinator {
        var identity="",color:Color?,wireframe=false,layer = -1,reset = -1,angle=""
        var showSupports=true
        var filamentColors:[Int:Color]=[:]
        var highlightSupports=true
        var pivot:SCNNode?
        var parts:[(SCNNode,MeshPart)]=[]
    }
}
