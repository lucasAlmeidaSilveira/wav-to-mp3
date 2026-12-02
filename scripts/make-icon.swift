// Desenha o ícone do app (PNG 1024×1024) seguindo o grid de ícones do macOS:
// forma "squircle" de 824 px centralizada, com sombra. Uso: swift make-icon.swift saida.png
import AppKit

let canvas: CGFloat = 1024
let output = URL(fileURLWithPath: CommandLine.arguments[1])

let rep = NSBitmapImageRep(
    bitmapDataPlanes: nil, pixelsWide: Int(canvas), pixelsHigh: Int(canvas), bitsPerSample: 8,
    samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
let ctx = NSGraphicsContext.current!.cgContext

/// Superelipse (|x|^n + |y|^n = 1), próxima da forma dos ícones da Apple.
func squircle(in rect: CGRect, exponent n: CGFloat = 5) -> CGPath {
    let path = CGMutablePath()
    let steps = 720
    for i in 0...steps {
        let t = CGFloat(i) / CGFloat(steps) * 2 * .pi
        let c = cos(t), s = sin(t)
        let x = rect.midX + rect.width / 2 * (c < 0 ? -1 : 1) * pow(abs(c), 2 / n)
        let y = rect.midY + rect.height / 2 * (s < 0 ? -1 : 1) * pow(abs(s), 2 / n)
        i == 0 ? path.move(to: CGPoint(x: x, y: y)) : path.addLine(to: CGPoint(x: x, y: y))
    }
    path.closeSubpath()
    return path
}

func rgb(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(red: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
}

let tile = CGRect(x: 100, y: 100, width: 824, height: 824)
let shape = squircle(in: tile)

// Sombra da peça
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -10), blur: 24, color: rgb(0x000000, 0.35))
ctx.addPath(shape)
ctx.setFillColor(rgb(0x4F6FE6))
ctx.fillPath()
ctx.restoreGState()

// Fundo: gradiente azul (as cores de destaque da versão web)
ctx.saveGState()
ctx.addPath(shape)
ctx.clip()
let background = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                            colors: [rgb(0x86AEFF), rgb(0x5B8CFF), rgb(0x3F5FD9)] as CFArray,
                            locations: [0, 0.5, 1])!
ctx.drawLinearGradient(background, start: CGPoint(x: 512, y: tile.maxY), end: CGPoint(x: 512, y: tile.minY), options: [])
// brilho suave no topo
let shine = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                       colors: [rgb(0xFFFFFF, 0.22), rgb(0xFFFFFF, 0)] as CFArray, locations: [0, 1])!
ctx.drawRadialGradient(shine, startCenter: CGPoint(x: 512, y: 980), startRadius: 0,
                       endCenter: CGPoint(x: 512, y: 980), endRadius: 560, options: [])
ctx.restoreGState()

// Ondas sonoras: barras arredondadas brancas
let heights: [CGFloat] = [0.26, 0.5, 0.8, 0.56, 1.0, 0.66, 0.86, 0.46, 0.24]
let barWidth: CGFloat = 42, gap: CGFloat = 26, maxHeight: CGFloat = 330, centerY: CGFloat = 590
let totalWidth = CGFloat(heights.count) * barWidth + CGFloat(heights.count - 1) * gap
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -6), blur: 14, color: rgb(0x1A2A80, 0.35))
ctx.setFillColor(rgb(0xFFFFFF))
for (i, h) in heights.enumerated() {
    let height = max(barWidth, h * maxHeight)
    let x = 512 - totalWidth / 2 + CGFloat(i) * (barWidth + gap)
    let bar = CGRect(x: x, y: centerY - height / 2, width: barWidth, height: height)
    ctx.addPath(CGPath(roundedRect: bar, cornerWidth: barWidth / 2, cornerHeight: barWidth / 2, transform: nil))
}
ctx.fillPath()
ctx.restoreGState()

// "MP3"
let font = NSFont.systemFont(ofSize: 168, weight: .heavy)
let rounded = font.fontDescriptor.withDesign(.rounded).flatMap { NSFont(descriptor: $0, size: 168) } ?? font
let text = NSAttributedString(string: "MP3", attributes: [
    .font: rounded,
    .foregroundColor: NSColor.white,
    .kern: 4,
])
let textSize = text.size()
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -6), blur: 14, color: rgb(0x1A2A80, 0.35))
text.draw(at: CGPoint(x: 512 - textSize.width / 2, y: 205))
ctx.restoreGState()

NSGraphicsContext.restoreGraphicsState()
try! rep.representation(using: .png, properties: [:])!.write(to: output)
print("ícone salvo em \(output.path)")
