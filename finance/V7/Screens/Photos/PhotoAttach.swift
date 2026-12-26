//
//  PhotoAttach.swift
//  finance · v7 共用的「给一条记录附一张照片」：PHOTO 一行 / 全屏看 / 相机
//
//  C9 一件东西的保修（`WarrantySheet`）和 A6 一张小票（W1b 接）共用这一份，样子和行为就是原来 C9 的那一套：
//    · `PhotoAttachRow`：PHOTO 一行。有照片 =「值 +〔看〕」→ 全屏看；没有 =「还没有 · 拍一张或选一张」+〔拍〕〔选〕（模拟器没有相机就不摆〔拍〕）。
//    · `PhotoAttachViewer`：全屏看（页面地图 C10）：黑底大图 +「换一张」（只能选，不能拍）/「不要了」/「好」。
//    · `PhotoAttachCamera`：拍一张（`UIImagePickerController` 的相机）。
//    · `PhotoAttachState`：这一行现在算「有照片」还是「没照片」（纯逻辑，单测钉着）。
//  照片只留在这台手机上（`PhotoStore`：Documents/Photos），库里只记文件名。
//  · 拍好 / 选好 / 全屏看里「换一张」：图先存进 `PhotoStore`（存的时候缩到长边 `PhotoStore.maxLongEdge`），再把新文件名交给调用方（`onReplace`）；
//    「不要了」交 `onRemove`。这个文件自己一个库也不写——两边写库的时机不一样，由调用方定：
//    C9 把文件名记进草稿，按「保存」才写进那一件（这一趟新存、没用上的文件由 C9 自己收拾）；A6 当场写进这张小票（W1b 接）。
//  · 文件名在、文件不在（换手机 / 从备份恢复之后）：按「没有照片」画，〔拍〕〔选〕照常能点，不会出现点了〔看〕却是空白的一页。
//

import SwiftUI
import PhotosUI
import UIKit

/// 一行现在算「有照片」还是「没照片」：文件名不空、`PhotoStore` 里那个文件真的在，才算有。
enum PhotoAttachState: Equatable {
    case none
    case attached(String)

    static func resolve(_ fileName: String?) -> PhotoAttachState {
        guard let fileName, PhotoStore.exists(fileName) else { return .none }
        return .attached(fileName)
    }

    var hasPhoto: Bool {
        if case .attached = self { return true }
        return false
    }
}

/// PHOTO 一行：有照片〔看〕；没有〔拍〕〔选〕。
struct PhotoAttachRow: View {
    /// 这一行现在指着哪张（草稿 / 库里的文件名；nil = 没有）。文件不在就当没有。
    let fileName: String?
    /// 有照片时那一格的值（C9 传「发票照片 · 1 张」）。
    let valueText: String
    let lang: String
    /// 拍好 / 选好 / 全屏看里「换一张」：新图已经存进 `PhotoStore`，收到的是新文件名。
    var onReplace: (String) -> Void
    /// 全屏看里「不要了」。
    var onRemove: () -> Void
    /// 图存不进 `PhotoStore`（题 464 B；以前悄悄返回、什么提示都没有）：调用方把它放进自己那一页现成的失败位
    /// （A6 = `ReceiptCopy.paperJam`，C9 = `StickerCopy.paperJam()`，都是「出票口卡纸了，再来一次」，降级时是各自现成的那句）。不写新字。
    var onSaveFailed: () -> Void = {}

    @State private var pickerItem: PhotosPickerItem?
    @State private var showCamera = false
    @State private var showViewer = false

