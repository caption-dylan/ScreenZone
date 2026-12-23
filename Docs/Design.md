# ScreenZone — macOS 屏幕分区与窗口约束管理器

> 开发需求与技术设计 · v1.0 草案 · 2026-11-30
>
> 技术栈：Objective-C / AppKit / ApplicationServices / Core Graphics / Core Animation

## 1. 项目目标

将一块物理显示器划分为多个互不重叠的逻辑工作区（Zone）。用户将第三方 App 的普通窗口放入指定工作区后，窗口持续受该区域的位置及最大宽高限制，而不是仅在拖放时执行一次吸附。支持自由分区、跨显示器、布局持久化、极淡分割线及低资源常驻。

核心优先级：P0 窗口边界正确性、交互稳定性与性能；P1 便捷操作、兼容性与视觉细节；P2 扩展能力。禁止为视觉效果引入高频重绘、屏幕录制、常驻 WebView 或大型依赖。

**实现边界：** macOS 公共 API 允许读取、修改支持 Accessibility 的其他进程窗口几何属性，但没有公开的 API 可以为任意第三方窗口直接设置硬性的最大尺寸或裁剪区域。采用事件驱动的越界纠正机制，而非 WindowServer 级强制隔离。因此允许短暂越界，且最小尺寸过大、拒绝修改几何、原生全屏等窗口无法保证始终被约束。不得通过私有 API、注入目标进程、关闭 SIP 或要求 root 实现。若产品要求任何时刻、任何 App 均绝对不越界，则该要求在本技术路线下不可保证。

## 2. 技术选型及默认约定

| 项目 | 方案 |
|---|---|
| 项目名称 | ScreenZone（暂定） |
| 语言 | Objective-C，启用 ARC；几何核心允许使用 C |
| UI | AppKit：NSApplication、NSStatusItem、NSWindowController、NSView、CALayer / CAShapeLayer |
| 第三方窗口 | ApplicationServices：AXUIElement、AXObserver |
| 屏幕与输入 | NSScreen、NSWorkspace、Core Graphics；可选被动 CGEventTap |
| 并发 | GCD、独立 AX 工作线程及 CFRunLoop |
| 存储 | NSUserDefaults（偏好）+ JSON 文件（布局、规则）；不引入数据库 |
| 建议最低系统 | macOS 13.0；兼容 macOS 14、15、26 等目标版本，实际支持范围以测试为准 |
| 架构 | arm64 + x86_64 Universal Binary，Intel 以支持对应系统的实机为准 |
| 发布 | Xcode 工程、Developer ID 签名、公证、DMG；不启用 App Sandbox，保留 Hardened Runtime |
| 常驻方式 | LSUIElement=YES；无默认 Dock 图标；用户打开设置时按正常窗口行为处理 |
| 外部依赖 | 默认 0 个，不使用 Electron、SwiftUI、第三方 UI/窗口管理 SDK |

以上最低版本、命名、持久化、默认交互和性能指标是建议默认值，不是已确认的用户要求。优先在 Apple Silicon 实机完成技术验证。

## 3. 分区行为与数据规则

### 3.1 布局

- 每个显示器拥有独立布局，可新增、编辑、复制、重命名、删除、切换布局。
- 默认未启用分区时，所有窗口正常使用。首次编辑支持左右二分、上下二分、三列、四宫格、主工作区 + 两个副区，以及自定义递归分割。
- 选中任一区域后，可左右或上下切为两块；拖动分割线改变比例；合并同一父节点下的子区域（非叶子子树合并须二次确认）。
- 编辑采用二叉分割树，支持不等宽、不等高与 T 形分割，不支持任意重叠区域；第一版不做非矩形区域。
- 布局默认覆盖 `NSScreen.visibleFrame`，避开菜单栏、Dock。根据显示器实际可用区域、背板比例和系统显示变化重新计算。
- 默认分区最小尺寸为 160×120 pt（可配置）；若缩放后无法满足全部叶节点下限，暂停该屏布局并提示调整，不自动破坏原布局。
- 默认内边距 0 pt、区间间距 2 pt；允许设置 0–24 pt。边界线绘制与窗口可用范围独立计算，不重复扣除共享边界。
- 保存归一化比例及稳定 UUID，不保存固定物理像素作为布局真值。编辑时使用草稿，保存才生效；Esc 取消且不修改任何窗口。

### 3.2 绑定与窗口分配

窗口是运行期管理单位，而非整个进程。一个 App 可打开多个独立窗口，分别属于不同 Zone。

