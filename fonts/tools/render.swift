// Draws text exactly as macOS will show it. Usage: render job.json
// job: {out, width, height, scale, fonts:[paths], blocks:[{font,size,text,x,y,w,line?,color?,kern?,features?}], bg}
import AppKit
import CoreText
let job = try! JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1]))) as! [String: Any]
for f in job["fonts"] as? [String] ?? [] {
    var e: Unmanaged<CFError>?
    if !CTFontManagerRegisterFontsForURL(URL(fileURLWithPath: f) as CFURL, .process, &e) { FileHandle.standardError.write("register \(f): \(e!.takeRetainedValue())\n".data(using: .utf8)!) }
}
func col(_ s: String) -> CGColor { let v = Int(s, radix: 16)!; return CGColor(srgbRed: Double(v >> 16 & 255)/255, green: Double(v >> 8 & 255)/255, blue: Double(v & 255)/255, alpha: 1) }
let sc = job["scale"] as? Double ?? 1, W = job["width"] as! Double, H = job["height"] as! Double
let ctx = CGContext(data: nil, width: Int(W*sc), height: Int(H*sc), bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
ctx.scaleBy(x: sc, y: sc)
ctx.setFillColor(col(job["bg"] as? String ?? "ffffff")); ctx.fill(CGRect(x: 0, y: 0, width: W, height: H))
for b in job["blocks"] as! [[String: Any]] {
    let size = b["size"] as! Double, name = b["font"] as! String
    if let r = b["rect"] as? String { ctx.setFillColor(col(r)); ctx.fill(CGRect(x: b["x"] as! Double, y: H - (b["y"] as! Double) - (b["h"] as! Double), width: b["w"] as! Double, height: b["h"] as! Double)); continue }
    var font: CTFont
    if name == "system" { font = NSFont.systemFont(ofSize: size) }
    else if name == "serif" { font = NSFont(descriptor: NSFont.systemFont(ofSize: size).fontDescriptor.withDesign(.serif)!, size: size)! }
    else { font = CTFontCreateWithName(name as CFString, size, nil)
        if (CTFontCopyPostScriptName(font) as String) != name { FileHandle.standardError.write("font \(name) not found\n".data(using: .utf8)!) } }
    if let fs = b["features"] as? [String: Int] {
        let arr = fs.map { [kCTFontOpenTypeFeatureTag: $0.key, kCTFontOpenTypeFeatureValue: $0.value] as [CFString: Any] }
        font = CTFontCreateCopyWithAttributes(font, size, nil, CTFontDescriptorCreateWithAttributes([kCTFontFeatureSettingsAttribute: arr] as CFDictionary))
    }
    let ps = NSMutableParagraphStyle()
    let line = b["line"] as? Double ?? size * 1.5
    ps.minimumLineHeight = line; ps.maximumLineHeight = line; ps.paragraphSpacing = b["gap"] as? Double ?? 0
    if b["center"] != nil { ps.alignment = .center }
    // A kern attribute of 0 would switch the font's own kerning off, so it is set only when asked for.
    var at: [NSAttributedString.Key: Any] = [.font: font as NSFont, .foregroundColor: NSColor(cgColor: col(b["color"] as? String ?? "1d1d1f"))!, .paragraphStyle: ps]
    if let k = b["kern"] as? Double { at[.kern] = k }
    let s = NSAttributedString(string: b["text"] as! String, attributes: at)
    let fs = CTFramesetterCreateWithAttributedString(s)
    let w = b["w"] as? Double ?? W - (b["x"] as! Double)
    let y = b["y"] as! Double, h = b["h"] as? Double ?? H - y
    CTFrameDraw(CTFramesetterCreateFrame(fs, CFRange(), CGPath(rect: CGRect(x: b["x"] as! Double, y: H - y - h, width: w, height: h), transform: nil), nil), ctx)
}
let rep = NSBitmapImageRep(cgImage: ctx.makeImage()!)
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: job["out"] as! String))
