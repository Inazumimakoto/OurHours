@preconcurrency import Photos
import SwiftUI
import UIKit

struct MediaPickerGrid: UIViewControllerRepresentable {
    let assets: PHFetchResult<PHAsset>
    let added: Set<String>
    let saved: Set<String>
    @Binding var selection: [String]
    @Binding var liveSelectionCount: Int?

    func makeUIViewController(context: Context) -> MediaGridController {
        MediaGridController()
    }

    func updateUIViewController(_ controller: MediaGridController, context: Context) {
        controller.update(self)
    }

    static func dismantleUIViewController(_ controller: MediaGridController, coordinator: ()) {
        controller.stop()
    }
}

final class MediaGridController: UICollectionViewController, UICollectionViewDataSourcePrefetching, UIGestureRecognizerDelegate {
    private var grid: MediaPickerGrid?
    private var selected = Set<String>()
    private let manager = PHCachingImageManager()
    private let options = PHImageRequestOptions()
    private var prefetched: [IndexPath: PHAsset] = [:]
    private var thumbnailSize = CGSize(width: 320, height: 320)
    private let feedback = UISelectionFeedbackGenerator()
    private lazy var pan = UIPanGestureRecognizer(target: self, action: #selector(handlePan))
    private var touchIndex: Int?
    private var displayLink: CADisplayLink?

    private var slide: MediaSlideSelection?

    init() {
        let layout = UICollectionViewCompositionalLayout { _, environment in
            let side = (environment.container.effectiveContentSize.width - 4) / 3
            let item = NSCollectionLayoutItem(layoutSize: .init(widthDimension: .absolute(side), heightDimension: .absolute(side)))
            let row = NSCollectionLayoutGroup.horizontal(
                layoutSize: .init(widthDimension: .fractionalWidth(1), heightDimension: .absolute(side)),
                repeatingSubitem: item, count: 3
            )
            row.interItemSpacing = .fixed(2)
            let section = NSCollectionLayoutSection(group: row)
            section.interGroupSpacing = 2
            return section
        }
        super.init(collectionViewLayout: layout)
        options.isNetworkAccessAllowed = false
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func viewDidLoad() {
        super.viewDidLoad()
        collectionView.register(MediaGridCell.self, forCellWithReuseIdentifier: "media")
        collectionView.backgroundColor = .systemBackground
        collectionView.alwaysBounceVertical = true
        collectionView.prefetchDataSource = self
        pan.maximumNumberOfTouches = 1
        pan.delegate = self
        collectionView.addGestureRecognizer(pan)
        collectionView.panGestureRecognizer.require(toFail: pan)
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let side = ceil((collectionView.bounds.width - 4) / 3 * traitCollection.displayScale)
        guard side > 0, side != thumbnailSize.width else { return }
        clearCache()
        thumbnailSize = CGSize(width: side, height: side)
        for case let cell as MediaGridCell in collectionView.visibleCells {
            if let path = collectionView.indexPath(for: cell), let asset = asset(at: path.item),
               cell.representedAssetIdentifier == asset.localIdentifier {
                loadThumbnail(cell, asset: asset)
            }
        }
    }

    func update(_ next: MediaPickerGrid) {
        loadViewIfNeeded()
        let changedAssets = grid?.assets !== next.assets
        let changedStatus = grid?.added != next.added || grid?.saved != next.saved
        let changedExternalSelection = grid?.selection != next.selection
        grid = next
        if changedAssets {
            finishSlide(asyncReset: true)
            selected = Set(next.selection)
            clearCache()
            collectionView.reloadData()
            return
        }
        if slide != nil {
            if changedStatus {
                let removed = slide?.prune(added: next.added) ?? []
                if !removed.isEmpty {
                    selected.subtract(removed)
                    let count = selected.count
                    DispatchQueue.main.async { [weak self] in
                        guard let self, self.slide != nil else { return }
                        self.grid?.liveSelectionCount = count
                    }
                }
            }
            refreshIndicators()
            return
        }
        if changedExternalSelection || selected != Set(next.selection) {
            selected = Set(next.selection)
        }
        refreshIndicators()
    }

    func stop() {
        finishSlide()
        clearCache()
        for case let cell as MediaGridCell in collectionView.visibleCells { cell.cancelThumbnail() }
    }

    private func clearCache() {
        manager.stopCachingImagesForAllAssets()
        prefetched.removeAll()
    }

    override func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int {
        grid?.assets.count ?? 0
    }

    override func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
        let cell = collectionView.dequeueReusableCell(withReuseIdentifier: "media", for: indexPath) as! MediaGridCell
        if let asset = asset(at: indexPath.item) {
            cell.configure(asset)
            refreshIndicator(cell)
        }
        return cell
    }

    private func loadThumbnail(_ cell: MediaGridCell, asset: PHAsset) {
        cell.load(asset, manager: manager, size: thumbnailSize, options: options)
    }

    override func collectionView(_ collectionView: UICollectionView, willDisplay cell: UICollectionViewCell, forItemAt indexPath: IndexPath) {
        guard let cell = cell as? MediaGridCell, let asset = asset(at: indexPath.item) else { return }
        loadThumbnail(cell, asset: asset)
        refreshIndicator(cell)
    }

    override func collectionView(_ collectionView: UICollectionView, didEndDisplaying cell: UICollectionViewCell, forItemAt indexPath: IndexPath) {
        (cell as? MediaGridCell)?.cancelThumbnail()
        self.collectionView(collectionView, cancelPrefetchingForItemsAt: [indexPath])
    }

    func collectionView(_ collectionView: UICollectionView, prefetchItemsAt indexPaths: [IndexPath]) {
        guard let grid else { return }
        let assets = indexPaths.compactMap { path -> PHAsset? in
            guard path.item < grid.assets.count, prefetched[path] == nil else { return nil }
            let asset = grid.assets.object(at: path.item)
            prefetched[path] = asset
            return asset
        }
        manager.startCachingImages(for: assets, targetSize: thumbnailSize, contentMode: .aspectFill, options: options)
    }

    func collectionView(_ collectionView: UICollectionView, cancelPrefetchingForItemsAt indexPaths: [IndexPath]) {
        let assets = indexPaths.compactMap { prefetched.removeValue(forKey: $0) }
        manager.stopCachingImages(for: assets, targetSize: thumbnailSize, contentMode: .aspectFill, options: options)
    }

    private func refreshIndicator(_ cell: MediaGridCell) {
        guard let grid, let id = cell.representedAssetIdentifier else { return }
        cell.showStatus(added: grid.added.contains(id), saved: grid.saved.contains(id), checked: selected.contains(id))
    }

    private func refreshIndicators() {
        for case let cell as MediaGridCell in collectionView.visibleCells { refreshIndicator(cell) }
    }

    private func asset(at index: Int) -> PHAsset? {
        guard let grid, index < grid.assets.count else { return nil }
        return grid.assets.object(at: index)
    }

    private func selectableID(at index: Int) -> String? {
        guard let grid, let id = asset(at: index)?.localIdentifier else { return nil }
        return grid.added.contains(id) ? nil : id
    }

    override func collectionView(_ collectionView: UICollectionView, shouldSelectItemAt indexPath: IndexPath) -> Bool {
        selectableID(at: indexPath.item) != nil
    }

    override func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        collectionView.deselectItem(at: indexPath, animated: false)
        guard let grid, let id = selectableID(at: indexPath.item) else { return }
        apply(selected.contains(id) ? grid.selection.filter { $0 != id } : grid.selection + [id])
    }

