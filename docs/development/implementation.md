# 实现记录

2026-11-06：当前1.2功能报告修复见[实现记录](field-fixes-20261106.md)。2026-10-25的1.1 UI历史见[记录](ui-refresh-20261025.md)。以下为原始1.0实现与验证历史。

updated: 2026-10-25

采用 V2 状态管理和轻量MVVM：页面仅组装；CameraViewModel 管理拍摄状态、操作与服务协调；LibraryViewModel 管理作品与回看；Repository保存设置、预设、作品索引；CameraService封装权限以外的双摄/录像；C++ EGL合成器处理两个真实相机surface。

root拥有入口/VM/存储/UI/构建与测试。camera_feasibility只写CameraService和对应记录；native_compositor只写cpp；identify_video只写参考资料。root统一构建、提交和设备操作。

参考能力：[公共双摄知识](../../../../dev/knowledge/camera-concurrency.md)。编译SDK26，兼容API17，高版本接口先检查后调用。照片使用真实预览取帧，非两次快门伪装同步。

节点：需求/设计基线 → 原生可构建实现 → 验证/修复 → 操作录屏与说明书。当前后续节点未完成。

## 首轮实现节点

2026-09-10：原生相机服务、EGL合成器、V2页面/状态、本地作品与预设、系统保存入口已接入。`artifacts/build-implementation.log` 构建通过；`artifacts/verification/lint-20260909T163942Z-b7xref61/verification.json` 报告errors=0/warnings=0，不代表扫描覆盖率。支持分辨率暂按当前并发预览能力开放，合成编码与真实双摄待设备检验。

参考素材仅本地分析；App图标为本项目新建SVG，未复用原品牌图形。C++离屏测试代码不属于实拍验证。

## 媒体与交互修复节点

- 当前实现显式NV12原始Surface输出，拒绝无真实帧/陈旧帧，并验证每个录制文件的真实视频元数据和首帧可解码性。4K分别判断预览合成与分轨能力。
- Ability内GPU验证18项通过；NV12分配在当前模拟器被allocator拒绝(format 24)，编码器枚举缺少H.264。两项为本次设备限制，见`artifacts/verification/media-final/`。CPU转换237项ASan/UBSan通过，独立JPEG与作品索引读写/删除通过。
- 首轮UI走查发现顶部画幅文案未刷新，保留`artifacts/device-qa/20260910-main/`失败证据。已将动态状态直接绑定并拆分LayoutIcon组件，复核1:1→9:16文字及容器同步变化。
- 其他修复：生命周期关闭期间回前台恢复、预设增删串行化、预设记录交换与焦段、删除后首页缩略图刷新、系统返回优先关闭菜单、小图标使用本项目SVG。
- 2026-09-10当前构建`artifacts/build-ui-fixed-2.log`通过，lint证据`lint-20260909T170117Z-ce3ynjwi`为0错误；继续最终UI录屏走查。调试SelfTestAbility仅用于隔离自检，最终交付恢复不可由外部启动。

## 最终交付节点

2026-09-10最终HAP已构建、安装启动；Lint 0错误/0警告，未发现本次应用崩溃记录。30步真实UI/数据/播放器走查及两段无声操作录屏完成；时间点与原截图逐项核对，HTML在375/1265px布局、搜索/状态筛选、大图与视频章节42.009秒跳转/55.282秒自动暂停已实测。浏览器仅用于HTML末轮交互检查，应用验收使用官方CLI/HDC。临时预览服务器和浏览器Tab已关闭。

最终包只关闭调试SelfTestAbility的公开启动，并再次验证被系统拒绝；正常拍摄入口仍已启动。产物与签名范围见`artifacts/delivery/manifest.json`，真机后续见工作项002。源代码已本地节点提交，不推送、不发布。
