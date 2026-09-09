# 001 · 完整复刻分屏相机

updated: 2026-09-10
status: delivered-with-validation-limits

目标：可试用原生鸿蒙分屏相机，按设备能力启用功能，无支持则明确提示。用户在2026-09-10授权完整实现。

角色资产：产品brief、设计spec/reference-observations、开发implementation/camera-service、验收acceptance、交接handoff。

root负责UI/VM/存储/配置/集成/设备；camera_feasibility负责CameraService；native_compositor负责cpp合成；identify_video负责参考。禁止同时操作同一模拟器，root唯一UI操作者。

完成条件：代码可构建、lint无错、逻辑与可用设备路径验证、实际录屏和截图式HTML手册、未测真机功能如实列出。

结果：实现、构建和30步UI走查已完成；双录屏手册已完成时间校准与浏览器交互检查；真实摄影与低版本硬件验证拆至002并保留blocked，未将其声明为通过。详见docs/testing/acceptance.md。
