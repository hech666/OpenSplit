# 自由分屏 / OpenSplit：构建与验收

## 身份与范围

独立实现，包域 `com.axs.opensplit`，Objective-C 类前缀 `AxsOpenSplit`。
Theos 主 target 为 `OpenSplit`，因此生成 `OpenSplit.dylib` 并使用同名过滤器 `OpenSplit.plist`。
只注入 `com.apple.springboard`，设置 bundle 为 `AxsOpenSplitPrefs`，不注入设置进程的主 tweak。
默认仅支持原生 RootHide、thin arm64e、最低 iOS 16.0。不是把 rootless deb 改架构标签。
没有安装、注销、自动触发云任务、push、仓库创建或 Release 步骤。

## 编译定义

唯一架构与 deployment target 定义在 `AxsOpenSplitBuild.mk`：
`ARCHS := arm64e`、`TARGET := iphone:clang:16.5:16.0`。
`16.5` 是工具链 SDK 目录名，不是声称 SDK 内部版本；本机该目录的 SDKSettings 实际为 iOS 16.4。
主工程收集 `Sources/*.m` 和可选 `Hooks/*.xm`，使用根 `Headers/`、`Sources/`。
目前入口是 plain Objective-C，无 `.xm` 时不运行 Logos 转换。新增 `.mm` 或子目录须显式扩充收集规则。
主工程链接 UIKit、Foundation、QuartzCore、CoreFoundation、substrate 和 roothide；后者供配置层实际调用官方 jbroot()，不是私有框架盲链。远程场景私有类由 backend 动态探测。
不要盲目新增不可用的 private framework 链接项。面板实际使用 Preferences 私有框架和官方 `libroothide`。
ARC、blocks、`-Wall -Wextra` 均启用，不屏蔽告警。链接使用 `-undefined error`，不以 dynamic_lookup 掩盖缺失符号。

## 生产构建条件与入口

需要 macOS、Apple Xcode 16.4 clang/linker、Python 3、make、Perl、dpkg-deb、xz、ldid。
`THEOS` 指向带完整递归 submodules 的原生 `roothide/theos`，必须有官方 `roothide.h`、RootHide mod、其库与 Preferences 桩。
SDK 安装于 `$THEOS/sdks/iPhoneOS16.5.sdk`。只读 doctor 不安装依赖。

```sh
export THEOS=/absolute/path/to/native-roothide-theos
python3 tools/verify.py --source
python3 tools/doctor.py --require-build
sh build.sh roothide
python3 tools/verify.py --source --packages
```

`build.sh` 无参数也只构建 RootHide；其他 scheme 拒绝。每次先 clean，再 package，失败停止；不调用 install/respring。生产编译通过 `xcrun --find clang/clang++` 显式设置 TARGET_CC、TARGET_CXX、TARGET_LD，确保主工程与面板均由选中 Xcode 的 Apple 工具编译链接。
`--packages` 检查 packages/ 内所有 deb，旧包不兼容时应自行移出该目录后重建，不会悄悄忽略旧包。

## 云端入口：仅手动构建与 artifact

`.github/workflows/build.yml` 仅声明 `workflow_dispatch`，权限 `contents: read`。
不监听 push/tag，不包含 release、仓库创建、提交或安装操作。必须经用户许可才上传源码或手动启动。
runner 固定 `macos-15`，显式选择 `/Applications/Xcode_16.4.app`，该路径不可用即失败，不回退未知工具链。
Homebrew 主机工具未锁二进制版本；不是逐字节可重复构建声明。
固定源码依赖：

- `roothide/theos`：`958fea4f779943505b15b93c88bb4db8d97b346d`，递归 submodules。
- `theos/sdks`：`0222fd5413cf4b9af096f37b4621afa2688572f7`，取 `iPhoneOS16.5.sdk`。
- `actions/checkout`：`3d3c42e5aac5ba805825da76410c181273ba90b1`。
- `actions/upload-artifact`：`cf430e030ddbb5b0abf93d22962f4752f3646cd9`。

Theos 和 SDK commit 在本轮通过 GitHub API 确认存在；不是猜测 hash。
工作流设计复用既有原生构建资料中的可核对依赖，但没有本轮云编译成功记录。
成功仅上传 deb、toolchain-report、package-verification 和 build log；失败尽量上传诊断。版本暂为独立工程 `0.1.0`，不自动发布。

## 设置：唯一写入方与沙盒语义

