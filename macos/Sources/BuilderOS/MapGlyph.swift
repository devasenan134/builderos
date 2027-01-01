import BuilderCore
import SwiftUI

/// The shapes on the map. Size, depth and detail all say how much something matters: a department is
/// a solid ore block, an agent a framed face, a goal a cut gem, a project a chest, a task a small square.
enum MapGlyph {
    static func draw(_ g: GraphicsContext, kind: MapNode.Kind, label: String, color: Color, status: TaskStatus? = nil,
                     progress: Double? = nil, at p: CGPoint, radius r: Double) {
        switch kind {
        case .core: core(g, label, CoreLook(), p, r)
        case .department: ore(g, label, color, p, r)
        case .agent: tile(g, label, color, p, r)
        case .goal: gem(g, color, progress ?? 0, p, r)
        case .project: chest(g, color, p, r)
        case .task: task(g, color, status ?? .todo, p, r)
        }
    }

    /// The coordinator: a small planet built of blocks, with its face in the colour of the last round.
    /// Each segment of the ring is one agent: green working, grey standing by, amber missing.
    static func core(_ g: GraphicsContext, _ name: String, _ look: CoreLook, _ p: CGPoint, _ r: Double) {
        let ball = r * 0.82, n = 19, cell = ball * 2 / Double(n)
        g.fill(Path(ellipseIn: CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2)), with: .color(Theme.bg))
        for y in 0..<n {
            for x in 0..<n {
                let u = (Double(x) + 0.5) / Double(n) * 2 - 1, v = (Double(y) + 0.5) / Double(n) * 2 - 1
                let d = u * u + v * v
                guard d <= 1 else { continue }
                // Light from the top left, in steps, so it reads as blocks and not as a glossy ball.
                let light = max(0, -0.5 * u - 0.6 * v + 0.62 * (1 - d).squareRoot())
                let speck = Double(PixelFace.hash("core\(x).\(y)") % 3) * 0.035
                let shade = 0.19 + (light * 5).rounded(.down) / 5 * 0.6 + speck
                let rect = CGRect(x: p.x - ball + Double(x) * cell, y: p.y - ball + Double(y) * cell, width: cell + 0.35, height: cell + 0.35)
                g.fill(Path(rect), with: .color(Color(red: shade * 0.93, green: shade * 0.98, blue: shade * 1.1)))
            }
        }
        // The visor sits on the block grid, in the middle.
        let side = cell * 9
        let visor = CGRect(x: p.x - side / 2, y: p.y - side / 2, width: side, height: side)
        g.fill(Path(visor), with: .color(Theme.sidebar))
        PixelAvatar.draw(g, name: name, color: look.color, in: visor.insetBy(dx: cell, dy: cell))

