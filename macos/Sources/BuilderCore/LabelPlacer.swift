import CoreGraphics

/// Finds room for names on the map. Ask in order of importance: whoever comes first gets the space.
public struct LabelPlacer {
    private var taken: [CGRect]

    public init(avoiding blocks: [CGRect]) { taken = blocks }

    /// Below the block if it's free, then above, right and left. nil when there is no room,
    /// unless the name has to be shown.
    public mutating func place(_ size: CGSize, around p: CGPoint, radius r: Double, always: Bool = false) -> CGRect? {
        let gap = 4.0, w = size.width, h = size.height
        let spots = [CGPoint(x: p.x - w / 2, y: p.y + r + gap), CGPoint(x: p.x - w / 2, y: p.y - r - gap - h),
                     CGPoint(x: p.x + r + gap, y: p.y - h / 2), CGPoint(x: p.x - r - gap - w, y: p.y - h / 2)]
            .map { CGRect(origin: $0, size: size) }
        guard let spot = spots.first(where: { s in !taken.contains { $0.intersects(s) } }) ?? (always ? spots[0] : nil) else { return nil }
        taken.append(spot)
        return spot
    }
}
