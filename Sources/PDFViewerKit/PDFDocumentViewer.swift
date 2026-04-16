//
//  PDFDocumentViewer.swift
//  PDFViewerKit
//
//  Created by muhammad.wajahat on 16/04/2026.
//

import SwiftUI
import PDFKit
import UIKit

/// A memory-safe, continuous PDF viewer with search highlighting, optional hero focus,
/// and pinch/double-tap zoom in the focused view.
public struct PDFDocumentViewer: View {
    public let document: PDFDocument
    @Binding public var goToPageIndex: Int?
    @Binding public var currentPageIndex: Int
    @Binding public var searchText: String
    @Binding public var searchResultsCount: Int
    @Binding public var selectedSearchResultIndex: Int
    @Binding public var isScrolling: Bool
    public var enableHeroFocus: Bool

    public init(
        document: PDFDocument,
        goToPageIndex: Binding<Int?>,
        currentPageIndex: Binding<Int>,
        searchText: Binding<String>,
        searchResultsCount: Binding<Int>,
        selectedSearchResultIndex: Binding<Int>,
        isScrolling: Binding<Bool>,
        enableHeroFocus: Bool = true
    ) {
        self.document = document
        _goToPageIndex = goToPageIndex
        _currentPageIndex = currentPageIndex
        _searchText = searchText
        _searchResultsCount = searchResultsCount
        _selectedSearchResultIndex = selectedSearchResultIndex
        _isScrolling = isScrolling
        self.enableHeroFocus = enableHeroFocus
    }

    public var body: some View {
        PDFDocumentViewerRepresentable(
            document: document,
            goToPageIndex: $goToPageIndex,
            currentPageIndex: $currentPageIndex,
            searchText: $searchText,
            searchResultsCount: $searchResultsCount,
            selectedSearchResultIndex: $selectedSearchResultIndex,
            isScrolling: $isScrolling,
            enableHeroFocus: enableHeroFocus
        )
    }
}

struct PDFDocumentViewerRepresentable: UIViewControllerRepresentable {
    let document: PDFDocument
    @Binding var goToPageIndex: Int?
    @Binding var currentPageIndex: Int
    @Binding var searchText: String
    @Binding var searchResultsCount: Int
    @Binding var selectedSearchResultIndex: Int
    @Binding var isScrolling: Bool
    var enableHeroFocus: Bool = true

    func makeUIViewController(context: Context) -> PDFContinuousViewController {
        let vc = PDFContinuousViewController(document: document)
        vc.setHeroFocusEnabled(enableHeroFocus)
        vc.onPageChanged = { index in
            context.coordinator.currentPageIndex.wrappedValue = index
        }
        vc.onScrollStateChanged = { scrolling in
            context.coordinator.isScrolling.wrappedValue = scrolling
        }
        DispatchQueue.main.async { currentPageIndex = .zero }
        return vc
    }

    func updateUIViewController(_ uiViewController: PDFContinuousViewController, context: Context) {
        if uiViewController.document !== document {
            uiViewController.setDocument(document)
            context.coordinator.setDocument(document)
        }
        uiViewController.setHeroFocusEnabled(enableHeroFocus)

        if let index = goToPageIndex, index >= .zero, index < document.pageCount {
            uiViewController.goToPage(at: index, animated: true)
            DispatchQueue.main.async { goToPageIndex = nil }
        }

        context.coordinator.updateSearch(
            pdfVC: uiViewController,
            query: searchText,
            selectedIndex: selectedSearchResultIndex,
            resultsCount: $searchResultsCount,
            selectedIndexBinding: $selectedSearchResultIndex
        )
    }

    static func dismantleUIViewController(_ uiViewController: PDFContinuousViewController, coordinator: Coordinator) {
        coordinator.teardown()
        uiViewController.teardown()
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(
            document: document,
            currentPageIndex: $currentPageIndex,
            isScrolling: $isScrolling
        )
    }
}

// MARK: - Coordinator (search logic)

extension PDFDocumentViewerRepresentable {
    final class Coordinator: NSObject {
        private var document: PDFDocument
        let currentPageIndex: Binding<Int>
        let isScrolling: Binding<Bool>
        private var lastQuery = ""
        private var selections: [PDFSelection] = []
        private var lastNavigatedIndex: Int?

