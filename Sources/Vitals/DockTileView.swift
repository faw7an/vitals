import AppKit

final class DockTileView: NSView {
    private var reading = DockSnapshot(degrees: nil, sensorName: nil, alert: .normal)

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        autoresizingMask = [.width, .height]
        setAccessibilityElement(true)
        setAccessibilityRole(.image)
    }

    required init?(coder: NSCoder) { nil }

    func update(_ reading: DockSnapshot) {
        self.reading = reading
        let label = reading.degrees.map {
            "\(reading.sensorName ?? "Battery temperature"), \($0) degrees Celsius"
        } ?? "Vitals"
        setAccessibilityLabel(label)
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        let side = min(bounds.width, bounds.height)
        context.saveGState()
        context.translateBy(x: bounds.midX - side / 2, y: bounds.midY - side / 2)
        context.scaleBy(x: side / 128, y: side / 128)
        Self.drawTile(reading)
        context.restoreGState()
    }

    static func appIcon() -> NSImage {
        NSImage(size: NSSize(width: 128, height: 128), flipped: false) { _ in
            drawTile(DockSnapshot(degrees: nil, sensorName: nil, alert: .normal))
            return true
        }
    }

    static func writeIconPNG(to url: URL) throws {
        let side = 1024
        guard let context = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8,
                                      bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { throw CocoaError(.fileWriteUnknown) }

        context.scaleBy(x: CGFloat(side) / 128, y: CGFloat(side) / 128)
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        drawTile(DockSnapshot(degrees: nil, sensorName: nil, alert: .normal))
        guard let image = context.makeImage(),
              let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
        else { throw CocoaError(.fileWriteUnknown) }
        try png.write(to: url)
    }

    private static func drawTile(_ reading: DockSnapshot) {
        let tint: NSColor
        switch reading.alert {
        case .normal: tint = NSColor(srgbRed: 0.36, green: 0.97, blue: 0.89, alpha: 1)
        case .warm: tint = NSColor(srgbRed: 1, green: 0.75, blue: 0.36, alpha: 1)
        case .hot: tint = NSColor(srgbRed: 1, green: 0.35, blue: 0.41, alpha: 1)
        }

        let silhouette = NSBezierPath(roundedRect: NSRect(x: 8, y: 8, width: 112, height: 112),
                                      xRadius: 28, yRadius: 28)
        NSColor.black.withAlphaComponent(0.22).setFill()
        NSBezierPath(roundedRect: NSRect(x: 8, y: 6, width: 112, height: 112),
                     xRadius: 28, yRadius: 28).fill()
        let base = NSColor(srgbRed: 0.035, green: 0.065, blue: 0.105, alpha: 1)
        NSGradient(starting: base, ending: base.blended(withFraction: 0.21, of: tint) ?? base)?
            .draw(in: silhouette, angle: 65)
        tint.withAlphaComponent(0.48).setStroke()
        silhouette.lineWidth = 1.3
        silhouette.stroke()

        let hasValue = reading.degrees != nil
        let waveform = NSBezierPath()
        let waveformOffset: CGFloat = hasValue ? 0 : -21
        for (index, point) in [(30.0, 83.0), (45, 83), (52, 95), (61, 72), (71, 101),
                               (80, 83), (98, 83)].enumerated() {
            let p = NSPoint(x: point.0, y: point.1 + waveformOffset)
            if index == 0 { waveform.move(to: p) } else { waveform.line(to: p) }
        }
        waveform.lineCapStyle = .round
        waveform.lineJoinStyle = .round
        waveform.lineWidth = hasValue ? 3 : 5
        tint.setStroke()
        waveform.stroke()

        if let degrees = reading.degrees {
            drawCentered("\(degrees)°", y: reading.sensorName == nil ? 21 : 32,
                         font: .monospacedDigitSystemFont(ofSize: reading.sensorName == nil ? 42 : 33, weight: .semibold),
                         color: .white)
            if let name = reading.sensorName {
                drawCentered(name, y: 20, font: .systemFont(ofSize: 9, weight: .semibold), color: tint)
            }
        }
    }

    private static func drawCentered(_ string: String, y: CGFloat, font: NSFont, color: NSColor) {
        let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color]
        let text = NSAttributedString(string: string, attributes: attributes)
        let width = text.size().width
        guard width > 0 else { return }
        let scale = min(1, 100 / width)
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        context.saveGState()
        context.translateBy(x: (128 - width * scale) / 2, y: y)
        context.scaleBy(x: scale, y: scale)
        text.draw(at: .zero)
        context.restoreGState()
    }
}
