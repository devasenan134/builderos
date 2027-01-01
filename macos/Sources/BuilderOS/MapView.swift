import AppKit
import BuilderCore
import SwiftUI

/// Where the map is and how it's being looked at. Lives in AppModel, so it survives page switches.
@MainActor @Observable
final class MapStage {
    var layout = MapLayout()
    var zoom = 1.0
    var pan = CGSize.zero
    var size = CGSize.zero
    /// Follow the map's size until the user takes over the camera.
    var fitting = true
    /// The settings panel is open.
    var menu = false
    private(set) var settings = MapSettings()
    private var motion: Task<Void, Never>?
    private var state = OrgState()
    private static let key = "map.settings"

    init() {
        if let d = UserDefaults.standard.data(forKey: Self.key), let s = try? JSONDecoder().decode(MapSettings.self, from: d) { settings = s }
        layout.settings = settings
    }

    /// Changes take effect at once and are remembered on this Mac.
    func change(_ edit: (inout MapSettings) -> Void) {
        var s = settings
        edit(&s)
        guard s != settings else { return }
        let hid = s.hidden != settings.hidden
        settings = s
        layout.settings = s
        if hid { load(state) }
        layout.warm(0.5)
        UserDefaults.standard.set(try? JSONEncoder().encode(s), forKey: Self.key)
    }

    func load(_ s: OrgState) {
        state = s
        let g = MapGraph(s, settings)
        if g != layout.graph {
            let empty = layout.graph.nodes.isEmpty, shape = layout.aspect
            layout = MapLayout(g, keeping: empty ? nil : layout)
            layout.settings = settings
            layout.aspect = shape
        }
    }

    func step() {
        layout.step()
        if fitting { fit() }
    }

    func fit() {
        guard size.width > 0, !layout.at.isEmpty else { return }
        let b = layout.bounds
        zoom = min(2.2, (size.width - 150) / max(b.2 - b.0, 1), (size.height - 170) / max(b.3 - b.1, 1))
        pan = CGSize(width: -(b.0 + b.2) / 2 * zoom, height: -(b.1 + b.3) / 2 * zoom - 12)
    }

    /// Any touch takes the camera back at once.
    func stop() { motion?.cancel(); motion = nil }

    /// Carry on at the speed it was let go, and slow down like a scroll.
    func glide(_ velocity: CGSize) {
        stop()
        guard hypot(velocity.width, velocity.height) > 60 else { return }
        motion = Task { [weak self] in
            var v = velocity
            while !Task.isCancelled, hypot(v.width, v.height) > 8, let self {
                self.pan.width += v.width * 0.016
                self.pan.height += v.height * 0.016
                v.width *= 0.93; v.height *= 0.93
                try? await Task.sleep(for: .milliseconds(16))
            }
        }
    }

    /// Ease from wherever the camera is now to showing everything.
    func flyHome(animated: Bool) {
        stop()
        let from = (zoom, pan)
        fit()
        let to = (zoom, pan)
        guard animated else { fitting = true; return }
        (zoom, pan) = from
        motion = Task { [weak self] in
            while !Task.isCancelled, let self {
                let k = 0.16
                self.zoom += (to.0 - self.zoom) * k
                self.pan.width += (to.1.width - self.pan.width) * k
                self.pan.height += (to.1.height - self.pan.height) * k
                if abs(to.0 - self.zoom) < 0.002, hypot(to.1.width - self.pan.width, to.1.height - self.pan.height) < 0.5 { self.fitting = true; self.fit(); return }
                try? await Task.sleep(for: .milliseconds(16))
            }
        }
    }

    func screen(_ p: MapLayout.Point) -> CGPoint {
        CGPoint(x: size.width / 2 + pan.width + p.x * zoom, y: size.height / 2 + pan.height + p.y * zoom)
    }

    func world(_ p: CGPoint) -> MapLayout.Point {
        .init((p.x - size.width / 2 - pan.width) / zoom, (p.y - size.height / 2 - pan.height) / zoom)
    }

