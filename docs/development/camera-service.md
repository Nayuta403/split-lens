# CameraService 实现记录

updated: 2026-09-10

状态：代码已实现、SDK 声明和官方指南已核对；2026-09-10 能力策略的9组独立矩阵测试已通过。构建、lint、模拟器与真机验证由 root 统一执行，本文不预先声明4K或双摄拍摄通过。

## 服务边界与契约

实现文件：`entry/src/main/ets/services/CameraService.ets` 与 `RecordedMediaValidator.ets`。普通服务类不持有 ArkUI 观察状态，不导入 native 库；UI/VM 负责权限、窗口、布局、原生 EGL 生命周期、图库保存和产品提示。

- `probe(context, preferredQuality = 720)` 返回 `CapabilityResult`：`available/reason/sdkApiVersion`、前后预览尺寸和传感器方向、`separateRecordingSupported/mergedRecordingSupported/frameRate`、`supportedQualities/mergedQualities/separateQualities/selectedQuality`。结果不是机型白名单，不构造模拟相机。
- `open(context, frontSurface, backSurface, preferredQuality?)` 再次探测并创建两路独立输入、预览输出、会话；任一路失败释放两路。省略质量参数时沿用最近一次 probe 请求。参数是原生合成器产生的相机输入 Surface ID。
- `prepareRecording(context, options)` 接受 `{mode: 'merged' | 'separate', width, height, frameRate, audioEnabled}`，返回 `{mode, recordSurfaceId, width, height, frameRate, paths, audioNote}`。
- `startRecording()` 启动已准备的录制器和可选 Camera VideoOutput。
- `stopRecording()` 返回 `{mode, paths, audioNote, width, height, durationMs, files}`。合并为一个文件，分轨顺序固定为前、后。返回前停止编码、关闭文件、提取真实元数据并解码首帧；失败不将半成品标作已保存。
- `getZoomRange()` / `setZoom(ratio)` 控制后摄，限制在实际设备范围；失败安全返回当前可知数值。
- `onError(message)` 通知 UI 相机/录制已中断；`release()` 负责资源清理并丢弃未完成文件。

所有异步设备操作在服务内排队；错误事件携带内部 generation，忽略已释放设备的迟到回调。权限必须先由 VM 申请；音频禁用时不创建 MIC 输入。

## VM / native 调用时序

合并录像：

1. 双摄已经 `open`，且 native 确认两路都收到真实帧。
2. `prepareRecording` 获得编码输入 Surface。
3. `startRecording()` 先启动消费端。
4. `await native.setRecordingSurface(recordSurfaceId, width, height)`，开始实时写入合成帧。
5. 停止时先 `await native.clearRecordingSurface()`，再 `await stopRecording()`。

后台、页面离开和错误恢复也必须先清除 native 录制 Surface，再 `release`。服务不直接释放 EGL 所拥有的 Surface。未调用 `stopRecording` 而直接 `release` 被视为取消录制，删除本次未完成文件。

分轨录像：`prepareRecording` 为两路分别创建 AVRecorder，并将其 Surface 接入对应 Camera VideoOutput；不调用 native.setRecordingSurface。两路独立文件保留各自 Camera Profile 与传感器方向，不包含合并构图、边框或 native 镜像变换。录制结束移除 VideoOutput 并恢复原先的预览会话。

分轨只允许前置录制器采集 MIC，后置文件没有音轨。`audioNote` 明确返回“声音保存在前置视频中，后置视频为无声素材”；当前不实施音轨复制或隐式混流。

`RecordedMediaInfo` 的 `files` 逐项返回 `{path, width, height, encodedWidth, encodedHeight, rotation, durationMs, hasAudio}`。前后素材尺寸可以不同，均取实际文件元数据；`width/height` 已按旋转角修正成展示尺寸，`encodedWidth/encodedHeight` 为原始编码尺寸。顶层尺寸取第一项，顶层时长取素材最大时长，VM 不应继续用构图尺寸和 UI 计时作为文件真实元数据。

`validateRecordedFiles` 使用 API11 AVMetadataExtractor 检查文件包含视频轨、正尺寸和正时长，再使用 API12 AVImageGenerator 解码首个关键帧。提取器与解码器分别打开文件描述符并顺序释放，避免共享 fd 状态。任何一路不通过则本次文件全部删除；首帧校验不等于逐帧完整性或真实摄像头来源验证，VM 仍需结合 native 帧统计排除没有收到真实帧的录制。

## 版本、规格与诚实降级

先检查 `deviceInfo.sdkApiVersion >= 18`、Camera Core SysCap，再调用 API18 的 `getCameraDevice/getCameraConcurrentInfos/CameraInput.open(type)`。静态编译使用 SDK26，旧系统不会执行新增调用。得到前后逻辑相机后，按 `cameraId` 对应并发结果，模式和输出均来自并发能力集。返回空、缺少任一路或无可用预览 Profile 即提示不可用。

当前选择 SDR RGBA8888 / YUV420SP，质量选项为720、1080、2160（UHD）。每档从两路各自并发模式的预览能力生成交集，只有两路都具有真实1280×720、1920×1080或3840×2160（允许宽高互换）时才提供对应档位；不会把单摄最高规格、只有 VideoProfile 的4K、另一侧缺少的4K、或 HDR-only Profile 当作已支持的双摄合并画质。4K仍需GPU资源和编码器实际接受规格。

选择不超过 `preferredQuality` 的最大真实档位，实际尺寸返回给 native；例如请求2160但两路最多1080，则返回 `selectedQuality=1080`，VM必须先同步UI质量再创建对应尺寸的合成画布。设备仅有1080而没有720预览时，请求720会返回不可用，但 `supportedQualities=[1080]` 仍提供给UI选择。`probe` 在相机已经打开时只返回当前能力，切换质量需要VM先释放旧相机与native再probe/open。