| 行为 | 默认处理 |
|---|---|
| 拖动未绑定窗口并放入分区 | 目标分区预览高亮；在鼠标释放且确认发生窗口拖动后绑定；首次填满区域 |
| 区域内缩小窗口 | 允许自由缩小，允许在区内移动 |
| 向区域外放大或移动 | 绑定保持，限制目标宽高与位置；超出时纠正 |
| 在其他分区上释放已绑定窗口 | 默认不换区；按住 Option 后拖放才允许显式换区，或使用菜单命令 |
| 区域最大化 | 将当前窗口设置为 Zone 的可用矩形，不进入 macOS 原生全屏 |
| 同一区域多个窗口 | 允许叠放，遵循系统 Z-order，不自动平铺，也不抢焦点 |
| 解除绑定 | 立即停止纠正，保留当前窗口尺寸与位置；可选恢复绑定前尺寸 |
| 暂停管理 | 保留配置和绑定关系，但不纠正、不自动吸附；恢复时校验现有窗口 |
| 原生全屏 / Split View | 自动挂起该窗口的分区约束；退出后若仍可可靠识别则重新校验 |
| 窗口最小化 / App 隐藏 | 暂停几何操作；恢复显示后重新校验 |
| 关闭窗口 / App 退出 | 清理 AX 引用、监听、队列与临时绑定 |
| 删除分区 | 解除受影响窗口绑定，默认保留位置，不自动猜测其他分区 |

仅普通可移动、可调整尺寸的 AXWindow 纳入管理。菜单、Popover、工具提示、Sheet、系统安全界面及本应用自己的窗口默认排除。只读/固定尺寸窗口默认不自动绑定；如未来支持只移动，则必须先判断实际尺寸能完整容纳。

拖放目标根据释放点所属分区选择，预览期间保持稳定，分界处用半开区间判定并使用小范围滞后避免抖动。只对已确认的移动窗口进行吸附，不能将普通文本选中、浏览器拖拽、文件拖放等误认为窗口拖动。

### 3.3 App 规则（P1）

- 可为 Bundle Identifier 指定目标显示器与分区；App 新建普通窗口时自动尝试绑定。
- 优先级：本次用户显式选择 > 当前窗口临时绑定 > App 默认规则 > 不自动管理。
- 同一 App 多窗口分别维护状态；App 规则不强制覆盖用户已手动分配的窗口。
- 支持排除 App 名单，排除优先于自动规则；用户显式添加也需先解除排除。
- 重启后恢复布局、偏好及 App 规则；不使用 PID 或窗口标题作为跨进程重启的稳定窗口身份。无规则的临时窗口绑定默认不跨重启恢复（避免错误匹配）。

## 4. UI 与交互设计

### 4.1 菜单栏

菜单图标采用细线矩形网格 Template Image，随系统浅色/深色适配；正常状态低调，暂停时可辨别。

菜单项：当前显示器/布局、编辑分区、将当前窗口放入指定区域、区域最大化、解除当前窗口绑定、暂停/恢复管理、显示/隐藏分割线、偏好设置、退出。未授权时将授权入口置顶；无法获取前台窗口时相关操作禁用并说明。

### 4.2 分区编辑器

在选定显示器上打开专用编辑覆盖层。仅编辑模式捕获相应鼠标事件。显示区块名称、编号、比例、实际尺寸（pt），支持选中区块后分割、合并、重命名，拖动细线调整比例。支持保存、取消、重置、撤销最后一次编辑（建议最多 20 步）。编辑器退出后销毁或隐藏交互覆盖层，恢复原应用焦点。

### 4.3 正常分割线（视觉重点）

- 默认线宽恰好 1 个物理像素：`1.0 / backingScaleFactor` pt；按 backing 坐标对齐，避免 Retina 模糊。共享边界只绘制一次，无外边框（可选）。
- 深色模式使用白色 alpha 0.12；浅色模式使用黑色 alpha 0.10；允许设置透明度 0–0.30。无阴影、模糊、渐变、发光和动态纹理。
- 常驻线层使用透明、无边框、非激活 NSPanel，每个显示器至多一个，`opaque=NO`、`hasShadow=NO`、`ignoresMouseEvents=YES`、不抢键盘焦点。采用静态 CAShapeLayer 或轻量 NSView 绘制；不创建每个分区一套窗口。
- 仅在布局、显示参数、主题或偏好变化时重建路径/重绘。静态时不启动动画或刷新循环；默认仅显示内部线。隐藏分割线后 orderOut 并释放不需要的层资源。
- 普通桌面层级上尽量可见且不挡交互，不覆盖系统菜单、锁屏、原生全屏、Mission Control 等特殊界面；验证窗口层级及 Space 行为，不能保证在所有系统转场中可见。设置提供隐藏覆盖层的降级选项。
- 拖动预览单独使用瞬时轻量层，目标区域浅色填充（约 6%–10%）、边框约 35%；鼠标释放立即隐藏。编辑模式才显示明显线和控制点；正常模式不因普通鼠标经过分割线而触发高亮。
- 开启辅助功能中的增强对比度时，可以提高线条可见度；尊重减少动态效果设置。UI 控件应提供无障碍标签及键盘操作。

