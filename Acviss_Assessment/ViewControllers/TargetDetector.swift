//
//  TargetDetector.swift
//  Acviss_assessment
//
//  Created by aksa nazir on 17/12/26.
//

import CoreImage
import Vision

/// Finds a QR code, barcode or printed label inside the guide image.
enum TargetDetector {
    /// Returns a rect in the image's pixels (Core Image, bottom-left origin).
    static func find(in image: CIImage) -> CGRect? {
        let handler = VNImageRequestHandler(ciImage: image)
        let size = image.extent.size

        func pixels(_ box: CGRect) -> CGRect {
            let rect = VNImageRectForNormalizedRect(box, Int(size.width), Int(size.height))
            return rect.insetBy(dx: -rect.width * 0.04, dy: -rect.height * 0.04)
                .intersection(image.extent).integral.intersection(image.extent)
        }
        func largest(_ boxes: [CGRect]) -> CGRect? {
            boxes.max { $0.width * $0.height < $1.width * $1.height }
        }

        let codes = VNDetectBarcodesRequest()
        try? handler.perform([codes])
        if let box = largest((codes.results ?? []).map(\.boundingBox)) { return pixels(box) }

        // No code: accept a rectangle only if it has printed text on it.
        let rectangles = VNDetectRectanglesRequest()
        rectangles.minimumAspectRatio = 0.3
        rectangles.minimumSize = 0.25
        rectangles.minimumConfidence = 0.7
        rectangles.maximumObservations = 3
        let text = VNDetectTextRectanglesRequest()
        try? handler.perform([rectangles, text])
        let words = (text.results ?? []).map(\.boundingBox)
        let labels = (rectangles.results ?? []).map(\.boundingBox).filter { label in
            words.contains { label.contains(CGPoint(x: $0.midX, y: $0.midY)) }
        }
        return largest(labels).map(pixels)
    }
}