    /// Zoom so that the point under the cursor stays put.
    func zoom(by f: Double, at p: CGPoint) {
        let w = world(p)
        fitting = false
        zoom = min(6, max(0.3, zoom * f))
        pan = CGSize(width: p.x - size.width / 2 - w.x * zoom, height: p.y - size.height / 2 - w.y * zoom)
    }

    func hit(_ p: CGPoint) -> Int? { layout.hit(world(p), reach: 6 / zoom) }
}

struct MapView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.controlActiveState) private var activeState
    @Binding var editing: Editing?
    @Binding var page: Page

    @State private var hover: Int?
    @State private var cursor: CGPoint?
    @State private var focus: String?
    @State private var query = ""
    @State private var drag: Drag?
    @State private var scrollMonitor: Any?
    @State private var pinch = 1.0
    @State private var overMenu = false

    /// A block remembers where it was grabbed, so it stays under that exact spot.
    private enum Drag { case block(Int, grab: MapLayout.Point), camera(CGSize) }
    /// Focus on the coordinator instead of a department.
    private static let core = "@core"
    private var stage: MapStage { model.map }
    private var glow: LiveGlow { LiveGlow(model.live, on: stage.layout.graph) }

    var body: some View {
        HStack(spacing: 0) {
            ZStack(alignment: .bottomLeading) {
                GeometryReader { geo in
                    // Light only moves while someone is working and the map is in front.
                    let still = glow.working.isEmpty || reduceMotion || activeState == .inactive
                    TimelineView(.animation(minimumInterval: 1 / 30, paused: still)) { ctx in
                        MapCanvas(layout: stage.layout, stage: stage, lit: lit, hover: hover, naming: !query.isEmpty, glow: glow,
                                  core: CoreLook(model.state, model.live, stage.settings),
                                  time: still ? nil : ctx.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 3600))
                    }
                        .contentShape(Rectangle())
                        .onContinuousHover(perform: hovered)
                        .gesture(dragging)
                        .simultaneousGesture(pinching)
                        .accessibilityElement()
                        .accessibilityLabel("Map of \(stage.layout.graph.nodes.count) departments, agents, goals, projects and tasks")
                        .onChange(of: geo.size, initial: true) { _, s in
                            stage.size = s
                            stage.layout.aspect = s.width / max(s.height, 1)
                            if stage.fitting { stage.fit() }
                        }
                }
                MapKey().padding(20)
                VStack { HStack { LiveList(); Spacer() }; Spacer() }.padding(20)
                HStack { Spacer(); searchBar; Spacer() }.padding(.bottom, 20)
                HStack(alignment: .bottom, spacing: 10) {
                    Spacer()
                    if stage.menu {
                        MapMenu(stage: stage)
                            .onHover { overMenu = $0; if $0 { hover = nil; cursor = nil } }
                            .onDisappear { overMenu = false }
                            .transition(reduceMotion ? .opacity : .scale(scale: 0.96, anchor: .bottomTrailing).combined(with: .opacity))
                    }
                    camera
                }
                .padding(20)
            }
            .clipped()
            if focus == Self.core {
                CorePanel(editing: $editing) { self.focus = nil }
                    .transition(reduceMotion ? .opacity : .move(edge: .trailing))
            } else if let focus, let d = model.state.department(focus) {
                DepartmentPanel(department: d, editing: $editing, page: $page) { self.focus = nil }
                    .id("panel").transition(reduceMotion ? .opacity : .move(edge: .trailing))
            }
        }
        .animation(.spring(response: 0.35, dampingFraction: 1), value: focus == nil)
        .animation(.spring(response: 0.28, dampingFraction: 1), value: stage.menu)
        .onChange(of: stage.settings.hidden) { _, hidden in
            hover = nil
            if let focus, focus == Self.core ? hidden.contains("agent:\(model.state.coordinator ?? "")") : hidden.contains("department:\(focus)") { self.focus = nil }
        }
        .onAppear { stage.load(model.state); watchScrolling() }
        .onDisappear { if let m = scrollMonitor { NSEvent.removeMonitor(m); scrollMonitor = nil } }
        .onChange(of: model.lastLoaded) { _, _ in stage.load(model.state); hover = nil }
        .task(id: stage.layout.settled) { await run() }
    }

    /// Runs only while something moves; a settled map costs nothing.
    private func run() async {
        if reduceMotion, drag == nil { stage.layout.settle(); if stage.fitting { stage.fit() }; return }
        while !stage.layout.settled, !Task.isCancelled {
            stage.step()
            try? await Task.sleep(for: .milliseconds(16))
        }
    }

    /// Blocks to keep bright; nil means all of them.
    private var lit: Set<Int>? {
        let g = stage.layout.graph
        if !query.trimmingCharacters(in: .whitespaces).isEmpty { return g.matches(query) }
        if let hover, g.nodes.indices.contains(hover) { return g.neighbourhood(of: hover) }
        if focus == Self.core, let i = g.nodes.firstIndex(where: { $0.kind == .core }) { return g.neighbourhood(of: i) }
        if let focus { return Set(g.nodes.indices.filter { g.nodes[$0].department == focus || g.nodes[$0].kind == .core }) }
        return nil
    }

    // MARK: pointer

    private func hovered(_ phase: HoverPhase) {
        switch phase {
        case .active(let p):
            guard !overMenu else { return }
            cursor = p
            guard drag == nil else { return }
            let h = stage.hit(p)
            if h != hover { hover = h }
        case .ended: cursor = nil; hover = nil
        }
    }

    private var dragging: some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { g in
                if drag == nil {
                    stage.stop()
                    if let i = stage.hit(g.startLocation) {
                        let p = stage.world(g.startLocation), at = stage.layout.at[i]
                        drag = .block(i, grab: .init(p.x - at.x, p.y - at.y))
                    } else { drag = .camera(stage.pan) }
                }
                guard hypot(g.translation.width, g.translation.height) > 3 || stage.layout.held != nil else { return }
                switch drag {
                case .block(let i, let grab):
                    stage.fitting = false
                    stage.layout.held = i
                    stage.layout.warm()
                    let p = stage.world(g.location)
                    stage.layout.move(i, to: .init(p.x - grab.x, p.y - grab.y))
                case .camera(let start):
                    stage.fitting = false
                    stage.pan = CGSize(width: start.width + g.translation.width, height: start.height + g.translation.height)
                case nil: break
                }
            }
            .onEnded { g in
                let moved = stage.layout.held != nil || hypot(g.translation.width, g.translation.height) > 3
                if moved, case .camera = drag, !reduceMotion { stage.glide(g.velocity) }
                stage.layout.held = nil
                drag = nil
                if !moved { tap(stage.hit(g.location)) }
            }
    }

    private var pinching: some Gesture {
        MagnifyGesture()
            .onChanged { stage.zoom(by: $0.magnification / pinch, at: $0.startLocation); pinch = $0.magnification }
            .onEnded { _ in pinch = 1 }
    }

    /// Two fingers pan, a mouse wheel zooms.
    private func watchScrolling() {
        guard scrollMonitor == nil else { return }
        scrollMonitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { e in
            guard let cursor, editing == nil, !overMenu else { return e }
            stage.stop()
            if e.hasPreciseScrollingDeltas, !e.modifierFlags.contains(.command) {
                stage.fitting = false
                stage.pan.width += e.scrollingDeltaX
                stage.pan.height += e.scrollingDeltaY
            } else {
                stage.zoom(by: exp(e.scrollingDeltaY * (e.hasPreciseScrollingDeltas ? 0.01 : 0.08)), at: cursor)
            }
            return nil
        }
    }

    private func tap(_ i: Int?) {
        guard let i else { focus = nil; return }
        let n = stage.layout.graph.nodes[i]
        switch n.kind {
        case .core: focus = focus == Self.core ? nil : Self.core
        case .task: if let t = model.state.tasks.first(where: { $0.id == n.ref }) { editing = .task(t, defaults: TaskDraft()) }
        case .goal: if let g = model.state.goal(n.ref) { editing = .goal(g, defaults: GoalDraft()) }
        default: focus = focus == n.department ? nil : n.department
        }
    }

    // MARK: overlays

    private var camera: some View {
        VStack(spacing: 1) {
            cameraButton("slider.horizontal.3", stage.menu ? "Close map settings" : "Map settings") { stage.menu.toggle() }
                .background(Color.white.opacity(stage.menu ? 0.10 : 0), in: RoundedRectangle(cornerRadius: 10).inset(by: 3))
            cameraButton("plus", "Zoom in") { stage.zoom(by: 1.3, at: middle) }
            cameraButton("minus", "Zoom out") { stage.zoom(by: 1 / 1.3, at: middle) }
            cameraButton("arrow.up.left.and.arrow.down.right", "Show everything") { stage.flyHome(animated: !reduceMotion) }
        }
        .floating()
    }

    private var middle: CGPoint { CGPoint(x: stage.size.width / 2, y: stage.size.height / 2) }

    private func cameraButton(_ icon: String, _ name: String, _ act: @escaping () -> Void) -> some View {
        Button(action: act) { Image(systemName: icon).font(.system(size: 12, weight: .medium)).frame(width: 36, height: 34).contentShape(Rectangle()) }
            .buttonStyle(PressStyle()).foregroundStyle(Theme.muted).help(name).accessibilityLabel(name)
    }

    private var searchBar: some View {
        HStack(spacing: 9) {
            Image(systemName: "magnifyingglass").foregroundStyle(Theme.muted)
            TextField("Find on the map", text: $query).textFieldStyle(.plain)
            if !query.isEmpty {
                Text("\(stage.layout.graph.matches(query).count)").foregroundStyle(Theme.muted).monospacedDigit()
                Button { query = "" } label: { Image(systemName: "xmark") }.buttonStyle(.plain)
                    .foregroundStyle(Theme.muted).accessibilityLabel("Clear search")
            }
        }
        .font(.system(size: 13))
        .padding(.horizontal, 13).padding(.vertical, 10)
        .frame(width: 300)
        .floating()
    }
}

