# 双景相机 · SplitLens

## 2026-11-06 · 1.2 功能报告修复版

已按报告处理预览Surface尺寸、旋转责任、构图边界、分轨照片裁切、变焦按钮、录像生命周期/恢复、设置重复导航和预设命名。构建、逻辑与16步骤界面回归通过；GPU24项中22项通过，NV12分配及外部纹理输入测试未通过，真实双摄/镜头/录像待原机复测。用户已允许先改可确认项，机型信息稍后补充。

[逐项结果](docs/testing/field-fixes-20261106.md) · [实现](docs/development/field-fixes-20261106.md) · [工作项004](work-items/004-field-report.md) · [1.2.0 HAP](artifacts/delivery/SplitLens-1.2.0-unsigned.hap)。未签名调试包，真机需测试端签名。以下1.1及更早章节保留为历史。

## 2026-10-25 · 1.1 UI 与交互优化

已完成拍摄入口、底部六宫格、能力禁用提示、设置参数层级与预设删除确认。构建和三个页面 lint 通过；模拟器 9 项界面功能、16 个截图步骤通过。真实摄影仍待真机。

[前后对照](artifacts/verification/ui-refresh-20261025/index.html) · [本轮验收](docs/testing/ui-refresh-20261025.md) · [工作项003](work-items/003-ui-refresh.md) · [1.1.0 HAP](artifacts/delivery/SplitLens-1.1.0-unsigned.hap)。

以下 2026-10-22 与 2026-09-10 内容为历史范围，旧视频不代表当前界面。

## 2026-10-22 录屏文件核查

两段历史无声录屏可用，覆盖菜单、预设与测试作品管理；不包含真实双摄拍摄的完整验证。 详见[文件与覆盖核查](docs/testing/recording-audit-20261022.md)；环境恢复截图不代表已补录。

## 2026-10-22 环境恢复复查

本次构建、保留数据覆盖安装、启动及模拟器基础交互通过；具体范围、原始截图、lint 诊断和未测边界见[本次测试记录](docs/testing/environment-restore-20261020.md)。环境恢复不改变原业务能力和硬件验收范围，以下旧记录仍作为历史。

updated: 2026-11-06

- 项目根：`/Users/nayuta/workspace/ai/Paths/02-personal/harm/apps/split-lens`。独立 Git，2026-11-06 经用户授权上传至 [Nayuta403/split-lens](https://github.com/Nayuta403/split-lens) 私有仓库，默认分支 `codex/replica`。
- bundle：`com.nayuta.splitlens`；模块：`entry`；ArkTS/ArkUI + C++ EGL。
- 范围：复刻胡一分屏相机的原生拍摄、构图与保存体验。2026-09-10 用户在了解同类与能力限制后明确授权完整实现，不支持的系统/设备提示不可用。
- 兼容：以 API17 为安装下限，API18 双摄功能运行时检测；编译 SDK26。HarmonyOS4/Android APK 不在原生HAP兼容范围。
- 当前阶段：1.2.0 功能报告修复版已交付；可确认代码修复已完成，真实双摄/镜头与录像验收未闭环。
- 产品：[brief](docs/product/brief.md)；设计：[spec](docs/design/spec.md)；实现：[implementation](docs/development/implementation.md)；验收：[acceptance](docs/testing/acceptance.md)；交接：[handoff](docs/handoff.md)。
- 工作项：[完整复刻](work-items/001-replica.md)。
- 设备：HelloHarmonyPhone / API26模拟器已安装并启动；无已连接真机。相机、NV12和视频编码限制详见验收。
- 交付：[当前HAP](artifacts/delivery/SplitLens-1.2.0-unsigned.hap)、[历史1.0说明书](artifacts/device-qa/20260910-delivery/index.html)、[运行脚本](scripts/run.sh)。
- 后续硬件验收：[002](work-items/002-physical-camera-validation.md)。
- 远端交付：[v1.2.0 测试版 HAP 与清单](https://github.com/Nayuta403/split-lens/releases/tag/v1.2.0)，标签精确指向应用源码提交 `1bcdfba`。HAP、修复清单与项目地址已按用户要求发送飞书“开鸿”群。