        let count = look.agents.count, ring = r * 0.95
        guard count > 0 else { return }
        let gap = count == 1 ? 0 : 12.0, step = 360 / Double(count)
        for (i, state) in look.agents.enumerated() {
            var arc = Path()
            let from = -90 + Double(i) * step + gap / 2
            arc.addArc(center: p, radius: ring, startAngle: .degrees(from), endAngle: .degrees(from + step - gap), clockwise: false)
            let color = switch state { case .working: Theme.green; case .waiting: Theme.amber; case .ready: Theme.muted.opacity(0.75); case nil: Theme.amber }
            g.stroke(arc, with: .color(color), style: .init(lineWidth: max(1.6, r * 0.065), lineCap: .butt, dash: state == nil ? [r * 0.08, r * 0.08] : []))
        }
    }

    private static func polygon(_ points: [CGPoint]) -> Path {
        var path = Path()
        path.addLines(points)
        path.closeSubpath()
        return path
    }

    /// A cube seen from above one corner: bright top, plain left, shaded right, flecked like ore.
    private static func ore(_ g: GraphicsContext, _ name: String, _ color: Color, _ p: CGPoint, _ r: Double) {
        let w = r * 0.866, h = r * 0.5
        func at(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: p.x + x, y: p.y + y) }
        let faces: [(origin: CGPoint, u: CGVector, v: CGVector, shade: Color)] = [
            (at(0, -r), CGVector(dx: w, dy: h), CGVector(dx: -w, dy: h), .white.opacity(0.26)),
            (at(-w, -h), CGVector(dx: w, dy: h), CGVector(dx: 0, dy: r), .black.opacity(0.10)),
            (at(0, 0), CGVector(dx: w, dy: -h), CGVector(dx: 0, dy: r), .black.opacity(0.36)),
        ]
        let outline = polygon([at(0, -r), at(w, -h), at(w, h), at(0, r), at(-w, h), at(-w, -h)])
        g.fill(outline, with: .color(color))
        for (k, f) in faces.enumerated() {
            func on(_ a: Double, _ b: Double) -> CGPoint { CGPoint(x: f.origin.x + f.u.dx * a + f.v.dx * b, y: f.origin.y + f.u.dy * a + f.v.dy * b) }
            g.fill(polygon([on(0, 0), on(1, 0), on(1, 1), on(0, 1)]), with: .color(f.shade))
            for cell in 0..<16 {
                let roll = PixelFace.hash("\(name)\(k)\(cell)") % 9
                guard roll < 4 else { continue }
                let a = Double(cell % 4) / 4, b = Double(cell / 4) / 4
                g.fill(polygon([on(a, b), on(a + 0.25, b), on(a + 0.25, b + 0.25), on(a, b + 0.25)]),
                       with: .color(roll < 2 ? .white.opacity(0.16) : .black.opacity(0.13)))
            }
        }
        // The near edges catch the light.
        var edge = Path()
        edge.addLines([at(-w, -h), at(0, 0), at(w, -h)])
        edge.move(to: at(0, 0)); edge.addLine(to: at(0, r))
        g.stroke(edge, with: .color(.white.opacity(0.30)), lineWidth: max(0.8, r * 0.035))
    }

    private static func tile(_ g: GraphicsContext, _ name: String, _ color: Color, _ p: CGPoint, _ r: Double) {
        let rect = CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2)
        let shape = Path(roundedRect: rect, cornerRadius: r * 0.34, style: .continuous)
        g.fill(shape, with: .color(Theme.cardRaised))
        g.fill(shape, with: .color(color.opacity(0.14)))
        g.stroke(shape, with: .color(color.opacity(0.85)), lineWidth: max(1, r * 0.09))
        PixelAvatar.draw(g, name: name, color: color, in: rect.insetBy(dx: r * 0.42, dy: r * 0.42))
    }

    /// A cut stone inside a ring that fills as its tasks get finished.
    private static func gem(_ g: GraphicsContext, _ color: Color, _ progress: Double, _ p: CGPoint, _ r: Double) {
        let line = max(1.2, r * 0.15), ring = r - line / 2
        g.fill(Path(ellipseIn: CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2)), with: .color(Theme.bg))
        g.stroke(Path(ellipseIn: CGRect(x: p.x - ring, y: p.y - ring, width: ring * 2, height: ring * 2)), with: .color(color.opacity(0.28)), lineWidth: line)
        if progress > 0 {
            var arc = Path()
            arc.addArc(center: p, radius: ring, startAngle: .degrees(-90), endAngle: .degrees(-90 + 360 * min(1, progress)), clockwise: false)
            g.stroke(arc, with: .color(color), style: .init(lineWidth: line, lineCap: .round))
        }
        let s = r * 0.62
        func at(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: p.x + x * s, y: p.y + y * s) }
        let l = at(-1, -0.25), tl = at(-0.55, -0.8), tr = at(0.55, -0.8), rt = at(1, -0.25), b = at(0, 0.95), ml = at(-0.4, -0.25), mr = at(0.4, -0.25)
        g.fill(polygon([l, tl, tr, rt, b]), with: .color(color))
        g.fill(polygon([tl, tr, mr, ml]), with: .color(.white.opacity(0.45)))
        g.fill(polygon([l, tl, ml]), with: .color(.white.opacity(0.18)))
        g.fill(polygon([ml, mr, b]), with: .color(.white.opacity(0.14)))
        g.fill(polygon([mr, rt, b]), with: .color(.black.opacity(0.28)))
    }

    private static func chest(_ g: GraphicsContext, _ color: Color, _ p: CGPoint, _ r: Double) {
        let box = CGRect(x: p.x - r, y: p.y - r * 0.82, width: r * 2, height: r * 1.64)
        let shape = Path(roundedRect: box, cornerRadius: r * 0.2)
        g.fill(shape, with: .color(Theme.bg))
        g.fill(shape, with: .color(color.opacity(0.42)))
        let lid = UnevenRoundedRectangle(topLeadingRadius: r * 0.2, topTrailingRadius: r * 0.2)
            .path(in: CGRect(x: box.minX, y: box.minY, width: box.width, height: box.height * 0.4))
        g.fill(lid, with: .color(color.opacity(0.62)))
        g.fill(Path(CGRect(x: box.minX, y: box.minY + box.height * 0.4, width: box.width, height: max(1, r * 0.14))), with: .color(Theme.bg.opacity(0.8)))
        g.fill(Path(roundedRect: CGRect(x: p.x - r * 0.2, y: box.minY + box.height * 0.3, width: r * 0.4, height: r * 0.52), cornerRadius: r * 0.08), with: .color(Theme.text))
    }

    /// Hollow while it waits, solid while it moves, faint once it's done.
    private static func task(_ g: GraphicsContext, _ color: Color, _ status: TaskStatus, _ p: CGPoint, _ r: Double) {
        func square(_ k: Double) -> Path { Path(roundedRect: CGRect(x: p.x - k, y: p.y - k, width: k * 2, height: k * 2), cornerRadius: k * 0.3) }
        let line = max(1, r * 0.28)
        switch status {
        case .todo:
            g.fill(square(r), with: .color(Theme.bg))
            g.stroke(square(r - line / 2), with: .color(color.opacity(0.75)), lineWidth: line)
        case .doing:
            g.fill(square(r * 1.3), with: .color(Theme.text))
            g.fill(square(r * 0.85), with: .color(color))
        case .blocked:
            g.fill(square(r * 1.3), with: .color(Theme.red))
            g.fill(Path(CGRect(x: p.x - r * 0.75, y: p.y - r * 0.22, width: r * 1.5, height: r * 0.44)), with: .color(Theme.bg))
        case .done:
            g.fill(square(r), with: .color(Theme.link))
            var tick = Path()
            tick.addLines([CGPoint(x: p.x - r * 0.5, y: p.y), CGPoint(x: p.x - r * 0.1, y: p.y + r * 0.42), CGPoint(x: p.x + r * 0.55, y: p.y - r * 0.42)])
            g.stroke(tick, with: .color(Theme.text.opacity(0.8)), lineWidth: max(0.9, r * 0.24))
        }
    }
}