/// Who is working now, in words: the glow alone shouldn't carry the meaning.
private struct LiveList: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let seen = model.live.sessions.filter { s in s.agent.map { !model.map.settings.hides(agent: $0, in: model.state) } ?? true }
        let working = seen.filter { $0.state == .working }
        let ready = Set(seen.compactMap(\.agent)).subtracting(working.compactMap(\.agent)).count
        if !seen.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                TimelineView(.periodic(from: .now, by: 30)) { ctx in
                    VStack(alignment: .leading, spacing: 8) { ForEach(working, id: \.self) { row($0, ctx.date) } }
                }
                if ready > 0 {
                    Text(working.isEmpty ? "\(ready) agents standing by" : "\(ready) more standing by").font(.system(size: 11)).foregroundStyle(Theme.muted)
                }
            }
            .padding(.horizontal, 14).padding(.vertical, 11)
            .floating()
        }
    }

    private func row(_ s: LiveSession, _ now: Date) -> some View {
        let s0 = model.state
        let dept = s0.project(s.project)?.department ?? s0.departments.first { $0.agents.contains(s.agent ?? "") }?.id
        let minutes = s.since.map { Int(now.timeIntervalSince1970 - Double($0)) / 60 }
        let place = [s0.project(s.project)?.title, s.machineName, minutes.map { $0 < 1 ? "just started" : "\($0) min" }].compactMap { $0 }
        return HStack(spacing: 9) {
            if let id = s.agent { PixelAvatar(name: s0.ownerName(id), color: Theme.department(dept), size: 24) }
            else { Dot(color: Theme.department(dept)).frame(width: 24) }
            VStack(alignment: .leading, spacing: 1) {
                Text("\(s.agent.map { s0.ownerName($0) } ?? s.appName) is working").font(.system(size: 12, weight: .medium))
                Text(place.joined(separator: " · ")).font(.system(size: 11)).foregroundStyle(Theme.muted)
            }
        }
    }
}

