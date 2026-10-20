# 双景相机 · SplitLens：环境恢复后重验

updated: 2026-10-20
status: build_passed_device_validation_pending

本轮恢复开发环境并重新构建现有工程，没有修改应用源码。共享安装详情见[环境恢复记录](../../../../dev/docs/environment-restore-20261020.md)。

## 当前结果

- 构建：通过。`harmony build --modules entry --build-mode debug`，33 个任务全部执行、0 个 up-to-date。依赖和原生构建产物由本次工具链重新生成。
- 环境：DevEco Studio 26.0.0.851、SDK API26 / 26.0.0.105、Hvigor 6.26.8、CLI 1.3.0-stable；使用配套 Node / Java。
- HAP：`entry/build/default/outputs/default/entry-default-unsigned.hap`，2681433 字节，SHA-256 `fd091ab9742662152fcd913db126b51cc32c2a043436d610c311bba322f94a17`。这是未签名模拟器调试包。
- lint：22 错误、0 警告；覆盖率未测。依据[原始报告](../../artifacts/verification/lint-20261020T061957Z-94_qtcmc/lint.json)，不以官方 CLI 退出码代替诊断结论。
- 安装 / 启动 / UI：`not_run`。官方模拟器协议尚待用户确认，基础镜像未恢复，没有用历史截图代替本轮运行证据。

本次错误均为 `@typescript-eslint/await-thenable`，指向原生 `.so` 接口。已核对本地 `.d.ts` 声明和 C++ `napi_create_promise` / resolve / reject 实现，接口确实返回 Promise；疑似新 Linter 对 Native 类型的识别问题，尚未消除，不能将 lint 标为通过，也没有删除必要的 await 或屏蔽规则。扩大检查范围后同样复现。

本次待验证不支持提示及构图菜单；真实双摄、拍照和录像仍需支持的真机。

## 证据与下一步

[结构化结果](../../artifacts/verification/environment-restore-20261020/verification.json) · [构建日志](../../artifacts/verification/environment-restore-20261020/build.log) · [构建与指纹](../../artifacts/verification/environment-restore-20261020/build-result.json)。

用户接受模拟器协议后继续恢复镜像；确认实例、数据盘与当前设备地址，再安装本次 HAP 并进行基础交互验证。完成后更新本记录，不重复请求例行构建/部署授权。旧验收保持原有适用范围。
