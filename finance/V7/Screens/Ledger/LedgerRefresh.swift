//
//  LedgerRefresh.swift
//  finance · v7 屏幕组 U4
//
//  账本几页的数据都是重画时现取的（`LedgerHomeModel.load` 等）；库里存了东西（任何 `ModelContext` 存盘：记一张、收摊、改金额、
//  撤销、快捷指令进来的小票…）就让页面重画一次。SwiftData 的 `ModelContext.didSave` 可能从后台上下文发出来，这里一律转到主线程再动 @State。
//

import SwiftUI
import SwiftData
import Combine

extension View {
    /// 库存盘之后（主线程）调一次 `action`。
    func onLedgerDataChange(_ action: @escaping () -> Void) -> some View {
        onReceive(NotificationCenter.default.publisher(for: ModelContext.didSave).receive(on: DispatchQueue.main)) { _ in
            action()
        }
    }
}
