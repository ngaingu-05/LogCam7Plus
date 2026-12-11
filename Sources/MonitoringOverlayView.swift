import UIKit
import CoreVideo

struct MonitoringMetrics {
    var histogram = Array(repeating: 0, count: 32)
    var zebraCells = Set<Int>()
    var focusPoints: [(CGPoint, CGFloat)] = []
}

final class MonitoringOverlayView: UIView {
    var showsHistogram = true { didSet { setNeedsDisplay() } }
    var showsGrid = true { didSet { setNeedsDisplay() } }
    var showsZebras = false { didSet { setNeedsDisplay() } }
    var showsFocusPeaking = false { didSet { setNeedsDisplay() } }
    private var metrics = MonitoringMetrics()
    private let analysisQueue = DispatchQueue(label: "com.custom.logcam7plus.monitoring", qos: .userInteractive)

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        backgroundColor = .clear
        contentMode = .redraw
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func analyze(_ pixelBuffer: CVPixelBuffer) {
        CVPixelBufferLockBaseAddress(pixelBuffer, .readOnly)
        guard let base = CVPixelBufferGetBaseAddressOfPlane(pixelBuffer, 0) else {
            CVPixelBufferUnlockBaseAddress(pixelBuffer, .readOnly)
            return
        }
        let width = CVPixelBufferGetWidthOfPlane(pixelBuffer, 0)
        let height = CVPixelBufferGetHeightOfPlane(pixelBuffer, 0)
        let bytesPerRow = CVPixelBufferGetBytesPerRowOfPlane(pixelBuffer, 0)
        let step = max(4, min(width, height) / 160)
        var samples: [(x: Int, y: Int, value: UInt8)] = []
        samples.reserveCapacity((width / step + 1) * (height / step + 1))
        let bytes = base.assumingMemoryBound(to: UInt8.self)
        for y in stride(from: 0, to: height, by: step) {
            for x in stride(from: 0, to: width, by: step) {
                samples.append((x, y, bytes[y * bytesPerRow + x]))
            }
        }
        CVPixelBufferUnlockBaseAddress(pixelBuffer, .readOnly)
        analysisQueue.async { [weak self] in
            guard let self else { return }
            var result = MonitoringMetrics()
            var edgeCandidates: [(CGPoint, CGFloat)] = []
            var previous: UInt8 = 0
            for sample in samples {
                let normalized = Float(sample.value) / 255
                result.histogram[min(31, Int(normalized * 32))] += 1
                let cellX = min(15, (sample.x * 16) / max(width, 1))
                let cellY = min(8, (sample.y * 9) / max(height, 1))
                if normalized >= 0.95 { result.zebraCells.insert(cellY * 16 + cellX) }
                if self.showsFocusPeaking {
                    let edge = abs(Int(sample.value) - Int(previous))
                    if edge > 28 {
                        edgeCandidates.append((CGPoint(x: CGFloat(sample.x) / CGFloat(width), y: CGFloat(sample.y) / CGFloat(height)), CGFloat(edge) / 255))
                    }
                }
                previous = sample.value
            }
            result.focusPoints = Array(edgeCandidates.prefix(180))
            DispatchQueue.main.async { [weak self] in
                self?.metrics = result
                self?.setNeedsDisplay()
            }
        }
    }

    override func draw(_ rect: CGRect) {
        guard let context = UIGraphicsGetCurrentContext() else { return }
        if showsGrid { drawGrid(in: context, rect: rect) }
        if showsZebras { drawZebras(in: context, rect: rect) }
        if showsFocusPeaking { drawFocus(in: context, rect: rect) }
        if showsHistogram { drawHistogram(in: context, rect: rect) }
    }

    private func drawGrid(in context: CGContext, rect: CGRect) {
        context.setStrokeColor(UIColor.white.withAlphaComponent(0.36).cgColor)
        context.setLineWidth(1)
        for fraction in [1.0 / 3.0, 2.0 / 3.0] {
            let x = rect.minX + rect.width * fraction
            let y = rect.minY + rect.height * fraction
            context.move(to: CGPoint(x: x, y: rect.minY)); context.addLine(to: CGPoint(x: x, y: rect.maxY))
            context.move(to: CGPoint(x: rect.minX, y: y)); context.addLine(to: CGPoint(x: rect.maxX, y: y))
        }
        context.strokePath()
    }

    private func drawZebras(in context: CGContext, rect: CGRect) {
        context.saveGState()
        context.setStrokeColor(UIColor.systemYellow.withAlphaComponent(0.8).cgColor)
        context.setLineWidth(1)
        for cell in metrics.zebraCells {
            let x = cell % 16
            let y = cell / 16
            let cellRect = CGRect(x: rect.minX + CGFloat(x) * rect.width / 16,
                                  y: rect.minY + CGFloat(y) * rect.height / 9,
                                  width: rect.width / 16 + 1, height: rect.height / 9 + 1)
            context.addRect(cellRect)
            context.clip()
            for offset in stride(from: -rect.height, through: rect.width, by: 8) {
                context.move(to: CGPoint(x: cellRect.minX + offset, y: cellRect.maxY))
                context.addLine(to: CGPoint(x: cellRect.minX + offset + cellRect.height, y: cellRect.minY))
            }
            context.strokePath()
            context.restoreGState()
            context.saveGState()
            context.setStrokeColor(UIColor.systemYellow.withAlphaComponent(0.8).cgColor)
            context.setLineWidth(1)
        }
        context.restoreGState()
    }

    private func drawFocus(in context: CGContext, rect: CGRect) {
        context.setFillColor(UIColor.systemGreen.withAlphaComponent(0.8).cgColor)
        for (point, strength) in metrics.focusPoints {
            let size = 1.5 + strength * 2
            context.fill(CGRect(x: rect.minX + point.x * rect.width - size / 2,
                                y: rect.minY + point.y * rect.height - size / 2,
                                width: size, height: size))
        }
    }

    private func drawHistogram(in context: CGContext, rect: CGRect) {
        let histogramRect = CGRect(x: rect.minX + 14, y: rect.minY + 58, width: 124, height: 74)
        context.setFillColor(UIColor.black.withAlphaComponent(0.55).cgColor)
        context.fill(histogramRect.insetBy(dx: -6, dy: -6))
        let maximum = max(metrics.histogram.max() ?? 1, 1)
        context.setFillColor(UIColor.white.withAlphaComponent(0.78).cgColor)
        let barWidth = histogramRect.width / CGFloat(metrics.histogram.count)
        for (index, count) in metrics.histogram.enumerated() {
            let height = histogramRect.height * CGFloat(count) / CGFloat(maximum)
            context.fill(CGRect(x: histogramRect.minX + CGFloat(index) * barWidth,
                                y: histogramRect.maxY - height,
                                width: max(1, barWidth - 1), height: height))
        }
    }
}
