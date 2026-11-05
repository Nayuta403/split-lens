# 004 · 真机功能报告修复

updated: 2026-11-06
status: implementation_complete_pending_device

已交付1.2.0代码修复版，源码`1bcdfba`。[逐项结果与两项未通过GPU检查](../docs/testing/field-fixes-20261106.md)、[实现记录](../docs/development/field-fixes-20261106.md)、[HAP](../artifacts/delivery/SplitLens-1.2.0-unsigned.hap)。用户补充“不确定机型，先改能改的，稍后回复机型”；真机依赖移交002，录像与实际外部纹理链未宣称通过。

用户授权：读取微信目录《双景相机功能问题报告.xlsx》，修复全部问题并交付新版本。原文件不修改；本地只读副本、单元格提取和 18 张原图在 `artifacts/verification/bugfix-20261105/source/`。SHA256 `2991f9333433b51ba839052f630190d83bd6f624dac8c9b4cb9ab686056b8e26`。

报告 Sheet1 A2:A21 共 20 条，按原行号验收：

| 行 | 问题 | 修复/验收目标 |
|---|---|---|
| 2–3 | 畸变、左转90° | 区分实际EGL目标尺寸、构图尺寸、传感器尺寸；旋转只做一次；方向图及等比例图验证 |
| 4 | 变焦按钮显示省略号 | 自定义按钮内容与零内边距，0.5×/1×/2×清晰显示 |
| 5–6 | 1:1/3:4黑边、前后比例变化 | 查询实际EGL缓冲尺寸铺满预览；切画幅保留标准化分割比例 |
| 7 | 预览圆角遮住矩形小窗 | 成片区域使用完整直角矩形 |
| 8–9 | 横竖画幅左右/上下越界 | 显示尺寸正确，比例限制20%–80%，四画幅极值图验证 |
| 10 | 分轨照片比合并多内容 | 分轨照片按构图区裁切；上下/左右/PIP分别保留各自可见矩形范围，斜分保持合并画幅（不加分割遮罩/边框） |
| 11–12 | 画中画不贴边/越界 | 根据实际宽高比、PIP形状与尺寸约束坐标 |
| 13–14 | 斜分移出画面 | 坐标和拖动方向一致；斜线范围保留两路可见区域 |
| 15–16、20 | 录像失败/结束后相机不可用 | 修正VideoOutput/AVRecorder时序、隔离录像错误、停止后恢复预览；检查合成输出格式及缓冲 |
| 17 | 设置卡顿与重复入栈 | 即时跳转，资源异步释放，单次路由锁 |
| 18–19 | 默认预设编号受自定义影响/删除后重名 | 找最小未占用的“我的构图 N”；串行保存及独立ID |
| 21 | 自动切长焦 | 新拍摄会话重置1×；确认设备选择/变焦调用，真实镜头需原机验证 |

范围：沿用ArkUI V2和原生双摄。报告截图作为真机现象证据，不能当作本轮通过证据。当前仅有HelloHarmonyPhone API26模拟器，已请求原测试手机型号/系统和USB调试；缺失真机不阻塞独立修复。

官方依据：
- [NativeImage V2变换包含生产者旋转](https://developer.huawei.com/consumer/en/doc/harmonyos-references-V13/_o_h___native_image-V13)
- [CameraKit录像启动/停止顺序](https://developer.huawei.com/consumer/cn/doc/doccenter-capabilities/camera-recording)
- 本机SDK26 `@ohos.multimedia.camera.d.ts`：PreviewOutput.setPreviewRotation/getPreviewRotation（API12）、cameraOrientation；应用锁定竖屏。

下一步：等待原机型/系统信息，完成报告相关真实摄影与录像复测。代码、构建、逻辑回归、界面走查、新包和逐项记录已完成；实机拍摄/编码未测项单独保留，不标为通过。
