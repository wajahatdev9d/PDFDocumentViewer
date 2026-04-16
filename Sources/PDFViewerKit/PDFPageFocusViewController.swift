//
//  PDFPageFocusViewController.swift
//  PDFViewerKit
//
//  Created by muhammad.wajahat on 16/04/2026.
//

import UIKit
import PDFKit

final class PDFPageFocusViewController: UIViewController, UIViewControllerTransitioningDelegate {
    var onDismiss: (() -> Void)?

    fileprivate let dimView = UIView()
    fileprivate let cardView = UIView()
    fileprivate let pageVC: PDFPageContentViewController
    private let pageAspect: CGFloat
    fileprivate let originFrameInWindow: CGRect?

    init(
        pdfPage: PDFPage?,
        documentURL: URL?,
        pageIndex: Int,
        imageCache: NSCache<NSNumber, UIImage>,
        selections: [PDFSelection],
        highlighted: PDFSelection?,
        originFrameInWindow: CGRect?
    ) {
        pageVC = PDFPageContentViewController(pdfPage: pdfPage, documentURL: documentURL, pageIndex: pageIndex)
        if let pdfPage {
            let b = pdfPage.bounds(for: .mediaBox)
            pageAspect = (b.width > 0 && b.height > 0) ? (b.height / b.width) : (CGFloat(4) / CGFloat(3))
        } else {
            pageAspect = CGFloat(4) / CGFloat(3)
        }
        self.originFrameInWindow = originFrameInWindow
        super.init(nibName: nil, bundle: nil)
        transitioningDelegate = self

        pageVC.update(pdfPage: pdfPage, documentURL: documentURL, pageIndex: pageIndex, imageCache: imageCache)
        pageVC.setSearchSelections(selections, highlighted: highlighted)
        pageVC.onSingleTap = nil
        pageVC.setInteractionMode(.zoomAndPanFocused)
        pageVC.setRenderingSuspended(true)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .clear

        dimView.backgroundColor = UIColor.black.withAlphaComponent(0.0)
        dimView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(dimView)
        NSLayoutConstraint.activate([
            dimView.topAnchor.constraint(equalTo: view.topAnchor),
            dimView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            dimView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            dimView.trailingAnchor.constraint(equalTo: view.trailingAnchor)
        ])

        let dismissTap = UITapGestureRecognizer(target: self, action: #selector(dismissTapped))
        dismissTap.cancelsTouchesInView = false
        dimView.addGestureRecognizer(dismissTap)

        cardView.translatesAutoresizingMaskIntoConstraints = false
        cardView.backgroundColor = .systemBackground
        cardView.layer.cornerRadius = 16
        cardView.layer.masksToBounds = true
        view.addSubview(cardView)

        let safe = view.safeAreaLayoutGuide
        let width = cardView.widthAnchor.constraint(equalTo: safe.widthAnchor, constant: -32)
        width.priority = .defaultHigh

        let aspect = cardView.heightAnchor.constraint(equalTo: cardView.widthAnchor, multiplier: pageAspect)
        aspect.priority = .defaultHigh

        NSLayoutConstraint.activate([
            cardView.centerXAnchor.constraint(equalTo: safe.centerXAnchor),
            cardView.centerYAnchor.constraint(equalTo: safe.centerYAnchor),
            cardView.widthAnchor.constraint(lessThanOrEqualTo: safe.widthAnchor, constant: -32),
            cardView.heightAnchor.constraint(lessThanOrEqualTo: safe.heightAnchor, constant: -32),
            width,
            aspect
        ])

        addChild(pageVC)
        pageVC.view.translatesAutoresizingMaskIntoConstraints = false
        cardView.addSubview(pageVC.view)
        NSLayoutConstraint.activate([
            pageVC.view.topAnchor.constraint(equalTo: cardView.topAnchor),
            pageVC.view.bottomAnchor.constraint(equalTo: cardView.bottomAnchor),
            pageVC.view.leadingAnchor.constraint(equalTo: cardView.leadingAnchor),
            pageVC.view.trailingAnchor.constraint(equalTo: cardView.trailingAnchor)
        ])
        pageVC.didMove(toParent: self)
    }

    @objc private func dismissTapped() {
        dismiss(animated: true) { [weak self] in self?.onDismiss?() }
    }

    func animationController(
        forPresented presented: UIViewController,
        presenting: UIViewController,
        source: UIViewController
    ) -> UIViewControllerAnimatedTransitioning? {
        PDFPageFocusAnimator(isPresenting: true)
    }

    func animationController(forDismissed dismissed: UIViewController) -> UIViewControllerAnimatedTransitioning? {
        PDFPageFocusAnimator(isPresenting: false)
    }
}

private final class PDFPageFocusAnimator: NSObject, UIViewControllerAnimatedTransitioning {
    private let isPresenting: Bool