### 4.4 快捷键（P1，允许关闭/修改）

默认提供 Option+Control+数字（1–9，分区顺序）分配当前窗口、Option+Control+M 区域最大化、Option+Control+U 解除绑定。实现可优先考虑 `RegisterEventHotKey`（公开但历史 API，需目标 SDK 验证）；不为快捷键记录所有键盘输入。冲突提示并允许修改；注册失败不得破坏窗口管理功能。

### 4.5 设置

分为通用、布局、应用规则、快捷键、外观、权限与诊断。支持开机启动（`SMAppService`）、显示分割线、透明度、间距、预览开关、绑定策略、排除应用、导出/导入 JSON 和恢复默认。设置更改即时生效（布局编辑保存除外）。

## 5. 总体架构

```text
AppController / NSStatusItem / Preferences
                  |
           WindowManager
      _________|___________
     |         |           |
 Display     ZoneEngine   BindingStore / RuleEngine
 Manager     LayoutStore          |
     |         |                  |
 OverlayController         ConstraintEngine
                                  |
                         AXWindowService / AXObserverHub
                                  |
                           Third-party AX windows

 InputMonitor ---> DragSession ---> WindowManager
 NSWorkspace / NSScreen events ---> WindowManager
```

| 模块 | 职责 |
|---|---|
| SZAppController | 应用生命周期、菜单栏、设置、暂停状态 |
| SZPermissionManager | 检测及引导 Accessibility；可选输入监控授权 |
| SZDisplayManager | 枚举显示器、工作区、坐标转换与变更通知 |
| SZLayoutStore | JSON 原子保存、迁移、导入校验 |
| SZZoneEngine | 分割树、比例计算、像素对齐、命中检测 |
| SZLayoutEditorController | 草稿、分割、合并、拖动与保存 |
| SZOverlayController | 常驻静态线层、瞬时预览与编辑层 |
| SZWindowManager | App 与窗口生命周期，绑定操作与事件调度 |
| SZAXWindowService | AX 属性读取、写入、能力检测、读回确认 |
| SZAXObserverHub | 每 PID 一个观察者、订阅与释放 |
| SZConstraintEngine | 纯几何约束，计算期望窗口 Frame |
| SZBindingStore | 运行期绑定、状态、目标区域与最后已知矩形 |
| SZRuleEngine | App 自动分配规则和排除列表 |
| SZInputMonitor | 可选被动输入监听，仅维护交互状态 |
| SZDragSession | 拖动窗口识别、目标预览、换区及落点 |
| SZDiagnostics | os_log、os_signpost、计数器、兼容性状态 |

## 6. 关键技术实现

### 6.1 第三方窗口控制

使用 `AXIsProcessTrustedWithOptions` 获取授权状态，授权弹窗仅由首次引导或用户主动操作触发。通过 `AXUIElementCreateApplication(pid)` 获取 App AX 对象，读取 `kAXWindowsAttribute`、`kAXFocusedWindowAttribute` 以及窗口的 `kAXPositionAttribute`、`kAXSizeAttribute`。绑定前检测角色、子角色、窗口状态及 `AXUIElementIsAttributeSettable`。使用 `AXValueCreate(kAXValueCGPointType, ...)` / `AXValueCreate(kAXValueCGSizeType, ...)` 构造参数，调用 `AXUIElementSetAttributeValue` 修改窗口。

