# Manager / Entry 有界只读审查

## 范围与证据边界

- 目标：独立自由分屏，iOS 16.6.1 / RootHide / arm64e；公开 GitHub 云编译已由用户确认，本报告不修改仓库、构建或设置。
- 主审：`Sources/AxsOpenSplitManager.m`、`Sources/AxsOpenSplitEntry.m`。仅为核对契约读取 Manager/Window/SceneSession/Config 头文件及 `AxsOpenSplitWindow.m`、`AxsOpenSplitSceneSession.m` 的相关调用；未继续检索参考工程或网络。
- 只写本文件。没有编译、注入、运行真机或验证 iOS 私有 ABI 的实际存在性；下文是源码可推导问题，不等于真机复现。
- 主审基线（UTC 2026-11-30 03:42）：Manager SHA-256 `e5b02456b19afbffda74e36684784c03034084973197146c8710ce908b040746`；Entry SHA-256 `f7998681a7485f2eb17d8fb0432493b98b14c700bd0119cda64424cd53ca5673`。UI/backend 正并行收尾，涉及它们的结论须在合并后复核。行号以下述基线为准。

## 应在交付前修复的确定问题

### M1 / P1：锁屏检查在异步落点使用缓存，不是实时 fail-closed

**位置**：Entry 36–39、111–128；Manager 148–151、195–211、226–248、251–261。

`lockedNow()` 对未知状态返回 YES 是正确的；但 Manager 显示 UI、完成 open 和 modal dismiss 后打开应用，仅检查 `axs_opensplit_locked`。该值只在安装及通知回调中更新。`notify_register_dispatch` 的结果也未检查。

**可推导交错**：解锁态开始 open → 系统已转锁屏，但主队列 lockstate 回调尚未执行 → open completion 先执行，看到旧的 NO 并挂上 presentationView。Picker dismiss completion 也存在相同落点。不能据此宣称已证明用户可在锁屏上看到内容，但代码确实允许在实时锁定后提交 hosted UI，不满足严格 fail-closed；注册通知失败还可能使旧的 NO 长期保留。

**最小修复**：将当前 Entry 已有的、带 ABI 检查的实时锁查询提炼为可共享函数/注入的查询块；Manager 在 open、showPicker、showError，以及 open/dismiss/fullscreen 等异步落点重新查询，未知按锁定处理并关闭/不显示。检查 `notify_register_dispatch` 返回状态；监控不可用时不得开放窗口。锁定时先隐藏 overlay、使待办 token 失效，再释放会话，避免关闭逻辑或回调先操作可见 UI。不能仅在入口再查一次代替异步落点检查。

### M2 / P1：closeAll 没有取消 picker 的待执行选择，迟到 dismiss 可重新打开应用

**位置**：Manager 175–180、259–261。

Picker 的 `dismiss` completion 无条件恢复 key window、执行传入的 open block。`closeAll` 清空 records/root/overlay，却不使这个 completion 失效。

**可推导交错**：用户选 App → animated dismiss 尚未完成 → 收到 close-all（或关闭总开关再打开）→ 旧 completion 执行 → `openApplication` 在当前已解锁且 enabled 时创建新窗口。closeAll 的关闭意图被旧 UI 回调撤销。锁定后又很快解锁同样不能仅靠布尔锁状态取消旧选择。

**最小修复**：Manager 增加 UI/operation epoch，`closeAll`、锁定、禁用时递增；picker 显示/选择时捕获 epoch 和具体 root/overlay。dismiss completion 只可在 epoch 及对象身份均匹配、实时解锁且 enabled 时执行打开；过期 completion 不操作当前 key window 或新 UI。保留现有 `record.closed` / records 成员检查，它们已经正确挡住被关闭 session 的迟到 open completion，但不覆盖 picker。

### M3 / P1：把“resize 已提交”保存成“已接受”，异步失败没有 content rollback

**位置**：Manager 284–299；对照 Session 383–446、Window 451–473 和 493–523。