    init(isPresenting: Bool) {
        self.isPresenting = isPresenting
        super.init()
    }

    func transitionDuration(using transitionContext: UIViewControllerContextTransitioning?) -> TimeInterval {
        isPresenting ? 0.28 : 0.24
    }

    func animateTransition(using transitionContext: UIViewControllerContextTransitioning) {
        let container = transitionContext.containerView

        if isPresenting {
            guard
                let toVC = transitionContext.viewController(forKey: .to) as? PDFPageFocusViewController,
                let toView = transitionContext.view(forKey: .to)
            else {
                transitionContext.completeTransition(false)
                return
            }

            toView.frame = container.bounds
            container.addSubview(toView)
            toVC.view.layoutIfNeeded()

            toVC.dimView.backgroundColor = UIColor.black.withAlphaComponent(0.0)
            let finalFrame = toVC.cardView.frame
            let originFrame = toVC.originFrameInWindow.map { container.convert($0, from: nil) } ?? finalFrame

            let dx = originFrame.midX - finalFrame.midX
            let dy = originFrame.midY - finalFrame.midY
            let sx = max(0.01, originFrame.width / max(1, finalFrame.width))
            let sy = max(0.01, originFrame.height / max(1, finalFrame.height))
            toVC.cardView.transform = CGAffineTransform(translationX: dx, y: dy).scaledBy(x: sx, y: sy)

            let duration = transitionDuration(using: transitionContext)
            UIView.animate(
                withDuration: duration,
                delay: 0,
                usingSpringWithDamping: 0.92,
                initialSpringVelocity: 0.7,
                options: [.curveEaseOut]
            ) {
                toVC.dimView.backgroundColor = UIColor.black.withAlphaComponent(0.45)
                toVC.cardView.transform = .identity
            } completion: { finished in
                toVC.pageVC.setRenderingSuspended(false)
                toVC.pageVC.resumeRenderingIfNeeded()
                transitionContext.completeTransition(finished)
            }
        } else {
            guard
                let fromVC = transitionContext.viewController(forKey: .from) as? PDFPageFocusViewController,
                let fromView = transitionContext.view(forKey: .from)
            else {
                transitionContext.completeTransition(false)
                return
            }

            let initialFrame = fromVC.cardView.frame
            let targetFrame = fromVC.originFrameInWindow.map { container.convert($0, from: nil) } ?? initialFrame

            let dx = targetFrame.midX - initialFrame.midX
            let dy = targetFrame.midY - initialFrame.midY
            let sx = max(0.01, targetFrame.width / max(1, initialFrame.width))
            let sy = max(0.01, targetFrame.height / max(1, initialFrame.height))
            let targetTransform = CGAffineTransform(translationX: dx, y: dy).scaledBy(x: sx, y: sy)

            let duration = transitionDuration(using: transitionContext)
            UIView.animate(withDuration: duration, delay: 0, options: [.curveEaseIn]) {
                fromVC.dimView.backgroundColor = UIColor.black.withAlphaComponent(0.0)
                fromVC.cardView.transform = targetTransform
            } completion: { finished in
                fromVC.pageVC.setRenderingSuspended(true)
                fromView.removeFromSuperview()
                transitionContext.completeTransition(finished)
            }
        }
    }
}