    var body: some View {
        let has = PhotoAttachState.resolve(fileName).hasPhoto
        Group {
            if has {
                Button { showViewer = true } label: {
                    STField(k: "PHOTO", v: valueText, tight: true) {
                        STTag(StickerCopy.view(lang), style: .ghost)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(STPressStyle())
                .stTouchTarget()
            } else {
                STField(k: "PHOTO", v: nil, placeholder: StickerCopy.photoPlaceholder(lang), tight: true) {
                    HStack(spacing: 4) {
                        if PhotoAttachCamera.isAvailable {
                            Button { showCamera = true } label: { STTag(StickerCopy.snap(lang), style: .ghost) }
                                .buttonStyle(STPressStyle())
                                .stTouchTarget()
                        }
                        PhotosPicker(selection: $pickerItem, matching: .images) {
                            STTag(StickerCopy.pick(lang), style: .ghost)
                        }
                        .buttonStyle(STPressStyle())
                        .stTouchTarget()
                    }
                }
            }
        }
        .onChange(of: pickerItem) { _, item in load(item) }
        .fullScreenCover(isPresented: $showCamera) {
            PhotoAttachCamera { image in if let image { store(image) } }
                .ignoresSafeArea()
        }
        .fullScreenCover(isPresented: $showViewer) {
            PhotoAttachViewer(fileName: fileName ?? "", lang: lang,
                              onRemove: onRemove,
                              onReplace: { store($0) })
        }
    }

    private func load(_ item: PhotosPickerItem?) {
        guard let item else { return }
        Task { @MainActor in
            if let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data) {
                store(image)
            }
            pickerItem = nil
        }
    }

    private func store(_ image: UIImage) {
        Self.store(image, onReplace: onReplace, onSaveFailed: onSaveFailed)
    }

    /// 存图：成功 → 把新文件名交给 `onReplace`；存不进去 → `onSaveFailed`（单测注入一个会抛错的 `save`）。
    static func store(_ image: UIImage, save: (UIImage) throws -> String = PhotoStore.save,
                      onReplace: (String) -> Void, onSaveFailed: () -> Void) {
        guard let name = try? save(image) else { onSaveFailed(); return }
        onReplace(name)
    }
}

// MARK: - 相机 / 看照片

/// 拍一张（`UIImagePickerController` 的相机；模拟器没有相机就不摆这颗）。
struct PhotoAttachCamera: UIViewControllerRepresentable {
    static var isAvailable: Bool {
        #if DEBUG
        if debugShowsCameraTag { return true }
        #endif
        return UIImagePickerController.isSourceTypeAvailable(.camera)
    }

    #if DEBUG
    /// 调试口子（只在 DEBUG 构建里有，Release 编译期就没有；题 460 量「还没有 · 拍一张或选一张」那一行用）：模拟器没有相机，〔拍〕那颗不摆，
    /// 那一行就比真机上少一颗钮、量不出真机上的折法。启动参数 `-STDebugShowCamera`（只在夹具模式 `-v7Fixture mockup` 下认）让它摆出来；
    /// 点〔拍〕在模拟器里会打不开相机，只拿来看版式。单测也能直接把 `debugForceAvailable` 设成 true。
    @MainActor static var debugForceAvailable = false
    @MainActor static var debugShowsCameraTag: Bool {
        debugForceAvailable
            || (V7LaunchOptions.isMockupFixture && ProcessInfo.processInfo.arguments.contains("-STDebugShowCamera"))
    }
    #endif

    var onDone: (UIImage?) -> Void
    @Environment(\.dismiss) private var dismiss

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let vc = UIImagePickerController()
        vc.sourceType = .camera
        vc.delegate = context.coordinator
        return vc
    }

    func updateUIViewController(_ vc: UIImagePickerController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let parent: PhotoAttachCamera
        init(_ parent: PhotoAttachCamera) { self.parent = parent }

        func imagePickerController(_ picker: UIImagePickerController,
                                   didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            parent.onDone(info[.originalImage] as? UIImage)
            parent.dismiss()
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            parent.onDone(nil)
            parent.dismiss()
        }
    }
}

/// 全屏看照片：换一张（`PhotosPicker`）/ 不要了 / 好。
struct PhotoAttachViewer: View {
    let fileName: String
    let lang: String
    var onRemove: () -> Void
    var onReplace: (UIImage) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var pickerItem: PhotosPickerItem?

    var body: some View {
        VStack(spacing: 16) {
            if let image = PhotoStore.load(fileName) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                Spacer()
            }
            HStack(spacing: 10) {
                PhotosPicker(selection: $pickerItem, matching: .images) {
                    STButton(L("换一张", "Replace", lang), style: .paper, small: true, expand: true).label
                }
                .buttonStyle(STPressStyle())
                STButton(L("不要了", "Remove", lang), style: .danger, small: true, expand: true) {
                    onRemove()
                    dismiss()
                }
                STButton(StickerCopy.done(lang), style: .lime, small: true, expand: true) { dismiss() }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 16)
        }
        .background(ST.Color.black.ignoresSafeArea())
        .onChange(of: pickerItem) { _, item in
            guard let item else { return }
            Task { @MainActor in
                if let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data) {
                    onReplace(image)
                }
                pickerItem = nil
                dismiss()
            }
        }
    }
}
