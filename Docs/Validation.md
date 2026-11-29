# 阶段 0 / 1 实机验证（尚未执行）
记录 macOS 版本、硬件、显示器配置、App 版本、Release 构建 commit。
- 授权前后：布局可用，授权后 Finder、Safari、Terminal、Chrome/IDE 普通窗口绑定。
- 在区域内缩小、移动；从四边拖出；普通 Zoom 及区域最大化；最小尺寸超区拒绝。
- 同一 App 多窗口，解绑、窗口关闭、进程退出、权限撤销。
- 左/上副屏、混合 Retina、主屏变化、断开恢复；全屏、Space、睡眠、最小化、Stage Manager。
- 线层穿透与深浅主题，1 物理像素，退出无残留。
- Instruments：60 秒空闲 CPU、physical footprint、启动、纠正延时 P95、WindowServer 对比，500 次生命周期。
设计预算：CPU ≤0.5% 单核；单屏 ≤40 MB；启动 P95 ≤500 ms；纠正 P95 ≤150 ms。均为目标，未测量。
