# 双景相机 · SplitLens：环境恢复后重验

updated: 2026-10-22
status: build_and_emulator_smoke_passed

本轮恢复开发环境并重新构建现有工程，没有修改应用源码。共享安装详情见[环境恢复记录](../../../../dev/docs/environment-restore-20261020.md)。

## 当前结果

- 构建：通过。`harmony build --modules entry --build-mode debug`，33 个任务全部执行、0 个 up-to-date。依赖和原生构建产物由本次工具链重新生成。
- 环境：DevEco Studio 26.0.0.851、SDK API26 / 26.0.0.105、Hvigor 6.26.8、CLI 1.3.0-stable；使用配套 Node / Java。
- HAP：`entry/build/default/outputs/default/entry-default-unsigned.hap`，2681433 字节，SHA-256 `fd091ab9742662152fcd913db126b51cc32c2a043436d610c311bba322f94a17`。这是未签名模拟器调试包。
- lint：22 错误、0 警告；覆盖率未测。依据[原始报告](../../artifacts/verification/lint-20261020T061957Z-94_qtcmc/lint.json)，不以官方 CLI 退出码代替诊断结论。
- 安装 / 启动 / UI：通过。2026-10-22 在恢复后的原 HelloHarmonyPhone / API26 模拟器执行覆盖安装，保留原数据；实际验证范围见下文。

本次错误均为 `@typescript-eslint/await-thenable`，指向原生 `.so` 接口。已核对本地 `.d.ts` 声明和 C++ `napi_create_promise` / resolve / reject 实现，接口确实返回 Promise；疑似新 Linter 对 Native 类型的识别问题，尚未消除，不能将 lint 标为通过，也没有删除必要的 await 或屏蔽规则。扩大检查范围后同样复现。

模拟器不具备本应用需要的双摄能力；本次未验证真实双摄、拍照、录像、编码或真机权限流程。

## 2026-10-22 实际运行验证

启动显示双摄暂不可用；六个构图选项可见，圆形画中画选中标记变化；切换 16:9 后取景框比例实际改变；设置和作品页可进入并返回，构图及比例恢复原值。

[运行结果](../../artifacts/verification/environment-restore-20261022/verification.json) · [安装日志](../../artifacts/verification/environment-restore-20261022/install.log) · [UI 原始证据](../../artifacts/verification/environment-restore-20261022/)。

## 构建证据与后续边界

[结构化结果](../../artifacts/verification/environment-restore-20261020/verification.json) · [构建日志](../../artifacts/verification/environment-restore-20261020/build.log) · [构建与指纹](../../artifacts/verification/environment-restore-20261020/build-result.json)。

环境恢复和本次基础运行验证已完成。保留既有 lint 诊断及上述未测范围；历史完整验收仍只证明其当时版本和覆盖范围。