        init(
            document: PDFDocument,
            currentPageIndex: Binding<Int>,
            isScrolling: Binding<Bool>
        ) {
            self.document = document
            self.currentPageIndex = currentPageIndex
            self.isScrolling = isScrolling
        }

        func setDocument(_ newDocument: PDFDocument) {
            guard document !== newDocument else { return }
            document = newDocument
            lastQuery = ""
            lastNavigatedIndex = nil
            selections.removeAll()
        }

        func teardown() {
            selections.removeAll()
            lastQuery = ""
            lastNavigatedIndex = nil
        }

        func updateSearch(
            pdfVC: PDFContinuousViewController,
            query: String,
            selectedIndex: Int,
            resultsCount: Binding<Int>,
            selectedIndexBinding: Binding<Int>
        ) {
            let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)

            if trimmed != lastQuery {
                lastQuery = trimmed
                if trimmed.isEmpty {
                    selections = []
                } else {
                    let opts: NSString.CompareOptions = [.caseInsensitive, .diacriticInsensitive]
                    selections = document.findString(trimmed, withOptions: opts)
                }
                lastNavigatedIndex = nil
                pdfVC.setSearchSelections(selections)
                DispatchQueue.main.async {
                    resultsCount.wrappedValue = self.selections.count
                    selectedIndexBinding.wrappedValue = .zero
                }
                if !selections.isEmpty {
                    navigateTo(pdfVC: pdfVC, index: .zero)
                }
                return
            }

            guard !selections.isEmpty else {
                DispatchQueue.main.async {
                    resultsCount.wrappedValue = .zero
                    selectedIndexBinding.wrappedValue = .zero
                }
                return
            }

            let clamped = max(.zero, min(selectedIndex, selections.count - 1))
            DispatchQueue.main.async {
                resultsCount.wrappedValue = self.selections.count
                if clamped != selectedIndexBinding.wrappedValue {
                    selectedIndexBinding.wrappedValue = clamped
                }
            }
            guard lastNavigatedIndex != clamped else { return }
            navigateTo(pdfVC: pdfVC, index: clamped)
        }

        private func navigateTo(pdfVC: PDFContinuousViewController, index: Int) {
            lastNavigatedIndex = index
            guard index < selections.count else { return }
            let selection = selections[index]
            guard let page = selection.pages.first else { return }
            let pageIndex = document.index(for: page)
            guard pageIndex >= .zero, pageIndex < document.pageCount else { return }
            pdfVC.setHighlightedSelection(selection)
            pdfVC.goToPage(at: pageIndex, animated: true)
        }
    }
}

// MARK: - Continuous scroll view controller (UIKit)