- 对已绑定窗口监听 `kAXMovedNotification`、`kAXResizedNotification`、`kAXUIElementDestroyedNotification`，以及可用的最小化/恢复通知。
- App 对象按需监听 `kAXWindowCreatedNotification`、`kAXFocusedWindowChangedNotification` 等；AXObserver 通知支持度因 App 而异，注册结果必须逐项检查。
- AX 对象、观察者与 RunLoop Source 必须按 Core Foundation 所有权规则管理，窗口关闭和进程退出时及时移除。
- 普通几何纠正优先采用先缩小必要维度、再移动、最后扩张至目标尺寸的顺序，针对个别 App 允许一次替代顺序。避免无变化的写入；每次写入后读回实际位置、大小。位置和大小无法原子设置，允许中间状态短时越界。
- AX 调用可能阻塞或不支持。建议每进程/元素的 AX messaging timeout 初始 0.2 秒（实测调整）；同一 PID 串行，慢 App 不阻塞主线程，必要时使用有限数量的工作队列隔离其他 PID。不可假设 timeout 是整个事务的硬时限。
- AX 错误码按不可修改/元素失效/通信失败等分类；不因写入失败持续循环。

### 6.2 几何约束算法

几何引擎统一使用逻辑点（pt）、标准化矩形及同一坐标系。设 R 为分区可用矩形，W 为实际窗口 Frame。对于支持调整尺寸的窗口：

```objc
// 纯几何示例，非完整 AX 调用实现。
static inline CGRect SZClampWindow(CGRect window, CGRect zone) {
    CGFloat w = MIN(CGRectGetWidth(window), CGRectGetWidth(zone));
    CGFloat h = MIN(CGRectGetHeight(window), CGRectGetHeight(zone));
    CGFloat x = MAX(CGRectGetMinX(zone),
                    MIN(CGRectGetMinX(window), CGRectGetMaxX(zone) - w));
    CGFloat y = MAX(CGRectGetMinY(zone),
                    MIN(CGRectGetMinY(window), CGRectGetMaxY(zone) - h));
    return CGRectMake(x, y, w, h);
}
```

前置校验：矩形必须有限、标准化且宽高为正。对于鼠标从左/上边缘拉伸的场景，可根据上次 Frame 与拖动方向优先固定对边，再进行 clamp；不要仅按固定左上角缩放造成跳动。区域最大化直接返回 R。

**不变量（正常可控窗口在纠正稳定后）：** `W.minX >= R.minX - ε`、`W.minY >= R.minY - ε`、`W.maxX <= R.maxX + ε`、`W.maxY <= R.maxY + ε`。初始 ε = 1 pt，按实测调整，不允许不断累积漂移。

**坐标转换：** AppKit 屏幕坐标通常以主显示器左下角为基准，AX/Quartz 屏幕坐标以主显示器左上角为基准。基于主显示器全 frame 的顶部进行统一转换（而不是当前屏幕高度或 visibleFrame）；常规配置中 `axY = NSMaxY(primaryScreen.frame) - NSMaxY(appKitRect)`。X 保留全局坐标。验证左侧/上方显示器、负坐标、混合 Retina、主屏切换。不要直接将 backing pixel 坐标传入 AX。区域共享边界先按屏幕 backing 网格统一取整，再由相同坐标派生相邻矩形。

### 6.3 事件驱动与防抖

```text
AX move/resize notification
  -> validate binding generation / visibility / permission
  -> coalesce by window; latest desired state wins
  -> read actual frame on AX worker
  -> compute allowed rectangle
  -> within tolerance? stop
  -> write only changed position / size
  -> read back and classify result
  -> settle / bounded retry / suspend with reason
```

- 空闲时不轮询所有 App/窗口、不启动显示刷新循环；首次启动或权限恢复时进行有限发现。仅发现前台 App、已绑定 App、存在自动规则的 App，并订阅 NSWorkspace 生命周期事件；用户主动打开窗口选择器时再临时枚举。
- 实时纠正以 AX 事件为基础，同一窗口合并间隔建议 32–50 ms（最高约 20–30 次处理/秒），松开鼠标后执行一次最终纠正；如果拖动期无 AX 通知，则在已确认的交互窗口上做有界检查或在释放后纠正。拖动预览只做缓存几何命中，最高 30 FPS，目标不变时不重绘。
- 自己写入产生的回调不能再次无条件写入。维护每窗口 generation、目标 Frame、最后实际 Frame、in-flight 状态、是否仍有更新；读回容差内即结束，外部新输入不得被误忽略。
- 同一失败目标最多初次尝试 + 2 次重试（例如 100/300 ms），失败后进入冷却或 Unsupported 状态；直到用户重试、区域变化或新交互才重启。布局变化只处理受影响窗口，批量限流。
- 禁止因 AX 事件缺失开启永久全量轮询。只在已绑定前台窗口的确认拖动期间使用短时补偿；如果无输入监听且 AX 不可靠，标记降级为手动纠正或仅在激活时校验。

### 6.4 拖动检测

