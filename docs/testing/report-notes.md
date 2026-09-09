# 模拟器说明书生成说明

updated: 2026-09-10

`scripts/make-manual.py` 将已有走查证据转换为 `device-manual` schema，再调用已安装 `user-journey-qa/scripts/render_report.py` 生成离线 `index.html`。它不操作设备，不截图、不录屏、不裁切和重绘图片，也不将技术自测标为摄影 UI 通过。

```sh
python3 scripts/make-manual.py artifacts/device-qa/RUN
```

运行目录必须已有 `steps.json`、`result.json`、`evidence/commands.json`、原尺寸截图，以及 `recording.json` 引用的真实 MP4。缺文件、无视频轨、音轨声明冲突、时长不一致或某步骤未完整落入任何一段录屏时直接报错，不生成占位录屏，不降级为无视频的“完整报告”。脚本依赖已安装的 `ffprobe`，不自动下载。

## 录屏元数据

单段格式兼容 `startEpoch`、`durationSeconds`、`appRevision`，默认文件为 `recordings/walkthrough.mp4`。多段格式如下，数字均填写本次采集事实：

```json
{
  "appRevision": "实际构建标识或源码与未提交差异标识",
  "inventoryComplete": false,
  "timelineCalibrated": false,
  "recordings": [
    {
      "id": "walk-01",
      "file": "recordings/walk-01.mp4",
      "startEpoch": 1,
      "durationSeconds": 1,
      "audio": "none"
    }
  ]
}
```

上例 `1` 只是格式占位，不得用于真实报告。`durationSeconds` 应来自 ffprobe，脚本以实际媒体时长入报告，并要求与声明相差不超过 0.5 秒。没有音轨时可省略 `audio`，脚本据探测填写 `none`；有音轨时必须明确声明已核实的 `system`、`microphone` 或 `system+microphone` 来源。不同录屏可单独声明 `appRevision`。

如录制启动墙钟与媒体首帧有差异，可以每段补 `timelineOffsetSeconds`，换算公式为 `媒体秒数 = 步骤 epoch - startEpoch + timelineOffsetSeconds`。该偏移必须经过视频校准。

## 章节时间与校准

- 每个已执行步骤必须有合法 `startedAt`、`completedAt`（秒级 epoch）。选择可以完整容纳该时间区间的一段录屏，优先保留更多前置上下文；无一段覆盖则报错。
- 现有主走查脚本的默认 `startedAt` 接近截图结果时间，不能直接当作用户动作起点。因此章节向前扩至上一原始步骤 `completedAt - 1`，但不早于所选录屏首帧。跨片段不拼接，不复制或重编码录屏；发生起点截断会在步骤依据内明确提示。
- 自动换算只是待审阅索引。root 必须核对关键操作起点、结果和截图是否一致，尤其是换段交界处；确认后才将 `timelineCalibrated` 设为 true。视频首帧、音轨和画面内容真实性不能由 renderer 自动证明。
- 可在 `recording.json` 的 `videoRanges` 中按 step id 提供实际审阅后的 `{recordingId,startSeconds,endSeconds}`。脚本使用该区间并校验边界。原始步骤 epoch 不会被修改。

## 覆盖与后续增补

按原始 `group` 分组说明功能目的、前置条件和操作。状态直接来自步骤，renderer 计算覆盖，不填写百分比。默认 `inventoryComplete=false`；只有根执行者与产品/验收目录核对齐全后才能设 true，且受阻项仍令整体未完成。

必须保留真实双摄、真实照片取帧、录像编码与分轨音轨、真机签名/性能、较低系统设备、拍摄权限与生命周期的 blocked 项。本轮主轨迹只覆盖菜单、预设、设置和空相册；作品浏览、系统保存/取消、删除/取消的实测轨迹尚未提供时保持 not_run。

后续 fixture 轨迹合入同一运行目录时，保留原截图/录屏，保证全局 step id 唯一，使用 `library-fixture`、`library-save`、`library-delete` 功能组。其步骤只能证明真实 UI 对 fixture 的浏览、保存或管理行为，不能关闭真实摄影 blocked 项。若轨迹保存在独立目录，可以分别生成手册；本脚本不会自动复制或混并不同目录和版本的媒体。

`technicalEvidenceNotes` 可加入已核对的 GPU、仓库等独立测试结论与证据定位；它们只出现在限制/技术说明内，不产生 UI 摄影 passed 项。原始 `result.json` 失败会保留失败/中断说明，不能因前面已有成功截图被掩盖。

输出包括 `report.json`、`index.html`、`evidence/recordings-ffprobe.json`；原始媒体与步骤保持不变。交付整个运行目录，保证 HTML 的截图、视频相对路径离线可用。HTML 桌面/窄屏、视频章节、搜索、筛选、图片放大及实际播放仍由最终 QA 核对。

## 本次浏览器复核

2026-09-10通过CUA在本地说明书核对：搜索、结果筛选、清除、大图打开/下一张/Escape、375px和1265px内容宽度无横向溢出、视频章节跳到42.009秒并在55.282秒自动暂停（目标结束55.205秒）。设备CLI不能验证HTML交互，因此只在这里使用浏览器。临时视口已重置、测试Tab已关闭，原图/录屏未改动。证据：`artifacts/device-qa/20260910-delivery/evidence/browser-check.json`。

HTTP方式预览录像需服务器支持Byte Range，否则浏览器seekable可能为0，章节跳转失效；这不改变MP4本身。最终文档使用相对文件，可直接本地打开；临时预览服务器已停止。