面板是唯一设置写入方，不在加载时种下默认值。只写自己的 7 个设置键；保留未改键，不写预留 layouts。
默认：enabled=NO、singleWindow=YES、persistLayout=YES、initialScale=0.62、windowLimit=5（0 不限）、longPressEnabled=NO、longPressDuration=0.5。
规范文件：未转换逻辑路径 `/var/mobile/Library/Preferences/com.axs.opensplit.plist` 经官方 `jbroot()` 转换**一次**。
不使用 Settings 的沙盒 HOME，不扫描随机根，不读写原插件域，不把系统框架加 jbroot 前缀。
已有配置若损坏或不可读，保存失败并提示；不会覆盖损坏数据。写入为原子替换。
仅在文件不存在时，用自己持久域的快照作兼容初始值；不复制全局 defaults。
成功写规范文件后，将完整快照镜像到同域 NSUserDefaults，再发 `com.axs.opensplit.preferences-changed`。
镜像依赖 RootHide 的偏好转接和 Settings 沙盒权限，尚无真机验证；路径转换本身不授予沙盒访问权限。

**已核对父配置接口**：父配置已直接复用 `AxsOpenSplitPrefs/AxsOpenSplitPrefsPaths.h` 的规范路径，读取文件字典而不经 CFPreferences 缓存；缺失/无效配置使用业务默认值。面板的同域 defaults 镜像仅作兼容初始值，不再是 tweak 生效所依赖的物理路径。
只共享路径函数，不把设置 writer 编译进 tweak。本 worker 没有改父 config/manager。
由于父配置现在实际调用 jbroot()，主工程显式链接 roothide；官方 RootHide mod 在关闭 modules 时也要求此库，不能只保留 substrate。

按钮只发 `com.axs.opensplit.show-picker` 和 `com.axs.opensplit.close-all`，不写 success、不直接创建假窗口。
Picker 按钮要求先启用；通知不提供执行结果 ACK，面板不声称应用已打开。Close-all 不应杀进程。

## 已实际执行 / 未执行（2026-11-30）

已通过 `tools/verify.py --source`：过滤器、默认值、plist、主源码/头文件收集和链接清单检查。
实际 Prefs 对象编译成功，退出 0，`-Wall -Wextra` 下 **0 条 warning**；不是仅 doctor 或语法伪验证。
编译器为本机 Alpine LLVM 21.1.2 的现代 arm64e wrapper，目标 `arm64e-apple-ios16.0`，使用本机 SDK16.5 目录（metadata16.4）。
使用固定 RootHide headers submodule `e1132e2bbc3ca15c50e2311bcd349cb7353409e1` 的真实 `roothide.h` 与 `roothide/roothide.h`，通过 GitHub API 获取到 /tmp；没有自造 jbroot 签名。
对象为 thin arm64e，CPU subtype `0x80000002`，SHA256 `05582b76c21b99bbe63e2aa5008707412af2ef6939ae0a026a6541ca94851181`。
详见 tools/PREFS-COMPILE.json 的原始命令；临时对象在 `/tmp/axs-opensplit-prefs-check/`。

本机 doctor 显示生产环境 **未就绪**：现有 Theos 为普通 upstream checkout，缺 RootHide mod/header，PATH 无 xcrun/ldid。
所以本 worker **未执行**完整原生 Theos 链接/打包；未运行 GitHub 工作流；没有安装、respring 或设备测试。
本地 arm64e 对象可编译不等于生产 Apple arm64e ABI/PAC 兼容验证；须由 macOS Apple clang/ld 和实际 iOS16 arm64e 设备完成。
backend/UI/manager 的全工程编译、运行语义、私有 API 可用性与设备特征差异由父集成验收，本文不代其作成功声明。

## 验收器边界

`tools/verify.py --packages` 用 Python 标准库和主机 dpkg-deb 读取实际包，不解压安装。
检查包身份、RootHide 架构、主 dylib/面板/入口存在、只含允许的原生二进制、thin arm64e、iOS16.0 min、SpringBoard-only filter，以及不存在原插件依赖。
记录导入 dylib 与 SHA256；并不证明所有动态 selector、PAC 调用约定、运行时 entitlement 或恢复逻辑正确。
`tools/compile_prefs.py` 编译实际面板源码对象，支持显式 compiler/sdk/theos/headers/out/report 参数；它从不链接、安装或运行 iOS 代码。
源码 archive 的 SHA/CRC 和最终 deb 验收由父代理对最终合并版本执行，不能把本轮单对象 hash 冒充整个工程 archive hash。