优先 AX 移动通知，结合可选 `CGEventTapCreate` 被动 session event tap（`kCGEventTapOptionListenOnly`）或系统全局鼠标事件监听，订阅必要的按下、拖动、释放事件。不要监听普通 mouseMoved 或全键盘事件作为常驻默认路径。事件回调只记录位置、修饰键、时戳，立刻返回；不调用 AX、不访问磁盘。交互状态需要 AX 前台窗口身份、初始 Frame、移动证据及鼠标释放联合判断。对无法识别真实移动的场景放弃自动吸附。按 Option 换区时暂停原区实时纠正，取消/无效释放则回到原区。事件 tap 失败/被禁用时尝试恢复一次，失败则提供手动菜单分配并标明自动拖放降级；不阻断系统输入。

### 6.5 系统窗口状态与最大化

系统标题栏的普通 Zoom / 填充动作会改变窗口 Frame，监听到后按区域约束收回；自带的“区域最大化”功能明确填充整块。macOS 绿色按钮默认可能进入原生全屏，不通过模拟点击或私有 API 篡改其语义。尽可能检测 `AXFullScreen` 等支持属性；不能可靠识别时保守暂停，不反复与系统争夺窗口位置。系统自带贴靠、Stage Manager、Split View 与本应用可能冲突；检测到不稳定反馈时暂停该窗口，保留退出原状态后恢复入口。公共 API 不保证所有系统状态可识别，须实机验证。

### 6.6 多显示器与 Space

通过 `NSApplicationDidChangeScreenParametersNotification` 处理接入、拔出、旋转、分辨率、主屏变化；`NSWorkspaceActiveSpaceDidChangeNotification` 触发一次可见/焦点状态校验。显示器身份优先使用公开显示 UUID（如 `CGDisplayCreateUUIDFromDisplayID`，目标 SDK 核验），显示 ID 仅运行期使用；身份匹配不确定时要求用户选择，不错误套用。

- 拔出屏幕：暂停该屏绑定，不强行移动到主屏；系统重新摆放窗口时不争抢。原屏恢复且窗口仍可识别时重新计算布局并校验；提供手动迁移入口。
- 布局跟随物理显示器，不实现每个虚拟桌面的独立布局（首版）。不使用私有 Spaces ID / SkyLight；只管理能确认处于当前正常可见工作区的窗口，无法可靠确认时保守暂停。
- 系统睡眠、锁屏、快速用户切换期间暂停；唤醒或会话恢复后做一次合并刷新。Dock 自动隐藏/改变位置时遵从系统 visibleFrame；激活、显示参数变化及用户手动刷新时更新，避免为了检测 Dock 而常驻高频轮询。

## 7. 数据模型及文件格式

```text
SZLayout: UUID, name, displayKey, rootNode, gap, padding, revision
SZSplitNode: UUID, kind(leaf/split), axis(x/y), ratio, first, second, name
SZAppRule: bundleIdentifier, displayKey, layoutId, zoneId, enabled
SZWindowBinding (memory): runtimeId, pid, AX reference, displayKey,
    layoutId, zoneId, originalFrame, lastFrame, targetFrame,
    generation, state, lastError, retryCount
```

分割比例定义：axis=x 为左右，first 在左；axis=y 为上下，first 在上（布局规范统一左上坐标）。比例表示扣除 gap 后 first 占可分配轴长度。叶节点 ID 稳定；分割时原叶 ID 保留给 first，新建 second ID；合并时保留 first 子树中选定的叶 ID，其他绑定按删除规则处理。

`~/Library/Application Support/ScreenZone/layouts.json` 示例：

```json
{
  "schemaVersion": 1,
  "displays": [
    {
      "displayKey": "example-display-uuid",
      "activeLayoutId": "layout-001",
      "layouts": [
        {
          "id": "layout-001",
          "name": "开发工作区",
          "gap": 2,
          "padding": 0,
          "root": {
            "id": "split-001", "kind": "split", "axis": "x", "ratio": 0.6,
            "first": {"id": "zone-ide", "kind": "leaf", "name": "IDE"},
            "second": {
              "id": "split-002", "kind": "split", "axis": "y", "ratio": 0.5,
              "first": {"id": "zone-browser", "kind": "leaf", "name": "浏览器"},
              "second": {"id": "zone-terminal", "kind": "leaf", "name": "终端"}
            }
          }
        }
      ]
    }
  ],
  "rules": [
    {"bundleIdentifier": "com.apple.Safari", "displayKey": "example-display-uuid",
     "layoutId": "layout-001", "zoneId": "zone-browser", "enabled": true}
  ]
}
```

