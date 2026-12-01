import UIKit
import Flutter

// A vertical Liquid Glass capsule holding a column of icon buttons. It is the
// building block of the iPhone Duo trailing bar, where the system shows each
// group of toolbar items, and the tab bar, as one glass capsule.

// MARK: - Factory
class iOS26GlassCapsuleFactory: NSObject, FlutterPlatformViewFactory {
    private var messenger: FlutterBinaryMessenger

    init(messenger: FlutterBinaryMessenger) {
        self.messenger = messenger
        super.init()
    }

    func create(
        withFrame frame: CGRect,
        viewIdentifier viewId: Int64,
        arguments args: Any?
    ) -> FlutterPlatformView {
        return iOS26GlassCapsuleView(
            frame: frame,
            viewIdentifier: viewId,
            arguments: args,
            binaryMessenger: messenger
        )
    }

    func createArgsCodec() -> FlutterMessageCodec & NSObjectProtocol {
        return FlutterStandardMessageCodec.sharedInstance()
    }
}

// MARK: - Lens gesture recognizer

/// A pan that remembers where the finger first touched down: whether the lens
/// is being taken is decided there, not where the finger is once it has moved.
private final class LensPanRecognizer: UIPanGestureRecognizer {
    private(set) var touchDownLocation: CGPoint?

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        if let view = view, let touch = touches.first, numberOfTouches == 0 {
            touchDownLocation = touch.location(in: view)
        }
        super.touchesBegan(touches, with: event)
    }

    override func reset() {
        super.reset()
        touchDownLocation = nil
    }
}

// MARK: - Container
private class GlassCapsuleContainer: UIView {
    var onLayout: (() -> Void)?

    override func layoutSubviews() {
        super.layoutSubviews()
        onLayout?()
    }
}

// MARK: - Platform View
class iOS26GlassCapsuleView: NSObject, FlutterPlatformView {
    private let container = GlassCapsuleContainer()
    private let glassContainer = UIVisualEffectView()
    private let effectView = UIVisualEffectView()
    private let selectionView = UIView()
    private let stack = UIStackView()
    private var channel: FlutterMethodChannel

    private var items: [[String: Any]] = []
    private var buttons: [UIButton] = []
    private var badges: [Int: UILabel] = [:]
    private var selectedIndex: Int?
    private var tint: UIColor?
    private var inset: CGFloat = 0
    // Room Flutter gives the view past the capsule on every side, for the
    // glass's shadow and rim and the lens drop; the capsule sits inside it.
    private var overhang: CGFloat = 0
    private var glassEdges: [NSLayoutConstraint] = []
    private var showsLabels = false
    // On the iPhone Duo the tab bar grows while its lens is held and shows the
    // labels under the icons until it is let go. Flutter gives the view the
    // larger frame (it is told through "onLensDrag"); the labels are drawn
    // here, at once, with the lens.
    private var expandsOnLensDrag = false
    private var lensLabels = false
    /// How far up the icon goes when its label shows under it, so a badge
    /// stays on the icon's corner.
    private static let labelIconLift: CGFloat = 8
    private var badgeCenterYs: [NSLayoutConstraint] = []
    private var stackTop: NSLayoutConstraint?
    private var stackBottom: NSLayoutConstraint?
    private var imageCache: [String: UIImage] = [:]

    // The selection highlight as a lens that can be taken and dragged along
    // the tabs, as on the iOS 26 tab bar and Instagram's rail. While it is
    // dragged [lensView], a round drop of clear glass wider than the capsule,
    // lifts over it. It is its own glass, above the capsule's container
    // ([lensLayer]) and not in it: there it would melt into the capsule,
    // while on its own the system glass bends and splits the tabs under its
    // rim as the system lens does. The highlight fades out while it is held;
    // the tab under it takes the tint.
    //
    // The clear glass blurs what is under it a little, while the system lens
    // shows the tabs sharp in its middle. So a copy of the tabs
    // ([lensSharpTabs]) lies over the lens's middle, right where they are,
    // fading out toward the rim, and the tabs under that middle fade out the
    // other way: the rim keeps bending the real ones.
    let lensView = UIVisualEffectView()
    private let lensLayer = UIView()
    static let lensOverhang: CGFloat = 10
    let lensSharpTabs = UIImageView()
    private let lensSharp = UIView()
    private let lensSharpFade = CAGradientLayer()
    private let tabsFade = CALayer()
    private let tabsFadeHole = CAGradientLayer()
    private let tabsFadeRest = CAShapeLayer()
    /// From the lens's centre (0) to its rim (1): sharp up to the first,
    /// bent by the glass from the second.
    private static let lensSharpFadeStops: [NSNumber] = [0.5, 0.8]
    private let lensPan = LensPanRecognizer()
    private let lensFeedback = UISelectionFeedbackGenerator()
    private var lensDragging = false
    private var lensNearest: Int?
    /// Where the held lens is along the tabs, 0 over the first and 1 over the
    /// last, so it stays over the same spot while the capsule grows.
    private var lensTrack: CGFloat = 0
    /// The tab a lens was let go over and reported, which keeps the highlight
    /// until Dart answers with the selection (or does not, see endLensDrag).
    private var pendingSelection: Int?

