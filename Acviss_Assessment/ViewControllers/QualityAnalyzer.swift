//
//  QualityAnalyzer.swift
//  Acviss_assessment
//
//  Created by aksa nazir on 17/12/26.
//

import Accelerate
import CoreVideo

enum ScanQuality: String {
    case tooDark = "Too dark"
    case tooBright = "Too bright"
    case blurry = "Blurry"
    case ready = "Ready to capture"
}

/// Not thread safe: use from the video queue only.
final class QualityAnalyzer {
    private let side = 256
    private var small = [UInt8](repeating: 0, count: 256 * 256)

    // Starting values. Tune on a real device.
    private let minMean = 60.0
    private let maxMean = 210.0
    private let maxClippedFraction = 0.20
    private let minSharpness = 100.0

    /// `roi` is in pixel coordinates (top-left origin) and lies inside the buffer.
    func analyze(_ buffer: CVPixelBuffer, roi: CGRect) -> ScanQuality? {
        CVPixelBufferLockBaseAddress(buffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        // Plane 0 of a bi-planar YCbCr buffer is luminance.
        guard let base = CVPixelBufferGetBaseAddressOfPlane(buffer, 0) else { return nil }
        let rowBytes = CVPixelBufferGetBytesPerRowOfPlane(buffer, 0)
        let start = base + Int(roi.minY) * rowBytes + Int(roi.minX)

        // Scale to a fixed size so thresholds do not depend on the ROI's pixel size.
        let error = small.withUnsafeMutableBytes { out -> vImage_Error in
            var src = vImage_Buffer(data: start, height: vImagePixelCount(roi.height),
                                    width: vImagePixelCount(roi.width), rowBytes: rowBytes)
            var dst = vImage_Buffer(data: out.baseAddress, height: vImagePixelCount(side),
                                    width: vImagePixelCount(side), rowBytes: side)
            return vImageScale_Planar8(&src, &dst, nil, vImage_Flags(kvImageNoFlags))
        }
        guard error == kvImageNoError else { return nil }

        var total = 0, clipped = 0
        for value in small {
            total += Int(value)
            if value >= 250 { clipped += 1 }
        }
        let mean = Double(total) / Double(small.count)
        if mean < minMean { return .tooDark }
        if mean > maxMean || Double(clipped) / Double(small.count) > maxClippedFraction { return .tooBright }
        return laplacianVariance() < minSharpness ? .blurry : .ready
    }

    /// Sharp edges give a wide spread of Laplacian responses; blur flattens them.
    private func laplacianVariance() -> Double {
        var sum = 0.0, sumSquares = 0.0
        small.withUnsafeBufferPointer { p in
            for y in 1..<(side - 1) {
                for x in 1..<(side - 1) {
                    let i = y * side + x
                    let neighbours = Int(p[i - 1]) + Int(p[i + 1]) + Int(p[i - side]) + Int(p[i + side])
                    let v = Double(neighbours - 4 * Int(p[i]))
                    sum += v
                    sumSquares += v * v
                }
            }
        }
        let n = Double((side - 2) * (side - 2))
        let mean = sum / n
        return sumSquares / n - mean * mean
    }
}
