import Cocoa

let iconsetPath = "AppIcon.iconset"
try? FileManager.default.removeItem(atPath: iconsetPath)
try FileManager.default.createDirectory(atPath: iconsetPath, withIntermediateDirectories: true)

func renderIcon(px: Int) -> NSImage {
    let s = CGFloat(px)
    let img = NSImage(size: NSSize(width: s, height: s))
    img.lockFocus()

    guard let ctx = NSGraphicsContext.current?.cgContext else {
        img.unlockFocus()
        return img
    }

    let cs = CGColorSpaceCreateDeviceRGB()

    // 1. macOS 표준 Squircle 배경 (딥 인디고-네이비 그라데이션)
    let margin = s * 0.098
    let rect = CGRect(x: margin, y: margin, width: s - margin * 2, height: s - margin * 2)
    let radius = s * 0.225
    let squircle = CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)

    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -s * 0.02), blur: s * 0.04, color: NSColor.black.withAlphaComponent(0.45).cgColor)
    ctx.addPath(squircle)
    ctx.setFillColor(NSColor(red: 0.07, green: 0.10, blue: 0.18, alpha: 1.0).cgColor)
    ctx.fillPath()
    ctx.restoreGState()

    ctx.saveGState()
    ctx.addPath(squircle)
    ctx.clip()

    let bgColors = [
        NSColor(red: 0.13, green: 0.18, blue: 0.30, alpha: 1.0).cgColor,
        NSColor(red: 0.06, green: 0.08, blue: 0.14, alpha: 1.0).cgColor
    ] as CFArray
    if let bgGrad = CGGradient(colorsSpace: cs, colors: bgColors, locations: [0.0, 1.0]) {
        ctx.drawLinearGradient(bgGrad, start: CGPoint(x: s * 0.5, y: s), end: CGPoint(x: s * 0.5, y: 0), options: [])
    }

    // 외부 테두리 하이라이트
    ctx.addPath(squircle)
    ctx.setStrokeColor(NSColor.white.withAlphaComponent(0.18).cgColor)
    ctx.setLineWidth(max(1.5, s * 0.008))
    ctx.strokePath()

    // 2. PAD 하드웨어 본체 (부드러운 스퀴클 형태의 컨트롤 패드 디바이스)
    let padSize = s * 0.65
    let padOrigin = CGPoint(x: (s - padSize) / 2, y: (s - padSize) / 2 + s * 0.01)
    let padRect = CGRect(origin: padOrigin, size: CGSize(width: padSize, height: padSize))
    let padRadius = padSize * 0.20
    let padPath = CGPath(roundedRect: padRect, cornerWidth: padRadius, cornerHeight: padRadius, transform: nil)

    // PAD 본체 그림자 & 입체 베젤
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -s * 0.015), blur: s * 0.035, color: NSColor.black.withAlphaComponent(0.55).cgColor)
    ctx.addPath(padPath)
    ctx.setFillColor(NSColor(red: 0.12, green: 0.14, blue: 0.20, alpha: 1.0).cgColor)
    ctx.fillPath()
    ctx.restoreGState()

    ctx.saveGState()
    ctx.addPath(padPath)
    ctx.clip()

    // PAD 메탈릭 프레임 그라데이션
    let padFrameColors = [
        NSColor(red: 0.26, green: 0.30, blue: 0.42, alpha: 1.0).cgColor,
        NSColor(red: 0.09, green: 0.11, blue: 0.16, alpha: 1.0).cgColor
    ] as CFArray
    if let padFrameGrad = CGGradient(colorsSpace: cs, colors: padFrameColors, locations: [0.0, 1.0]) {
        ctx.drawLinearGradient(padFrameGrad, start: CGPoint(x: padOrigin.x, y: padOrigin.y + padSize), end: CGPoint(x: padOrigin.x, y: padOrigin.y), options: [])
    }

    // PAD 내부 어두운 스크린/패드 면 (Inner Plate)
    let innerMargin = padSize * 0.08
    let innerRect = padRect.insetBy(dx: innerMargin, dy: innerMargin)
    let innerRadius = padRadius * 0.75
    let innerPath = CGPath(roundedRect: innerRect, cornerWidth: innerRadius, cornerHeight: innerRadius, transform: nil)

    ctx.addPath(innerPath)
    ctx.setFillColor(NSColor(red: 0.07, green: 0.08, blue: 0.13, alpha: 1.0).cgColor)
    ctx.fillPath()

    // 패드 디테일: 미세한 격자망 (Pad Grid / Matrix)
    ctx.setStrokeColor(NSColor(red: 0.35, green: 0.55, blue: 0.85, alpha: 0.12).cgColor)
    ctx.setLineWidth(max(1.0, s * 0.003))
    let gridCount = 4
    let stepX = innerRect.width / CGFloat(gridCount + 1)
    let stepY = innerRect.height / CGFloat(gridCount + 1)
    for i in 1...gridCount {
        // 수직선
        ctx.move(to: CGPoint(x: innerRect.minX + CGFloat(i) * stepX, y: innerRect.minY))
        ctx.addLine(to: CGPoint(x: innerRect.minX + CGFloat(i) * stepX, y: innerRect.maxY))
        // 수평선
        ctx.move(to: CGPoint(x: innerRect.minX, y: innerRect.minY + CGFloat(i) * stepY))
        ctx.addLine(to: CGPoint(x: innerRect.maxX, y: innerRect.minY + CGFloat(i) * stepY))
    }
    ctx.strokePath()

    // 패드 상/하단 LED 인디케이터 바
    let ledW = innerRect.width * 0.18
    let ledH = max(2.5, innerRect.height * 0.035)
    let ledYTop = innerRect.maxY - innerRect.height * 0.12
    let ledYBot = innerRect.minY + innerRect.height * 0.10

    // 상단 Cyan LED
    let ledTopPath = CGPath(roundedRect: CGRect(x: innerRect.midX - ledW / 2, y: ledYTop, width: ledW, height: ledH), cornerWidth: ledH/2, cornerHeight: ledH/2, transform: nil)
    ctx.addPath(ledTopPath)
    ctx.setFillColor(NSColor(red: 0.28, green: 0.82, blue: 1.0, alpha: 0.85).cgColor)
    ctx.fillPath()

    // 하단 Purple LED
    let ledBotPath = CGPath(roundedRect: CGRect(x: innerRect.midX - ledW / 2, y: ledYBot, width: ledW, height: ledH), cornerWidth: ledH/2, cornerHeight: ledH/2, transform: nil)
    ctx.addPath(ledBotPath)
    ctx.setFillColor(NSColor(red: 0.65, green: 0.35, blue: 1.0, alpha: 0.85).cgColor)
    ctx.fillPath()

    // 3. 중앙 "MLX" 텍스트 디스플레이 패널 (Glass Display)
    let dispW = innerRect.width * 0.72
    let dispH = innerRect.height * 0.42
    let dispRect = CGRect(x: innerRect.midX - dispW / 2, y: innerRect.midY - dispH / 2, width: dispW, height: dispH)
    let dispRadius = dispH * 0.22
    let dispPath = CGPath(roundedRect: dispRect, cornerWidth: dispRadius, cornerHeight: dispRadius, transform: nil)

    // 디스플레이 백글로우 & 그라데이션
    ctx.saveGState()
    ctx.setShadow(offset: .zero, blur: s * 0.025, color: NSColor(red: 0.25, green: 0.65, blue: 1.0, alpha: 0.4).cgColor)
    ctx.addPath(dispPath)
    ctx.clip()

    let dispColors = [
        NSColor(red: 0.10, green: 0.15, blue: 0.28, alpha: 0.95).cgColor,
        NSColor(red: 0.06, green: 0.09, blue: 0.18, alpha: 0.95).cgColor
    ] as CFArray
    if let dispGrad = CGGradient(colorsSpace: cs, colors: dispColors, locations: [0.0, 1.0]) {
        ctx.drawLinearGradient(dispGrad, start: CGPoint(x: dispRect.midX, y: dispRect.maxY), end: CGPoint(x: dispRect.midX, y: dispRect.minY), options: [])
    }

    // 디스플레이 내부 하이라이트 글래스 테두리
    ctx.addPath(dispPath)
    ctx.setStrokeColor(NSColor(red: 0.45, green: 0.80, blue: 1.0, alpha: 0.4).cgColor)
    ctx.setLineWidth(max(1.0, s * 0.005))
    ctx.strokePath()

    // "MLX" 텍스트 렌더링
    let fontSize = dispH * 0.58
    let font = NSFont.systemFont(ofSize: fontSize, weight: .bold)
    let attrs: [NSAttributedString.Key: Any] = [
        .font: font,
        .foregroundColor: NSColor.white
    ]
    let text = NSString(string: "MLX")
    let textSize = text.size(withAttributes: attrs)
    let textPoint = CGPoint(
        x: dispRect.midX - textSize.width / 2,
        y: dispRect.midY - textSize.height / 2 + dispH * 0.02
    )

    // 텍스트 소프트 글로우 효과
    ctx.saveGState()
    ctx.setShadow(offset: .zero, blur: dispH * 0.18, color: NSColor(red: 0.35, green: 0.75, blue: 1.0, alpha: 0.65).cgColor)
    text.draw(at: textPoint, withAttributes: attrs)
    ctx.restoreGState()

    // 텍스트 선명하게 덮어쓰기
    text.draw(at: textPoint, withAttributes: attrs)

    ctx.restoreGState() // 디스플레이 클리핑 해제

    // PAD 외각 메탈릭 하이라이트 베젤 링
    ctx.addPath(padPath)
    ctx.setStrokeColor(NSColor.white.withAlphaComponent(0.28).cgColor)
    ctx.setLineWidth(max(1.5, s * 0.007))
    ctx.strokePath()

    ctx.restoreGState() // 스퀴클 클리핑 해제

    img.unlockFocus()
    return img
}

let specs: [(String, Int)] = [
    ("icon_16x16.png", 16),
    ("icon_16x16@2x.png", 32),
    ("icon_32x32.png", 32),
    ("icon_32x32@2x.png", 64),
    ("icon_128x128.png", 128),
    ("icon_128x128@2x.png", 256),
    ("icon_256x256.png", 256),
    ("icon_256x256@2x.png", 512),
    ("icon_512x512.png", 512),
    ("icon_512x512@2x.png", 1024)
]

for (filename, px) in specs {
    let image = renderIcon(px: px)
    if let tiff = image.tiffRepresentation,
       let bitmap = NSBitmapImageRep(data: tiff),
       let png = bitmap.representation(using: .png, properties: [:]) {
        try png.write(to: URL(fileURLWithPath: "\(iconsetPath)/\(filename)"))
    }
}

print("✅ PAD + MLX 융합 디자인 AppIcon.iconset 생성 완료")
