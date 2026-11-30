# 父线程整合记录 · 0.1.0 历史基线 · 2026-11-30

0.1.0 后续收到真机场景发现超时反馈，未实现分屏。以下是当时的源码整合和对象检查，不是成功运行结论；0.1.1 改动与复测边界见 `SCENE-FIX-0.1.1.md`。

本文件是源码整合记录，不是运行/真机通过证明。独立审查原报告保留其检查基线；父线程随后修改后的代码不能直接沿用 worker 旧对象的验证结果。

## 修复

- 全部场景获取/健康检查/恢复/全屏验证统一使用带 ABI 检查的现代 base-scene→FBSceneManager 获取链，保留受检查的 legacy fallback。
- 注册锁屏通知失败时不开放窗口；管理器在显示及异步落点实时 fail-closed 检查，锁定先隐藏/resign 再释放。
- close-all/锁定/禁用使 picker 回调代际失效；同一个旧 root/overlay 的迟到 completion 不可操作新 UI。
- 单窗模式只保留一个已有可用窗口和最近一个 pending 替换，替换失败不主动删除已有窗口；配置收紧先区分 ready/pending。
- 错误 modal 串行，归还 key window 须匹配当前 overlay/代际、同 UIWindowScene、最后一层 modal 已关闭且实时解锁。程序关闭使用实际 dismiss completion，不将单次主队列延后当作完成。
- backend 的 resize BOOL 仅表示提交。新增真实 `session-layout-confirmed` 本地事件，只有 native completion、代际、scene 健康及 frame/orientation 回读均通过后才发；manager 按当前几何核对后才晋升持久缓存。pending 时普通移动/关闭不保存未经确认的内容几何。
- 同步尺寸拒绝可回放 UI；异步拒绝/超时则关闭失效 session 并保留原缓存，不声称已完成原生异步回滚。
- restore ACK 若仍有更早未确认的写入，不自动解除隔离，需重载 SpringBoard 后再测试，防止不明顺序的迟到写覆盖后错误复用。
- 非正常释放的 dealloc 安全网只对原 scene/原 process/PID/bundle 做设置恢复，并使用同一隔离规则；不终止进程。
- 设置页及 README 明示远程键盘焦点缺失、未真机、实验测试版边界。

## 本地最终检查

父线程对最终五个主源码及 Prefs 一共六个 `.m` 实际执行现代 arm64e wrapper：ARC、blocks、`-Os -Wall -Wextra -Werror`；六个对象均退出 0、诊断为空，Mach-O MH_OBJECT/cputype arm64/cpusubtype `0x80000002`，源码前后 SHA 无变化。初次整合发现的倒序枚举静态类型和 dealloc 未用变量问题已修复后完整重跑。

`tools/verify.py --source` 与 `sh -n build.sh` 通过。路径中 16.5 SDK 的实际 metadata 是 16.4。对象检查结果和哈希存于父工程外的 `verification/final/RESULTS.json`；完整生产包必须另经 macOS/Apple 原生云链接、签名和验包。

## 仍需设备验证

真实主场景获取与原生 presenter 路由、跨进程触摸、旋转接受、锁屏生命周期、Settings 规范路径权限、关闭/全屏恢复与其他插件兼容。remote keyboard focus 没有实现；本地模型/对象/云编译均不能补足这个能力。
