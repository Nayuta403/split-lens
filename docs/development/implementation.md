# 实现记录

updated: 2026-09-10

采用 V2 状态管理和轻量MVVM：页面仅组装；CameraViewModel 管理拍摄状态、操作与服务协调；LibraryViewModel 管理作品与回看；Repository保存设置、预设、作品索引；CameraService封装权限以外的双摄/录像；C++ EGL合成器处理两个真实相机surface。

root拥有入口/VM/存储/UI/构建与测试。camera_feasibility只写CameraService和对应记录；native_compositor只写cpp；identify_video只写参考资料。root统一构建、提交和设备操作。

参考能力：[公共双摄知识](../../../../dev/knowledge/camera-concurrency.md)。编译SDK26，兼容API17，高版本接口先检查后调用。照片使用真实预览取帧，非两次快门伪装同步。

节点：需求/设计基线 → 原生可构建实现 → 验证/修复 → 操作录屏与说明书。当前后续节点未完成。

## 首轮实现节点

2026-09-10：原生相机服务、EGL合成器、V2页面/状态、本地作品与预设、系统保存入口已接入。`artifacts/build-implementation.log` 构建通过；`artifacts/verification/lint-20260909T163942Z-b7xref61/verification.json` 报告errors=0/warnings=0，不代表扫描覆盖率。支持分辨率暂按当前并发预览能力开放，合成编码与真实双摄待设备检验。

参考素材仅本地分析；App图标为本项目新建SVG，未复用原品牌图形。C++离屏测试代码不属于实拍验证。
