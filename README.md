# MacDraw

一个 macOS 屏幕标注工具，用法类似 Windows 上的 ZoomIt：在**任意应用之上**用画笔、高亮、箭头、形状做标注。

原生 Swift 实现，无第三方依赖。

## 功能

| 工具 | 说明 |
|---|---|
| 画笔 | 自由绘制，起收笔自动收细，带平滑曲线 |
| 荧光笔 | 半透明宽笔迹（35% 不透明度） |
| 橡皮 | 擦除接触到的笔画，悬停时红色虚线高亮待删除对象 |
| 箭头 | 拖拽生成带箭头的箭头 |
| 矩形 / 椭圆 | 拖拽生成形状轮廓 |
| 文字 | 点击输入文字标注 |

- 默认红色画笔，9 种颜色、1–20px 笔宽可调
- 撤销 / 重做 / 清空
- 保存标注为透明 PNG
- 全局快捷键 **⌘1** 切换标注模式（可自定义）
- 标注模式下按 **Esc** 退出标注
- 多显示器支持，跨越所有屏幕
- 不抢焦点：标注时底层应用照常操作
- 白板 / 黑板背景（每次进入标注模式都从无背景开始）
- **所有快捷键均可自定义**（设置窗口）
- **可选开机自启**

## 标注模式快捷键（ZoomIt 风格）

进入标注模式后生效：

| 分类 | 快捷键 | 作用 |
|---|---|---|
| 颜色 | `R` / `G` / `B` / `Y` / `O` / `P` | 红 / 绿 / 蓝 / 黄 / 橙 / 粉 |
| 形状 | `⇧\` | 直线 |
| 形状 | `⌃\` | 矩形 |
| 形状 | `Tab` | 椭圆 |
| 形状 | `⌃⇧\` | 箭头 |
| 工具 | `D` / `H` / `X` / `T` | 画笔 / 荧光笔 / 橡皮 / 文字 |
| 画布 | `W` / `K` | 白板 / 黑板（仅当前会话有效，下次进入恢复无背景） |
| 编辑 | `⌃Z` | 撤销 |
| 编辑 | `E` | 清除所有标注 |
| 退出 | `Esc` | 退出标注模式 |
| 工具栏 | `⌘2` | 显示/隐藏工具栏（进入标注模式默认不显示） |
| 粗细 | `⌃` + 滚轮 | 调整笔宽 |

所有这些都可以在「设置 → 快捷键」里改。

> ⚠️ **需要辅助功能权限**：标注模式的快捷键通过 `CGEventTap` 在系统层捕获（因为覆盖层窗口刻意不抢焦点，普通窗口收不到按键）。首次使用时请在「系统设置 → 隐私与安全性 → 辅助功能」中允许 MacDraw。
>
> **如果所有快捷键都按不动**（Esc、颜色、形状都没反应，但工具栏按钮和 ⌘1 正常），几乎一定是这个权限掉了。macOS 把授权记在**二进制的签名要求**上，重新构建并重新签名之后旧的授权就失效了 —— 详见下面的[「辅助功能权限与重新构建」](#辅助功能权限与重新构建)。

## 环境要求

- macOS 13.0 或更高
- Xcode Command Line Tools 或完整 Xcode
- Swift 6.0+

本项目在 macOS 26.6.2 / Apple M1 Pro / Swift 6.4 上开发验证。

## 快速开始

```bash
# 重新生成应用图标（需要 Pillow）
python3 Scripts/make-icon.py Resources
iconutil -c icns Resources/AppIcon.iconset -o Resources/AppIcon.icns

# 构建 .app 包（会在图标过期时自动重新生成）
./Scripts/build-app.sh

# 启动
open dist/MacDraw.app
```

启动后：

- **菜单栏会出现一个画笔图标**（应用是 `.accessory` 模式，没有 Dock 图标）
- **按 ⌘1** 进入标注模式，菜单栏图标变为实心
- 再按一次 ⌘1 或点击图标退出

如果 ⌘1 被其他应用占用，**点击菜单栏图标**也可以进入标注模式。

首次运行如果 macOS 弹出「辅助功能」或「屏幕录制」授权请求，请允许 —— 否则应用无法在其他应用之上绘制。

## 辅助功能权限与重新构建

**这是本项目最容易踩的坑，值得单独说明。**

标注模式的快捷键靠 `CGEventTap` 在系统层捕获按键。macOS 只允许「受信任」的应用创建事件捕获 —— 不受信任时 `CGEvent.tapCreate` 直接返回 `NULL`，于是**所有应用内快捷键（Esc、R/G/B、⌃\、Tab…）会同时失效**，而全局热键 ⌘1 和工具栏按钮一切正常。

授权之所以会莫名其妙地消失，是因为 **macOS 把「辅助功能」授权记在二进制的签名要求（designated requirement）上**：

- 默认的 ad-hoc 签名，其签名要求是 `cdhash H"…"` —— 也就是「必须是这个字节完全相同的二进制」。
- 每次 `./Scripts/build-app.sh` 都会重新签名，二进制内容一变 cdhash 就变。
- 于是每次重新构建，旧的授权就自动失效了。系统里那条「已允许」的记录还在，但它匹配不上新的二进制。

`Scripts/build-app.sh` 因此把签名要求固定成 bundle identifier：

```bash
codesign --force --sign - --options runtime --timestamp=none \
  -r '=designated => identifier "tech.javai.macdraw"' "$APP_DIR"