    init(
        frame: CGRect,
        viewIdentifier viewId: Int64,
        arguments args: Any?,
        binaryMessenger messenger: FlutterBinaryMessenger
    ) {
        channel = FlutterMethodChannel(
            name: "adaptive_platform_ui/ios26_glass_capsule_\(viewId)",
            binaryMessenger: messenger
        )
        super.init()

        container.frame = frame
        container.backgroundColor = .clear

        if #available(iOS 26.0, *) {
            let glass = UIGlassEffect()
            glass.isInteractive = true
            effectView.effect = glass
            glassContainer.effect = UIGlassContainerEffect()
        } else {
            effectView.effect = UIBlurEffect(style: .systemThinMaterial)
        }
        glassContainer.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(glassContainer)
        // On iOS 26 the glass takes the capsule shape itself (see
        // updateCornerRadii) and draws its shadow and rim outside it, as the
        // system tab bar does: clipping would cut them off. The blur before
        // it has neither, and is clipped to the shape.
        if #unavailable(iOS 26.0) {
            effectView.clipsToBounds = true
        }
        effectView.translatesAutoresizingMaskIntoConstraints = false
        glassContainer.contentView.addSubview(effectView)

        // Over the capsule, in its coordinates.
        lensLayer.isUserInteractionEnabled = false
        lensLayer.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(lensLayer)
        lensView.isUserInteractionEnabled = false
        lensView.isHidden = true
        lensLayer.addSubview(lensView)
        setUpSharpLens()

        selectionView.backgroundColor = UIColor.label.withAlphaComponent(0.1)
        selectionView.isUserInteractionEnabled = false
        selectionView.isHidden = true
        effectView.contentView.addSubview(selectionView)

        stack.axis = .vertical
        stack.distribution = .fillEqually
        stack.alignment = .fill
        stack.translatesAutoresizingMaskIntoConstraints = false
        effectView.contentView.addSubview(stack)

        let top = stack.topAnchor.constraint(equalTo: effectView.contentView.topAnchor)
        let bottom = stack.bottomAnchor.constraint(equalTo: effectView.contentView.bottomAnchor)
        stackTop = top
        stackBottom = bottom
        let glassContent = glassContainer.contentView
        // The glass container is the capsule; the view around it is the
        // capsule plus the overhang, which the lens and the shadow reach into.
        glassEdges = [
            glassContainer.topAnchor.constraint(equalTo: container.topAnchor),
            container.bottomAnchor.constraint(equalTo: glassContainer.bottomAnchor),
            glassContainer.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            container.trailingAnchor.constraint(equalTo: glassContainer.trailingAnchor),
        ]
        NSLayoutConstraint.activate(glassEdges + [
            effectView.topAnchor.constraint(equalTo: glassContent.topAnchor),
            effectView.bottomAnchor.constraint(equalTo: glassContent.bottomAnchor),
            effectView.leadingAnchor.constraint(equalTo: glassContent.leadingAnchor),
            effectView.trailingAnchor.constraint(equalTo: glassContent.trailingAnchor),
            lensLayer.topAnchor.constraint(equalTo: glassContainer.topAnchor),
            lensLayer.bottomAnchor.constraint(equalTo: glassContainer.bottomAnchor),
            lensLayer.leadingAnchor.constraint(equalTo: glassContainer.leadingAnchor),
            lensLayer.trailingAnchor.constraint(equalTo: glassContainer.trailingAnchor),
            stack.leadingAnchor.constraint(equalTo: effectView.contentView.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: effectView.contentView.trailingAnchor),
            top,
            bottom,
        ])

        container.onLayout = { [weak self] in
            guard let self = self else { return }
            if self.lensDragging {
                self.followLayoutWhileDragging()
            } else {
                self.layoutChrome(animated: false)
            }
        }

        lensPan.addTarget(self, action: #selector(lensDragged(_:)))
        lensPan.delegate = self
        effectView.contentView.addGestureRecognizer(lensPan)

        if let params = args as? [String: Any] {
            apply(params)
        }

        channel.setMethodCallHandler { [weak self] call, result in
            guard let self = self else { return result(nil) }
            switch call.method {
            case "update":
                if let params = call.arguments as? [String: Any] {
                    self.apply(params)
                }
                result(nil)
            default:
                result(FlutterMethodNotImplemented)
            }
        }
    }

    func view() -> UIView { container }

    /// The capsule's glass container; the lens is above it, not in it.
    var glassContainerView: UIVisualEffectView { glassContainer }

    /// The selection highlight, which follows the lens, unseen, while it is
    /// dragged.
    var selectionHighlight: UIView { selectionView }

    /// The column of tabs.
    var tabsView: UIView { stack }

    /// The colour of each tab now.
    var tabTintColors: [UIColor?] { buttons.map { $0.tintColor } }

    /// Where the icon of tab [index] is centred, in the column of tabs.
    func iconCenter(at index: Int) -> CGPoint {
        let button = buttons[index]
        guard let icon = button.imageView, !icon.bounds.isEmpty else {
            return button.convert(CGPoint(x: button.bounds.midX, y: button.bounds.midY), to: stack)
        }
        return icon.convert(CGPoint(x: icon.bounds.midX, y: icon.bounds.midY), to: stack)
    }

    // MARK: Content

    private func apply(_ params: [String: Any]) {
        if let dark = params["isDark"] as? Bool {
            container.overrideUserInterfaceStyle = dark ? .dark : .light
        }
        if let n = params["tint"] as? NSNumber {
            tint = Self.colorFromARGB(n.intValue)
        } else if params.keys.contains("items") {
            tint = nil
        }
        if let value = params["overhang"] as? NSNumber {
            overhang = CGFloat(truncating: value)
            glassEdges.forEach { $0.constant = overhang }
        }
        if let value = params["inset"] as? NSNumber {
            inset = CGFloat(truncating: value)
            stackTop?.constant = inset
            stackBottom?.constant = -inset
        }

        if params.keys.contains("items") {
            showsLabels = params["showLabels"] as? Bool ?? false
            expandsOnLensDrag = params["expandOnLensDrag"] as? Bool ?? false
        }

        let newSelected = (params["selectedIndex"] as? NSNumber)?.intValue
        // Dart answered a tab reported from the lens.
        pendingSelection = nil
        let selectionChanged = newSelected != selectedIndex
        selectedIndex = newSelected

        if let newItems = params["items"] as? [[String: Any]] {
            let same = (newItems as NSArray).isEqual(to: items)
            items = newItems
            if !same || buttons.count != newItems.count {
                rebuildButtons()
            }
        }
        refreshAppearance()
        container.setNeedsLayout()
        // A held lens keeps the highlight under the finger: it settles once
        // it is let go.
        guard !lensDragging else { return }
        layoutChrome(animated: selectionChanged && !buttons.isEmpty)
    }

    private func rebuildButtons() {
        NSLayoutConstraint.deactivate(selectionConstraints)
        selectionConstraints = []
        selectionAnchor = nil
        buttons.forEach { $0.removeFromSuperview() }
        buttons = []
        badges.values.forEach { $0.removeFromSuperview() }
        badges = [:]
        badgeCenterYs = []

        for (index, item) in items.enumerated() {
            let button = UIButton(type: .system)
            button.tag = index
            if let entries = item["menu"] as? [[String: Any]] {
                // The overflow control: a menu of the items that did not fit.
                button.showsMenuAsPrimaryAction = true
                button.menu = UIMenu(children: entries.map { entry in
                    let id = (entry["id"] as? NSNumber)?.intValue ?? -1
                    let symbol = entry["symbol"] as? String
                    return UIAction(
                        title: entry["title"] as? String ?? "",
                        image: symbol.flatMap { UIImage(systemName: $0) ?? UIImage(named: $0) }
                    ) { [weak self] _ in
                        self?.channel.invokeMethod("onMenuItemTapped", arguments: ["id": id])
                    }
                })
            } else {
                button.addTarget(self, action: #selector(tapped(_:)), for: .touchUpInside)
            }
            if let label = item["label"] as? String {
                button.accessibilityLabel = label
            }
            stack.addArrangedSubview(button)
            buttons.append(button)

            if let count = (item["badge"] as? NSNumber)?.intValue, count > 0 {
                let badge = UILabel()
                badge.text = count > 99 ? "99+" : "\(count)"
                badge.font = .systemFont(ofSize: 11, weight: .semibold)
                badge.textColor = .white
                badge.textAlignment = .center
                badge.backgroundColor = .systemRed
                badge.clipsToBounds = true
                badge.isUserInteractionEnabled = false
                badge.layer.cornerRadius = 9
                badge.translatesAutoresizingMaskIntoConstraints = false
                // Above the glass, so the capsule's rounded clipping does not
                // cut it, and tied to its button so it follows every layout.
                container.addSubview(badge)
                let width = badge.widthAnchor.constraint(
                    equalToConstant: max(18, badge.intrinsicContentSize.width + 8))
                let centerY = badge.centerYAnchor.constraint(
                    equalTo: button.centerYAnchor, constant: badgeOffsetY)
                NSLayoutConstraint.activate([
                    badge.heightAnchor.constraint(equalToConstant: 18),
                    width,
                    badge.centerXAnchor.constraint(equalTo: button.centerXAnchor, constant: 11),
                    centerY,
                ])
                badges[index] = badge
                badgeCenterYs.append(centerY)
            }
        }
    }

    /// Whether the labels show under the icons: always on a rail, and on the
    /// iPhone Duo while the lens is held.
    private var labelsShown: Bool { showsLabels || lensLabels }

    /// Where a badge sits above its button's center: on the icon's corner,
    /// which goes up while the lens shows the labels under the icons.
    private var badgeOffsetY: CGFloat {
        lensLabels ? -12 - Self.labelIconLift : -12
    }

    private func refreshAppearance() {
        badgeCenterYs.forEach { $0.constant = badgeOffsetY }
        for (index, button) in buttons.enumerated() {
            let item = items[index]
            // While the lens is held, the tab under it.
            let selected = index == (lensDragging ? lensNearest : selectedIndex)
            let itemTint = (item["tint"] as? NSNumber).map { Self.colorFromARGB($0.intValue) }

            var config = UIButton.Configuration.plain()
            config.contentInsets = .zero
            config.preferredSymbolConfigurationForImage =
                UIImage.SymbolConfiguration(pointSize: 17, weight: .medium)

            if let image = image(for: item, selected: selected, index: index) {
                config.image = image
                // A rail: the label under the icon, as the tab bar shows it.
                if labelsShown, let label = item["label"] as? String {
                    var text = AttributedString(label)
                    text.font = .systemFont(ofSize: 10, weight: selected ? .semibold : .medium)
                    config.attributedTitle = text
                    config.imagePlacement = .top
                    config.imagePadding = 3
                    config.titleLineBreakMode = .byTruncatingTail
                    config.titleAlignment = .center
                }
            } else if let title = item["title"] as? String {
                var text = AttributedString(title)
                text.font = .systemFont(ofSize: 12, weight: .medium)
                config.attributedTitle = text
            }
            let color: UIColor
            if selectedIndex != nil {
                // A tab: tinted while selected, label colour otherwise.
                color = selected ? (itemTint ?? tint ?? .systemBlue) : .label
            } else {
                color = itemTint ?? tint ?? .label
            }
            config.baseForegroundColor = color
            button.configuration = config
            button.tintColor = color
        }
    }

    /// An SF Symbol (or asset catalog image) is tinted; a picture from the
    /// Flutter assets, a file or the network keeps its colours, as an avatar.
    private func image(for item: [String: Any], selected: Bool, index: Int) -> UIImage? {
        // Bytes from Flutter (an avatar the app already has), before the
        // symbol that stands in for them.
        if let data = (item["image"] as? FlutterStandardTypedData)?.data {
            let key = Self.cacheKey(for: data)
            if let cached = imageCache[key] { return cached }
            if let picture = UIImage(data: data) {
                let avatar = Self.avatar(picture)
                imageCache[key] = avatar
                return avatar
            }
        }
        let symbol = (selected ? item["selectedSymbol"] as? String : nil) ?? item["symbol"] as? String
        if let symbol = symbol, !symbol.isEmpty {
            return UIImage(systemName: symbol) ?? UIImage(named: symbol)
        }
        if let asset = item["asset"] as? String, !asset.isEmpty {
            let key = FlutterDartProject.lookupKey(forAsset: asset)
            if let path = Bundle.main.path(forResource: key, ofType: nil),
               let image = UIImage(contentsOfFile: path) {
                return Self.avatar(image)
            }
        }
        if let file = item["file"] as? String, !file.isEmpty,
           let image = UIImage(contentsOfFile: file) {
            return Self.avatar(image)
        }
        if let network = item["network"] as? String, !network.isEmpty {
            if let cached = imageCache[network] { return cached }
            fetch(network)
            return UIImage(systemName: "person.crop.circle")
        }
        return nil
    }

    private func fetch(_ urlString: String) {
        guard let url = URL(string: urlString) else { return }
        URLSession.shared.dataTask(with: url) { [weak self] data, _, _ in
            guard let data = data, let image = UIImage(data: data) else { return }
            let avatar = Self.avatar(image)
            DispatchQueue.main.async {
                self?.imageCache[urlString] = avatar
                self?.refreshAppearance()
            }
        }.resume()
    }

    /// A key for [data] that covers every byte: two photos from the same
    /// camera share their first bytes, so a prefix would not do.
    private static func cacheKey(for data: Data) -> String {
        var hasher = Hasher()
        data.withUnsafeBytes { hasher.combine(bytes: $0) }
        return "bytes:\(data.count):\(hasher.finalize())"
    }

    private static func avatar(_ image: UIImage, side: CGFloat = 26) -> UIImage {
        let size = CGSize(width: side, height: side)
        let rendered = UIGraphicsImageRenderer(size: size).image { _ in
            UIBezierPath(ovalIn: CGRect(origin: .zero, size: size)).addClip()
            let scale = max(side / image.size.width, side / image.size.height)
            let w = image.size.width * scale
            let h = image.size.height * scale
            image.draw(in: CGRect(x: (side - w) / 2, y: (side - h) / 2, width: w, height: h))
        }
        return rendered.withRenderingMode(.alwaysOriginal)
    }

    // MARK: Layout

    private var selectionConstraints: [NSLayoutConstraint] = []
    private weak var selectionAnchor: UIButton?

    private func layoutChrome(animated: Bool) {
        updateCornerRadii()

        guard let selected = pendingSelection ?? selectedIndex, selected < buttons.count else {
            selectionView.isHidden = true
            return
        }
        let button = buttons[selected]
        guard selectionAnchor !== button else { return }
        anchorSelection(to: button, animated: animated)
    }

    /// The capsule's bounds, without the overhang around it.
    private var capsuleBounds: CGRect { glassContainer.bounds }

    private func updateCornerRadii() {
        if #available(iOS 26.0, *) {
            // The shape the system gives its own glass: the effect draws its
            // rim and shadow along it, which a clipped layer radius would not.
            effectView.cornerConfiguration = .capsule()
            selectionView.cornerConfiguration = .capsule()
            lensView.cornerConfiguration = .capsule()
            return
        }
        let width = capsuleBounds.width
        guard width > 0 else { return }
        effectView.layer.cornerRadius = width / 2
        effectView.layer.cornerCurve = .continuous
        selectionView.layer.cornerRadius = (width - 6) / 2
        selectionView.layer.cornerCurve = .continuous
    }

    /// Ties the highlight to [button]. It follows it through constraints, so
    /// it is right on every layout pass, not only the one it was set in.
    private func anchorSelection(to button: UIButton, animated: Bool) {
        let wasVisible = !selectionView.isHidden && selectionAnchor != nil
        selectionAnchor = button

        NSLayoutConstraint.deactivate(selectionConstraints)
        selectionView.translatesAutoresizingMaskIntoConstraints = false
        selectionConstraints = [
            selectionView.centerXAnchor.constraint(equalTo: button.centerXAnchor),
            selectionView.centerYAnchor.constraint(equalTo: button.centerYAnchor),
            selectionView.widthAnchor.constraint(equalTo: button.widthAnchor, constant: -6),
            selectionView.heightAnchor.constraint(equalTo: button.heightAnchor),
        ]
        NSLayoutConstraint.activate(selectionConstraints)
        selectionView.isHidden = false

        if animated && wasVisible {
            UIView.animate(
                withDuration: 0.35, delay: 0,
                usingSpringWithDamping: 0.8, initialSpringVelocity: 0,
                options: [.beginFromCurrentState],
                animations: {
                    self.selectionView.transform = .identity
                    self.effectView.contentView.layoutIfNeeded()
                })
        } else {
            selectionView.transform = .identity
        }
    }

    // MARK: Lens

    /// Where tab [index] is centred, in the content view's coordinates, which
    /// are also the glass container's: the capsule fills it.
    func tabCenterY(at index: Int) -> CGFloat {
        buttons[index].convert(buttons[index].bounds, to: effectView.contentView).midY
    }

    /// The tab nearest to [y], in the content view's coordinates.
    private func nearestButton(to y: CGFloat) -> Int? {
        guard !buttons.isEmpty else { return nil }
        return buttons.indices.min { abs(tabCenterY(at: $0) - y) < abs(tabCenterY(at: $1) - y) }
    }

    @objc private func lensDragged(_ pan: UIPanGestureRecognizer) {
        switch pan.state {
        case .began:
            beginLensDrag()
        case .changed:
            moveLensDrag(toY: pan.location(in: effectView.contentView).y)
        case .ended, .cancelled, .failed:
            endLensDrag(committed: pan.state == .ended)
        default:
            break
        }
    }

    func beginLensDrag() {
        lensDragging = true
        lensNearest = selectedIndex
        refreshAppearance()
        lensFeedback.prepare()
        pendingSelection = nil
        // Free the highlight from its button and let it follow the finger.
        let frame = selectionView.frame
        NSLayoutConstraint.deactivate(selectionConstraints)
        selectionConstraints = []
        selectionAnchor = nil
        selectionView.translatesAutoresizingMaskIntoConstraints = true
        selectionView.frame = frame
        lensTrack = trackPosition(atY: frame.midY)
        if expandsOnLensDrag {
            // Flutter grows the view around its place; the labels show now.
            channel.invokeMethod("onLensDrag", arguments: ["active": true])
            setLensLabels(true)
        }

        guard #available(iOS 26.0, *) else {
            UIView.animate(
                withDuration: 0.25, delay: 0,
                usingSpringWithDamping: 0.7, initialSpringVelocity: 0,
                options: [.beginFromCurrentState],
                animations: {
                    self.selectionView.transform = CGAffineTransform(scaleX: 1.12, y: 1.12)
                })
            return
        }

        // The lens lifts off the capsule where the highlight was, which
        // fades: the drop is clear glass.
        lensView.bounds = CGRect(origin: .zero, size: lensSize)
        lensView.center = CGPoint(x: capsuleBounds.midX, y: frame.midY)
        lensView.effect = nil
        lensView.transform = CGAffineTransform(scaleX: 0.8, y: 0.8)
        lensView.isHidden = false
        updateSharpLens(redraw: true)
        // It comes in with the glass, without the glass's pop: it lies on
        // the tabs.
        lensSharp.alpha = 0

        let glass = UIGlassEffect(style: .clear)
        glass.isInteractive = true
        UIView.animate(
            withDuration: 0.3, delay: 0,
            usingSpringWithDamping: 0.7, initialSpringVelocity: 0,
            options: [.beginFromCurrentState],
            animations: {
                self.lensView.effect = glass
                self.lensView.transform = .identity
                self.lensSharp.alpha = 1
                self.selectionView.alpha = 0
            })
    }

    /// A round drop, as wide as the capsule and the drop on each side.
    private var lensSize: CGSize {
        let side = capsuleBounds.width + 2 * Self.lensOverhang
        return CGSize(width: side, height: side)
    }

    /// Follows the finger at [y], in the content view's coordinates, without
    /// leaving the tabs.
    func moveLensDrag(toY y: CGFloat) {
        guard !buttons.isEmpty else { return }
        let clamped = min(max(y, tabCenterY(at: 0)), tabCenterY(at: buttons.count - 1))
        selectionView.center.y = clamped
        lensView.center.y = clamped
        lensTrack = trackPosition(atY: clamped)
        let nearest = nearestButton(to: clamped)
        let changed = nearest != lensNearest
        if changed {
            lensNearest = nearest
            lensFeedback.selectionChanged()
            refreshAppearance()
        }
        updateSharpLens(redraw: changed)
    }

    /// Lets go of the lens. [committed] is false for a cancelled drag, which
    /// selects nothing.
    func endLensDrag(committed: Bool) {
        // Where it was let go, before anything is laid out again.
        let dropped = nearestButton(to: selectionView.center.y)
        lensDragging = false
        let reports = committed && dropped != nil && dropped != selectedIndex
        // Until Dart answers, the highlight stays on the tab it was let go
        // over, through the layout passes of the capsule going back.
        pendingSelection = reports ? dropped : nil
        clearSharpLens()
        refreshAppearance()
        selectionView.alpha = 1
        defer {
            // Whatever an update said meanwhile, what grew goes back.
            if lensLabels {
                // Back to its size before the tab is reported, which may
                // replace the screen.
                channel.invokeMethod("onLensDrag", arguments: ["active": false])
                setLensLabels(false)
            }
            if reports, let dropped = dropped {
                channel.invokeMethod("onItemTapped", arguments: ["index": dropped])
            }
        }
        guard let target = dropped else {
            dissolveLens(atY: nil)
            return
        }
        // Settle on the tab it was let go over and report it, as a tap.
        anchorSelection(to: buttons[target], animated: true)
        dissolveLens(atY: tabCenterY(at: target))
        if reports {
            // A tab that opens something else instead of being selected
            // leaves the selection where it was: go back to it.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { [weak self] in
                guard let self = self, !self.lensDragging else { return }
                self.pendingSelection = nil
                self.layoutChrome(animated: true)
            }
        } else {
            layoutChrome(animated: true)
        }
    }

    /// Where [y] is along the tabs: 0 over the first, 1 over the last.
    private func trackPosition(atY y: CGFloat) -> CGFloat {
        guard buttons.count > 1 else { return 0 }
        let first = tabCenterY(at: 0)
        let span = tabCenterY(at: buttons.count - 1) - first
        return span > 0 ? min(max((y - first) / span, 0), 1) : 0
    }

    /// The y of [track] along the tabs, as they are laid out now.
    private func centerY(atTrack track: CGFloat) -> CGFloat {
        guard !buttons.isEmpty else { return 0 }
        let first = tabCenterY(at: 0)
        return first + track * (tabCenterY(at: buttons.count - 1) - first)
    }

    /// Shows or hides the labels under the icons, as a quick cross-fade.
    private func setLensLabels(_ shown: Bool) {
        guard lensLabels != shown else { return }
        lensLabels = shown
        UIView.transition(
            with: stack, duration: 0.2,
            options: [.transitionCrossDissolve, .allowUserInteraction, .beginFromCurrentState],
            animations: { self.refreshAppearance() })
        UIView.animate(
            withDuration: 0.2, delay: 0, options: [.beginFromCurrentState],
            animations: { self.container.layoutIfNeeded() })
    }

    /// While the lens is held Flutter may resize the view (it grows on the
    /// iPhone Duo): the highlight and the lens, which are laid out by hand
    /// then, keep their place over the tabs and the capsule's width.
    private func followLayoutWhileDragging() {
        updateCornerRadii()
        guard !buttons.isEmpty else { return }
        // The glass and the tabs nested in it take their new frames first:
        // this runs in the container's pass, before theirs, and each level
        // only learns its new size from the one above it.
        for level in [glassContainer, glassContainer.contentView, effectView, effectView.contentView, stack] {
            level.setNeedsLayout()
            level.layoutIfNeeded()
        }
        let width = capsuleBounds.width
        let cell = buttons[0].bounds.height
        let y = centerY(atTrack: lensTrack)

        selectionView.bounds = CGRect(x: 0, y: 0, width: max(0, width - 6), height: cell)
        selectionView.center = CGPoint(x: width / 2, y: y)

        guard !lensView.isHidden else { return }
        lensView.bounds = CGRect(origin: .zero, size: lensSize)
        lensView.center = CGPoint(x: width / 2, y: y)
        // The labels may have come in, or the tabs grown: draw them again.
        updateSharpLens(redraw: true)
    }

    // MARK: Sharp middle

    private func setUpSharpLens() {
        lensSharp.isUserInteractionEnabled = false
        lensSharp.layer.mask = lensSharpFade
        // Over the glass, in the capsule's coordinates like the lens: it lies
        // on the tabs, not on the glass.
        lensLayer.addSubview(lensSharp)
        lensSharpTabs.isHidden = true
        lensSharp.addSubview(lensSharpTabs)

        let opaque = UIColor.black.cgColor
        let clear = UIColor.clear.cgColor
        let stops: [NSNumber] = [0] + Self.lensSharpFadeStops
        for gradient in [lensSharpFade, tabsFadeHole] {
            // An ellipse inside the frame: a circle in the round lens.
            gradient.type = .radial
            gradient.startPoint = CGPoint(x: 0.5, y: 0.5)
            gradient.endPoint = CGPoint(x: 1, y: 1)
            gradient.locations = stops
        }
        lensSharpFade.colors = [opaque, opaque, clear]
        tabsFadeHole.colors = [clear, clear, opaque]
        tabsFadeRest.fillColor = opaque
        tabsFadeRest.fillRule = .evenOdd
        tabsFade.addSublayer(tabsFadeRest)
        tabsFade.addSublayer(tabsFadeHole)
    }

    /// Lays the sharp tabs in the lens's middle, over the tabs, and fades the
    /// tabs out under it. [redraw] draws the copy again, as after the tint
    /// moved to another tab.
    private func updateSharpLens(redraw: Bool) {
        guard lensDragging, !lensView.isHidden, !buttons.isEmpty else { return }
        stack.layoutIfNeeded()
        guard !stack.bounds.isEmpty else { return }

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }

        if redraw || lensSharpTabs.image?.size != stack.bounds.size {
            lensSharpTabs.image = renderedTabs()
        }
        lensSharpTabs.isHidden = false

        // The lens, as it is laid out (its pop-in scale aside), in the
        // capsule's coordinates.
        let size = lensView.bounds.size
        let lens = CGRect(
            x: lensView.center.x - size.width / 2,
            y: lensView.center.y - size.height / 2,
            width: size.width, height: size.height)
        lensSharp.bounds = CGRect(origin: .zero, size: size)
        lensSharp.center = lensView.center
        lensSharpFade.frame = lensSharp.bounds
        let tabs = stack.convert(stack.bounds, to: lensLayer)
        lensSharpTabs.frame = tabs.offsetBy(dx: -lens.minX, dy: -lens.minY)

        let hole = stack.convert(lens, from: lensLayer)
        tabsFade.frame = stack.bounds
        tabsFadeRest.frame = stack.bounds
        let rest = UIBezierPath(rect: stack.bounds.insetBy(dx: -200, dy: -200))
        rest.append(UIBezierPath(rect: hole))
        tabsFadeRest.path = rest.cgPath
        tabsFadeHole.frame = hole
        stack.layer.mask = tabsFade
    }

    /// The tabs as the lens shows them: as on the system lens, everything
    /// seen through it takes the selection tint. Each tab is filled with
    /// the tint where it is drawn (drawn away from the glass, a symbol
    /// would come out pale anyway), and a picture (an avatar) is drawn as
    /// it is over that.
    private func renderedTabs() -> UIImage {
        let mask = stack.layer.mask
        stack.layer.mask = nil
        defer { stack.layer.mask = mask }
        let traits = container.traitCollection
        return UIGraphicsImageRenderer(bounds: stack.bounds).image { _ in
            for (index, button) in buttons.enumerated() where !button.bounds.isEmpty {
                let shape = UIGraphicsImageRenderer(bounds: button.bounds).image { context in
                    button.layer.render(in: context.cgContext)
                }
                let itemTint = (items[index]["tint"] as? NSNumber).map { Self.colorFromARGB($0.intValue) }
                let color = (itemTint ?? tint ?? .systemBlue).resolvedColor(with: traits)
                Self.filled(shape, with: color).draw(in: button.frame)
                guard Self.isPicture(items[index]), let icon = button.imageView,
                      !icon.bounds.isEmpty else { continue }
                let picture = UIGraphicsImageRenderer(bounds: icon.bounds).image { context in
                    icon.layer.render(in: context.cgContext)
                }
                picture.draw(in: icon.convert(icon.bounds, to: stack))
            }
        }
    }

    /// Whether [item] is shown as a picture with its own colours, in the
    /// order image(for:) picks its icon: bytes first, then a symbol, then an
    /// asset, a file or the network.
    private static func isPicture(_ item: [String: Any]) -> Bool {
        if item["image"] is FlutterStandardTypedData { return true }
        if let symbol = item["symbol"] as? String, !symbol.isEmpty { return false }
        return ["asset", "file", "network"].contains { item[$0] != nil }
    }

    /// [shape] filled with [color] where it is drawn.
    private static func filled(_ shape: UIImage, with color: UIColor) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = shape.scale
        return UIGraphicsImageRenderer(size: shape.size, format: format).image { context in
            color.setFill()
            context.fill(CGRect(origin: .zero, size: shape.size))
            shape.draw(at: .zero, blendMode: .destinationIn, alpha: 1)
        }
    }

    private func clearSharpLens() {
        stack.layer.mask = nil
        lensSharpTabs.isHidden = true
        lensSharpTabs.image = nil
    }

    /// The lens melts back into the highlight, over the tab at [y].
    private func dissolveLens(atY y: CGFloat?) {
        guard #available(iOS 26.0, *), !lensView.isHidden else { return }
        UIView.animate(
            withDuration: 0.3, delay: 0,
            usingSpringWithDamping: 0.8, initialSpringVelocity: 0,
            options: [.beginFromCurrentState],
            animations: {
                if let y = y { self.lensView.center.y = y }
                self.lensView.effect = nil
                self.lensView.transform = CGAffineTransform(scaleX: 0.8, y: 0.8)
            },
            completion: { _ in
                guard !self.lensDragging else { return }
                self.lensView.isHidden = true
                self.lensView.transform = .identity
            })
    }

    @objc private func tapped(_ sender: UIButton) {
        channel.invokeMethod("onItemTapped", arguments: ["index": sender.tag])
    }

    private static func colorFromARGB(_ argb: Int) -> UIColor {
        let a = CGFloat((argb >> 24) & 0xFF) / 255.0
        let r = CGFloat((argb >> 16) & 0xFF) / 255.0
        let g = CGFloat((argb >> 8) & 0xFF) / 255.0
        let b = CGFloat(argb & 0xFF) / 255.0
        return UIColor(red: r, green: g, blue: b, alpha: a)
    }
}

// MARK: - Lens gesture

extension iOS26GlassCapsuleView: UIGestureRecognizerDelegate {
    /// The lens is taken from the selected tab only, so a drag elsewhere, or
    /// any drag on a capsule of actions, is not one.
    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard gestureRecognizer === lensPan,
              let selected = selectedIndex, selected < buttons.count,
              !selectionView.isHidden else { return false }
        let point = lensPan.touchDownLocation ?? gestureRecognizer.location(in: effectView.contentView)
        return selectionView.frame.insetBy(dx: -6, dy: -6).contains(point)
    }
}
