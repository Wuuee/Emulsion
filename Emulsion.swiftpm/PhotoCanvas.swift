import SwiftUI
import UIKit

struct PhotoCanvas: UIViewRepresentable {
    let source: CGImage
    let edited: CGImage?
    let split: Bool
    let lensGrid: Bool
    let layoutSize: CGSize
    @Environment(\.appLanguage) private var lang

    func makeUIView(context: Context) -> PhotoViewport { PhotoViewport(frame: .zero) }

    func updateUIView(_ view: PhotoViewport, context: Context) {
        view.configure(source: source, edited: edited, split: split, language: lang, lensGrid: lensGrid, layoutSize: layoutSize)
    }
}

private final class SplitControl: UIControl {
    var move: ((CGFloat) -> Void)?
    override func accessibilityIncrement() { move?(0.05) }
    override func accessibilityDecrement() { move?(-0.05) }
}

// One zoom target for both images. The unscaled divider is placed in the
// visible image rect, and its x-coordinate is converted back to image space.
final class PhotoViewport: UIView, UIScrollViewDelegate, UIGestureRecognizerDelegate {
    private let scroll = UIScrollView()
    private let grid = CAShapeLayer()
    private let canvas = UIView()
    private let processed = UIImageView()
    private let reveal = UIView()
    private let original = UIImageView()
    private let divider = SplitControl()
    private let rule = UIView()
    private let knob = UIImageView(image: UIImage(systemName: "arrow.left.and.right"))
    private let left = UILabel()
    private let right = UILabel()
    private var photoSize = CGSize.zero
    private var lastSize = CGSize.zero
    private var split = false
    private var holding = false
    private var fraction: CGFloat = 0.5
    private var initialFraction: CGFloat = 0.5
    private var fitting = false
    private var pinchBase: CGFloat = 1
    private var pinchAnchor: CGPoint = .zero
    private lazy var zoomGesture = UIPinchGestureRecognizer(target: self, action: #selector(pinch(_:)))
    private var language = AppLanguage.system
    private lazy var press = UILongPressGestureRecognizer(target: self, action: #selector(hold(_:)))
    private lazy var moveDivider = UIPanGestureRecognizer(target: self, action: #selector(slide(_:)))

    override init(frame: CGRect) {
        super.init(frame: frame)
        clipsToBounds = true
        isMultipleTouchEnabled = true
        canvas.isMultipleTouchEnabled = true
        scroll.isMultipleTouchEnabled = true
        scroll.delegate = self
        scroll.minimumZoomScale = 1
        scroll.maximumZoomScale = 8
        scroll.bouncesZoom = true
        scroll.contentInsetAdjustmentBehavior = .never
        scroll.showsHorizontalScrollIndicator = false
        scroll.showsVerticalScrollIndicator = false
        scroll.isAccessibilityElement = true
        scroll.accessibilityIdentifier = "photo.viewport"
        addSubview(scroll)
        grid.fillColor = nil
        grid.strokeColor = UIColor.white.withAlphaComponent(0.62).cgColor
        grid.lineWidth = 0.65
        grid.shadowColor = UIColor.black.cgColor
        grid.shadowRadius = 0.8
        grid.shadowOpacity = 0.95
        grid.shadowOffset = .zero
        grid.isHidden = true
        layer.addSublayer(grid)
        scroll.addSubview(canvas)
        // The viewport owns two-finger magnification, including touches that
        // start over the separator. UIScrollView keeps its single-finger pan.
        scroll.pinchGestureRecognizer?.isEnabled = false
        scroll.panGestureRecognizer.maximumNumberOfTouches = 1
        zoomGesture.delegate = self
        addGestureRecognizer(zoomGesture)
        canvas.addSubview(processed)
        canvas.addSubview(reveal)
        reveal.clipsToBounds = true
        reveal.addSubview(original)
        for view in [processed, original] {
            view.contentMode = .scaleToFill
            view.isAccessibilityElement = false
        }
        press.minimumPressDuration = 0.2
        press.allowableMovement = 8
        press.numberOfTouchesRequired = 1
        press.delegate = self
        scroll.addGestureRecognizer(press)
        let double = UITapGestureRecognizer(target: self, action: #selector(doubleTap(_:)))
        double.numberOfTapsRequired = 2
        scroll.addGestureRecognizer(double)
        divider.addSubview(rule)
        rule.backgroundColor = .white
        rule.layer.shadowOpacity = 0.65
        rule.layer.shadowOffset = .zero
        rule.layer.shadowRadius = 2
        knob.contentMode = .center
        knob.tintColor = .black
        knob.backgroundColor = .white
        knob.layer.cornerRadius = 17
        knob.layer.shadowOpacity = 0.24
        knob.layer.shadowOffset = CGSize(width: 0, height: 1)
        knob.layer.shadowRadius = 4
        divider.addSubview(knob)
        divider.isAccessibilityElement = true
        divider.accessibilityTraits = .adjustable
        divider.accessibilityIdentifier = "photo.divider"
        divider.move = { [weak self] step in
            guard let self else { return }
            self.setFraction(self.fraction + step)
        }
        moveDivider.maximumNumberOfTouches = 1
        divider.addGestureRecognizer(moveDivider)
        addSubview(divider)
        for badge in [left,right] {
            badge.textColor = .white
            badge.backgroundColor = UIColor(white: 0.05, alpha: 0.68)
            badge.textAlignment = .center
            badge.font = .systemFont(ofSize: 12, weight: .semibold)
            badge.clipsToBounds = true
            badge.layer.cornerRadius = 9
            badge.isUserInteractionEnabled = false
            addSubview(badge)
        }
        left.accessibilityIdentifier = "photo.before"
        right.accessibilityIdentifier = "photo.after"
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    func configure(source: CGImage, edited: CGImage?, split: Bool, language: AppLanguage,
                   lensGrid: Bool, layoutSize: CGSize) {
        grid.isHidden = !lensGrid
        if original.image?.cgImage !== source { original.image = UIImage(cgImage: source) }
        // Replacing pixels during lens scrubbing must not reset zoom, pan or split.
        if photoSize != layoutSize {
            photoSize = layoutSize
            lastSize = .zero
            holding = false
            fraction = 0.5
            setNeedsLayout()
        }
        let result = edited ?? source
        if processed.image?.cgImage !== result { processed.image = UIImage(cgImage: result) }
        if split && !self.split { fraction = 0.5 }
        self.split = split
        self.language = language
        left.text = language("Original", "原图")
        right.text = language("Edited", "调整后")
        divider.accessibilityLabel = language("Before and after divider", "前后对比分割线")
        scroll.accessibilityLabel = language("Photograph", "照片")
        positionOverlay()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard !bounds.isEmpty, photoSize.width > 0 else { return }
        if lastSize != bounds.size {
            fitting = true
            lastSize = bounds.size
            scroll.frame = bounds
            scroll.setZoomScale(1, animated: false)
            let factor = min(bounds.width / photoSize.width, bounds.height / photoSize.height)
            let size = CGSize(width: photoSize.width * factor, height: photoSize.height * factor)
            canvas.frame = CGRect(origin: .zero, size: size)
            original.frame = canvas.bounds
            processed.frame = canvas.bounds
            scroll.contentSize = size
            centerImage()
            scroll.contentOffset = CGPoint(x: -scroll.contentInset.left, y: -scroll.contentInset.top)
            fitting = false
        }
        positionOverlay()
    }

    func viewForZooming(in scrollView: UIScrollView) -> UIView? { canvas }

    private func centerImage() {
        let dx = max(0, (bounds.width - scroll.contentSize.width) / 2)
        let dy = max(0, (bounds.height - scroll.contentSize.height) / 2)
        let insets = UIEdgeInsets(top: dy, left: dx, bottom: dy, right: dx)
        if scroll.contentInset != insets { scroll.contentInset = insets }
    }

    func scrollViewDidZoom(_ scrollView: UIScrollView) {
        guard !fitting else { return }
        centerImage()
        positionOverlay()
    }
    func scrollViewDidScroll(_ scrollView: UIScrollView) { if !fitting { positionOverlay() } }
    func scrollViewWillBeginZooming(_ scrollView: UIScrollView, with view: UIView?) { endHold() }
    func scrollViewWillBeginDragging(_ scrollView: UIScrollView) { endHold() }

    private var visiblePhoto: CGRect { canvas.convert(canvas.bounds, to: self).intersection(bounds) }
    private func positionOverlay() {
        let visible = visiblePhoto
        guard !fitting, !visible.isNull, !visible.isEmpty else { return }
        if !grid.isHidden && (grid.frame != visible || grid.path == nil) {
            let path = CGMutablePath()
            for step in 1..<8 {
                let f = CGFloat(step) / 8
                let x = f*visible.width, y = f*visible.height
                path.move(to: CGPoint(x: x, y: 0))
                path.addLine(to: CGPoint(x: x, y: visible.height))
                path.move(to: CGPoint(x: 0, y: y))
                path.addLine(to: CGPoint(x: visible.width, y: y))
            }
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            grid.frame = visible
            grid.path = path
            CATransaction.commit()
        }
        let x = visible.minX + visible.width * fraction
        let cut = canvas.convert(CGPoint(x: x, y: visible.midY), from: self).x
        let width = holding ? canvas.bounds.width : (split ? min(canvas.bounds.width, max(0, cut)) : 0)
        reveal.frame = CGRect(x: 0, y: 0, width: width, height: canvas.bounds.height)
        divider.isHidden = holding || !split
        divider.isUserInteractionEnabled = !scroll.isZooming && !scroll.isDragging
        divider.frame = CGRect(x: x - 24, y: visible.minY, width: 48, height: visible.height)
        rule.frame = CGRect(x: 23, y: 0, width: 2, height: visible.height)
        knob.frame = CGRect(x: 7, y: visible.height / 2 - 17, width: 34, height: 34)
        knob.isHidden = visible.height < 38
        divider.accessibilityValue = "\(Int((fraction * 100).rounded()))%"
        let labelWidth: CGFloat = language.chinese ? 62 : 78
        left.frame = CGRect(x: visible.minX + 10, y: visible.minY + 10, width: labelWidth, height: 26)
        right.frame = CGRect(x: visible.maxX - labelWidth - 10, y: visible.minY + 10, width: labelWidth, height: 26)
        left.isHidden = visible.height < 46 || (holding ? visible.width < labelWidth + 20 : (!split || x < left.frame.maxX + 18))
        right.isHidden = holding || !split || visible.height < 46 || x > right.frame.minX - 18
        scroll.accessibilityValue = "\(Int((scroll.zoomScale*100).rounded()))%"
    }

    func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool) { positionOverlay() }
    func scrollViewDidEndZooming(_ scrollView: UIScrollView, with view: UIView?, atScale scale: CGFloat) { positionOverlay() }
    func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) { positionOverlay() }

    private func setFraction(_ f: CGFloat) {
        fraction = max(0, min(1, f))
        positionOverlay()
    }

    @objc private func slide(_ pan: UIPanGestureRecognizer) {
        guard split else { return }
        if pan.state == .began { initialFraction = fraction }
        if pan.state == .cancelled || pan.state == .failed { setFraction(initialFraction); return }
        let dx = pan.translation(in: self).x
        setFraction(initialFraction + dx / max(1, visiblePhoto.width))
    }

    override func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        if gestureRecognizer === zoomGesture { return !visiblePhoto.isEmpty }
        if gestureRecognizer === press {
            return press.numberOfTouches == 1 && zoomGesture.numberOfTouches < 2 && !scroll.isZooming && !scroll.isDragging && !scroll.isDecelerating &&
                visiblePhoto.contains(gestureRecognizer.location(in: self))
        }
        return super.gestureRecognizerShouldBegin(gestureRecognizer)
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                           shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
        gestureRecognizer === zoomGesture || other === zoomGesture
    }

    private func zoom(to requested: CGFloat, fixing anchor: CGPoint, at location: CGPoint) {
        let value = min(scroll.maximumZoomScale, max(scroll.minimumZoomScale, requested))
        scroll.setZoomScale(value, animated: false)
        centerImage()
        let current = canvas.convert(anchor, to: self)
        let inset = scroll.contentInset
        let limitX = max(-inset.left, scroll.contentSize.width - scroll.bounds.width + inset.right)
        let limitY = max(-inset.top, scroll.contentSize.height - scroll.bounds.height + inset.bottom)
        let x = scroll.contentOffset.x + current.x - location.x
        let y = scroll.contentOffset.y + current.y - location.y
        scroll.contentOffset = CGPoint(x: min(limitX, max(-inset.left, x)),
                                       y: min(limitY, max(-inset.top, y)))
        positionOverlay()
    }

    @objc private func pinch(_ gesture: UIPinchGestureRecognizer) {
        guard gesture.numberOfTouches >= 2 else { return }
        let center = gesture.location(in: self)
        switch gesture.state {
        case .began:
            endHold()
            pinchBase = scroll.zoomScale
            pinchAnchor = canvas.convert(center, from: self)
        case .changed:
            zoom(to: pinchBase * gesture.scale, fixing: pinchAnchor, at: center)
        default: break
        }
    }

    @objc private func doubleTap(_ tap: UITapGestureRecognizer) {
        guard !holding else { return }
        if scroll.zoomScale > 1.01 {
            scroll.setZoomScale(1, animated: true)
        } else {
            let center = tap.location(in: canvas)
            guard canvas.bounds.contains(center) else { return }
            let size = CGSize(width: bounds.width / 2.5, height: bounds.height / 2.5)
            scroll.zoom(to: CGRect(x: center.x-size.width/2, y: center.y-size.height/2,
                                   width: size.width, height: size.height), animated: true)
        }
    }

    private func endHold() {
        if holding { holding = false; positionOverlay() }
    }
    @objc private func hold(_ gesture: UILongPressGestureRecognizer) {
        switch gesture.state {
        case .began: holding = true; positionOverlay()
        case .ended, .failed, .cancelled: endHold()
        default: break
        }
    }

    #if targetEnvironment(simulator)
    func verifyInteraction() {
        layoutIfNeeded()
        precondition(split && !divider.isHidden && abs(fraction - 0.5) < 0.001)
        let initial = visiblePhoto
        precondition(abs(divider.center.x - initial.midX) < 1)
        precondition(abs(divider.frame.height - initial.height) < 1)
        setFraction(0.34)
        let focus = CGPoint(x: initial.midX + initial.width * 0.15, y: initial.midY)
        let anchor = canvas.convert(focus, from: self)
        zoom(to: 2, fixing: anchor, at: focus)
        precondition(abs(scroll.zoomScale - 2) < 0.01)
        precondition(abs(canvas.convert(anchor, to: self).x - focus.x) < 1)
        scroll.contentOffset = CGPoint(x: max(0,(scroll.contentSize.width-bounds.width)*0.35),
                                       y: max(0,(scroll.contentSize.height-bounds.height)*0.4))
        positionOverlay()
        let cut = canvas.convert(CGPoint(x: reveal.frame.maxX, y: 0), to: self)
        precondition(abs(cut.x-divider.center.x) < 1 && original.frame == processed.frame)
        holding = true
        positionOverlay()
        precondition(divider.isHidden && reveal.bounds.width == canvas.bounds.width)
        endHold()
        precondition(!divider.isHidden && abs(fraction - 0.34) < 0.001)
        zoom(to: 12, fixing: anchor, at: focus)
        precondition(scroll.zoomScale == 8)
        zoom(to: 0.2, fixing: anchor, at: focus)
        precondition(scroll.zoomScale == 1)
        setFraction(0.5)
    }
    #endif
}