/// What the sphere shows: the last round's verdict, and every other agent's state in ORG.md order.
struct CoreLook: Equatable {
    var level: Health.Level?
    var agents: [LiveSession.State?] = []

    init(level: Health.Level? = nil, agents: [LiveSession.State?] = []) { self.level = level; self.agents = agents }

    init(_ s: OrgState, _ live: LiveReport, _ settings: MapSettings = MapSettings()) {
        level = live.health?.level
        agents = s.agents.filter { $0.id != s.coordinator && !$0.departments.contains("personal") && !settings.hides(agent: $0.id, in: s) }.map { live.state(of: $0.id) }
    }

    var color: Color { Self.color(level) }
    static func color(_ l: Health.Level?) -> Color {
        switch l { case .ok: Theme.accent; case .attention: Theme.amber; case .problem: Theme.red; case nil: Theme.faint }
    }
}

/// What the shapes mean. Departments and agents carry their names on the map, so only the rest needs explaining.
struct MapKey: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            row("Goal", .goal, progress: 0.4)
            row("Project", .project)
            row("To do", .task, .todo)
            row("Doing", .task, .doing)
            row("Blocked", .task, .blocked)
            row("Done", .task, .done)
        }
        .padding(.horizontal, 12).padding(.vertical, 10)
        .floating()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func row(_ name: String, _ kind: MapNode.Kind, _ status: TaskStatus? = nil, progress: Double? = nil) -> some View {
        HStack(spacing: 8) {
            Canvas { g, size in
                MapGlyph.draw(g, kind: kind, label: "", color: Theme.muted, status: status, progress: progress,
                              at: CGPoint(x: size.width / 2, y: size.height / 2), radius: kind == .task ? 4.5 : 8)
            }
            .frame(width: 18, height: 18)
            Text(name).font(.system(size: 12)).foregroundStyle(Theme.muted)
        }
    }
}