示例 ID 为可读占位符；生产实现使用 NSUUID。导入校验 schema、树深（建议 ≤ 12）、每屏区块数（建议 ≤ 32）、有限比例、gap、ID 唯一性、规则引用、最小尺寸；拒绝不合法文件并保留当前配置。使用原子写入、备份及版本迁移；高频拖线时只更新内存草稿，保存时才落盘。UI 偏好放 NSUserDefaults。日志不得保存窗口标题、屏幕内容或用户输入。

## 8. 权限、安全与发布

- 必须：辅助功能权限（系统设置 → 隐私与安全性 → 辅助功能）。拒绝或撤销后停用窗口控制，保留布局编辑、静态分割线与设置。
- 可选：若被动全局事件监听在目标系统需要输入监控权限，则按需单独引导；不因拒绝而禁止手动窗口管理。按实际 API 和系统授权结果判断，不能假定 AX 授权等同于所有输入权限。
- 不需要屏幕录制、完全磁盘访问、管理员权限、网络、Apple Events 自动化授权（此设计不使用 AppleScript）。不抓取屏幕像素，不采集键盘内容、不上传数据。
- 发布采用非沙盒独立 DMG（跨进程 AX 控制为核心），不关闭 SIP；Mac App Store 不作为首版发布目标。稳定 Bundle ID 与签名以降低重复授权问题。
- Hardened Runtime、Developer ID 签名、公证与 stapling；打包脚本输出集中在 `Dist/`，仅保留最终 App/DMG 和必要日志。开机启动由用户自愿开启，使用 SMAppService，显示系统实际状态。

## 9. 性能目标与资源预算

下列数值为开发验收目标，不是已实测结果；若无法达到，需提交 Instruments 数据、瓶颈及优化方案。

| 指标 | 建议目标 / 口径 |
|---|---|
| 常驻空闲 CPU | Apple Silicon 平均 ≤ 0.5% 单核占用；稳定后 60 秒采样，无人为输入 |
| 常驻内存 | 单屏、关闭编辑器时 physical footprint ≤ 40 MB；双屏 ≤ 60 MB（实测调整） |
| 启动 | 授权完成、已保存布局条件下，菜单可交互 P95 ≤ 500 ms；AX 后台发现不阻塞 UI |
| 预览响应 | 健康 App 中确认窗口拖动后，目标分区切换 P95 ≤ 50 ms |
| 越界纠正 | 健康 App 中自最后一次外部几何事件起 P95 ≤ 150 ms；鼠标释放后 P95 ≤ 200 ms（可用输入事件时） |
| 空闲唤醒 | 无业务周期性全量扫描、无常驻动画/DisplayLink、无业务高频 timer |
| 绘制 | 普通模式每屏最多一个静态线层窗口；布局不变时应用主动绘制次数为 0 |
| 资源回收 | 反复绑定、解绑、关闭 500 次后无持续增长的 AX 对象、观察者、窗口或任务 |

使用 Release 构建、记录系统版本/硬件/显示器数量/刷新率、授权状态、目标 App 版本与采样口径。测试 10 个已绑定窗口、三屏及慢响应 App 情况；记录 median / P95、AX 调用次数、超时数。WindowServer CPU 与内存变化也应在基线对比中测量。使用 Instruments Time Profiler、Allocations、Leaks、Energy Log / System Trace（按 Xcode 可用模板）、os_signpost。禁止以 Debug 指标冒充 Release 验收。

## 10. 异常处理与状态机

运行状态：Unbound → Binding → Bound；Bound 可进入 DragOverride、Suspended（全屏/隐藏/离屏/权限暂停）、Unsupported（不可控）或 Unbound。回调必须校验窗口 generation，防止旧任务在换区、解绑后写入。

| 异常 | 处理 |
|---|---|
| App 最小宽高超过区域 | 读回确认失败，若新绑定则回滚/拒绝并提示；已有绑定标记不兼容、停止纠正，用户可调整区域或解绑 |
| AX 属性不支持 / 不可写 | 不进入正常受控状态；显示具体原因 |
| AX 超时 / App 无响应 | 有限重试，慢 App 独立冷却；设置可继续使用 |
| 窗口关闭、PID 复用 | 失效引用释放；不得按 PID+标题误关联新窗口 |
| 切换布局 | 相同稳定 zone ID 才沿用绑定，否则解绑；App 默认规则不得静默重定向 |
| JSON 损坏 | 读取有效备份，失败则载入默认布局并提示，不覆盖原损坏文件 |
| 覆盖层焦点异常 | 立即隐藏覆盖层，确保用户可继续操作桌面 |
| 权限撤销 | 停止写入及监听，清除 pending work；显式重新授权后重建状态 |

