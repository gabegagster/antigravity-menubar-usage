import AppKit
import Foundation

struct PillItem: Decodable {
    let frac: Double
    let label: String
    let prefix: String?
    let sep: Bool?
}

struct PillRequest: Decodable {
    let items: [PillItem]
    let stale: Bool
    let mono: Bool
    let font: String?
}

private func resolveFont(_ preset: String?) -> (font: NSFont, smooth: Bool) {
    switch preset ?? "sf-medium-13" {
    case "menubar":
        return (NSFont.menuBarFont(ofSize: 0), false)
    case "menubar-13":
        return (NSFont.menuBarFont(ofSize: 13.0), false)
    case "sf-regular-13":
        return (NSFont.monospacedDigitSystemFont(ofSize: 13.0, weight: .regular), false)
    case "sf-regular-13-smooth":
        return (NSFont.monospacedDigitSystemFont(ofSize: 13.0, weight: .regular), true)
    case "sf-regular-14":
        return (NSFont.monospacedDigitSystemFont(ofSize: 14.0, weight: .regular), false)
    case "sf-medium-13":
        return (NSFont.monospacedDigitSystemFont(ofSize: 13.0, weight: .medium), false)
    case "sf-medium-13.5":
        return (NSFont.monospacedDigitSystemFont(ofSize: 13.5, weight: .medium), false)
    case "sf-medium-14":
        return (NSFont.monospacedDigitSystemFont(ofSize: 14.0, weight: .medium), false)
    case "sf-semibold-13":
        return (NSFont.monospacedDigitSystemFont(ofSize: 13.0, weight: .semibold), false)
    case "sf-rounded-13":
        let base = NSFont.systemFont(ofSize: 13.0, weight: .medium)
        if let desc = base.fontDescriptor.withDesign(.rounded),
           let rounded = NSFont(descriptor: desc, size: 13.0) {
            return (rounded, false)
        }
        return (base, false)
    case "helvetica-13":
        let hn = NSFont(name: "HelveticaNeue", size: 13.0)
            ?? NSFont.systemFont(ofSize: 13.0, weight: .regular)
        return (hn, false)
    default:
        return (NSFont.monospacedDigitSystemFont(ofSize: 13.0, weight: .medium), false)
    }
}

private func ringColor(pct: Int, dark: Bool, mono: Bool) -> NSColor {
    if mono {
        return dark
            ? NSColor(srgbRed: 1.0, green: 1.0, blue: 1.0, alpha: 1.0)
            : NSColor(srgbRed: 0.0, green: 0.0, blue: 0.0, alpha: 1.0)
    }
    if pct <= 15 {
        return dark
            ? NSColor(srgbRed: 1.0, green: 0.333, blue: 0.290, alpha: 1.0)
            : NSColor(srgbRed: 0.851, green: 0.188, blue: 0.145, alpha: 1.0)
    }
    if pct <= 35 {
        return dark
            ? NSColor(srgbRed: 0.984, green: 0.737, blue: 0.016, alpha: 1.0)
            : NSColor(srgbRed: 0.890, green: 0.455, blue: 0.0, alpha: 1.0)
    }
    return dark
        ? NSColor(srgbRed: 0.357, green: 0.725, blue: 0.455, alpha: 1.0)
        : NSColor(srgbRed: 0.118, green: 0.557, blue: 0.243, alpha: 1.0)
}