    private func apply(_ values: [String]) {
        guard let grid, values != grid.selection else { return }
        if values.count != grid.selection.count {
            feedback.selectionChanged()
            feedback.prepare()
        }
        selected = Set(values)
        grid.selection = values
        refreshIndicators()
    }

    private func slideIndex(at point: CGPoint) -> Int? {
        guard let count = grid?.assets.count, count > 0 else { return nil }
        let width = collectionView.bounds.width
        guard width > 4 else { return nil }
        let side = (width - 4) / 3
        let step = side + 2
        guard step > 0 else { return nil }
        let row = max(0, Int(floor(max(0, point.y) / step)))
        let col = min(2, max(0, Int(floor(max(0, point.x) / step))))
        return min(count - 1, row * 3 + col)
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        let point = touch.location(in: collectionView)
        touchIndex = collectionView.indexPathForItem(at: point)?.item ?? slideIndex(at: point)
        return touchIndex.flatMap(selectableID(at:)) != nil
    }

    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        let velocity = pan.velocity(in: collectionView)
        return touchIndex.flatMap(selectableID(at:)) != nil && abs(velocity.x) > 0 && abs(velocity.x) >= abs(velocity.y)
    }

    @objc private func handlePan() {
        switch pan.state {
        case .began:
            guard let grid, let anchor = touchIndex, let id = selectableID(at: anchor) else { return }
            slide = MediaSlideSelection(anchor: anchor, original: grid.selection, selecting: !selected.contains(id))
            feedback.prepare()
            extend(to: anchor)
            trackFinger()
        case .changed:
            trackFinger()
        case .ended:
            trackFinger()
            if let finalSelection = slide?.materializedSelection(excluding: grid?.added ?? []) {
                finishSlide()
                apply(finalSelection)
            } else {
                finishSlide()
            }
        case .cancelled, .failed:
            if let original = slide?.original {
                selected = Set(original)
                refreshIndicators()
            }
            finishSlide()
        default: break
        }
    }

    private func extend(to index: Int) {
        guard let delta = slide?.move(to: index, selectableID: selectableID(at:)), !delta.isEmpty else { return }
        let previousCount = selected.count
        for id in delta.added { selected.insert(id) }
        for id in delta.removed { selected.remove(id) }
        if selected.count != previousCount {
            feedback.selectionChanged()
            feedback.prepare()
        }
        grid?.liveSelectionCount = selected.count
        refreshIndicators()
    }

    private func trackFinger() {
        guard slide != nil else { return }
        let point = pan.location(in: collectionView)
        let viewport = collectionView.bounds.inset(by: collectionView.adjustedContentInset)
        guard viewport.width > 1, viewport.height > 1 else { return }
        let clamped = CGPoint(x: min(max(point.x, viewport.minX), viewport.maxX - 1),
                              y: min(max(point.y, viewport.minY), viewport.maxY - 1))
        if let targetIndex = collectionView.indexPathForItem(at: clamped)?.item ?? slideIndex(at: clamped) {
            extend(to: targetIndex)
        }
        if effectiveScrollSpeed == 0 {
            stopDisplayLink()
        } else if displayLink == nil {
            let link = CADisplayLink(target: self, selector: #selector(scrollFrame(_:)))
            link.add(to: .main, forMode: .common)
            displayLink = link
        }
    }

    private var scrollBounds: (lower: CGFloat, upper: CGFloat) {
        let inset = collectionView.adjustedContentInset
        let lower = -inset.top
        let upper = max(lower, collectionView.contentSize.height - collectionView.bounds.height + inset.bottom)
        return (lower, upper)
    }

    private var effectiveScrollSpeed: CGFloat {
        let viewport = collectionView.bounds.inset(by: collectionView.adjustedContentInset)
        let y = pan.location(in: collectionView).y
        let edge = min(60, viewport.height / 2)
        guard edge > 0 else { return 0 }
        let up = max(0, 1 - (y - viewport.minY) / edge)
        let down = max(0, 1 - (viewport.maxY - y) / edge)
        let rawSpeed = min(1, max(-1, down - up)) * 680
        let bounds = scrollBounds
        let offsetY = collectionView.contentOffset.y
        if rawSpeed < 0 && offsetY <= bounds.lower + 0.5 { return 0 }
        if rawSpeed > 0 && offsetY >= bounds.upper - 0.5 { return 0 }
        return rawSpeed
    }

    @objc private func scrollFrame(_ link: CADisplayLink) {
        let speed = effectiveScrollSpeed
        guard speed != 0 else {
            stopDisplayLink()
            return
        }
        let bounds = scrollBounds
        let nextY = min(bounds.upper, max(bounds.lower, collectionView.contentOffset.y + speed * (link.targetTimestamp - link.timestamp)))
        if abs(nextY - collectionView.contentOffset.y) < 0.01 {
            stopDisplayLink()
            return
        }
        collectionView.contentOffset.y = nextY
        trackFinger()
    }

    private func stopDisplayLink() {
        displayLink?.invalidate()
        displayLink = nil
    }

    private func finishSlide(asyncReset: Bool = false) {
        stopDisplayLink()
        slide = nil
        if grid?.liveSelectionCount != nil {
            if asyncReset {
                DispatchQueue.main.async { [weak self] in
                    guard let self, self.slide == nil else { return }
                    self.grid?.liveSelectionCount = nil
                }
            } else {
                grid?.liveSelectionCount = nil
            }
        }
    }
}