## 11. Objective-C 工程目录建议

```text
ScreenZone/
├── ScreenZone.xcodeproj
├── Sources/
│   ├── App/                 # main.m, SZAppDelegate, SZAppController
│   ├── Models/              # SZLayout, SZSplitNode, SZWindowBinding, SZAppRule
│   ├── Display/             # SZDisplayManager, SZCoordinateConverter
│   ├── Layout/              # SZZoneEngine, SZLayoutStore
│   ├── Window/              # SZWindowManager, SZAXWindowService, SZAXObserverHub
│   ├── Constraint/          # SZConstraintEngine
│   ├── Input/               # SZInputMonitor, SZDragSession, SZHotKeyManager
│   ├── Rules/               # SZRuleEngine, SZBindingStore
│   ├── Overlay/             # SZOverlayController, SZZoneLineView, SZPreviewPanel
│   ├── UI/                  # StatusMenu, LayoutEditor, Preferences
│   ├── Services/            # Permission, LoginItem, Diagnostics
│   └── Resources/           # Assets.xcassets, Info.plist, Localizable.strings
├── Tests/                   # XCTest Objective-C, geometry / layout / mock AX
├── UITests/                 # integration harness + manual compatibility checklist
├── Scripts/                 # build.sh, package.sh, notarize.sh
├── Docs/                    # architecture, troubleshooting, compatibility, benchmarks
├── Dist/                    # ignored build artifacts
└── README.md
```

设置 `MACOSX_DEPLOYMENT_TARGET=13.0`、`CLANG_ENABLE_OBJC_ARC=YES`，启用常规警告、静态分析与 XCTest；Release 进行实际签名及资源性能测试。AppKit 对象只在主线程访问；模型及 AX 事务有明确的队列所有权，CF 引用跨队列传递需保证生命周期。使用协议注入 AX 服务，测试不依赖用户真实桌面。

## 12. 测试与验收

| ID | 场景 | 预期 |
|---|---|---|
| T01 | 新建左右/上下/递归布局，重启 | 比例、名称、ID 一致，互不重叠 |
| T02 | 拖动分割线到最小尺寸 | 不允许突破最小区块尺寸，Esc 回滚 |
| T03 | Finder/Safari/Terminal/TextEdit/IDE/Chrome 等普通可控窗口手动绑定 | 首次进入分区并填满；不会抢焦点 |
| T04 | 在区域内缩小及移动 | 正常操作，不被强制填满 |
| T05 | 四边/四角拖动尺寸、移出区域 | 支持的窗口最终四边不越界，误差在容差内 |
| T06 | 系统普通 Zoom、菜单区域最大化 | Zoom 越界被收回；区域最大化填充 Zone |
| T07 | Option 换区、取消换区、解绑 | 正确绑定新区域或恢复原区；解绑后不再干预 |
| T08 | 不支持 AX / 最小尺寸超区 / 慢 App | 标记原因，不产生持续纠正风暴 |
| T09 | 同 App 两个窗口及同区多窗口 | 分别绑定，Z-order 保持，不错误重用状态 |
| T10 | 原生全屏、最小化、隐藏、恢复、Space 切换 | 可确认状态下挂起/恢复；不可确认则保守暂停 |
| T11 | 双屏/三屏、左侧负坐标、上方显示器、混合 Retina | 坐标正确、每个显示器独立布局 |
| T12 | 拔插屏幕、旋转、修改主屏、睡眠唤醒 | 不错误绑定、不持续争抢窗口 |
| T13 | 分割线浅色/深色、Retina、非 Retina | 单物理像素清晰、透明度正确，点击穿透 |
| T14 | 拒绝/撤销辅助功能与输入监控权限 | 按功能降级，授权后可恢复 |
| T15 | 编辑布局、删除区域、切换布局、导入损坏 JSON | 原子保存、受影响窗口按规则处理，不误删数据 |
| T16 | 空闲 60 秒，窗口交互及 500 次生命周期压力测试 | 符合或记录偏离性能预算；无持续资源泄漏 |
| T17 | 系统贴靠、Stage Manager、Split View、Mission Control | 不与系统反复争抢；不支持情形明确提示 |
| T18 | 退出应用 | 释放所有 overlay、观察者、事件 tap、快捷键；其他 App 保持当前 Frame |