`supportedQualities` 与 `mergedQualities` 保持相同，专门表示两路真实预览支持的照片/合并质量，不能混入只有VideoOutput支持的4K。`selectedQuality` 始终是实际预览档位。`separateQualities` 独立表示当前会话模式下前后 VideoProfile 的同档、同宽高比、共同帧率（不超过30fps）交集，可能高于预览档位。两个 `...RecordingSupported` 布尔值分别表示最近一次 `preferredQuality` 是否在对应质量列表内；VM改变或回退质量后应以列表对应新值判断，不沿用旧请求的布尔值。

| 并发能力 | 照片/合并质量 | 分轨质量 |
| --- | --- | --- |
| 两路preview和video都有UHD | 可提供2160 | 可提供2160 |
| 两路preview最多1080，video可UHD | 最大1080，不能放大冒充4K | 可直接接真实UHD VideoOutput，预览保持1080 |
| 两路preview可UHD，video最大1080 | 可提供2160 | 最大1080 |
| 只有一侧可UHD，或无共同帧率 | 只取两侧preview交集 | 只取两侧video规格与帧率交集 |

`prepareRecording` 合并路径检查当前实际预览是否足够，拒绝720输入放大保存成4K；分轨路径依据 `separateQualities` 和真实VideoProfile，可在较低预览下输出更高质量的原始视频。3840×2160输出上限仅对已满足条件的设备开放。实际添加输出前还有 `canAddInput/canAddOutput` 检测，编码器prepare失败仍返回不可用，不能只靠相机规格宣称录像成功。

策略验证使用 `tests/camera-policy.test.cjs` 执行实际服务源码并注入明确的相机能力fixture；覆盖API17和SysCap提前退出、双侧4K、非对称4K、只有4K VideoProfile、只有4K PreviewProfile、分轨帧率无交集、请求720不擅自启动1080、低分辨率输入拒绝4K编码分配。9组矩阵全部通过；它们只验证选择与守护逻辑，不构造摄像头、编码器或文件，不是设备能力通过证据。

MediaSelfTest 的报告区分 `outcome=passed/failed/blocked`，`passed` 在阻塞时仍为false。编码前通过API11 `getAvailableEncoder` 保存能力数组；当平台没有 `video/avc` 视频编码器时，将该项记录为blocked并解释原因，继续独立JPEG/作品存储测试。能力查询或有编码器时prepare失败不会仅凭5400103被猜测成“缺编码器”，仍需实际日志证据归因。

合并录制的 AVRecorder 输入采用 `VIDEO_SOURCE_TYPE_SURFACE_YUV` 原始 Surface 路径；`SURFACE_ES` 表示已经编码的码流，不能直接接 GL RGBA。官方 Media Kit 介绍提到 RGBA Surface 视频源，但 GL→AVRecorder 的目标设备实际 Buffer 格式协商尚未验证，必须记录真机结果。若设备拒绝规格，服务报错并释放，不输出假文件或自动截图替代录像。

补充源码证据：OpenHarmony 官方 `recorder.h` 内部将 YUV、ES、RGBA 分别定义为0、1、2，`avrecorder_napi.cpp` 将 ArkTS 配置值直接转换成内部枚举；[HiRecorderImpl::CreateAndConfigureEncoder](https://github.com/openharmony/multimedia_player_framework/blob/master/services/engine/histreamer/recorder/hirecorder_impl.cpp#L579) 仅在 RGBA 来源标志为真时显式设置 RGBA 像素格式。由此不能仅凭“原始 Surface”推断 YUV 来源接受 EGL RGBA。当前未硬编码未公开的枚举值2。建议通过测试专用注入帧验证 EGL→AVRecorder→可解码且颜色正确的文件；此测试只说明编码合成链路，不代表双摄拍摄通过。若无法成立，应使用公开 AVCodec RGBA Surface 编码链路。

照片由 native 从两路真实预览取帧，VM 用 Image Kit 保存。服务不创建两个 PhotoOutput 同时拍照，避免绕过官方尚未开放的能力限制。预览帧拼图不能描述为同时双摄原始高质量照片。

## 证据与待验证项

- [共享双摄能力核实](/Users/nayuta/workspace/harm/dev/knowledge/camera-concurrency.md)。
- [华为多摄同开指南](https://developer.huawei.com/consumer/cn/doc/harmonyos-guides/camera-concurrent-open)，通过已安装 DevEco CLI 官方文档包读取；[OpenHarmony 同主题官方原文](https://github.com/openharmony/docs/blob/master/zh-cn/application-dev/media/camera/camera-concurrent-open.md)。
- SDK26：`@ohos.multimedia.camera.d.ts` 的并发信息、泛型 createSession、输入/输出事件、会话配置、Video Profile；`@ohos.multimedia.media.d.ts` 的 AVRecorderProfile、输入 Surface、单 MIC 约束、状态机；`@ohos.deviceInfo.d.ts` 的 sdkApiVersion。
- ArkUI 知识检索器未包含 CameraSession/AVRecorder 对应条目，因此按技能允许的官方 CLI/SDK 回退核实。

必须真机验收：双摄能力返回与持续帧输出、720/1080/2160实际规格、合并 RGBA 编码、两路独立编码负载、音画同步、分轨初始时间偏差、镜像/方向、文件可播放和时长、无麦克风权限、相机占用、后台中断、温升和长录像。已实现的元数据与首帧检查仍不能替代整段播放、同步和稳定性验收。4K单张RGBA预览图约33MB、双路约66MB，拷贝和GPU缓冲还会增加峰值，不能由接口支持推断所有真机能持续录制。
