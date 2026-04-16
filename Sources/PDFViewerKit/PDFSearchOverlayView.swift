//
//  PDFSearchOverlayView.swift
//  PDFViewerKit
//
//  Created by muhammad.wajahat on 16/04/2026.
//

import UIKit
import PDFKit

final class PDFSearchOverlayView: UIView {
    private struct Highlight {
        let rect: CGRect
        let isPrimary: Bool
    }

    private var highlights: [Highlight] = []
    private var pendingSelections: [PDFSelection] = []
    private var pendingHighlighted: PDFSelection?
    private var pendingPage: PDFPage?

    override func draw(_ rect: CGRect) {
        guard let ctx = UIGraphicsGetCurrentContext() else { return }
        for h in highlights {
            (h.isPrimary
                ? UIColor.systemOrange.withAlphaComponent(0.55)
                : UIColor.systemYellow.withAlphaComponent(0.35)
            ).setFill()
            ctx.fill(h.rect)
        }
    }

    func setSelections(
        _ selections: [PDFSelection],
        highlighted: PDFSelection?,
        page: PDFPage?,
        containerSize: CGSize
    ) {
        pendingSelections = selections
        pendingHighlighted = highlighted
        pendingPage = page
        rebuild(containerSize: containerSize)
        setNeedsDisplay()
    }

    func updateLayout(containerSize: CGSize, page: PDFPage?) {
        if let page { pendingPage = page }
        rebuild(containerSize: containerSize)
        setNeedsDisplay()
    }

    private func rebuild(containerSize: CGSize) {
        guard let page = pendingPage, containerSize.width > 0, containerSize.height > 0 else {
            highlights = []
            return
        }
        let pageBounds = page.bounds(for: .mediaBox)
        guard pageBounds.width > 0, pageBounds.height > 0 else {
            highlights = []
            return
        }

        let fitScale = min(containerSize.width / pageBounds.width, containerSize.height / pageBounds.height)
        let renderW = pageBounds.width * fitScale
        let renderH = pageBounds.height * fitScale
        let ox = (containerSize.width - renderW) / 2
        let oy = (containerSize.height - renderH) / 2

        highlights = pendingSelections.map { sel in
            let pdfR = sel.bounds(for: page)
            let viewR = CGRect(
                x: (pdfR.minX - pageBounds.minX) * fitScale + ox,
                y: (pageBounds.maxY - pdfR.maxY) * fitScale + oy,
                width: pdfR.width * fitScale,
                height: pdfR.height * fitScale
            )
            return Highlight(rect: viewR, isPrimary: sel === pendingHighlighted)
        }
    }
}