```

这样授权记录的是 `identifier "tech.javai.macdraw"`，**重新构建不会掉权限**，只需要在第一次时授权一次。

> 发布版本请改用 Developer ID 签名，并把签名要求换成 `anchor apple generic and identifier "tech.javai.macdraw"`。当前写法只要求 identifier，理论上任何自称该 identifier 的 ad-hoc 程序都能通过校验 —— 对本地自用没问题，但不适合分发。

**权限掉了怎么办**

应用不会再无声地失败：捕获不到按键时，工具栏顶部会显示橙色警告条「快捷键失效：缺少「辅助功能」权限」，菜单栏图标的下拉菜单里也会提示。点警告条上的「去授权」，或者到「设置 → 通用 → 权限」里点「请求授权」/「打开系统设置」，重新允许一次即可。

如果授权记录已经失效得太久、系统连提示都不弹了，用下面这条命令清掉旧记录，重新启动应用后会重新弹出授权提示：

```bash
tccutil reset Accessibility tech.javai.macdraw
```

## 开发

```bash
# 运行测试（18 个单元测试）
./Scripts/test.sh

# 冒烟测试：启动应用、验证存活、无崩溃
./Scripts/smoke-test.sh

# 构建 .app
./Scripts/build-app.sh
```

> 覆盖层的实际绘制效果（颜色、线宽、收细）由 `RenderingTests` 在离屏 bitmap 上验证，不依赖屏幕录制权限。

> **关于 `--disable-sandbox`**：SwiftPM 自带的 manifest 沙箱在部分环境下无法启动（`sandbox-exec: Operation not permitted`），脚本已默认加上此参数。

> **关于 `TestingMacros` 插件**：只安装 Command Line Tools 时，SwiftPM 6.1 存在一个已知问题 —— 不会把 `libTestingMacros.dylib` 的插件路径传给测试目标，编译报 `external macro implementation type ... could not be found`。`Scripts/test.sh` 通过 `-Xswiftc -load-plugin-library` 显式指定来绕过。装好完整 Xcode 并 `xcode-select --switch` 后可以去掉这个参数。

## 设置

菜单栏图标 → 「设置…」，或应用菜单 → 「设置…」。

- **快捷键**：点击按键区域后直接按下想要的组合键即可修改，按 `Esc` 取消
- **通用**：开机自启开关、版本信息

设置保存在 `UserDefaults`，重启后保留。

> **开机自启**需要 MacDraw 位于 `/Applications`。macOS 不允许从其他位置（如 `dist/`）注册登录项，此时开关会给出明确提示。

## 项目结构

```
Sources/
├── MacDrawCore/          # 纯逻辑层，可独立测试
│   ├── Stroke.swift          # 笔画数据模型 + 采样/收细算法
│   ├── AnnotationDocument.swift # 笔画集合、撤销重做、橡皮命中检测
│   ├── StrokeRenderer.swift  # Core Graphics 渲染
│   ├── ToolSettings.swift    # 工具/颜色/笔宽设置
│   └── AppPreferences.swift  # 快捷键绑定 + 持久化
└── MacDraw/              # 应用层
    ├── main.swift              # 入口点（不能用 @main + NSApplicationDelegate）
    ├── AppDelegate.swift       # .accessory 模式，无 Dock 图标
    ├── Core/AppController.swift # 协调覆盖层窗口、工具栏、快捷键
    ├── UI/OverlayWindow.swift  # 透明置顶窗口
    ├── UI/CanvasView.swift     # 画布视图，AppKit 指针事件处理
    ├── UI/ToolbarView.swift    # 浮动工具栏
    ├── UI/StatusItemController.swift # 菜单栏图标
    ├── UI/SettingsView.swift    # 设置窗口 + 快捷键录制器
    ├── UI/ShortcutHandler.swift  # 应用内快捷键 -> 动作
    ├── UI/LaunchAtLoginController.swift # 开机自启 (SMAppService)
    ├── Hotkey/GlobalHotkeyManager.swift # Carbon 全局热键
    └── Hotkey/AnnotationEventTap.swift # 系统级事件捕获（应用内快捷键）
