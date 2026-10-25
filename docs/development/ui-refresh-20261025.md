# 1.1 UI 与交互实现

updated: 2026-10-25

本轮按[设计评估](../design/ui-review-20261025.md)调整三个 Screen，保留 V2、Navigation、相机生命周期与 C++ 合成管线。App 版本为 1.1.0 / 1001000。

- 拍摄：带用途与当前值的四个入口；底部可滚动选项面板；六宫格构图；画质能力禁用与说明；保存方式就地说明；模式置于快门上方；作品/设置文字标签；不可用提示可滚动、可进入构图。
- 交互保护：相机不可用时拖动不修改隐藏构图；分轨录像不受支持时选项禁用，已存分轨切到视频时明确提示并禁止开始录制，停止录像仍保留。
- 设置：当前构图摘要；仅当前布局的大小/比例滑块；44vp 色点目标；预设应用动词、删除确认。
- 作品：SVG 空态、应用内存储说明、文本对比度与分轨素材切换目标尺寸。
- 兼容：圆形快门/色点使用通用背景、边框与圆角，避免 SDK26 对 Circle 新绘制重载产生的兼容警告；本轮仅 API26 模拟器可实测。

验证：`artifacts/verification/ui-refresh-20261025/build-refined.log` 构建成功；`lint-views-refined.log` 为三个修改页面的 lint 结果；既有 settings 与 camera-policy 测试通过。全工程历史 native Promise lint 诊断不在这次页面修改范围，不能由局部 lint 推断全工程通过。

接口依据：现有工程已验证基础用法；安装的 ArkUI 开发技能 `quick-apis/01-layout.md`、`02-basic-components.md`、`11-dialog-menu.md`，以及 `quick-rules/04-state-v2.md`、`common-mistakes/12-builder-params.md`。选项组件使用 V2 @Param/@Event，避免按值 Builder 参数依赖失效。UI 回归与最终证据另见测试记录。

模拟器截图复核补充：原生 Button 的 disabled 样式会使原因文字一同淡化，改用无点击事件的说明行来呈现不可用选项，保留原有可用 Button。分轨录像不支持的原因优先于历史状态消息。最初验证原图仍保留，不覆盖；最终回归使用修正构建。
