//
//  AppRouter+DuoBackLabel.swift
//  finance · V7 / Shell / Duo（iPhone Duo 适配 · D5b：还留着字的返回钮写右格的频道名）
//
//  契约 `docs/v7/duo/CONTRACT.md` §3.2 末条、D5-NOTES ⑥-3：两格时掌柜层顶上那一页（例：从掌柜页眉进的「设置」「回执」）的返回按下去是退掌柜栈，
//  退空之后露出来的是右格的 `mainChannel`；而页面拼返回字用的是 `router.channel`，两格时它在掌柜层显示着（或这一拍预约了掌柜栈）时读成 `.keeper`，
//  字就写成「掌柜」，按了却回到街区一类。贴着条时返回只有图标（读屏念这个字），内屏竖着（上格没有条）时字看得见。
//
//  ⛔ 一格（普通 iPhone、Duo 的外屏 / 分屏 / 兜底）逐字读 `channel`，和改之前每个页面里写的 `router.channel` 是同一个值（RULINGS G3-1）。
//

import Foundation

extension AppRouter {
    /// 拼返回钮上的字用的频道：两格时 = `mainChannel`（掌柜层退空后露出来的那一格）；一格时 = `channel`（逐字原样）。
    ///
    /// 两格时不读 `channel`：掌柜层显示着、或这一拍预约了掌柜栈（`go(.keeper)` 之后到这一拍结束）它都读成 `.keeper`（契约 §3.2），
    /// 而 `mainChannel` 在这些时刻都是稳的。两格时 App 格不在掌柜层、栈在 `mainChannel` 上时两者本来就相等。
    var backLabelChannel: STChannel {
        switch arrangement {
        case .single: return channel
        case .dual: return mainChannel
        }
    }
}
