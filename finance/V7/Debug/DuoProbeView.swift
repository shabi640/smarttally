//
//  DuoProbeView.swift
//  finance · iPhone Duo 探针的 SwiftUI 那一路 + 屏上印读数的页（D0，⛔ 只在调试构建里；入口与用法见 DuoProbe.swift 文件头）
//
//  量 SwiftUI 能看到的：根的大小与安全区（GeometryReader 忽略安全区）、安全区里那一块的 global 矩形（不忽略安全区，含键盘避让）、
//  横竖尺寸类别、toolbarVerticalEdge 与 onHingeChange（27.1，放在 `DuoProbeEnv271` 里）、GeometryProxy 的保留区域。
//  页面本身：读数（最新一条展开）+ 一个输入框（弹键盘）+ 一排钮（弹九种系统呈现件，和启动参数 `-v7DuoProbePresent` 同一套）。
//

#if DEBUG
import SwiftUI
import PhotosUI
import UniformTypeIdentifiers

struct DuoProbeView: View {

    @ObservedObject var model: DuoProbeModel
    let sceneKey: String
    let presentShare: () -> Void
    let makeKey: () -> Void

    @Environment(\.horizontalSizeClass) private var hsc
    @Environment(\.verticalSizeClass) private var vsc
    @FocusState private var typing: Bool
    @State private var text = ""
    @State private var showing: String?
    @State private var sheet: DuoProbeSheetKind?
    @State private var photo: PhotosPickerItem?

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color(red: 0.95, green: 0.94, blue: 0.90).ignoresSafeArea()
            GeometryReader { full in
                Color.clear.onChange(of: Self.root(full), initial: true) { _, v in model.set("swiftui.\(sceneKey).root", v) }
            }
            .ignoresSafeArea()
            GeometryReader { safe in
                Color.clear.onChange(of: DuoJSON.object([("frameGlobal", .rect(safe.frame(in: .global))), ("size", .size(safe.size)),
                                                         ("safeArea", .insets(safe.safeAreaInsets))]), initial: true) { _, v in
                    model.set("swiftui.\(sceneKey).safe", v)
                }
            }
            if #available(iOS 27.1, *) {
                DuoProbeEnv271(model: model, sceneKey: sceneKey)
            }
            DuoProbeReadout(model: model, text: $text, typing: $typing, onPresent: trigger)
                .popover(isPresented: bind("popover")) { DuoPresentedProbe(kind: "popover", model: model) }
        }
        .onChange(of: DuoJSON.object([("h", .str(Self.name(hsc))), ("v", .str(Self.name(vsc)))]), initial: true) { _, v in
            model.set("swiftui.\(sceneKey).sizeClass", v)
        }
        .sheet(item: $sheet) { kind in
            switch kind {
            case .plain: DuoPresentedProbe(kind: "sheet", model: model)
            case .medium: DuoPresentedProbe(kind: "sheetMedium", model: model).presentationDetents([.medium])
            }
        }
        .fullScreenCover(isPresented: bind("fullScreenCover")) { DuoPresentedProbe(kind: "fullScreenCover", model: model) }
        .alert("Duo probe · alert", isPresented: bind("alert")) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("V7 里没有用 .alert；这里当参照")
        }
        .confirmationDialog("Duo probe · confirmationDialog", isPresented: bind("confirmationDialog"), titleVisibility: .visible) {
            Button("A") {}
            Button("B", role: .destructive) {}
            Button("Cancel", role: .cancel) {}
        }
        .fileImporter(isPresented: bind("fileImporter"), allowedContentTypes: [.json, .commaSeparatedText, .plainText]) { _ in }
        .photosPicker(isPresented: bind("photosPicker"), selection: $photo, matching: .images)
        .task { await startUp() }
    }

    private func startUp() async {
        if DuoProbe.wantsKeyboard {
            try? await Task.sleep(for: .seconds(1))
            makeKey()
            typing = true
        }
        if let kind = DuoProbe.presentKind {
            try? await Task.sleep(for: .seconds(1.5))
            trigger(kind)
        }
    }

    private func trigger(_ kind: String) {
        switch kind {
        case "share": presentShare()
        case "sheet": sheet = .plain
        case "sheetMedium": sheet = .medium
        default: showing = kind
        }
        model.set("swiftui.\(sceneKey).lastTrigger", .str(kind))
    }

    private func bind(_ kind: String) -> Binding<Bool> {
        Binding(get: { showing == kind }, set: { if $0 == false, showing == kind { showing = nil } })
    }

    private static func root(_ g: GeometryProxy) -> DuoJSON {
        var pairs: [(String, DuoJSON)] = [("size", .size(g.size)), ("safeArea", .insets(g.safeAreaInsets)),
                                          ("frameGlobal", .rect(g.frame(in: .global)))]
        if #available(iOS 27.1, *) {
            pairs.append(("reservedRegions", .object([
                ("occlusion", regions(g.reservedRegions(kind: .occlusion, options: .includeInactive))),
                ("division", regions(g.reservedRegions(kind: .division, options: .includeInactive))),
            ])))
        }
        return .object(pairs)
    }

    @available(iOS 27.1, *)
    private static func regions(_ rs: [ReservedRegion]) -> DuoJSON {
        .arr(rs.map { r in
            .object([("id", .str(String(describing: r.id))), ("kind", .str(r.kind == .occlusion ? "occlusion" : r.kind == .division ? "division" : "other")),
                     ("frame", .rect(r.frame)), ("margins", .insets(r.margins)), ("isActive", .bool(r.isActive))])
        })
    }

    private static func name(_ c: UserInterfaceSizeClass?) -> String {
        switch c {
        case .compact: return "compact"
        case .regular: return "regular"
        case nil: return "nil"
        @unknown default: return "unknown"
        }
    }
}