final class PDFContinuousViewController: UIViewController,
                                        UICollectionViewDataSource,
                                        UICollectionViewDelegateFlowLayout,
                                        UIScrollViewDelegate {

    private(set) var document: PDFDocument
    private var documentURL: URL?
    var onPageChanged: ((Int) -> Void)?
    var onScrollStateChanged: ((Bool) -> Void)?

    private var collectionView: UICollectionView!
    private var pageAspects: [CGFloat] = []
    private let imageCache = NSCache<NSNumber, UIImage>()

    private var searchSelections: [PDFSelection] = []
    private var highlightedSelection: PDFSelection?

    private var pendingScrollStop: DispatchWorkItem?
    private(set) var currentIndex: Int = 0
    private var presentedFocusIndex: Int?
    private var heroFocusEnabled: Bool = true

    private enum Layout {
        static let verticalSpacing: CGFloat = 0
        static let sectionInset = UIEdgeInsets(top: 0, left: 0, bottom: 0, right: 0)
    }

    init(document: PDFDocument) {
        self.document = document
        self.documentURL = document.documentURL
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        imageCache.countLimit = 8
        imageCache.totalCostLimit = 120 * 1024 * 1024
        rebuildAspects()
        installCollectionView()
    }

    func setHeroFocusEnabled(_ enabled: Bool) {
        guard heroFocusEnabled != enabled else { return }
        heroFocusEnabled = enabled
        refreshVisibleCells()
    }

    func setDocument(_ newDocument: PDFDocument) {
        guard document !== newDocument else { return }
        document = newDocument
        documentURL = newDocument.documentURL
        currentIndex = 0
        rebuildAspects()
        searchSelections = []
        highlightedSelection = nil
        collectionView.setContentOffset(.zero, animated: false)
        collectionView.reloadData()
        onPageChanged?(0)
    }

    func goToPage(at index: Int, animated: Bool) {
        guard index >= 0, index < document.pageCount else { return }
        currentIndex = index
        collectionView.scrollToItem(at: IndexPath(item: index, section: 0), at: .top, animated: animated)
        onPageChanged?(index)
    }

    func setSearchSelections(_ selections: [PDFSelection]) {
        searchSelections = selections
        highlightedSelection = nil
        refreshVisibleCells()
    }

    func setHighlightedSelection(_ selection: PDFSelection) {
        highlightedSelection = selection
        refreshVisibleCells()
    }

    func teardown() {
        pendingScrollStop?.cancel()
        pendingScrollStop = nil
        onPageChanged = nil
        onScrollStateChanged = nil
        documentURL = nil
        searchSelections = []
        highlightedSelection = nil
        presentedFocusIndex = nil
    }

    // MARK: UICollectionView

    private func installCollectionView() {
        let layout = UICollectionViewFlowLayout()
        layout.scrollDirection = .vertical
        layout.minimumLineSpacing = Layout.verticalSpacing
        layout.minimumInteritemSpacing = 0
        layout.sectionInset = Layout.sectionInset

        collectionView = UICollectionView(frame: .zero, collectionViewLayout: layout)
        collectionView.translatesAutoresizingMaskIntoConstraints = false
        collectionView.backgroundColor = .systemBackground
        collectionView.dataSource = self
        collectionView.delegate = self
        collectionView.allowsSelection = false
        collectionView.allowsMultipleSelection = false
        collectionView.alwaysBounceVertical = true
        collectionView.showsVerticalScrollIndicator = true
        collectionView.prefetchDataSource = nil
        collectionView.register(PDFPageCell.self, forCellWithReuseIdentifier: PDFPageCell.reuseId)

        view.addSubview(collectionView)
        NSLayoutConstraint.activate([
            collectionView.topAnchor.constraint(equalTo: view.topAnchor),
            collectionView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            collectionView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            collectionView.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])
    }

    func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int {
        document.pageCount
    }

    func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
        guard let cell = collectionView.dequeueReusableCell(
            withReuseIdentifier: PDFPageCell.reuseId,
            for: indexPath
        ) as? PDFPageCell else { return UICollectionViewCell() }

        let index = indexPath.item
        let pdfPage = document.page(at: index)
        cell.configure(
            pageIndex: index,
            pdfPage: pdfPage,
            documentURL: documentURL,
            imageCache: imageCache,
            selections: selectionsForPage(index),
            highlighted: highlightForPage(index)
        )
        if heroFocusEnabled {
            cell.onSingleTap = { [weak self] tappedIndex in self?.presentFocusedPage(at: tappedIndex) }
        } else {
            cell.onSingleTap = nil
        }
        cell.setInteractionMode(heroFocusEnabled ? .tapToFocus : .zoomAndPanInCell)
        return cell
    }

    func collectionView(
        _ collectionView: UICollectionView,
        layout collectionViewLayout: UICollectionViewLayout,
        sizeForItemAt indexPath: IndexPath
    ) -> CGSize {
        let width = collectionView.bounds.width
        let ratio = (indexPath.item < pageAspects.count) ? pageAspects[indexPath.item] : (CGFloat(4) / CGFloat(3))
        return CGSize(width: width, height: max(1, width * ratio))
    }

    // MARK: scroll state

    func scrollViewWillBeginDragging(_ scrollView: UIScrollView) {
        pendingScrollStop?.cancel()
        onScrollStateChanged?(true)
    }

    func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool) {
        if !decelerate { scheduleScrollStop() }
    }

    func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) { scheduleScrollStop() }

    func scrollViewDidScroll(_ scrollView: UIScrollView) { updateCurrentIndexFromVisible() }

    private func scheduleScrollStop() {
        pendingScrollStop?.cancel()
        let w = DispatchWorkItem { [weak self] in self?.onScrollStateChanged?(false) }
        pendingScrollStop = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2, execute: w)
    }

    // MARK: helpers

    private func rebuildAspects() {
        pageAspects = (0..<document.pageCount).map { idx in
            guard let p = document.page(at: idx) else { return CGFloat(4) / CGFloat(3) }
            let b = p.bounds(for: .mediaBox)
            guard b.width > 0, b.height > 0 else { return CGFloat(4) / CGFloat(3) }
            return b.height / b.width
        }
    }

    private func updateCurrentIndexFromVisible() {
        let visible = collectionView.indexPathsForVisibleItems
        guard !visible.isEmpty else { return }
        let centerY = collectionView.contentOffset.y + collectionView.bounds.height / 2
        let best = visible.min { a, b in
            let ay = collectionView.layoutAttributesForItem(at: a)?.frame.midY ?? 0
            let by = collectionView.layoutAttributesForItem(at: b)?.frame.midY ?? 0
            return abs(ay - centerY) < abs(by - centerY)
        }
        guard let best else { return }
        if currentIndex != best.item {
            currentIndex = best.item
            onPageChanged?(currentIndex)
        }
    }

    private func selectionsForPage(_ index: Int) -> [PDFSelection] {
        guard let page = document.page(at: index) else { return [] }
        return searchSelections.filter { $0.pages.contains(page) }
    }

    private func highlightForPage(_ index: Int) -> PDFSelection? {
        guard let page = document.page(at: index),
              let sel = highlightedSelection,
              sel.pages.contains(page) else { return nil }
        return sel
    }

    private func refreshVisibleCells() {
        for ip in collectionView.indexPathsForVisibleItems {
            guard let cell = collectionView.cellForItem(at: ip) as? PDFPageCell else { continue }
            cell.applySearch(selections: selectionsForPage(ip.item), highlighted: highlightForPage(ip.item))
            cell.setInteractionMode(heroFocusEnabled ? .tapToFocus : .zoomAndPanInCell)
        }
    }

    private func presentFocusedPage(at index: Int) {
        guard presentedViewController == nil else { return }
        guard index >= .zero, index < document.pageCount else { return }
        guard presentedFocusIndex != index else { return }
        presentedFocusIndex = index

        let originFrameInWindow: CGRect? = {
            let ip = IndexPath(item: index, section: 0)
            if let cell = collectionView.cellForItem(at: ip) {
                return cell.convert(cell.bounds, to: nil)
            }
            if let attrs = collectionView.layoutAttributesForItem(at: ip) {
                return collectionView.convert(attrs.frame, to: nil)
            }
            return nil
        }()

        let modal = PDFPageFocusViewController(
            pdfPage: document.page(at: index),
            documentURL: documentURL,
            pageIndex: index,
            imageCache: imageCache,
            selections: selectionsForPage(index),
            highlighted: highlightForPage(index),
            originFrameInWindow: originFrameInWindow
        )
        modal.modalPresentationStyle = .custom
        modal.onDismiss = { [weak self] in self?.presentedFocusIndex = nil }
        present(modal, animated: true)
    }
}

