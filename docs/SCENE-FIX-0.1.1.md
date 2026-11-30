# 0.1.1 场景获取修正测试版

## 实际问题与证据边界

2026-11-30，0.1.0 用户真机反馈：没有分屏，App 正常打开后弹出 `Timed out waiting for a live main scene after native launch.`。这是实际失败，不是已成功分屏。旧提示同时覆盖 scene=nil 和 PID 不可用，无法仅凭照片判断唯一根因。

## 本次代码改动

- 新增带 ABI 校验的 `SBDeviceApplicationSceneEntity.defaultEntityWithApplicationForMainDisplay:` → `sceneHandle` → `sceneIfExists`。核对 handle.sceneIdentifier 与 scene.identifier、管理器注册对象、进程 bundle 和 PID；不凭 bundle 拼 scene ID。
- base identifier 仅作候选，不再是唯一现代路径。保留受检查 legacy mainScene；可用时使用 `scenesMatchingPredicate:` 的对象 ABI，验证实际 NSArray/NSSet/NSOrderedSet，限制数量，筛选真实 UIKit scene 和匹配活进程。没有明确主句柄且匹配多个时拒绝，绝不随取第一个。
- 不调用 newEntity 或生成新场景的初始化器，不猜私有枚举 block 的调用约定，不读取私有 ivar/KVC，不接入原插件二进制。
- 成功取得后固定真实 scene ID；健康检查、关闭和析构恢复只查同 ID 的注册对象并核对原 PID/bundle，不因默认场景变化恢复错对象。
- 保留 8 秒等待，不以增加超时冒充修复。新提示区分 entity、handle、base、legacy、枚举、process=nil、PID ABI/零值、进程退出等阶段；不记录 App 内容、认证信息或对象图。
- 不改变管理器/UI/入口和 7 个偏好语义，不增加终止 App 行为。包和面板版本均为 0.1.1。

## 依据

原始参考 `TrollOpen-2.0.2-Continuation-Evidence/modules-core/slices/create.asm`：0xb88f4–0xb8910 明确使用 SBDeviceApplicationSceneEntity/defaultEntityWithApplicationForMainDisplay:；0xb7cfc 取 sceneIfExists，后续传入既有 scene 与 handle 走 reuse=YES。原 `TOJRAttachNative.m` 对二者一致性、真实 sceneID、clientProcess/PID/bundle 有对应防线。没有声称尚缺的原 helper 已全部恢复。

GitHub 原始生成头仓库 `nst/iOS-Runtime-Headers` 的 FrontBoard/FBSceneManager.h、FBScene.h、FBProcess.h 和 FrontBoardServices/FBSSceneSettings.h 提供场景注册查询、scenesMatchingPredicate:、specification 和进程声明；这些不是 iOS16.6.1 专属验证。所有实际使用方法仍须通过设备运行时 ABI gate。

## 验证与限制

`tools/test_scene_discovery.py` 从当前生产 .m 精确提取实际发现函数、PID/helper 和校验器，在 macOS Foundation 测试替身中执行；测试不重写另一套路由算法。覆盖 base ID 错配仍经真实句柄取得、唯一枚举、多场景拒绝、同 ID 替换、默认场景切换、PID=0/返回 ABI 错误、bundle 错配、异常回退、错误集合及非 UIKit scene 等。

本地可做真实 arm64e 对象编译和测试夹具对象编译；Apple runner 另外实际运行路由测试，再完整链接、签名、打 deb 和验包。结果以本次对应 commit/run/artifact 为准，不沿用 0.1.0 对象/哈希。路由替身测试不是私有 API 存在性、远程画面/触摸、PAC 硬件或真机分屏证明。

当前仍是启动已有 App 后复用 scene 的路线，冷启动可能先正常全屏打开 App；不是原版完整独立场景创建事务链。远程键盘焦点未实现。目标设备效果尚须复测，不能保证本次一定解决。

## 用户复测

保存工作、停止录屏/重要任务；关闭其他分屏/场景接管插件。安装 0.1.1 覆盖同包名旧版，重载 SpringBoard，保持单窗口，从设置页选一个普通、无未保存内容的 App 测试。先看是否出现真实浮窗及内容触摸，再测移动、迷你和关闭恢复；最后测试旋转。若仍失败，请完整截图新诊断及告知所选 App；不要循环重装同包。关闭总开关可停止继续发起托管。