private func renderPNG(request: PillRequest, dark: Bool) -> Data? {
    let scale: CGFloat = 2.0
    let ptH: CGFloat = 20.0
    let leftMargin: CGFloat = 1.0
    let rightMargin: CGFloat = 1.0
    let ringDiameter: CGFloat = 13.0
    let ringRadius: CGFloat = 5.5
    let lineWidth: CGFloat = 2.0
    let ringLabelGap: CGFloat = 4.0
    let prefixGap: CGFloat = 4.0
    let itemGap: CGFloat = 9.0
    let sepPad: CGFloat = 7.0
    let sepWidth: CGFloat = 1.0
    let sepHeight: CGFloat = 11.0
    let warnGap: CGFloat = 3.0

    let (font, smooth) = resolveFont(request.font)
    let isTemplate = request.mono && !dark

    let textColor: NSColor
    let prefixColor: NSColor
    let sepColor: NSColor
    let trackColor: NSColor
    if isTemplate {
        textColor = NSColor(srgbRed: 0.0, green: 0.0, blue: 0.0, alpha: 1.0)
        prefixColor = NSColor(srgbRed: 0.0, green: 0.0, blue: 0.0, alpha: 0.65)
        sepColor = NSColor(srgbRed: 0.0, green: 0.0, blue: 0.0, alpha: 0.25)
        trackColor = NSColor(srgbRed: 0.0, green: 0.0, blue: 0.0, alpha: 0.28)
    } else if dark {
        textColor = NSColor(srgbRed: 1.0, green: 1.0, blue: 1.0, alpha: 1.0)
        prefixColor = NSColor(srgbRed: 1.0, green: 1.0, blue: 1.0, alpha: 0.68)
        sepColor = NSColor(srgbRed: 1.0, green: 1.0, blue: 1.0, alpha: 0.28)
        trackColor = NSColor(srgbRed: 1.0, green: 1.0, blue: 1.0, alpha: 0.24)
    } else {
        textColor = NSColor(srgbRed: 0.0, green: 0.0, blue: 0.0, alpha: 0.88)
        prefixColor = NSColor(srgbRed: 0.0, green: 0.0, blue: 0.0, alpha: 0.58)
        sepColor = NSColor(srgbRed: 0.0, green: 0.0, blue: 0.0, alpha: 0.22)
        trackColor = NSColor(srgbRed: 0.0, green: 0.0, blue: 0.0, alpha: 0.19)
    }

    let warnColor: NSColor
    if request.mono {
        warnColor = textColor
    } else {
        warnColor = dark
            ? NSColor(srgbRed: 0.984, green: 0.737, blue: 0.016, alpha: 1.0)
            : NSColor(srgbRed: 0.890, green: 0.455, blue: 0.0, alpha: 1.0)
    }

    let warnAttrs: [NSAttributedString.Key: Any] = [
        .font: font,
        .foregroundColor: warnColor,
    ]
    let prefixAttrs: [NSAttributedString.Key: Any] = [
        .font: font,
        .foregroundColor: prefixColor,
    ]
    let textAttrs: [NSAttributedString.Key: Any] = [
        .font: font,
        .foregroundColor: textColor,
    ]

    let warnStr = NSAttributedString(string: "!", attributes: warnAttrs)
    let prefixStrs: [NSAttributedString?] = request.items.map { item in
        if let p = item.prefix, !p.isEmpty {
            return NSAttributedString(string: p, attributes: prefixAttrs)
        }
        return nil
    }
    let labelStrs = request.items.map { NSAttributedString(string: $0.label, attributes: textAttrs) }

    var ptW = leftMargin
    if request.stale {
        ptW += ceil(warnStr.size().width) + warnGap
    }
    for (idx, item) in request.items.enumerated() {
        if idx > 0 {
            if item.sep == true {
                ptW += sepPad + sepWidth + sepPad
            } else {
                ptW += itemGap
            }
        }
        if let pStr = prefixStrs[idx] {
            ptW += ceil(pStr.size().width) + prefixGap
        }
        ptW += ringDiameter
        if !item.label.isEmpty {
            ptW += ringLabelGap + ceil(labelStrs[idx].size().width)
        }
    }
    ptW += rightMargin
    ptW = max(1.0, ceil(ptW))

    let pxW = Int(ptW * scale)
    let pxH = Int(ptH * scale)

    guard let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: pxW,
        pixelsHigh: pxH,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    ) else {
        return nil
    }
    rep.size = NSSize(width: ptW, height: ptH)

    guard let ctx = NSGraphicsContext(bitmapImageRep: rep) else {
        return nil
    }

    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = ctx
    defer { NSGraphicsContext.restoreGraphicsState() }

    ctx.cgContext.setAllowsFontSmoothing(smooth)
    ctx.cgContext.setShouldSmoothFonts(smooth)
    ctx.imageInterpolation = .high
    ctx.shouldAntialias = true

    NSColor.clear.setFill()
    NSRect(x: 0, y: 0, width: ptW, height: ptH).fill()

    let originY = round(((ptH - font.capHeight) / 2.0 + font.descender) * scale) / scale
    var cursorX = leftMargin

    if request.stale {
        warnStr.draw(at: NSPoint(x: cursorX, y: originY))
        cursorX += ceil(warnStr.size().width) + warnGap
    }

    for (idx, item) in request.items.enumerated() {
        if idx > 0 {
            if item.sep == true {
                cursorX += sepPad
                sepColor.setFill()
                let sepY = (ptH - sepHeight) / 2.0
                NSRect(x: cursorX, y: sepY, width: sepWidth, height: sepHeight).fill()
                cursorX += sepWidth + sepPad
            } else {
                cursorX += itemGap
            }
        }

        if let pStr = prefixStrs[idx] {
            pStr.draw(at: NSPoint(x: cursorX, y: originY))
            cursorX += ceil(pStr.size().width) + prefixGap
        }

        let center = NSPoint(x: cursorX + (ringDiameter / 2.0), y: ptH / 2.0)
        let frac = min(1.0, max(0.0, item.frac))
        let pct = max(0, min(100, Int((frac * 100.0).rounded())))

        let ovalRect = NSRect(
            x: center.x - ringRadius,
            y: center.y - ringRadius,
            width: ringRadius * 2.0,
            height: ringRadius * 2.0
        )

        let trackPath = NSBezierPath(ovalIn: ovalRect)
        trackPath.lineWidth = lineWidth
        trackColor.setStroke()
        trackPath.stroke()

        if frac > 0.001 {
            let arcColor = ringColor(pct: pct, dark: dark, mono: request.mono)
            arcColor.setStroke()
            if frac >= 0.999 {
                let fullPath = NSBezierPath(ovalIn: ovalRect)
                fullPath.lineWidth = lineWidth
                fullPath.stroke()
            } else {
                let arcPath = NSBezierPath()
                arcPath.appendArc(
                    withCenter: center,
                    radius: ringRadius,
                    startAngle: 90.0,
                    endAngle: 90.0 - 360.0 * frac,
                    clockwise: true
                )
                arcPath.lineWidth = lineWidth
                arcPath.lineCapStyle = .round
                arcPath.stroke()
            }
        }

        cursorX += ringDiameter

        if !item.label.isEmpty {
            cursorX += ringLabelGap
            labelStrs[idx].draw(at: NSPoint(x: cursorX, y: originY))
            cursorX += ceil(labelStrs[idx].size().width)
        }
    }

    return rep.representation(using: .png, properties: [:])
}

let inputData = FileHandle.standardInput.readDataToEndOfFile()
guard
    let request = try? JSONDecoder().decode(PillRequest.self, from: inputData),
    let lightData = renderPNG(request: request, dark: false),
    let darkData = renderPNG(request: request, dark: true)
else {
    exit(1)
}

let out = "\(lightData.base64EncodedString()),\(darkData.base64EncodedString())\n"
FileHandle.standardOutput.write(Data(out.utf8))