// Keep changes in traversal order so shortening a drag restores the original order.
struct MediaSlideDelta {
    var added: [String] = []
    var removed: [String] = []
    var isEmpty: Bool { added.isEmpty && removed.isEmpty }
}

struct MediaSlideSelection {
    let anchor: Int
    var original: [String]
    let selecting: Bool
    private var originalIDs: Set<String>
    private var endpoint: Int?
    private var changes: [(index: Int, id: String)] = []

    init(anchor: Int, original: [String], selecting: Bool) {
        self.anchor = anchor
        self.original = original
        self.selecting = selecting
        originalIDs = Set(original)
    }

    mutating func prune(added: Set<String>) -> [String] {
        var removed: [String] = []
        original.removeAll { id in
            if added.contains(id) {
                originalIDs.remove(id)
                removed.append(id)
                return true
            }
            return false
        }
        changes.removeAll { item in
            if added.contains(item.id) {
                if selecting { removed.append(item.id) }
                return true
            }
            return false
        }
        return removed
    }

    mutating func move(to index: Int, selectableID: (Int) -> String?) -> MediaSlideDelta? {
        guard endpoint != index else { return nil }
        var delta = MediaSlideDelta()
        let direction = index >= anchor ? 1 : -1
        // When crossing the anchor, retain only the anchor from the previous side.
        let previousDistance = ((endpoint ?? anchor) - anchor) * direction
        let retainedEnd = max(0, min(previousDistance, abs(index - anchor)))
        while let last = changes.last, abs(last.index - anchor) > retainedEnd {
            let popped = changes.removeLast()
            if selecting { delta.removed.append(popped.id) }
            else { delta.added.append(popped.id) }
        }

        let firstDistance = endpoint == nil ? 0 : retainedEnd + 1
        for distance in stride(from: firstDistance, through: abs(index - anchor), by: 1) {
            let offset = anchor + distance * direction
            if let id = selectableID(offset), originalIDs.contains(id) != selecting {
                changes.append((offset, id))
                if selecting { delta.added.append(id) }
                else { delta.removed.append(id) }
            }
        }
        endpoint = index
        return delta
    }

