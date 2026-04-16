//
//  PDFPageContentViewController.swift
//  PDFViewerKit
//
//  Created by muhammad.wajahat on 16/04/2026.
//

import UIKit
import PDFKit

final class PDFPageContentViewController: UIViewController, UIScrollViewDelegate {
    enum InteractionMode {
        case tapToFocus
        case zoomAndPanInCell
        case zoomAndPanFocused
    }

    private(set) var pageIndex: Int
    private var configuredPageIndex: Int = -1
    private var pdfPage: PDFPage?
    private var documentURL: URL?
    private var scrollView: UIScrollView!
    private var contentView: UIView!
    private var imageView: UIImageView!
    private var overlayView: PDFSearchOverlayView!

    private var renderTask: Task<Void, Never>?
    private var lastContainerSize: CGSize = .zero
    private weak var imageCache: NSCache<NSNumber, UIImage>?
    private var renderingSuspended = false
    private var pendingCachedImage: UIImage?

    var onSingleTap: ((Int) -> Void)?
    private var interactionMode: InteractionMode = .tapToFocus
    private var singleTapRecognizer: UITapGestureRecognizer?
    private var doubleTapRecognizer: UITapGestureRecognizer?

    private var pendingSelections: [PDFSelection] = []
    private var pendingHighlighted: PDFSelection?

    init(pdfPage: PDFPage?, documentURL: URL?, pageIndex: Int) {
        self.pdfPage = pdfPage
        self.documentURL = documentURL
        self.pageIndex = pageIndex
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground

        scrollView = UIScrollView()
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.backgroundColor = .systemBackground
        scrollView.delegate = self
        scrollView.minimumZoomScale = 1
        scrollView.maximumZoomScale = 4
        scrollView.zoomScale = 1
        scrollView.bounces = true
        scrollView.bouncesZoom = false
        scrollView.alwaysBounceVertical = false
        scrollView.alwaysBounceHorizontal = false
        scrollView.showsVerticalScrollIndicator = false
        scrollView.showsHorizontalScrollIndicator = false
        scrollView.delaysContentTouches = false

        contentView = UIView()
        contentView.backgroundColor = .systemBackground

        imageView = UIImageView()
        imageView.contentMode = .scaleAspectFit
        imageView.backgroundColor = .systemBackground
        if let pendingCachedImage {
            imageView.image = pendingCachedImage
            self.pendingCachedImage = nil
        }

        overlayView = PDFSearchOverlayView()
        overlayView.isUserInteractionEnabled = false
        overlayView.backgroundColor = .clear

        view.addSubview(scrollView)
        NSLayoutConstraint.activate([
            scrollView.topAnchor.constraint(equalTo: view.topAnchor),
            scrollView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            scrollView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: view.trailingAnchor)
        ])

        scrollView.addSubview(contentView)
        contentView.addSubview(imageView)
        contentView.addSubview(overlayView)

