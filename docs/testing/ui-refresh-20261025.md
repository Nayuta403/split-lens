# 1.1 UI 与交互回归

updated: 2026-10-25
status: scoped_ui_passed

本轮是现有相机的 UI/交互优化。原始基线 `ffe53e1`，最终应用源码 `51a161d`，版本 1.1.0 / 1001000；模拟器 HelloHarmonyPhone / 127.0.0.1:5555 / HarmonyOS7 API26。全程为当前 Agent 使用官方 CLI/HDC 串行自动化操作，无 CUA；保留覆盖安装前数据。

## 结果

- 构建通过：[原始日志](../../artifacts/verification/ui-refresh-20261025/build-refined.log)。保留已有服务/存储编译告警，不将其计作页面 lint。
- 修改的三个页面 lint：0 错误、0 警告，范围 `entry/src/main/ets/views`。不是全工程 lint，也不以有诊断文件数声明覆盖率。全工程 2026-10-22 的 Native Promise 诊断不在本轮修改范围。
- 设置边界、持久化序列化及 12 组输出尺寸既有逻辑测试通过；9 组相机能力策略既有测试通过。这些是源码逻辑测试，不是真实设备拍摄。
- 9 项界面功能通过，16 个截图步骤；6 种构图和 4 种画幅均实际操作，不计作等价代表。
- 验证了四入口标签、不可用快门、六宫格选择、菜单关闭/系统返回/遮罩、画幅宽高、横幅重试、不可用画质点击无效、照片/视频、保存说明、分轨录像保护、设置条件滑块、预设保存/应用/重启/取消删除/确认删除、作品空态和返回。
- 预设应用在保存上下分屏后，先切到左右分屏，再应用回到上下分屏；已验证实际参数恢复。仅删除本轮创建的预设；测试结束恢复原布局、比例与保存方式。
- 模拟器日志本轮未发现应用崩溃；相机探测记录 `7400201 / cameraInfo is null`，对应不可用状态；具体检索日志保存在证据目录，不据此宣称无潜在崩溃。
- 两份 HTML 在 1280px 与 375px 下离线加载、图片解码、无横向溢出、放大/关闭、跳转、搜索/筛选/重置通过，无 JavaScript 错误。

## 可审阅材料

- [前后对照与问题清单](../../artifacts/verification/ui-refresh-20261025/index.html)
- [逐步截图回归](../../artifacts/verification/ui-refresh-20261025/regression/index.html)
- [结构化结果](../../artifacts/verification/ui-refresh-20261025/regression/result.json)
- [原始命令与布局](../../artifacts/verification/ui-refresh-20261025/regression/evidence/)
- [HAP 指纹和签名边界](../../artifacts/verification/ui-refresh-20261025/build-result.json)

最初一轮的截图与结果保留于 `regression-initial/`。截图复核发现系统 Button 默认禁用样式使原因过淡，最终采用无点击事件的说明行，随后用修正构建完成最终回归。未覆盖或修改旧原图。

## 验证边界

| 范围 | 状态 | 原因 |
| --- | --- | --- |
| 真实双摄、拍照、录音、合并/分轨录像 | blocked | 未连接真机；模拟器不支持所需双摄，不能把不可用页面验证当摄影通过 |
| 作品播放、系统相册另存、媒体删除 | not_run | 本轮未改业务逻辑，现有作品为空，没有注入假摄影素材 |
| 自定义预设名称与输入法 | not_run | 本轮只验证默认命名，不更改输入法初始化授权 |
| API17–25、横屏/折叠/平板、大字体 | not_run | 只有当前 API26 竖屏默认字体环境 |

运行：`./scripts/run.sh HelloHarmonyPhone`。未签名调试 HAP 只作为模拟器交付，真机仍需签名和工作项 002 的硬件验收。本轮未录制新操作视频；历史视频不代表 1.1 界面。
