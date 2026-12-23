import SwiftUI
import Testing
#if os(macOS)
import AppKit

private struct ProbeAttribute: TextAttribute { let name: String }
@MainActor private final class ProbeBox { var lines: [String] = [] }

private struct ProbeView<C: View>: View {
    let box: ProbeBox
    let content: C
    var body: some View {
        content.overlayPreferenceValue(Text.LayoutKey.self) { value in
            GeometryReader { proxy in
                let _ = dump(value, proxy)
                Color.clear
            }
        }
    }
    func dump(_ value: Text.LayoutKey.Value, _ proxy: GeometryProxy) {
        box.lines = ["size \(proxy.size) layouts \(value.count)"]
        for entry in value {
            let layout = entry.layout
            box.lines.append(" layout origin \(proxy[entry.origin]) lines \(layout.count)")
            let all = layout.flatMap { line in line.flatMap { $0.characterIndices } }
            guard let base = all.min() else { continue }
            for line in layout {
                box.lines.append("  line origin \(line.origin) rect \(line.typographicBounds.rect)")
                for run in line {
                    let name = run[ProbeAttribute.self]?.name ?? "-"
                    let offsets = run.characterIndices.map { base.distance(to: $0) }
                    let slices = run.map { slice in "\(slice.characterIndices.map { base.distance(to: $0) })@\(Int(slice.typographicBounds.rect.minX))..\(Int(slice.typographicBounds.rect.maxX))" }
                    box.lines.append("   run[\(name)] \(run.layoutDirection) \(offsets.prefix(12)) \(slices.prefix(9).joined(separator: " "))")
                }
            }
        }
    }
}

@Test @MainActor func probeLayouts() async throws {
    _ = NSApplication.shared
    func show(_ name: String, _ view: some View) async throws {
        let box = ProbeBox()
        let host = NSHostingView(rootView: ProbeView(box: box, content: view).frame(width: 160, alignment: .leading).environment(\.font, .system(size: 14)))
        let window = NSWindow(contentRect: .init(x: 0, y: 0, width: 200, height: 300), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        window.layoutIfNeeded()
        try await Task.sleep(for: .milliseconds(300))
        host.layoutSubtreeIfNeeded()
        print("PROBE == \(name)")
        for line in box.lines { print("PROBE \(line)") }
        window.close()
    }
    let tag = ProbeAttribute(name: "A")
    try await show("wrap", Text("Hello world that wraps over lines").customAttribute(tag))
    try await show("code", Text(AttributedString("a\n\n  b😀c\nde\u{301}f")).customAttribute(tag).lineSpacing(5).fixedSize(horizontal: false, vertical: true).padding(.vertical, 7))
    try await show("leading newline", Text("\nabc\n\nd").customAttribute(tag))
    let image = Text(Image(size: CGSize(width: 30, height: 18)) { _ in }).baselineOffset(-4).customAttribute(ProbeAttribute(name: "img"))
    try await show("image", (Text(verbatim: "") + Text("ab ") + image + Text(" cd 😀 e")).customAttribute(tag))
    var link = AttributedString("go "); var l = AttributedString("there"); l.link = URL(string: "x://1"); link.append(l)
    try await show("link", Text(link).customAttribute(tag))
    try await show("rtl", Text("ab שלום cd").customAttribute(tag))
    try await show("ligature", Text("office ffi waffle").font(.custom("Hoefler Text", size: 16)).customAttribute(tag))
    try await show("system selection", Text("selectable").customAttribute(tag).textSelection(.enabled))
    try await show("scroll", ScrollView(.horizontal) { Text("in a scroll view").customAttribute(tag).fixedSize() })
    try await show("order", VStack(alignment: .leading) {
        Text("1").customAttribute(tag)
        HStack { Text("2").customAttribute(ProbeAttribute(name: "B")); Text("3").customAttribute(tag) }
        ForEach([4, 5], id: \.self) { Text("\($0)").customAttribute(tag).padding(.leading, 9) }
    })
    try await show("center", Text("mid").customAttribute(tag).multilineTextAlignment(.center).frame(maxWidth: .infinity, alignment: .center))
}
#endif
