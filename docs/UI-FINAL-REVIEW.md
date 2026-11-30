# UI 最终复核（源码冻结）

时间：2026-11-30 11:38:34 +0800 最终编译。交付范围仅 `Sources/AxsOpenSplitWindow.m`、`Headers/AxsOpenSplitWindow.h`、`docs/INTERACTIONS.md` 和本报告。没有修改 manager/backend/config/build/prefs，没有 GitHub 写入、安装或运行新二进制。支持 UI 类均在 `.m` 内，未引入额外文件。

## 冻结接口与实际行为

- 冻结头文件与五个 delegate selector 不变，尺寸请求仍是 `void`。窗口是 `UIView`，父负责 UIWindow、session、焦点置顶及持久文件。
- `axs_opensplit_initialScale()` 现在实际作用于初始 frame 和 mini 恢复种子；有限值限制 .2…1，非有限回退 .62。恢复已有布局优先。逻辑 `sceneSize` 不乘 visual scale。
- backend 原生 presentationView 直接装入逻辑尺寸 host，host 做等比 transform。没有 UIWebView、截图当 live content、空白成功替身或原版鉴权/设备代码。
- 蓝色 tap mini/恢复，drag 等比缩放；绿色 tap 请求全屏、.35 秒 long press 旋转、drag 移动；黄色/橙色 tap 请求关闭、drag 移动。颜色/区域图/方向 1→3→2→4→1 对照参考 owner-chain；不复用原二进制。
- 普通模式的 pan 仅装在彩色区域；pinch 只接受从外露彩色边缘开始的触点，拒绝原生内容子树。mini 仅透明 cover 接管恢复/移动输入，实际原生内容仍显示。
- ring 在内容下方，透明中间不命中。窗口 `pointInside:` 扩展半个触控条厚度，`hitTest:` 保留原生返回对象；父 root 不可仅按内容 frame 排除外侧手柄。
- mini 记录正常 center/scale；mini 移动不覆盖记录；恢复后重新屏幕 clamp。capture/apply 持久化完整 mini/restore 状态。
- 持久布局先整体检查：字典类型、bundle、schema1、有限 NSNumber、64…4096 逻辑尺寸、1…4 整数方向与横竖一致、.01…3 比例、有限规范化坐标、mini bool/0/1。非法值原子拒绝，合法离屏值 clamp。
- 修复确定几何问题：拒绝 origin+size 溢出的约束矩形；clamp 按最终 scale 对应的 ring 求 fit 并统一 bounds 的宽高比，不再使用旧的过大 ring 留白。

## 尺寸失败与父端接线

UI 在 synchronous `requestsContentSize:orientation:` 前设置目标逻辑尺寸；不能从 `void` 回调判断 backend 成功。只读核对当前父 manager：已有 `acceptedLayout`、backend resize 失败后 re-apply、`restoringLayout` 防递归请求/保存。UI 在回调之后才发最终 layout change，故同步回滚后的实际布局被捕获。此结论是源码复核，不是失败场景真机测试。没有擅自改成 BOOL 或扩展冻结接口。

## 最终真实编译

```sh
/var/minis/shared/toolchains/arm64e-modern/clang++ \
  -target arm64e-apple-ios16.0 \
  -isysroot /var/minis/shared/toolchains/sdks/iPhoneOS16.5.sdk \
  -x objective-c -fobjc-arc -fblocks -O2 -Wall -Wextra -Werror \
  -c Sources/AxsOpenSplitWindow.m -o /tmp/AxsOpenSplitWindow.final.arm64e.o
```

退出 0，diagnostics 0 字节，无 warning suppression。Alpine clang 21.1.2。SDK 路径 16.5，但真实 metadata：Version 16.4 / DisplayName iOS 16.4 / CanonicalName iphoneos16.4。Mach-O header：magic 0xfeedfacf、CPU 0x0100000c、subtype 0x80000002、MH_OBJECT 1。解析符号表：真实窗口类 defined；父 `_axs_opensplit_initialScale` strong undefined（对象编译正常，由父链接提供）。

| 输入/产物 | 字节 | SHA-256 | CRC32 |
| --- | ---: | --- | --- |
| Sources/AxsOpenSplitWindow.m | 29348 | f4fd426ec73097cbbb01f7e679fe79118cc45d8a034607592e2b964e7384815b | 6f77a452 |
| Headers/AxsOpenSplitWindow.h | 1684 | 82c478f99a58b3e6df7d0778df50021d02a96e8e217025e7e39c589b978cd8a0 | 539af785 |
| /tmp/AxsOpenSplitWindow.final.arm64e.o | 113104 | e24332bfbcb001a00eaeea3bd5b31127d6aa422d5eac41597a42671691c24d97 | 未记录 |

最后编译后没有再修改 `.m` 或 `.h`。空编译日志 `/tmp/AxsOpenSplitWindow.final.compile.log`。旧 `/tmp/AxsOpenSplitWindow.arm64e.o` 不是最终产物。

## 检查边界与缺口

- Python 固定种子 620 的 20000 组几何模型输入通过：逻辑尺寸64…4096、约束宽高80…2000、比例.01…3，检查最终内容+ring在边界内。此模型测试不执行 ObjC/UIKit，也不是触摸/远程画面测试。
- 头文件冻结、真实对象编译/架构/符号/哈希已检查；没有进行本单元完整链接、云构建、deb 打包、安装或真机运行。父负责完整集成和云验证。
- 没有 runtime device。真实远程触摸、键盘、焦点、mini 动画、目标 App 方向支持、后台存活及失败回滚仍待真机测试。
- 黄色长按杀后台、角落长按重启/比例/布局、速度全屏/关闭、小窗滑出关闭、原版多屏/停靠策略均未实现且不宣称已实现。正常 pinch 特意只从 chrome 开始以保护 App 自身手势。
- 极端小于最小可渲染内容+ring 的 parent bounds 不可能完全容纳窗口；正常屏幕 safe area 在模型测试范围内。不要把此 UI 单元编译通过称为 end-to-end scene 成功。