private final class PDFPageCell: UICollectionViewCell {
    static let reuseId = "PDFPageCell"

    private let pageVC = PDFPageContentViewController(pdfPage: nil, documentURL: nil, pageIndex: 0)
    var onSingleTap: ((Int) -> Void)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        contentView.backgroundColor = .systemBackground
        pageVC.view.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(pageVC.view)
        NSLayoutConstraint.activate([
            pageVC.view.topAnchor.constraint(equalTo: contentView.topAnchor),
            pageVC.view.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            pageVC.view.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
            pageVC.view.bottomAnchor.constraint(equalTo: contentView.bottomAnchor)
        ])
        pageVC.onSingleTap = { [weak self] pageIndex in self?.onSingleTap?(pageIndex) }
    }

    required init?(coder: NSCoder) { fatalError() }

    override func prepareForReuse() {
        super.prepareForReuse()
        pageVC.prepareForReuse()
        onSingleTap = nil
    }

    func configure(
        pageIndex: Int,
        pdfPage: PDFPage?,
        documentURL: URL?,
        imageCache: NSCache<NSNumber, UIImage>,
        selections: [PDFSelection],
        highlighted: PDFSelection?
    ) {
        pageVC.onSingleTap = { [weak self] pageIndex in self?.onSingleTap?(pageIndex) }
        pageVC.update(pdfPage: pdfPage, documentURL: documentURL, pageIndex: pageIndex, imageCache: imageCache)
        pageVC.setSearchSelections(selections, highlighted: highlighted)
    }

    func applySearch(selections: [PDFSelection], highlighted: PDFSelection?) {
        pageVC.setSearchSelections(selections, highlighted: highlighted)
    }

    func setInteractionMode(_ mode: PDFPageContentViewController.InteractionMode) {
        pageVC.setInteractionMode(mode)
    }
}