struct LiveBadge: View {
    let state: LiveSession.State?
    var body: some View {
        switch state {
        case .working: Pill(text: "Working", color: Theme.green, filled: true)
        case .waiting: Pill(text: "Waiting for you", color: Theme.amber, filled: true)
        case .ready: Pill(text: "Standing by")
        case nil: EmptyView()
        }
    }
}

/// Draws the map: flat blocks, with light only where agents are live.
struct MapCanvas: View {
    let layout: MapLayout
    let stage: MapStage
    let lit: Set<Int>?
    let hover: Int?
    let naming: Bool
    let glow: LiveGlow
    let core: CoreLook
    /// nil when nothing should move.
    let time: Double?

    var body: some View {
        let zoom = stage.zoom, pan = stage.pan
        Canvas { g, size in
            let nodes = layout.graph.nodes
            let pts = layout.at.map { CGPoint(x: size.width / 2 + pan.width + $0.x * zoom, y: size.height / 2 + pan.height + $0.y * zoom) }
            func on(_ i: Int) -> Bool { lit?.contains(i) ?? true }

            for l in layout.graph.links {
                let a = nodes[l.a], b = nodes[l.b]
                var p = Path()
                p.move(to: pts[l.a]); p.addLine(to: pts[l.b])
                let bright = hover.map { $0 == l.a || $0 == l.b } ?? (lit != nil && on(l.a) && on(l.b))
                let color = Theme.department(b.kind == .department ? b.department : a.department)
                let fade = lit == nil || bright ? 1 : 0.2
                if bright {
                    g.stroke(p, with: .color(color), lineWidth: a.kind == .task ? 1.4 : 2.2)
                } else if a.kind == .core && b.kind == .agent {
                    // Who it looks after.
                    g.stroke(p, with: .color(Theme.muted.opacity(0.34 * fade)), lineWidth: 1.2)
                } else if a.kind != .task {
                    // The trunk: what belongs to a department.
                    g.stroke(p, with: .color(color.opacity(0.42 * fade)), lineWidth: 1.8)
                } else if b.kind == .agent || b.kind == .core {
                    g.stroke(p, with: .color(Theme.link.opacity(0.8 * fade)), style: .init(lineWidth: 0.8, dash: [2, 4]))
                } else {
                    g.stroke(p, with: .color(Theme.link.opacity(0.85 * fade)), lineWidth: 0.8)
                }
            }
            let grow = zoom.squareRoot()
            lights(g, nodes, pts, grow, on)
            for (i, n) in nodes.enumerated() {
                var c = g
                c.opacity = on(i) ? 1 : 0.16
                if n.kind == .core { MapGlyph.core(c, n.label, core, pts[i], n.radius * grow * (i == hover ? 1.05 : 1)); continue }
                MapGlyph.draw(c, kind: n.kind, label: n.label, color: Theme.department(n.department), status: n.status, progress: n.progress,
                              at: pts[i], radius: n.radius * grow * (i == hover ? 1.12 : 1))
            }
            names(g, nodes, pts, grow, zoom, on)
        }
    }

