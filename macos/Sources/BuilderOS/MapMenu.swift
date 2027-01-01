import BuilderCore
import SwiftUI

/// The map's settings, like Obsidian's graph menu: what is shown, the forces, and the weight of each type.
struct MapMenu: View {
    @Environment(AppModel.self) private var model
    let stage: MapStage
    @AppStorage("map.menu.show") private var showOpen = false
    @AppStorage("map.menu.forces") private var forcesOpen = true
    @AppStorage("map.menu.types") private var typesOpen = false

    private static let types: [(MapNode.Kind, String)] = [(.department, "Departments"), (.agent, "Agents"), (.goal, "Goals"), (.project, "Projects"), (.task, "Tasks")]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                section("Forces", $forcesOpen) {
                    slider("Gravity", "How strongly everything is drawn to the middle", value(\.pull), MapSettings.pullRange)
                    slider("Repel", "How hard blocks push each other away", value(\.repel), MapSettings.repelRange)
                    slider("Link force", "How tightly links hold", value(\.link), MapSettings.linkRange)
                    slider("Link length", "How long links like to be", value(\.length), MapSettings.lengthRange)
                }
                Rectangle().fill(Theme.line).frame(height: 1)
                section("Mass and gravity by type", $typesOpen) {
                    if let lead = model.state.agents.first(where: { $0.id == model.state.coordinator }) { type(.core, lead.name) }
                    ForEach(Self.types, id: \.0) { type($0.0, $0.1) }
                }
                Rectangle().fill(Theme.line).frame(height: 1)
                section("Show and hide", $showOpen) { show }
                if !stage.settings.forcesAreStandard {
                    Button("Reset forces") { stage.change { $0.resetForces() } }.buttonStyle(GhostButtonStyle())
                }
            }
            .padding(16)
        }
        .scrollBounceBehavior(.basedOnSize)
        .frame(width: 272)
        .frame(maxHeight: 560)
        .fixedSize(horizontal: false, vertical: true)
        .floating()
    }

    private func section<V: View>(_ title: String, _ open: Binding<Bool>, @ViewBuilder _ content: () -> V) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Button { open.wrappedValue.toggle() } label: {
                HStack {
                    Text(title).font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.text)
                    Spacer()
                    Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold)).foregroundStyle(Theme.muted)
                        .rotationEffect(.degrees(open.wrappedValue ? 90 : 0))
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityValue(open.wrappedValue ? "Open" : "Closed")
            if open.wrappedValue { content() }
        }
    }

    // MARK: show

    @ViewBuilder private var show: some View {
        let s = model.state
        VStack(alignment: .leading, spacing: 2) {
            ForEach(s.departments) { d in
                let gone = stage.settings.hidden.contains("department:\(d.id)")
                row("department:\(d.id)", d.name, gone: gone) { Dot(color: Theme.department(d.id), size: 9).frame(width: 18) }
                // An agent with two departments is listed once, under the first.
                ForEach(s.agents.filter { a in s.departments.first { $0.agents.contains(a.id) }?.id == d.id }) { a in
                    row("agent:\(a.id)", a.name, gone: stage.settings.hides(agent: a.id, in: s)) {
                        PixelAvatar(name: a.name, color: Theme.department(d.id), size: 18)
                    }
                    .padding(.leading, 18)
                    .disabled(gone && a.id != s.coordinator)
                }
            }
        }
        if !stage.settings.hidden.isEmpty {
            Button("Show everything") { stage.change { $0.hidden = [] } }.buttonStyle(GhostButtonStyle())
        }
    }

    private func row<I: View>(_ id: String, _ name: String, gone: Bool, @ViewBuilder icon: () -> I) -> some View {
        let mark = icon()
        return Button { stage.change { if $0.hidden.remove(id) == nil { $0.hidden.insert(id) } } } label: {
            HStack(spacing: 8) {
                mark
                Text(name).font(.system(size: 12)).foregroundStyle(Theme.text)
                Spacer()
                Image(systemName: gone ? "eye.slash" : "eye").font(.system(size: 11)).foregroundStyle(Theme.muted)
            }
            .opacity(gone ? 0.45 : 1)
            .padding(.vertical, 4)
            .clickableRow()
        }
        .buttonStyle(.plain)
        .accessibilityLabel(name).accessibilityValue(gone ? "Hidden" : "Shown")
    }

    // MARK: sliders

    private func value(_ key: WritableKeyPath<MapSettings, Double>) -> Binding<Double> {
        Binding { stage.settings[keyPath: key] } set: { v in stage.change { $0[keyPath: key] = v } }
    }

    private func slider(_ name: String, _ help: String, _ value: Binding<Double>, _ range: ClosedRange<Double>, digits: Int = 1) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text(name)
                Spacer()
                Text(value.wrappedValue.formatted(.number.precision(.fractionLength(digits)))).monospacedDigit()
            }
            .font(.system(size: 11)).foregroundStyle(Theme.muted)
            Slider(value: value, in: range).controlSize(.mini).tint(Theme.muted).accessibilityLabel(name)
        }
        .help(help)
    }

    private func type(_ kind: MapNode.Kind, _ name: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Canvas { g, size in
                    MapGlyph.draw(g, kind: kind, label: name, color: Theme.muted, status: .doing, progress: 0.4,
                                  at: CGPoint(x: size.width / 2, y: size.height / 2), radius: kind == .task ? 5 : 9)
                }
                .frame(width: 20, height: 20)
                Text(name).font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.text)
            }
            HStack(spacing: 14) {
                slider("Mass", "Heavier blocks push harder and move less", value(\.[kind].mass), MapSettings.massRange, digits: 0)
                // The coordinator is pinned to the middle, so only its mass matters.
                if kind != .core { slider("Gravity", "Draws this type to the middle", value(\.[kind].gravity), MapSettings.gravityRange) }
            }
        }
    }
}
