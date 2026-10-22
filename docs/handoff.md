# 当前交接

## 2026-10-22 录屏文件核查

两段历史无声录屏可用，覆盖菜单、预设与测试作品管理；不包含真实双摄拍摄的完整验证。 详见[文件与覆盖核查](testing/recording-audit-20261022.md)；环境恢复截图不代表已补录。

## 2026-10-22 环境恢复复查

本次构建、保留数据覆盖安装、启动及模拟器基础交互通过；具体范围、原始截图、lint 诊断和未测边界见[本次测试记录](testing/environment-restore-20261020.md)。环境恢复不改变原业务能力和硬件验收范围，以下旧记录仍作为历史。

updated: 2026-10-22

实现已交付：双景相机，独立仓库分支codex/replica，无远端/未推送。用户已确认完整复刻和运行时不支持提示，无需重新确认此范围。

入口：PROJECT.md、docs/testing/acceptance.md、artifacts/delivery/manifest.json。原生ArkTS/ArkUI+EGL/NV12；真实CameraKit双摄服务；6布局、照片预览取帧、合并/分轨、720/1080/4K分能力选择、作品/系统保存/预设。

验证：构建及lint通过，30步UI/数据/播放走查通过；GPU18项通过，CPU237项通过；实际摄影仍受真机条件阻塞。输入法首次初始化未授权，自定义键盘输入未测，默认预设完整通过。

当前HelloHarmonyPhone / 127.0.0.1:5555保持运行，已安装最终未签名调试HAP并停留拍摄入口。所有本次录屏会话结束后释放；无其他长期测试进程需接管。新操作者仍须确认设备/占用，不能固定使用此地址。

下一步是work-items/002-physical-camera-validation.md。若只体验当前模拟器，scripts/run.sh HelloHarmonyPhone可重跑。真机需设备及签名，不能拿未签名HAP直接宣称可安装真机。
