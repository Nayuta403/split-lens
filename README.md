# 双景相机 · SplitLens

原生 HarmonyOS 分屏相机。白底黄色控件，前后双摄、六种构图、预览取帧照片、合并/分轨视频、本地作品、系统相册另存与预设。

当前版本为 **1.2.0 功能报告修复测试版**：[下载 HAP 与校验清单](https://github.com/Nayuta403/split-lens/releases/tag/v1.2.0) · [修复说明](docs/development/release-1.2.0.md) · [逐项测试结果](docs/testing/field-fixes-20261106.md)。HAP 未签名，真实双摄、镜头与录像仍待原测试手机复测。

使用前检查系统和设备开放的双摄组合；不支持时显示不可用并禁用快门。API17为安装下限，双摄API18起；画质按实际能力提供720P/1080P/4K。照片是预览取帧，不是双路原生同时曝光。

## 构建与运行

```sh
harmony build --modules entry --build-mode debug
harmony device list --format json
./scripts/run.sh HelloHarmonyPhone
```

本机工具使用配套DevEco Node/Java，不修改全局版本。已存在的模拟器镜像若未被CLI列表识别，可明确指定官方镜像根启动：

```sh
/Applications/DevEco-Studio.app/Contents/tools/emulator/Emulator \
  -start HelloHarmonyPhone \
  -instancePath /Users/nayuta/.Huawei/Emulator/deployed \
  -imageRoot /Users/nayuta/Library/Huawei/Sdk \
  -bootMode cold
```

此命令只启动已存在实例，不创建或下载，不清空数据。

构建产物位于`entry/build/default/outputs/default/entry-default-unsigned.hap`。模拟器支持未签名调试包；真机须连接目标设备并配置对应调试签名。项目托管在 [Nayuta403/split-lens](https://github.com/Nayuta403/split-lens) 私有仓库，默认分支为 `codex/replica`，尚未发布到商店。

克隆后需先安装配套的 DevEco Studio/SDK 与 DevEco CLI，也可直接用 DevEco Studio 打开工程。`scripts/build.sh` 额外调用作者工作区的共享 lint 脚本；独立克隆时使用上面的原生构建命令。历史文档中的 `artifacts/` 证据保留在作者本机，未纳入源码仓库；当前交付包通过 Release 下载。

## 验证与记录

- [产品范围](docs/product/brief.md)、[设计事实](docs/design/reference-observations.md)、[实现](docs/development/implementation.md)。
- [实际验收](docs/testing/acceptance.md)、[交接](docs/handoff.md)。
- `tests/settings.test.cjs`、`tests/camera-policy.test.cjs`：实际纯逻辑源码测试。
- C++ GPU/NV12测试与API契约见`entry/src/main/cpp/README.md`。
- `scripts/qa-walkthrough.py --device SERIAL --output RUN`：原生CLI界面走查，截图与结构化结果。
- `SelfTestAbility`仅调试使用，离屏合成测试明确使用合成数据，不证明真实摄像头；正常入口不会调用。

权限：相机与可选麦克风。系统相册保存通过用户确认的保存对话框，无需广泛相册读取权限。没有联网权限、账号、支付或后台拍摄。