Tests/MacDrawTests/       # 单元测试
Scripts/                  # 构建与测试脚本
```

## 实现要点

### 覆盖层窗口

`OverlayWindow` 用 `NSWindow` 而非 SwiftUI `Window`：

- `.borderless` + `.nonactivatingPanel` —— 无标题栏，点击时不激活本应用
- `level = .screenSaver` —— 浮在所有普通窗口之上
- `collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]` —— 跨 Space 跟随，全屏应用之上可见
- `canBecomeKey = false` —— 焦点始终留在底层应用

### 笔迹平滑

笔迹不是简单折线。`StrokeRenderer` 的做法：

1. **重采样** —— `StrokeBuilder` 丢弃间距小于 1.5pt 的采样点
2. **变宽填充** —— 左右两侧法线偏移生成 ribbon 边界，而非描边路径，这样线宽可以沿线变化
3. **二次曲线平滑** —— 通过中点的二次贝塞尔曲线连接，避开 Catmull-Rom 在急转弯处的过冲
4. **首尾收细** —— `StrokeBuilder.width(at:baseWidth:)` 在首尾 10pt 内把线宽从满宽渐变到 35%

### 全局热键

用 Carbon 的 `RegisterEventHotKey`，而不是 `NSEvent.addGlobalMonitorForEvents`。后者只能观察事件不能消费，⌘1 会同时触发底层应用。

快捷键当前为 **⌘1**。虚拟键码经过实测确认（用 Carbon 的 `UCKeyTranslate` 遍历键码表）：`18` 对应主键盘区的 `1`，`83` 对应数字小键盘的 `1`。

**冲突检查**：⌘1 在 macOS 里没有被系统级 symbolic hotkey 占用（`com.apple.symbolichotkeys` 中与 `1` 相关的绑定全部不带 Command 修饰键），实测 `RegisterEventHotKey` 返回 `0`（成功）。

⚠️ 实际影响：⌘1 在不少应用里是「切换到第 1 个标签页」（Safari、Chrome、Finder 等）。由于 MacDraw 是全局热键，**在这些应用里按 ⌘1 会先触发标注模式**，需要按两次才能切换标签页。如果这带来困扰，把 `GlobalHotkeyManager.defaultHotKey` 改成 ⌘⇧D 之类的组合键更安全（键码 `2`）。

### 入口点

**`@main` 属性不能用在 `NSApplicationDelegate` 上。** 编译器会合成一个从不调用 `NSApplicationMain` 的 `main()`，导致事件循环根本不启动、`applicationDidFinishLaunching` 永不触发 —— 表现为「进程在后台活着，但没有任何窗口」。

正确做法是把入口点写在名为 `main.swift` 的文件里（见 `Sources/MacDraw/main.swift`）：

```swift
let applicationDelegate = AppDelegate()
let app = NSApplication.shared
app.delegate = applicationDelegate
app.setActivationPolicy(.accessory)
app.run()
```

### 应用内快捷键的捕获

覆盖层窗口刻意设置了 `canBecomeKey = false`（不抢走底层应用的焦点），代价是它**收不到按键事件**。因此应用内快捷键通过 `CGEventTap`（`.cgSessionEventTap`）在系统层捕获：

- 匹配到快捷键的事件返回 `nil`，被彻底吞掉，底层应用不会收到
- `Ctrl` + 滚轮同样由它捕获，用于调整笔宽
- 绑定表用 `NSLock` 保护，因为 tap 回调运行在独立的 run loop 线程上

**创建事件捕获需要「辅助功能」权限**，否则 `CGEvent.tapCreate` 返回 `NULL`，所有应用内快捷键会一起消失。所以：

- `AnnotationEventTap.start()` 先用 `AXIsProcessTrusted()` 判断权限，再返回 `.started` / `.notTrusted` / `.failed`
- 失败时 `AppController` 把 `CaptureIssue` 写进 `ToolbarBanner`，工具栏顶部显示橙色警告条，菜单栏下拉菜单也给出提示
- 标注模式下有一个 2 秒的轮询，用户在「系统设置」里授权后快捷键会立刻恢复，不用重启应用
- 「设置 → 通用 → 权限」里随时可以查看状态并重新申请授权

### 会话状态的重置

每次进入标注模式（⌘1）都会重置为：无背景、红色画笔、画笔工具。

白板 / 黑板只能通过 `W` / `K` 在当前会话内切换，退出标注模式后即失效，
下次按 ⌘1 一定是无背景。这样可以避免「上次用了黑板，下次以为还是黑板」
的困惑。

### 菜单栏图标

因为应用是 `.accessory` 模式（无 Dock 图标），用户无法确认它是否在运行。所以额外加了一个 `NSStatusItem`：既是「我已启动」的视觉反馈，也是全局热键被占用时的备用入口。

## 已知限制

- 工具栏是独立窗口，不随覆盖层一起置顶层级变化（已用 `level = .screenSaver` 对齐）
- 「保存」导出的是透明背景 PNG，不含底层屏幕内容
- 文字工具用 `NSAlert` 输入，会临时激活应用（这是必要的，否则无法接收键盘输入）
- 形状快捷键默认用 `\`（⇧\ 直线 / ⌃\ 矩形 / ⌃⇧\ 箭头），非美式键盘布局上这个键位可能对不上，可以在「设置 → 快捷键」里改成别的组合

## 后续可做

- 屏幕截图后叠加标注（需要屏幕录制权限）
- 标注历史回放
- 自定义快捷键
- 发布版签名与公证（需要 Apple Developer Program 账号）
