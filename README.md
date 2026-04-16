## PDFDocumentViewer

A memory-conscious SwiftUI PDF viewer (PDFKit + UIKit) designed for smooth scrolling on asset-heavy PDFs.

- Product: `PDFViewerKit`
- Public SwiftUI view: `PDFDocumentViewer`

## Why this exists (memory)

`PDFView` is great, but on image/asset-heavy PDFs it can grow memory due to internal tiling/caching behavior while scrolling.

This package uses a different approach:

- **Renders each page to a UIImage at view-fit resolution** (not “infinite tiles”).
- **Uses CoreGraphics (`CGPDFDocument` + `CGContext.drawPDFPage`) when a file URL is available**, so page image streams are not retained by `PDFDocument` / PDFKit internals during scrolling.
- **Caches rendered images with `NSCache`** (count + cost limits) to prevent “white flash” when cells are reused while still keeping memory bounded.
- **Cancels in-flight renders on reuse** so fast scrolls don’t queue a backlog of expensive renders.
- **Optionally suspends rendering during hero transitions** to avoid “re-render flash” while animating.

## Layout & UX

- **Continuous vertical scrolling**: pages are shown in a `UICollectionView` for efficient reuse.
- **Custom page sizing**: each cell height is derived from the PDF page aspect ratio, so pages stay stable while scrolling.
- **Search highlighting**: uses `PDFDocument.findString` and draws highlight rects in an overlay view.
- **Two interaction modes** (controlled by `enableHeroFocus`):
  - `true` (default): tap a page to present a focused full-screen “card” with an Apple-style hero animation.
  - `false`: zoom + pan directly inside the scrolling list (hero focus disabled).
- **Zoom behavior**:
  - Pinch zoom supported in zoom modes.
  - **Double-tap** toggles zoom (no zoom reset on single tap).
  - If zoom ends near/below 1×, it **snaps back to fit** and recenters.

## Usage

```swift
import PDFKit
import PDFViewerKit
import SwiftUI

struct MyView: View {
    let document: PDFDocument

    @State private var goToPageIndex: Int?
    @State private var currentPageIndex: Int = 0
    @State private var searchText: String = ""
    @State private var searchResultsCount: Int = 0
    @State private var selectedSearchResultIndex: Int = 0
    @State private var isScrolling: Bool = false

    var body: some View {
        PDFDocumentViewer(
            document: document,
            goToPageIndex: $goToPageIndex,
            currentPageIndex: $currentPageIndex,
            searchText: $searchText,
            searchResultsCount: $searchResultsCount,
            selectedSearchResultIndex: $selectedSearchResultIndex,
            isScrolling: $isScrolling,
            enableHeroFocus: true
        )
    }
}
```

## Integration

### Keep using as a local package (recommended for development)

Add it as a **local** Swift Package in Xcode:

- `Packages/PDFViewerKit`
- Product to link: `PDFViewerKit`

### Also publish to a remote repo (optional)

You can publish this same package to a Git repo (for sharing), while still keeping your app wired to the local package for day-to-day work.

## Notes / constraints

- Best results when `PDFDocument.documentURL` is available (enables CoreGraphics rendering path).
- The viewer is iOS-only (current `Package.swift` targets iOS 16+).


