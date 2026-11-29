# ScreenZone

原生 Objective-C / AppKit macOS 屏幕分区工具，性能优先，无第三方依赖。开发基线见 [需求与技术设计](Docs/Design.md)。

## 构建与运行

macOS 13+，安装 Xcode，运行：
```sh
bash Scripts/build.sh
open Dist/ScreenZone.app
```
DMG: `bash Scripts/package.sh`。也可以直接打开 ScreenZone.xcodeproj。正式发布需要 Developer ID；提供 SIGN_IDENTITY 和 NOTARY_PROFILE 后执行打包脚本。默认测试构建采用 ad-hoc 签名，不是公证发行版。

## 使用

菜单栏 → 选择显示器及预设/编辑分区 → 授权辅助功能 → 激活目标 App → 菜单栏“将当前窗口放入区域”。区域内自由移动、缩小或放大；鼠标按住时不进行 AX 强制写入，松手后仅纠正越界部分（拖动期间可能短暂越界）。首次绑定及显式区域最大化除外。区域最大化、解绑、暂停、隐藏分割线均通过菜单。默认没有启用布局，编辑保存后生效。编辑分区时可在原生预览中直接拖动任意分割线、选择区域后分割或合并。

### 拖放自动识别
默认开启“拖入分区自动绑定”。拖动普通窗口标题栏，确认窗口实际移动后显示浅色目标区预览，松手自动绑定并填满目标区。已绑定窗口按住 Option 拖到其他区域才换区；普通拖动仍保留原区。文字、文件拖动和窗口缩放不触发吸附。落点以鼠标为准，释放于间隙/无布局显示器不绑定。若全局鼠标监听、AX 命中或窗口几何检测不可用，使用手动菜单分配；不请求屏幕录制。

## 当前阶段与限制

本分支是阶段 0/1 的首轮实现，不代表完成设计文档或实机验收。仅普通支持 AX 读写及通知的窗口；只对前台焦点窗口主动纠正，避免不可靠的 Space 识别；不能提供 WindowServer 级硬边界。自动拖放及 Option 换区为待实机验证的初版；尚无规则、快捷键、登录启动、多命名布局、完整偏好/导入导出。初版只保存每屏活动树，JSON 格式暂与设计示例不同；不支持自动备份恢复。暂用全局串行 AX 队列、主 RunLoop 的 AX 通知源，未实现每 PID 隔离、完整重试及代际取消、全屏/Space 检测与拔插状态机。所有功能及性能须在真实 Mac 验证；CI 仅编译、纯几何测试和打包。

## 测试

`cc -std=c11 -Wall -Wextra -Werror Tests/geometry.c Sources/Core/SZGeometry.c -lm -o /tmp/sz-test && /tmp/sz-test`

见 [实机验收清单](Docs/Validation.md)。不要求屏幕录制、网络、管理员权限或关闭 SIP。