    /// Most important first, so a task never takes the room a department needs.
    private func names(_ g: GraphicsContext, _ nodes: [MapNode], _ pts: [CGPoint], _ grow: Double, _ zoom: Double, _ on: (Int) -> Bool) {
        var placer = LabelPlacer(avoiding: nodes.indices.map {
            let r = nodes[$0].radius * grow
            return CGRect(x: pts[$0].x - r, y: pts[$0].y - r, width: r * 2, height: r * 2)
        })
        let rank: [MapNode.Kind: Int] = [.core: 1, .department: 1, .agent: 2, .goal: 3, .project: 4, .task: 5]
        func order(_ i: Int) -> Int { i == hover ? 0 : rank[nodes[i].kind]! }
        for i in nodes.indices.sorted(by: { (order($0), $0) < (order($1), $1) }) {
            let n = nodes[i], major = n.kind == .core || n.kind == .department || n.kind == .agent
            let picked = i == hover || (lit != nil && on(i) && (hover != nil || naming))
            guard on(i) || n.kind == .department, major || picked || zoom > (n.kind == .task ? 1.9 : 0.7) else { continue }
            let (size, weight, color): (CGFloat, Font.Weight, Color) = switch n.kind {
            case .core, .department: (15, .semibold, Theme.text)
            case .agent: (12, .medium, Theme.text.opacity(0.9))
            case .goal: (11, .medium, Theme.muted)
            case .project, .task: (11, .regular, i == hover ? Theme.text : Theme.muted.opacity(0.85))
            }
            var c = g
            c.opacity = on(i) ? 1 : 0.3
            // A crowded goal or project gets a second try with a shorter name.
            let limits = i == hover ? [80] : major ? [34] : [zoom > 1.4 ? 34 : 24, 16]
            var found: (GraphicsContext.ResolvedText, CGRect)?
            for limit in limits where found == nil {
                let s = n.label.count <= limit ? n.label : n.label.prefix(limit - 1).trimmingCharacters(in: .whitespaces) + "…"
                let text = c.resolve(Text(s).font(.system(size: size, weight: weight)).foregroundStyle(color))
                let room = text.measure(in: CGSize(width: 480, height: 40))
                if let spot = placer.place(room, around: pts[i], radius: n.radius * grow, always: major || i == hover) { found = (text, spot) }
            }
            guard let (text, spot) = found else { continue }
            c.fill(Path(roundedRect: spot.insetBy(dx: -4, dy: -1), cornerRadius: 4), with: .color(Theme.bg.opacity(i == hover ? 1 : 0.72)))
            c.draw(text, in: spot)
        }
    }