    func materializedSelection(excluding added: Set<String>) -> [String] {
        let validOriginal = original.filter { !added.contains($0) }
        if selecting {
            return validOriginal + changes.map(\.id).filter { !added.contains($0) }
        }
        let removed = Set(changes.map(\.id))
        return validOriginal.filter { !removed.contains($0) }
    }
}

private final class MediaGridCell: UICollectionViewCell {
    private(set) var representedAssetIdentifier: String?
    private let photo = UIImageView()
    private let shade = UIView()
    private let indicator = UIView()
    private let check = UIImageView(image: UIImage(systemName: "checkmark", withConfiguration: UIImage.SymbolConfiguration(pointSize: 14, weight: .bold)))
    private let status = MediaBadge()
    private let duration = MediaBadge()
    private var imageManager: PHCachingImageManager?
    private var request: PHImageRequestID?
    private var generation = 0

    override init(frame: CGRect) {
        super.init(frame: frame)
        clipsToBounds = true
        contentView.clipsToBounds = true
        contentView.backgroundColor = .secondarySystemFill
        isAccessibilityElement = true
        photo.contentMode = .scaleAspectFill
        photo.clipsToBounds = true
        for view in [photo, shade, indicator, status, duration] {
            view.isUserInteractionEnabled = false
            contentView.addSubview(view)
        }
        check.tintColor = .white
        check.contentMode = .center
        indicator.addSubview(check)
        indicator.layer.cornerRadius = 13
        indicator.layer.borderWidth = 2
        indicator.layer.shadowColor = UIColor.black.cgColor
        indicator.layer.shadowOpacity = 0.3
        indicator.layer.shadowRadius = 2
        indicator.layer.shadowOffset = CGSize(width: 0, height: 1)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func layoutSubviews() {
        super.layoutSubviews()
        let bounds = contentView.bounds
        photo.frame = bounds
        shade.frame = bounds
        indicator.frame = CGRect(x: bounds.maxX - 31, y: bounds.maxY - 31, width: 26, height: 26)
        check.frame = indicator.bounds
        status.sizeToFit()
        status.frame.origin = CGPoint(x: 5, y: 5)
        duration.sizeToFit()
        duration.frame.origin = CGPoint(x: 5, y: bounds.maxY - duration.bounds.height - 5)
        duration.frame.size.width = max(0, min(duration.bounds.width, indicator.frame.minX - 10))
    }

    func configure(_ asset: PHAsset) {
        representedAssetIdentifier = asset.localIdentifier
        photo.image = nil
        let video = asset.mediaType == .video
        duration.isHidden = !video
        let seconds = Int(asset.duration)
        duration.text = video ? String(format: "%d:%02d", seconds / 60, seconds % 60) : nil
        let date = asset.creationDate?.formatted(date: .abbreviated, time: .shortened)
        accessibilityLabel = [video ? OHText("動画", "影片") : OHText("写真", "照片"), date, duration.text].compactMap { $0 }.joined(separator: "、")
        setNeedsLayout()
    }

    func showStatus(added: Bool, saved: Bool, checked: Bool) {
        status.text = added ? OHText("追加済み", "已加入") : saved ? OHText("保存済み", "已儲存") : nil
        status.isHidden = status.text == nil
        shade.backgroundColor = UIColor.black.withAlphaComponent(added ? 0.54 : checked ? 0.32 : 0)
        indicator.isHidden = added
        indicator.backgroundColor = checked ? .systemBlue : UIColor.black.withAlphaComponent(0.12)
        indicator.layer.borderColor = UIColor.white.withAlphaComponent(checked ? 1 : 0.78).cgColor
        check.isHidden = !checked
        accessibilityValue = status.text
        accessibilityTraits = added ? [.button, .notEnabled] : checked ? [.button, .selected] : [.button]
        setNeedsLayout()
    }

    func load(_ asset: PHAsset, manager: PHCachingImageManager, size: CGSize, options: PHImageRequestOptions) {
        cancelThumbnail()
        imageManager = manager
        let token = generation
        let id = asset.localIdentifier
        request = manager.requestImage(for: asset, targetSize: size, contentMode: .aspectFill, options: options) { @Sendable [weak self] image, _ in
            DispatchQueue.main.async {
                guard let self, self.generation == token, self.representedAssetIdentifier == id, let image else { return }
                self.photo.image = image
            }
        }
    }

    func cancelThumbnail() {
        generation += 1
        if let request { imageManager?.cancelImageRequest(request) }
        request = nil
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        cancelThumbnail()
        representedAssetIdentifier = nil
        photo.image = nil
    }
}

private final class MediaBadge: UILabel {
    override init(frame: CGRect) {
        super.init(frame: frame)
        font = .monospacedDigitSystemFont(ofSize: 11, weight: .semibold)
        textColor = .white
        backgroundColor = UIColor.black.withAlphaComponent(0.65)
        textAlignment = .center
        layer.cornerRadius = 8
        clipsToBounds = true
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func sizeThatFits(_ size: CGSize) -> CGSize {
        let textSize = super.sizeThatFits(size)
        return CGSize(width: textSize.width + 10, height: textSize.height + 3)
    }
}