Session 当前明确规定 `resizeToSize:...` 返回 YES 只代表 updateSettings 已提交；ACK/超时在之后到达，失败走 session invalidation。Manager 却在 YES 分支立即覆盖 `acceptedLayout`；紧接着 Window 的 `windowDidChangeLayout` 又覆盖并落盘。Session invalidation 时 `removeRecord` 还会保存当前布局。于是未经 ACK 的内容方向/尺寸会变成回滚基线和下次启动缓存；超时/ACK 不匹配时窗口被移除，并不是恢复上次已确认的 UI content layout。

**最小修复**：给内容尺寸事务提供真实的异步成功/失败结果和 transaction ID。Manager 只有在对应 ACK 验证通过后才能更新 confirmed content layout 和持久化其宽高/方向；pending 时普通移动/缩放回调不能晋升未确认的 content 字段。失败时，在 session 仍有效的条件下先恢复已确认 native settings 并等 ACK，再在 `restoringLayout` 保护下恢复 UI；如果 backend 已失效，只能关闭并保留最后确认缓存，不得声称 rollback 成功。若本轮坚持同步 BOOL 接口，最小安全降级是暂禁内容尺寸/方向改变、保留纯外观缩放，明确异步 rollback 未实现，而不是把 submitted 当 accepted。

同步返回 NO 时已有 `restoringLayout` 防递归及 `acceptedLayout` 回放，不应删除；问题在异步接受语义和缓存提交时机。

### M4 / P2：singleWindow 是“先完成者胜”，还会无界累积 pending；配置收紧会提前丢掉可用旧窗

**位置**：Manager 182–185、213–233。

singleWindow 分支绕过 limit 拒绝，允许多个不同 App 同时 opening。任一完成者在 233 行删除所有其他 record，连用户稍后请求、尚在 opening 的 record 也删掉。因此 B→C 连点后 B 先完成就会取消 C，而不是按最后选择替换；同时 pending 数量没有单窗模式自己的上界。配置通知在 records 超限时从 firstObject 开始删除，不区分 ready/pending：旧可用窗 A + 待打开 B，收紧为 singleWindow 即先删 A，随后 B 失败就一个也不剩，违背“取得新 presentation 前保留旧窗”的现有注释。

**最小修复**：分开 ready 与 pending-replacement；单窗模式至多保留一个 ready 旧窗、一个最新 pending。新选择取消旧 pending；只有最新请求 epoch 的成功回调可替换 ready；失败则保留旧窗。配置收紧先取消多余 pending，再收缩 ready 数，不能让一个未成功 replacement 挤掉最后可用窗。现有多窗模式 count 包含 pending，避免并发超额，这点应保留。

### M5 / P2：key window 恢复没有 modal 层级/overlay 身份约束

**位置**：Manager 163–180、191–205、259、266。

`showError` 可以在 picker 仍显示时叠加 alert，例如已有 open 仍在等待，用户打开 picker，此时 open 失败弹 alert。alert action 无条件把 `previousKeyWindow` 设为 key，即使底下 picker 还需要保持 key 来输入搜索。其 dispatch_async 也不等于 dismissal 完成；cleanup 若此时仍看到 presented controller 就返回，之后没有可靠的 alert-dismiss cleanup。旧 picker 的 dismissal/delegate 同样会无条件恢复 key，可能干扰新的 overlay/modal。锁定 closeAll 仍会强制 makeKeyWindow 上次的非锁屏窗口，不应将此行为当成锁屏恢复策略。

**最小修复**：统一一个 overlay-local modal/key lease（与 M2 的 epoch 共用）；仅在该 overlay 仍是当前对象、仍为 key、最后一层 modal 确认消失时，才恢复捕获于同一 UIWindowScene 且仍有效的旧窗口。alert 关闭应在真实 dismiss completion/生命周期落点处理，不依靠一次主队列延迟。过期回调、锁屏关闭不强制旧窗口重新成为 key；锁屏时隐藏/resign overlay，交回系统锁屏窗口管理。overlay 仍有任一 modal（例如 alert 关闭后留下 picker）时维持 overlay key。普通 hosted 窗口展示本就不应该抢 key。