        let doubleTap = UITapGestureRecognizer(target: self, action: #selector(handleDoubleTap(_:)))
        doubleTap.numberOfTapsRequired = 2
        doubleTap.cancelsTouchesInView = false
        scrollView.addGestureRecognizer(doubleTap)
        doubleTapRecognizer = doubleTap

        let singleTap = UITapGestureRecognizer(target: self, action: #selector(handleSingleTap(_:)))
        singleTap.numberOfTapsRequired = 1
        singleTap.cancelsTouchesInView = false
        singleTap.require(toFail: doubleTap)
        scrollView.addGestureRecognizer(singleTap)
        singleTapRecognizer = singleTap

        applyInteractionMode()

        overlayView.setSelections(
            pendingSelections,
            highlighted: pendingHighlighted,
            page: pdfPage,
            containerSize: lastContainerSize
        )
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let size = scrollView.bounds.size
        guard size.width > 0, size.height > 0, size != lastContainerSize else { return }
        lastContainerSize = size
        layoutForCurrentPage(containerSize: size)
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        renderTask?.cancel()
        renderTask = nil
    }

    func prepareForReuse() {
        renderTask?.cancel()
        renderTask = nil
        imageView?.image = nil
        scrollView?.zoomScale = 1
        scrollView?.contentOffset = .zero
        pendingSelections = []
        pendingHighlighted = nil
        if isViewLoaded {
            overlayView.setSelections([], highlighted: nil, page: pdfPage, containerSize: lastContainerSize)
        }
    }

    func update(pdfPage: PDFPage?, documentURL: URL?, pageIndex: Int) {
        let pageChanged = configuredPageIndex != pageIndex
        configuredPageIndex = pageIndex
        self.pageIndex = pageIndex
        self.pdfPage = pdfPage
        self.documentURL = documentURL

        renderTask?.cancel()
        renderTask = nil
        pendingSelections = []
        pendingHighlighted = nil

        if let cached = imageCache?.object(forKey: NSNumber(value: pageIndex)) {
            if isViewLoaded {
                imageView?.image = cached
            } else {
                pendingCachedImage = cached
            }
        }

        if isViewLoaded {
            overlayView.setSelections([], highlighted: nil, page: pdfPage, containerSize: lastContainerSize)
            overlayView.updateLayout(containerSize: contentView?.bounds.size ?? lastContainerSize, page: pdfPage)
            if lastContainerSize.width > 0, lastContainerSize.height > 0 {
                if pageChanged {
                    scrollView.zoomScale = scrollView.minimumZoomScale
                    scrollView.contentOffset = .zero
                }
                layoutForCurrentPage(containerSize: lastContainerSize)
            } else {
                view.setNeedsLayout()
            }
        }
    }

    func update(pdfPage: PDFPage?, documentURL: URL?, pageIndex: Int, imageCache: NSCache<NSNumber, UIImage>) {
        self.imageCache = imageCache
        update(pdfPage: pdfPage, documentURL: documentURL, pageIndex: pageIndex)
    }

    func setInteractionMode(_ mode: InteractionMode) {
        guard interactionMode != mode else { return }
        interactionMode = mode
        if isViewLoaded { applyInteractionMode() }
    }

    private func applyInteractionMode() {
        switch interactionMode {
        case .tapToFocus:
            scrollView.isScrollEnabled = false
            scrollView.minimumZoomScale = 1
            scrollView.maximumZoomScale = 1
            scrollView.zoomScale = 1
            doubleTapRecognizer?.isEnabled = false
            singleTapRecognizer?.isEnabled = true

        case .zoomAndPanInCell, .zoomAndPanFocused:
            scrollView.isScrollEnabled = true
            scrollView.minimumZoomScale = 1
            scrollView.maximumZoomScale = 4
            doubleTapRecognizer?.isEnabled = true
            singleTapRecognizer?.isEnabled = false
        }
    }

    private func renderPage(in containerSize: CGSize) {
        renderTask?.cancel()
        guard !renderingSuspended else { return }
        if let url = documentURL {
            renderWithURL(url, containerSize: containerSize)
        } else if let pdfPage {
            renderWithPDFPage(pdfPage, containerSize: containerSize)
        }
    }

    private func layoutForCurrentPage(containerSize: CGSize) {
        let pageBounds: CGRect = {
            if let p = pdfPage { return p.bounds(for: .mediaBox) }
            return CGRect(x: 0, y: 0, width: 612, height: 792)
        }()

        let aspect = (pageBounds.width > 0) ? (pageBounds.height / pageBounds.width) : (CGFloat(4) / CGFloat(3))
        let width = containerSize.width
        let height = max(1, width * aspect)

        contentView.frame = CGRect(x: 0, y: 0, width: width, height: height)
        imageView.frame = contentView.bounds
        overlayView.frame = contentView.bounds

        scrollView.contentSize = contentView.bounds.size
        recenterIfNeeded()

        renderPage(in: contentView.bounds.size)
        overlayView.updateLayout(containerSize: contentView.bounds.size, page: pdfPage)
    }

    private func recenterIfNeeded() {
        let boundsSize = scrollView.bounds.size
        let contentSize = scrollView.contentSize
        let horizontalInset = max(0, (boundsSize.width - contentSize.width) / 2)
        let verticalInset = max(0, (boundsSize.height - contentSize.height) / 2)
        scrollView.contentInset = UIEdgeInsets(
            top: verticalInset,
            left: horizontalInset,
            bottom: verticalInset,
            right: horizontalInset
        )
    }

    func viewForZooming(in scrollView: UIScrollView) -> UIView? { contentView }

    func scrollViewDidZoom(_ scrollView: UIScrollView) {
        let minScale = scrollView.minimumZoomScale
        if scrollView.zoomScale < minScale { scrollView.zoomScale = minScale }
        recenterIfNeeded()
    }

    func scrollViewDidEndZooming(_ scrollView: UIScrollView, with view: UIView?, atScale scale: CGFloat) {
        let minScale = scrollView.minimumZoomScale
        let epsilon: CGFloat = 0.02
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            let endedScale = min(scrollView.zoomScale, scale)
            if endedScale <= minScale * (1 + epsilon) {
                scrollView.zoomScale = minScale
                scrollView.setZoomScale(minScale, animated: true)
            }
            self.recenterIfNeeded()
            if scrollView.zoomScale <= minScale * (1 + epsilon) {
                let maxOffsetY = max(0, scrollView.contentSize.height - scrollView.bounds.height)
                let targetY: CGFloat = (maxOffsetY > 0) ? 0 : -scrollView.contentInset.top
                let targetX: CGFloat = -scrollView.contentInset.left
                scrollView.setContentOffset(CGPoint(x: targetX, y: targetY), animated: true)
            }
        }
    }