    private func lights(_ g: GraphicsContext, _ nodes: [MapNode], _ pts: [CGPoint], _ grow: Double, _ on: (Int) -> Bool) {
        func line(_ f: LiveGlow.Flow) -> Path {
            var p = Path()
            p.move(to: pts[f.from]); p.addLine(to: pts[f.to])
            return p
        }
        func strength(_ f: LiveGlow.Flow) -> Double { on(f.from) && on(f.to) ? 1 : 0.2 }
        for f in glow.ready {
            let color = Theme.department(nodes[f.to].department), s = strength(f)
            g.stroke(line(f), with: .color(color.opacity(0.13 * s)), style: .init(lineWidth: 7, lineCap: .round))
            g.stroke(line(f), with: .color(color.opacity(0.6 * s)), lineWidth: 1.3)
        }
        for (k, f) in glow.working.enumerated() {
            let color = Theme.department(nodes[f.to].department), s = strength(f)
            for (width, alpha) in [(18.0, 0.10), (10, 0.18), (5, 0.35)] {
                g.stroke(line(f), with: .color(color.opacity(alpha * s)), style: .init(lineWidth: width, lineCap: .round))
            }
            g.stroke(line(f), with: .color(color.opacity(s)), lineWidth: 2)
            guard let time else { continue }
            let a = pts[f.from], b = pts[f.to]
            for spark in 0..<2 {
                let t = (time / 1.9 + Double(spark) / 2 + Double(k) * 0.31).truncatingRemainder(dividingBy: 1)
                let p = CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t)
                halo(g, p, 11, color, 0.9 * sin(t * .pi) * s)
                g.fill(Path(CGRect(x: p.x - 2, y: p.y - 2, width: 4, height: 4)), with: .color(.white.opacity(sin(t * .pi) * s)))
            }
        }
        for i in glow.busy {
            halo(g, pts[i], nodes[i].radius * grow * 1.9, Theme.department(nodes[i].department), 0.6 * (on(i) ? 1 : 0.2))
        }
    }

    private func halo(_ g: GraphicsContext, _ c: CGPoint, _ r: Double, _ color: Color, _ alpha: Double) {
        g.fill(Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)),
               with: .radialGradient(Gradient(colors: [color.opacity(alpha), color.opacity(alpha * 0.35), color.opacity(0)]), center: c, startRadius: 0, endRadius: r))
    }
}

/// A department's contents, beside the map.
private struct DepartmentPanel: View {
    @Environment(AppModel.self) private var model
    let department: Department
    @Binding var editing: Editing?
    @Binding var page: Page
    let close: () -> Void
    @AppStorage("filter.department") private var boardDepartment = ""

