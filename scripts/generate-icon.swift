#!/usr/bin/env swift
import AppKit
import CoreGraphics

_ = NSApplication.shared

let size: CGFloat = 1024
let outputDir = "icon-variants"

func makeBitmapContext(_ s: Int) -> (NSBitmapImageRep, NSGraphicsContext) {
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: s, pixelsHigh: s,
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
        colorSpaceName: .calibratedRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    return (rep, NSGraphicsContext(bitmapImageRep: rep)!)
}

func save(_ rep: NSBitmapImageRep, _ name: String) {
    guard let png = rep.representation(using: .png, properties: [:]) else { return }
    try? png.write(to: URL(fileURLWithPath: "\(outputDir)/\(name)"))
    print("Saved \(name)")
}

func tintedSymbol(name: String, ptSize: CGFloat, weight: NSFont.Weight,
                  fg: NSColor) -> NSImage? {
    let config = NSImage.SymbolConfiguration(pointSize: ptSize, weight: weight)
    guard let sym = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
                        .withSymbolConfiguration(config) else { return nil }
    let sw = sym.size.width, sh = sym.size.height
    let maxD = max(Int(sw), Int(sh))
    let (symRep, symCtx) = makeBitmapContext(maxD)
    NSGraphicsContext.current = symCtx
    symCtx.cgContext.setFillColor(fg.cgColor)
    symCtx.cgContext.fill(CGRect(x: 0, y: 0, width: CGFloat(maxD), height: CGFloat(maxD)))
    sym.draw(in: CGRect(x: 0, y: 0, width: sw, height: sh),
             from: .zero, operation: .destinationIn, fraction: 1.0)
    let out = NSImage(size: NSSize(width: sw, height: sh))
    out.addRepresentation(symRep)
    return out
}

func generate(fg: NSColor, bg: NSColor, name: String) {
    let s = Int(size)
    let (rep, gctx) = makeBitmapContext(s)
    NSGraphicsContext.current = gctx
    let ctx = gctx.cgContext

    ctx.setFillColor(bg.cgColor)
    ctx.fill(CGRect(x: 0, y: 0, width: size, height: size))

    // ── Render "waveform" SF Symbol, shifted left ─────────────────────
    let ptSize: CGFloat = size * 0.48
    guard let wave = tintedSymbol(name: "waveform", ptSize: ptSize,
                                  weight: .regular, fg: fg) else { return }

    // Position: left-of-centre so stand fits on the right
    let waveW = wave.size.width
    let waveH = wave.size.height
    let waveX = size * 0.08                        // left padding
    let waveY = (size - waveH) / 2 + size * 0.04  // vertically centred + tiny up nudge

    NSGraphicsContext.current = gctx
    wave.draw(in: CGRect(x: waveX, y: waveY, width: waveW, height: waveH))

    // ── Mic stand: attached right of the waveform ─────────────────────
    // Estimate rightmost bar position (waveform symbol is symmetric → right edge ≈ waveX + waveW)
    let standGap: CGFloat = size * 0.030           // small gap after last bar
    let barCX = waveX + waveW + standGap           // x-centre of stand = just right of wave

    // Waveform baseline (bottom of symbol in CG y-up)
    let waveBaseline = waveY                        // bottom of bounding box

    let arcR:     CGFloat = size * 0.052
    let neckLen:  CGFloat = size * 0.060
    let baseHalf: CGFloat = arcR * 1.55
    let sw:       CGFloat = size * 0.042

    ctx.setStrokeColor(fg.cgColor)
    ctx.setLineCap(.round)
    ctx.setLineJoin(.round)
    ctx.setLineWidth(sw)

    // U bracket (opens upward = toward the bars)
    let leftFoot  = CGPoint(x: barCX - arcR, y: waveBaseline - arcR)
    let rightFoot = CGPoint(x: barCX + arcR, y: waveBaseline - arcR)
    let uBottom   = CGPoint(x: barCX,         y: waveBaseline - 2 * arcR)

    let k: CGFloat = 0.552
    let uPath = CGMutablePath()
    uPath.move(to: leftFoot)
    uPath.addCurve(to: uBottom,
                   control1: CGPoint(x: leftFoot.x,           y: leftFoot.y - arcR * k),
                   control2: CGPoint(x: uBottom.x - arcR * k, y: uBottom.y))
    uPath.addCurve(to: rightFoot,
                   control1: CGPoint(x: uBottom.x + arcR * k, y: uBottom.y),
                   control2: CGPoint(x: rightFoot.x,           y: rightFoot.y - arcR * k))
    ctx.addPath(uPath)
    ctx.strokePath()

    // Neck
    let neckBot = CGPoint(x: barCX, y: uBottom.y - neckLen)
    ctx.move(to: uBottom); ctx.addLine(to: neckBot); ctx.strokePath()

    // Base
    ctx.move(to: CGPoint(x: barCX - baseHalf, y: neckBot.y))
    ctx.addLine(to: CGPoint(x: barCX + baseHalf, y: neckBot.y))
    ctx.strokePath()

    save(rep, name)
}

let white = NSColor(white: 0.97, alpha: 1)
let black = NSColor(white: 0.09, alpha: 1)
let navy  = NSColor(red: 0.08, green: 0.18, blue: 0.36, alpha: 1)

generate(fg: black, bg: white, name: "variant1.png")
generate(fg: navy,  bg: white, name: "variant2.png")
generate(fg: white, bg: black, name: "variant3.png")

print("Done.")
