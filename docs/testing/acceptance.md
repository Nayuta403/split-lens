# 实际验收与交付范围

2026-11-06：当前1.2的20条结果、构建、逻辑、UI及GPU未通过项见[本轮验收](field-fixes-20261106.md)；不能视为真机全部问题通过。1.1历史见[2026-10-25验收](ui-refresh-20261025.md)。以下为2026-09-10历史，不代表当前全工程lint或全部媒体功能重验。

updated: 2026-10-25

本次设备：HelloHarmonyPhone，API26模拟器，序列号127.0.0.1:5555。原生工程已构建、安装并启动；最终HAP为未签名调试包，真机安装需对应签名。

| 检查 | 结果 | 证据与边界 |
| --- | --- | --- |
| 最终构建 | passed | `artifacts/build-delivery.log`；SDK26，兼容API17 |
| Lint | passed | `artifacts/verification/lint-20260909T172552Z-1sexx0ol/verification.json`：errors=0/warnings=0；不以reported文件数当覆盖率 |
| 版本/能力/画质策略 | passed | 9组真实纯逻辑源码测试；非设备能力实测 |
| 设置持久化与输出尺寸 | passed | 参数边界、序列化、12组偶数尺寸/比例检查 |
| GPU合成 | passed / blocked | Ability内18项通过：6布局、比例、边框、镜像/旋转、双帧取图、失效拒绝、释放/重建；NV12分配被模拟器allocator拒绝(format24)，保留独立未通过项 |
| CPU NV12转换 | passed | 237项ASan/UBSan通过，含stride/padding/边界和颜色；不是视频录制实测 |
| 图像与作品数据 | passed | 真实JPEG编解码、作品索引写入回读和删除；输入为合成测试图 |
| 原生UI与作品管理 | passed | 30步实际CLI操作：不支持提示/禁用、菜单选择、画幅同步、4K拒绝、设置、默认预设保存/应用/重开恢复/删除、系统相册允许/禁止、删除取消/确认、两文件切换与两段视频进度增长、返回菜单 |
| 真实前后双摄 | blocked | 模拟器CameraKit报7400201/cameraInfo is null，无真机；不把UI或fixture当实拍 |
| 真实合并/分轨录像 | blocked | 模拟器编码能力只返回AAC，无H.264；NV12格式也被拒绝；未将视频fixture播放冒充摄像录制 |
| 低版本真机/权限/长录像 | not_run | API17/18安装、摄像头和麦克风授权分支、占用恢复、音画同步、热/性能须目标真机实测 |
| 自定义预设键盘输入 | blocked | 小艺输入法首次隐私初始化未完成；已退出，不改变其授权。默认命名流程完整通过 |

## 直接查看

- [使用说明书](../../artifacts/device-qa/20260910-delivery/index.html)
- [主流程录屏](../../artifacts/device-qa/20260910-delivery/recordings/walkthrough.mp4)
- [双文件与播放补充录屏](../../artifacts/device-qa/20260910-delivery/recordings/pairs.mp4)
- [最终HAP与校验清单](../../artifacts/delivery/manifest.json)
- [最终启动截图](../../artifacts/verification/delivery/home.png)

录屏均为macOS对明确Emulator窗口的实际连续采集、无声；MOV原片保留，MP4仅转容器未拼接。根执行者是唯一UI操作者。测试作品使用明确的“合成测试素材（非相机实拍）”标注，已从应用内清理；系统相册内仅保留本次允许保存的测试副本。

## 修复与保留项

早期发现顶部画幅文案未刷新，修正状态绑定后复测通过；宽幅不可用提示改为紧凑布局并实测未截断。前后台恢复、预设并发增删、交换/焦段持久化与删除后缩略图更新经代码修复，支持设备的拍摄生命周期仍须实测。早期脚本输入法中断及系统对话框按钮文案差异保留在`artifacts/device-qa/20260910-main/`、`20260910-final/`，这些尝试没有可用配对录屏，不作为最终手册来源。

最终交付包在录屏版本基础上只关闭SelfTestAbility的公开启动；已再次安装、启动、截图，并确认外部启动测试入口被系统拒绝。各录屏保存当时HAP SHA-256。功能目录列齐不代表真实摄影验收完成。

最终HAP SHA-256：`06acaba15f940d19e49fc0e30cf2c19c7cdb62e94f72d4fae5dcc0422e471457`。