## 未发现确定阻塞的部分（不是设备通过结论）

### 原生桌面 hook ABI

Entry 100–106、130–143 对 shortcut action 验证 `void` 返回、5 个含 self/_cmd 的参数及三个对象参数；分别检查实例与元类，原函数指针也分别保存。items 验证 2 参数、对象返回；使用 `SBSApplicationShortcutItem` 而不是 UIKit 同名类。`didMoveToWindow` 是已知 UIView 的无参 void ABI，并先为 SBIconView 建本类实现再 hook，没有直接改全体 UIView。按现有源码没有足够依据指出一个确定的 shortcut hook ABI 错误，也不应凭空改 selector 或猜返回值。

这些检查只能保证“存在且基本签名匹配才挂钩”，不能证明目标 iOS 16.6.1 的 selector 实际存在、菜单到 action 的真实分派、Substrate/RootHide/arm64e 注入及 PAC 兼容。目标缺方法时日志/Picker fallback 合理；不能称桌面原生菜单已真机支持。

### App 内容触摸

Manager 18–40 的 root/overlay 空白 hit-test 返回 nil，未在全屏透明区域吞触摸。Window 当前 chrome 的空白中心 hit-test 返回 nil，且 viewport 排在 chrome 上面；普通内容不是一整层透明手势罩。普通模式 pinch 的 shouldReceiveTouch 排除 viewport 子树；hitTest 只请求外观焦点，不把 remote view 的命中换掉。因此当前静态代码未见“外观层盖住整个 App”的确定阻塞。miniCover 只在 mini 模式显示，是有意用于恢复/拖动。

后续 UI 合并不得将整个 chrome bringToFront 后让透明中心/覆盖层接收普通内容触摸，也不得把 pinch 无条件覆盖到 remote view。真实跨进程触摸链和内容内单指/双指交互仍须设备验证。

### Native keyboard focus 明确未实现

Session 的 `setFocused:` 当前只发 warning/notification，不建立 remote keyboard focus 路由。Manager 的蓝框、置顶、调用 setFocused、Picker 的本地 key-window 输入，都不能证明宿主 App 能唤起或切换键盘。不得添加猜测的私有 focus 方法或宣称完整多 App 键盘支持；如用户验收要求原生键盘焦点，此项本身是已知未完成能力，必须在发布/验收说明中保留。

## 修复后的最小验证清单

下列都是待执行，不是本次测试结果：

1. 主线程可控 stub：延迟 open ACK，先把实时锁查询变 YES、后投递锁通知；应不 attach、不弹 modal。模拟锁通知注册失败应拒绝开放。
2. Picker 选择开始动画后 closeAll；再解锁/重启用，旧 completion 不可打开 App、不可恢复新 UI 的 key。
3. 单窗 A ready，连续 B/C；两种 completion 顺序及 C 失败都只按最新请求策略执行，pending 有上界。配置收紧不能用失败 pending 替掉最后 ready。
4. 尺寸事务：同步拒绝、异步 ACK 不匹配、超时、连续旋转、pending 时移动/缩放、事务中 close；确认缓存只含已确认内容字段，晚 ACK 不复活窗口。若采用降级，应明确方向/内容 resize 被禁用。
5. Picker 上方错误 alert 关闭后搜索仍可输入；modal 交错、交互式下拉关闭、锁屏关闭不抢走当前系统/新 modal 的 key。
6. 在目标 iOS 16.6.1 / RootHide / arm64e 的实际注入环境检查 ABI gate 日志、原生菜单分派、普通 App 点击/滚动/地图双指、外观边条及 mini。云编译成功不是这些项目通过的证据。

## 结论

建议先阻塞交付 M1–M3，随后一并修复 M4–M5；原生桌面 hook 与普通 App 触摸目前没有查到确定源码阻塞，但不具备真机通过证据。原生 keyboard focus 仍明确未实现。父代理负责源代码修改、编译和最终合并复核，本报告没有修改任何源、设置或构建文件。
