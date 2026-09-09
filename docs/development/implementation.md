# 实现记录

updated: 2026-09-10

采用 V2 状态管理和轻量MVVM：页面仅组装；CameraViewModel 管理拍摄状态、操作与服务协调；LibraryViewModel 管理作品与回看；Repository保存设置、预设、作品索引；CameraService封装权限以外的双摄/录像；C++ EGL合成器处理两个真实相机surface。

root拥有入口/VM/存储/UI/构建与测试。camera_feasibility只写CameraService和对应记录；native_compositor只写cpp；identify_video只写参考资料。root统一构建、提交和设备操作。

参考能力：[公共双摄知识](../../../../dev/knowledge/camera-concurrency.md)。编译SDK26，兼容API17，高版本接口先检查后调用。照片使用真实预览取帧，非两次快门伪装同步。

节点：需求/设计基线 → 原生可构建实现 → 验证/修复 → 操作录屏与说明书。当前后续节点未完成。
