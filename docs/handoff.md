# 当前交接

updated: 2026-11-06

当前版本 **1.2.0 / 1002000**，应用源码提交 `1bcdfba4f139811e844271abaa06bf392822c920`，分支`codex/replica`。用户提供Excel真机问题报告，共20条；补充决策为先改可确认项，机型与系统稍后提供。

2026-11-06 经用户明确授权，将完整已跟踪源码、文档与提交历史推送到 [Nayuta403/split-lens](https://github.com/Nayuta403/split-lens) 私有仓库，`origin` 已配置。已发布 [v1.2.0 预发布测试版](https://github.com/Nayuta403/split-lens/releases/tag/v1.2.0)，标签指向上述应用源码提交，包含 HAP 与 manifest；GitHub 返回的 HAP 大小及 SHA256 与本地一致。未上传本机配置、构建缓存、原始微信报告或 artifacts 运行证据。

同日 00:28–00:32，已通过飞书客户端以用户身份向“开鸿”群发送 HAP、8 项修复清单/真机未测项、GitHub 项目与 Release 链接，发送后在群内确认可见。飞书 CLI 读取系统钥匙串失败，故使用客户端；没有修改钥匙串保护。仓库仍为私有，群成员需要仓库权限才能访问源码，HAP 可直接从群文件获取。

- [逐条处理与验收](testing/field-fixes-20261106.md)、[实现记录](development/field-fixes-20261106.md)、[工作项004](../work-items/004-field-report.md)。原始报告、截图与本轮证据保存在`artifacts/verification/bugfix-20261105/`，原微信文件未修改。
- 已改：显示Surface与导出画布尺寸分离、生产者旋转固定0/手动方向一次、PIP及斜分边界、直角取景、分轨照片按构图区裁切、变焦文字/新会话1×、录像启停与错误隔离/预览恢复、即时单次导航、默认预设命名去重。
- 构建/3组逻辑测试/16步UI通过；GPU22/24通过。NV12 allocator拒绝、OES输入全黑、H.264缺失保留为未通过/未运行，不可写“全部真机问题解决”。页面lint0/0，全ets历史Native Promise诊断22项仍在。
- [当前HAP](../artifacts/delivery/SplitLens-1.2.0-unsigned.hap)，2,986,077 bytes，SHA256 `4731e6524da820f28a7057e00d0f799b8ab08c370e26e4e37a29c3adda4b02d7`；[清单](../artifacts/delivery/manifest-1.2.0.json)。未签名debug，SelfTestAbility非导出。已保留数据覆盖安装到HelloHarmonyPhone API26。
- 正常相机页未注入测试图。GPU/media自测使用独立非导出入口和明确测试素材，未改用户作品。用户`.DS_Store`未纳入提交。没有持续录屏/测试进程。

下一步：拿到原测试机型/系统与调试连接后，沿用002真机验收，重点复测A2/A3/A4/A15/A16/A20/A21。A16合并录像的原机具体根因仍未知，不能只以自动恢复预览代替录像成功。

---

## 2026-10-25 历史交接

updated: 2026-10-25

当前版本 1.1.0 / 1001000，分支 `codex/replica`，独立本地 Git，无远端/未推送。用户本轮要求评估现有 UI、交互与视觉并优化一个版本，工作项 003 已完成。

- 应用实现：四个有标签的拍摄入口、底部六宫格、可读的不可用原因、模式/快门层级、上下文设置、预设确认删除、作品空态说明。保留既有真实双摄和 EGL/NV12 管线。
- 应用源码提交 `51a161d`；设计 `f65b533`、实现 `87be525`、视觉复核修正 `51a161d`。文档/QA 后续提交不改变 HAP。
- 本轮构建、三个修改页面 lint 和既有两组逻辑测试通过；9 项 UI 功能/16 个截图步骤通过，已恢复原构图与保存偏好，仅清理测试创建的预设。全工程历史 Native Promise lint 诊断未在本轮消除。
- [前后对照](../artifacts/verification/ui-refresh-20261025/index.html)；[回归记录与未测项](testing/ui-refresh-20261025.md)；[交付指纹](../artifacts/delivery/manifest-1.1.0.json)。新 HAP 为模拟器未签名调试包。
- 当前 HelloHarmonyPhone / API26 / 127.0.0.1:5555 已安装 1.1 并留在拍摄入口。本轮没有长期测试或录屏进程；下次操作仍要重新核对设备占用。

下一步：工作项 [002 真机拍摄验收](../work-items/002-physical-camera-validation.md)。真实双摄、录音与编码需要兼容真机和签名，模拟器页面通过不等于摄影通过。自定义预设输入、媒体播放/另存、大字体与其他设备形态未在本轮重验。

历史 2026-10-22 环境恢复与录屏核查见对应 testing 文档；2026-09-10 的两段录屏和完整媒体走查只证明当时版本。本轮提供新截图与前后对照，没有把旧视频标成 1.1。
