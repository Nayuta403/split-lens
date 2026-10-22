# SplitLens · 双景相机 模拟器录屏核查

updated: 2026-10-22

两段历史无声录屏可用，覆盖菜单、预设与测试作品管理；不包含真实双摄拍摄的完整验证。

`artifacts/playback/20261009/` 已有两段可用副本，原说明书的 recordings 路径缺文件。本次从现有 `SplitLens-1.0.0-review.zip` 原样恢复到原路径，哈希与 playback 副本一致：

- [主流程，300.045 秒](../../artifacts/device-qa/20260910-delivery/recordings/walkthrough.mp4)。
- [双文件与播放，100.02 秒](../../artifacts/device-qa/20260910-delivery/recordings/pairs.mp4)。

均为 992×1634 H.264、无音轨，已全片解码并抽查代表画面。视频实际采集于 2026-09-10；20261009 是副本目录日期，不能当作新的录制日期，更不是 2026-10-22 新构建录屏。

原覆盖目录共 20 项：12 passed、8 blocked。通过部分涉及兼容提示、构图/比例/保存方式/画质、设置与默认预设、作品浏览/保存/删除及双文件播放。画面中的作品为明确标注的合成测试素材。真实双摄、拍照/录像输出、音轨、权限/生命周期及真机性能等仍受阻；自定义预设名称输入也有未完成分支。因此不是全功能录屏。

[恢复来源与哈希](../../artifacts/recording-audit-20261022/archive-videos.json) · [主片复核](../../artifacts/recording-audit-20261022/walkthrough-verification.json) · [补片复核](../../artifacts/recording-audit-20261022/pairs-verification.json)。抽帧是内容抽查，不等同重新走查。旧截图和 MOV 未一并恢复，旧 HTML 完整性没有重新认证。

本轮范围为已有文件、归档、媒体可解码性与历史覆盖清单核查，没有新增录屏，也没有改变 App 功能。