enum DuoProbeSheetKind: String, Identifiable {
    case plain, medium
    var id: String { rawValue }
}

/// 27.1 才有的两样：toolbarVerticalEdge（环境值）与 onHingeChange。
@available(iOS 27.1, *)
private struct DuoProbeEnv271: View {
    @ObservedObject var model: DuoProbeModel
    let sceneKey: String
    @Environment(\.toolbarVerticalEdge) private var edge
    @State private var updates = 0

    var body: some View {
        Color.clear
            .frame(width: 1, height: 1)
            .onChange(of: edge.map { $0 == .leading ? "leading" : "trailing" } ?? "nil", initial: true) { _, v in
                model.set("swiftui.\(sceneKey).toolbarVerticalEdge", .str(v))
            }
            .onHingeChange { old, new in
                updates += 1
                model.set("swiftui.\(sceneKey).hinge", .object([("updates", .int(updates)), ("old", Self.hinge(old)), ("new", Self.hinge(new))]))
            }
    }

    private static func hinge(_ c: DeviceHingeContext) -> DuoJSON {
        guard let h = c.hinge else { return .null }
        let s = h.status
        let name = s == .closed ? "closed" : s == .partiallyOpen ? "partiallyOpen" : s == .fullyOpen ? "fullyOpen" : "other"
        return .object([("status", .str(name)), ("angleDegrees", .num(h.angle.degrees))])
    }
}

/// 屏上那一页：标题、输入框、九颗钮、读数。
private struct DuoProbeReadout: View {
    @ObservedObject var model: DuoProbeModel
    @Binding var text: String
    var typing: FocusState<Bool>.Binding
    let onPresent: (String) -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: "DUO PROBE · #\(model.recordCount) · \(DuoProbe.tag ?? "-")")
                    .font(.system(size: 13, weight: .bold, design: .monospaced))
                TextField("keyboard probe", text: $text)
                    .focused(typing)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 13, design: .monospaced))
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(DuoProbe.presentKinds, id: \.self) { kind in
                            Button(kind) { onPresent(kind) }
                                .font(.system(size: 11, design: .monospaced))
                                .buttonStyle(.bordered)
                        }
                    }
                }
                ForEach(model.lines, id: \.self) { line in
                    Text(verbatim: line)
                        .font(.system(size: 9, design: .monospaced))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(8)
        }
    }
}

/// 弹出来的那一层：量自己在 global 坐标里的框（sheet / fullScreenCover / popover 有效；alert 一类系统画的看 uikit.presentedChain）。
private struct DuoPresentedProbe: View {
    let kind: String
    @ObservedObject var model: DuoProbeModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        GeometryReader { g in
            ZStack {
                Color.yellow.opacity(0.35)
                VStack(spacing: 8) {
                    Text(verbatim: "presented · \(kind)").font(.system(size: 15, weight: .bold, design: .monospaced))
                    Text(verbatim: "frame(in: .global) = \(Int(g.frame(in: .global).minX)),\(Int(g.frame(in: .global).minY)) \(Int(g.size.width))×\(Int(g.size.height))")
                        .font(.system(size: 11, design: .monospaced))
                    Button("Close") { dismiss() }.buttonStyle(.bordered)
                }
            }
            .onChange(of: DuoJSON.object([("kind", .str(kind)), ("frameGlobal", .rect(g.frame(in: .global))), ("size", .size(g.size)),
                                          ("safeArea", .insets(g.safeAreaInsets))]), initial: true) { _, v in
                model.set("presented.swiftui", v)
            }
        }
    }
}
#endif
