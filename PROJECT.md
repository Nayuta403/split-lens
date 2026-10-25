# 双景相机 · SplitLens

## 2026-10-25 · 1.1 UI 与交互优化

已完成拍摄入口、底部六宫格、能力禁用提示、设置参数层级与预设删除确认。构建和三个页面 lint 通过；模拟器 9 项界面功能、16 个截图步骤通过。真实摄影仍待真机。

[前后对照](artifacts/verification/ui-refresh-20261025/index.html) · [本轮验收](docs/testing/ui-refresh-20261025.md) · [工作项003](work-items/003-ui-refresh.md) · [1.1.0 HAP](artifacts/delivery/SplitLens-1.1.0-unsigned.hap)。

以下 2026-10-22 与 2026-09-10 内容为历史范围，旧视频不代表当前界面。

## 2026-10-22 录屏文件核查

两段历史无声录屏可用，覆盖菜单、预设与测试作品管理；不包含真实双摄拍摄的完整验证。 详见[文件与覆盖核查](docs/testing/recording-audit-20261022.md)；环境恢复截图不代表已补录。

## 2026-10-22 环境恢复复查

本次构建、保留数据覆盖安装、启动及模拟器基础交互通过；具体范围、原始截图、lint 诊断和未测边界见[本次测试记录](docs/testing/environment-restore-20261020.md)。环境恢复不改变原业务能力和硬件验收范围，以下旧记录仍作为历史。

updated: 2026-10-25

- 项目根：`/Users/nayuta/workspace/ai/Paths/02-personal/harm/apps/split-lens`。独立本地 Git，无远端，不推送。
- bundle：`com.nayuta.splitlens`；模块：`entry`；ArkTS/ArkUI + C++ EGL。
- 范围：复刻胡一分屏相机的原生拍摄、构图与保存体验。2026-09-10 用户在了解同类与能力限制后明确授权完整实现，不支持的系统/设备提示不可用。
- 兼容：以 API17 为安装下限，API18 双摄功能运行时检测；编译 SDK26。HarmonyOS4/Android APK 不在原生HAP兼容范围。
- 当前阶段：1.1.0 UI 与交互优化已交付并完成本轮模拟器回归；真机拍摄验收待完成。
- 产品：[brief](docs/product/brief.md)；设计：[spec](docs/design/spec.md)；实现：[implementation](docs/development/implementation.md)；验收：[acceptance](docs/testing/acceptance.md)；交接：[handoff](docs/handoff.md)。
- 工作项：[完整复刻](work-items/001-replica.md)。
- 设备：HelloHarmonyPhone / API26模拟器已安装并启动；无已连接真机。相机、NV12和视频编码限制详见验收。
- 交付：[当前HAP](artifacts/delivery/SplitLens-1.1.0-unsigned.hap)、[历史1.0说明书](artifacts/device-qa/20260910-delivery/index.html)、[运行脚本](scripts/run.sh)。
- 后续硬件验收：[002](work-items/002-physical-camera-validation.md)。