    func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool) {
        if !decelerate {
            UIView.animate(withDuration: 0.2) { [weak self] in self?.recenterIfNeeded() }
        }
    }

    @objc private func handleDoubleTap(_ recognizer: UITapGestureRecognizer) {
        let minScale = scrollView.minimumZoomScale
        let maxScale = scrollView.maximumZoomScale
        let current = scrollView.zoomScale

        if current > minScale * 1.05 {
            scrollView.setZoomScale(minScale, animated: true)
            DispatchQueue.main.async { [weak self] in self?.recenterIfNeeded() }
            return
        }

        let targetScale = min(maxScale, max(minScale * 2, 2))
        let pointInContent = recognizer.location(in: contentView)
        let size = scrollView.bounds.size
        let w = size.width / targetScale
        let h = size.height / targetScale
        let rect = CGRect(x: pointInContent.x - (w / 2), y: pointInContent.y - (h / 2), width: w, height: h)
        scrollView.zoom(to: rect, animated: true)
    }

    @objc private func handleSingleTap(_ recognizer: UITapGestureRecognizer) {
        onSingleTap?(pageIndex)
    }

    private func renderWithURL(_ url: URL, containerSize: CGSize) {
        let capturedPageIndex = pageIndex
        let capturedIndex = capturedPageIndex + 1
        let capturedURL = url
        let scale = UIScreen.main.scale
        let cacheKey = NSNumber(value: capturedPageIndex)
        let cache = imageCache

        renderTask = Task.detached(priority: .userInitiated) { [weak self] in
            guard !Task.isCancelled else { return }
            guard let cgDoc = CGPDFDocument(capturedURL as CFURL),
                  let page = cgDoc.page(at: capturedIndex) else { return }

            let mediaBox = page.getBoxRect(.mediaBox)
            guard mediaBox.width > 0, mediaBox.height > 0 else { return }

            let fitScale = min(containerSize.width / mediaBox.width, containerSize.height / mediaBox.height)
            let pixelSize = CGSize(
                width: ceil(mediaBox.width * fitScale * scale),
                height: ceil(mediaBox.height * fitScale * scale)
            )

            guard !Task.isCancelled else { return }

            let format = UIGraphicsImageRendererFormat()
            format.scale = 1
            format.preferredRange = .standard
            let image = UIGraphicsImageRenderer(size: pixelSize, format: format).image { ctx in
                UIColor.white.setFill()
                ctx.fill(CGRect(origin: .zero, size: pixelSize))
                let cgCtx = ctx.cgContext
                cgCtx.saveGState()
                cgCtx.translateBy(x: 0, y: pixelSize.height)
                cgCtx.scaleBy(x: fitScale * scale, y: -(fitScale * scale))
                cgCtx.translateBy(x: -mediaBox.origin.x, y: -mediaBox.origin.y)
                cgCtx.drawPDFPage(page)
                cgCtx.restoreGState()
            }

            guard !Task.isCancelled else { return }
            let cost = Int(min(Double(Int.max), Double(pixelSize.width * pixelSize.height * 4)))
            cache?.setObject(image, forKey: cacheKey, cost: cost)
            await MainActor.run { [weak self] in self?.imageView.image = image }
        }
    }

    private func renderWithPDFPage(_ pdfPage: PDFPage, containerSize: CGSize) {
        let pageBounds = pdfPage.bounds(for: .mediaBox)
        guard pageBounds.width > 0, pageBounds.height > 0 else { return }

        let scale = UIScreen.main.scale
        let fitScale = min(containerSize.width / pageBounds.width, containerSize.height / pageBounds.height)
        let pixelSize = CGSize(
            width: ceil(pageBounds.width * fitScale * scale),
            height: ceil(pageBounds.height * fitScale * scale)
        )
        let capturedPageIndex = pageIndex
        let captured = pdfPage
        let cacheKey = NSNumber(value: capturedPageIndex)
        let cache = imageCache

        renderTask = Task.detached(priority: .userInitiated) { [weak self] in
            guard !Task.isCancelled else { return }

            let format = UIGraphicsImageRendererFormat()
            format.scale = 1
            format.preferredRange = .standard
            let image = UIGraphicsImageRenderer(size: pixelSize, format: format).image { ctx in
                UIColor.white.setFill()
                ctx.fill(CGRect(origin: .zero, size: pixelSize))
                let cgCtx = ctx.cgContext
                cgCtx.saveGState()
                cgCtx.translateBy(x: 0, y: pixelSize.height)
                cgCtx.scaleBy(x: fitScale * scale, y: -(fitScale * scale))
                captured.draw(with: .mediaBox, to: cgCtx)
                cgCtx.restoreGState()
            }

            guard !Task.isCancelled else { return }
            let cost = Int(min(Double(Int.max), Double(pixelSize.width * pixelSize.height * 4)))
            cache?.setObject(image, forKey: cacheKey, cost: cost)
            await MainActor.run { [weak self] in self?.imageView.image = image }
        }
    }

    func setSearchSelections(_ selections: [PDFSelection], highlighted: PDFSelection?) {
        pendingSelections = selections
        pendingHighlighted = highlighted
        guard isViewLoaded else { return }
        overlayView.setSelections(selections, highlighted: highlighted, page: pdfPage, containerSize: lastContainerSize)
    }
}

extension PDFPageContentViewController {
    func setRenderingSuspended(_ suspended: Bool) {
        renderingSuspended = suspended
        if suspended {
            renderTask?.cancel()
            renderTask = nil
        }
    }

    func resumeRenderingIfNeeded() {
        guard !renderingSuspended else { return }
        guard isViewLoaded else { return }
        if lastContainerSize.width > 0, lastContainerSize.height > 0 {
            layoutForCurrentPage(containerSize: lastContainerSize)
        } else {
            view.setNeedsLayout()
        }
    }
}