几何单元测试额外覆盖 NaN、无限值、零尺寸、负坐标、混合 DPI、极端比例、相邻边界无缝对齐及 clamp 幂等性。模拟 AX 服务测试写入回调、延迟、拒绝、失效、解绑与在途任务竞争。跨版本验证以实际可获得系统为准，不能将未测试 App 标记为已兼容。

## 13. 实施顺序与交付要求

**阶段 0：技术可行性验证（必须先完成）**：构建最小 Objective-C App；取得 AX 授权，控制 Safari/Finder/Terminal 及至少一个非 AppKit/复杂应用，验证连续 resize/move、最小尺寸、普通最大化、双屏坐标、通知缺失与 overlay 穿透。提供视频或操作记录及性能初测。若关键 App 无法稳定纠正，先调整产品承诺或降级策略，不承诺绝对锁定。

**阶段 1 / P0：核心 MVP**：菜单栏、单/多屏基础布局、二叉树编辑与保存、静态分割线、当前窗口手动绑定/解绑/区域最大化、AX 观察与边界纠正、权限及异常状态。

**阶段 2 / P0：交互与稳定性**：自动拖放预览、显式换区、事件合并、多窗口、屏幕变化、全屏/Space 保守处理、完整性能基准及异常回退。自动拖放不可用时保留手动入口。

**阶段 3 / P1：便捷功能与发布**：App 规则、快捷键、开机启动、布局导入导出、外观偏好、签名公证、DMG、兼容清单。

**P2（暂不开发）**：每 Space 独立布局、复杂应用窗口恢复匹配、团队共享布局、复杂非矩形分区、窗口栈导航。不要为了 P2 提前引入常驻服务、数据库或网络。

最终交付：可编译 Xcode 项目（Objective-C 源码）、Release Universal App、DMG、README、权限说明、架构/数据格式说明、兼容性测试表、性能测试结果、已知限制、打包脚本。开发人员不得将示例代码视为已经编译验证的实现，必须通过实际 macOS 测试后才能标记完成。

## 14. Apple 官方参考资料

- AXUIElement API: https://developer.apple.com/documentation/applicationservices/axuielement_h
- AXUIElementSetAttributeValue: https://developer.apple.com/documentation/applicationservices/1460434-axuielementsetattributevalue?language=objc
- AXUIElementIsAttributeSettable: https://developer.apple.com/documentation/applicationservices/1459972-axuielementisattributesettable?language=objc
- AXUIElementSetMessagingTimeout: https://developer.apple.com/documentation/applicationservices/1459345-axuielementsetmessagingtimeout?language=objc
- AXIsProcessTrustedWithOptions: https://developer.apple.com/documentation/applicationservices/1459186-axisprocesstrustedwithoptions?language=objc
- AXObserverAddNotification: https://developer.apple.com/documentation/applicationservices/1462089-axobserveraddnotification
- NSScreen: https://developer.apple.com/documentation/appkit/nsscreen
- NSWindow ignoresMouseEvents: https://developer.apple.com/documentation/appkit/nswindow/ignoresmouseevents?language=objc
- CGEventTapOptions: https://developer.apple.com/documentation/coregraphics/cgeventtapoptions
- NSWorkspace: https://developer.apple.com/documentation/appkit/nsworkspace
- SMAppService: https://developer.apple.com/documentation/servicemanagement/smappservice

---

**产品验收核心：** 正常可控窗口进入指定分区后，在稳定状态下窗口完整位于分区允许的范围内；不影响用户的区内移动缩放、不产生明显持续抖动、不侵入其他应用内容，且静止时几乎没有额外业务活动。无法约束的窗口必须有清晰可见的降级状态。

### 6.4 补充：跨应用低开销手势识别

2026-12-23 实现更新：鼠标回调不访问 AX 或同步扫描 WindowServer；记录轻量状态并异步捕获初始可见窗口 ID、PID、几何。初始捕获排队超过 100ms 时放弃自动吸附，不使用可能已经变化的窗口作为原始身份。微小位移不采样；未证实移动时 10Hz、证实后 20Hz 单个在途 metadata 采样。预览只使用原 ID 的可见几何和移动证据；不遍历目标应用控件树。释放时通过唯一可见几何、PID 和普通前台焦点 AX 窗口完成身份核查后才允许写入。特殊窗口不可可靠核对时保守降级为手动操作。绑定约束在鼠标拖动期间延后、观察通知在入队前合并；原生 Zoom 复核先使用 metadata，稳定后才纠正。详细验证和统计口径见 Validation.md。该方案不依赖任何应用名称黑名单。