    var body: some View {
        let s = model.state
        let color = Theme.department(department.id)
        let goals = s.goals.filter { $0.department == department.id && $0.status == .active }
        let tasks = TaskStatus.allCases.filter { $0 != .done }.flatMap { st in
            Insights.column(st, s.tasks.filter { $0.department == department.id })
        }
        let projects = s.projects.filter { $0.department == department.id }
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack {
                    Text(department.name).font(.system(size: 22, weight: .light))
                    Spacer()
                    Button(action: close) { Image(systemName: "xmark") }.buttonStyle(.plain).foregroundStyle(Theme.muted)
                        .keyboardShortcut(.cancelAction).accessibilityLabel("Close")
                }
                ForEach(department.agents.compactMap { s.agent($0) }) { a in
                    HStack(spacing: 11) {
                        PixelAvatar(name: a.name, color: color, size: 36)
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 7) { Text(a.name).font(.system(size: 13, weight: .medium)); LiveBadge(state: model.live.state(of: a.id)) }
                            Text("\(a.platform == "orca" ? "Orca" : "Hermes") · \(a.machines)").font(.system(size: 11)).foregroundStyle(Theme.muted)
                        }
                    }
                }
                section("Goals", goals.count) {
                    ForEach(goals) { g in GoalRow(goal: g).onTapGesture { editing = .goal(g, defaults: GoalDraft()) } }
                }
                section("Open tasks", tasks.count) {
                    ForEach(tasks) { t in
                        HStack(alignment: .top, spacing: 9) {
                            Dot(color: t.status.color, size: 7).padding(.top, 5)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(t.title).font(.system(size: 13)).fixedSize(horizontal: false, vertical: true)
                                Text([t.status.label, s.ownerName(t.owner), t.due.map { "due \(Dates.short($0, today: model.today))" }].compactMap { $0 }.joined(separator: " · "))
                                    .font(.system(size: 11)).foregroundStyle(Theme.muted)
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(.vertical, 6).clickableRow()
                        .onTapGesture { editing = .task(t, defaults: TaskDraft()) }
                    }
                }
                section("Projects", projects.count) { ForEach(projects) { ProjectRow(project: $0) } }
                HStack {
                    Button("New task") { editing = .task(nil, defaults: TaskDraft(department: department.id, owner: model.state.me.id)) }.buttonStyle(PrimaryButtonStyle())
                    Button("Open board") { boardDepartment = department.id; page = .board }.buttonStyle(GhostButtonStyle())
                }
            }
            .padding(20)
        }
        .frame(width: 330)
        .background(Theme.sidebar)
        .overlay(alignment: .leading) { Rectangle().fill(Theme.line).frame(width: 1) }
    }

    @ViewBuilder private func section<C: View>(_ title: String, _ count: Int, @ViewBuilder content: () -> C) -> some View {
        if count > 0 {
            VStack(alignment: .leading, spacing: 4) {
                Text("\(title)  \(count)").font(.system(size: 11, weight: .medium)).foregroundStyle(Theme.muted)
                content()
            }
        }
    }
}

struct PixelAvatar: View {
    let name: String
    let color: Color
    var size: CGFloat = 18
    var body: some View {
        Canvas { g, s in
            Self.draw(g, name: name, color: color, in: CGRect(origin: .zero, size: s).insetBy(dx: s.width * 0.2, dy: s.height * 0.2))
        }
        .frame(width: size, height: size)
        .background(color.opacity(0.16), in: RoundedRectangle(cornerRadius: size * 0.18))
        .accessibilityHidden(true)
    }

    nonisolated static func draw(_ g: GraphicsContext, name: String, color: Color, in rect: CGRect) {
        let cell = rect.width / 8
        var body = Path(), eyes = Path()
        for (y, row) in PixelFace.rows(for: name).enumerated() {
            for (x, ch) in row.enumerated() where ch != "." {
                // A hair of overlap hides seams between the cells.
                let r = CGRect(x: rect.minX + Double(x) * cell, y: rect.minY + Double(y) * cell, width: cell + 0.3, height: cell + 0.3)
                if ch == "o" { eyes.addRect(r) } else { body.addRect(r) }
            }
        }
        g.fill(body, with: .color(color))
        g.fill(eyes, with: .color(Color(hex: 0x0C0E12)))
    }
}
