//
//  DuoRouteView.swift
//  finance · V7 / Shell / Duo（iPhone Duo 适配 D4 · 路由目的页的具名包装）
//
//  `RouteDestinations.view(for:)` 的返回类型是个很大的 opaque 类型（`scripts/measure-type-depth.py` 量到约 12 KB）。`DuoShell` 的第六个泛型实参（destination）
//  用这个具名结构体，类型里就只有它的名字，不会把那个 opaque 类型整个摊进 `DuoShell<…>` 的类型（类型深度，真机栈 1 MB）。
//  单独一个文件：`RootComposition.o` 里不带这一个符号（手机上它的类型深度和以前一样）。
//

import SwiftUI

struct DuoRouteView: View {
    let route: STRoute

    var body: some View {
        RouteDestinations.view(for: route)
    }
}
