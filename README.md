# 屏幕翻译（iOS 实时屏幕翻译）

一款适配 iPhone / iPad 的实时屏幕翻译 App：通过系统屏幕广播捕获任意 App 的画面，
用 Vision 框架 OCR 识别文字，再翻译并以画中画小窗悬浮显示译文。

- 语言：Swift + SwiftUI
- 最低系统：**iOS 17.4**（Apple Translation 翻译引擎需要 **iOS 18+**，见下方说明）
- 结构：主 App + ReplayKit Broadcast Upload Extension，App Group 共享数据

## 功能

- 实时屏幕捕获：在其他 App 里也能用（系统屏幕广播，ReplayKit）
- OCR：Vision 框架，支持中（简/繁）、英、日、韩、西、法、德、俄、葡、意；
  按设置间隔节流抽帧（默认 1 秒），相同文字自动去重，不重复翻译
- 翻译：优先 Apple Translation 框架（iOS 18+，端侧、免费、离线语言包）；
  不可用时走可替换的 `TranslationService` 接口（见 `App/TranslationService.swift`，
  内含接入第三方 API 的说明，本工程不含任何 API Key）
- 语言选择：源语言默认自动识别，目标语言默认简体中文，可选英/日/韩/西/法/德等
- 悬浮译文：画中画（PiP）小窗，可拖动缩放（原因见“已知限制”）
- 原文/译文对照、点按复制、历史记录（最多 200 条）、识别间隔设置
- 手动输入翻译，可用来先验证语言包是否下载成功

## 项目结构

```
ScreenTranslator/
├── ScreenTranslator.xcodeproj/     # Xcode 工程（两个 target）
├── App/
│   ├── ScreenTranslatorApp.swift   # 入口
│   ├── ContentView.swift           # 主界面 + Apple Translation 接入 + 广播选择器
│   ├── AppState.swift              # 状态、历史、接收扩展 OCR 结果
│   ├── TranslationService.swift    # 翻译服务协议 + 占位实现 + 语言检测
│   ├── PiPManager.swift            # 画中画译文窗（译文渲染成视频帧）
│   ├── Info.plist
│   └── ScreenTranslator.entitlements
├── BroadcastExtension/
│   ├── SampleHandler.swift         # 广播扩展：抽帧、Vision OCR、去重、写共享存储
│   ├── Info.plist
│   └── BroadcastExtension.entitlements
└── Shared/
    └── SharedStore.swift           # App Group 共享存储、语言列表、跨进程通知
```

工作原理：扩展抽帧 OCR → 写入 App Group 共享 UserDefaults → 发 Darwin 通知 →
主 App 收到后翻译 → 更新界面、历史记录和画中画小窗。

## 在 Xcode 中打开与运行

1. 用 **Xcode 16+** 打开 `ScreenTranslator/ScreenTranslator.xcodeproj`。
2. **改 Bundle ID**（必须改成你自己的，否则无法签名）：
   - 主 App target `ScreenTranslator`：`com.example.ScreenTranslator`
     → 改成如 `com.你的名字.ScreenTranslator`
   - 扩展 target `BroadcastExtension`：`com.example.ScreenTranslator.BroadcastExtension`
     → 改成主 App Bundle ID 后面加 `.BroadcastExtension`
   - 同步修改 `Shared/SharedStore.swift` 里的 `broadcastExtensionBundleID`
     为新的扩展 Bundle ID（广播选择器靠它默认选中扩展）。
3. **设置 Team**：两个 target 的 Signing & Capabilities 里都选你的 Apple ID Team
   （免费 Apple ID 也可以，真机调试有效期 7 天）。
4. **App Group**：两个 target 都已带 App Groups 能力，占位值是
   `group.com.example.ScreenTranslator`。请改成你自己的，例如
   `group.com.你的名字.ScreenTranslator`，需要改三处并保持一致：
   - `App/ScreenTranslator.entitlements`
   - `BroadcastExtension/BroadcastExtension.entitlements`
   - `Shared/SharedStore.swift` 的 `appGroupID`
   在 Xcode 的 Signing & Capabilities → App Groups 里勾选/新建同一个组，
   Xcode 会自动同步 entitlements 文件。
5. 连接 iPhone 真机（**屏幕广播在模拟器上不可用，必须真机**），
   选择主 App scheme 运行。首次安装需在手机「设置 → 通用 → VPN 与设备管理」
   里信任开发者证书。

## 使用步骤

1. 打开 App，选好源语言（默认自动识别）和目标语言（默认简体中文）。
2. （可选）点「开启画中画译文窗」，译文会以小窗悬浮。
3. 点广播按钮，在系统弹窗里选中「屏幕翻译」，点「开始广播」。
   首次使用系统会询问是否允许广播，确认即可。
4. 切到任意 App（浏览器、游戏、聊天、视频等），屏幕文字会被周期性识别并翻译，
   译文显示在画中画小窗；切回本 App 可看原文/译文对照和历史记录。
5. 停止：点屏幕顶部红色状态条（或灵动岛）停止广播；或在控制中心长按录屏按钮停止。

首次翻译某个语言对时（iOS 18+），系统会弹窗要求下载语言包，下载后可离线翻译。
也可以先在「手动测试翻译」里输一句话，提前把语言包下好。

## 权限说明

- **屏幕广播**：由系统弹窗授权，用户主动开始/停止；App 无法在后台偷偷录屏。
- **画中画**：无需额外权限，Info.plist 已声明 audio 后台模式以满足 PiP 要求。
- 本 App 不申请相机、麦克风、相册、定位等权限；广播选择器已隐藏麦克风按钮。
- OCR 在本机完成；Apple Translation 为端侧翻译。若你自行接入第三方翻译 API，
  原文会发送到该服务商，请自行评估隐私与合规，并在上架时填写隐私标签。

## 已知限制（如实说明）

1. **iOS 没有真悬浮窗**：普通 App 不能在其他 App 上方画悬浮窗（那是安卓的能力）。
   本项目用系统画中画（PiP）小窗显示译文作为替代：可拖动、缩放、关闭，
   但尺寸和样式受系统管理，不能做成贴边小条或半透明覆盖层。
2. **翻译引擎**：Apple Translation 需 iOS 18+ 且下载语言包；其会话与 SwiftUI
   视图绑定，主 App 被系统挂起时翻译可能延迟。保持画中画开启有助于 App 存活。
   iOS 17.4–17.x 或语言包不可用时，只会显示“未配置翻译服务”提示，
   需按 `TranslationService.swift` 的说明接入第三方 API 才能翻译。
3. **扩展内存上限约 50MB**：OCR 已节流（默认 1 秒一帧）并单帧串行处理；
   若把间隔调到 0.5 秒且画面文字极多，仍可能被系统杀掉扩展，表现为广播自动停止。
4. **识别质量**：小字、艺术字、快速滚动的画面、视频字幕可能识别不全或延迟一帧；
   状态栏等小文字已被过滤（minimumTextHeight）。
5. **受保护内容**：DRM 视频（如部分流媒体）、银行类 App 的安全页面在广播中
   会显示为黑屏，无法识别，这是系统限制。
6. **耗电**：持续广播 + OCR 比较耗电，建议插电或短时间使用。
7. **上架审核**：屏幕广播类 App 上架 App Store 时需说明用途；
   若接入第三方翻译 API，还需提供隐私政策与数据收集声明。

## 开发说明

- 本工程在无 Xcode 的环境中编写，未能在此实际编译验证；
  代码按 Swift 5 / iOS 17.4 SDK 编写，Translation 相关代码用
  `#if canImport(Translation)` + `#available(iOS 18.0, *)` 做了兼容处理。
  如在你的 Xcode 版本出现个别 API 报错，优先检查 Translation 框架与
  `AVPictureInPictureController.ContentSource(sampleBufferDisplayLayer:)` 的签名。
- 工程文件 `project.pbxproj` 为手工生成，两个 target、Embed App Extensions、
  App Group entitlements 均已配置；若 Xcode 提示工程需要升级，点确认即可。

## 没 Mac：GitHub 云端打包 IPA + 全能签安装

仓库已带 GitHub Actions 配置 `.github/workflows/build-ipa.yml`，
用云端 Mac 编译出**未签名 IPA**，再用全能签签名安装。

### 步骤

1. 把整个项目文件夹上传到你自己的 GitHub 仓库（网页上传或 git push 均可；
   注意 `.github/workflows/build-ipa.yml` 要一起传，隐藏文件夹别漏）。
   仓库可以设为私有，Actions 一样能跑（私有仓库每月有免费分钟数额度）。
2. 打开仓库的 **Actions** 页，左侧选 **Build Unsigned IPA**，
   点右侧 **Run workflow** 手动运行。
3. 等运行变绿（一般几分钟），点进这次运行记录，
   在页面底部 **Artifacts** 下载 `ScreenTranslator-unsigned-ipa`，
   解压得到 `ScreenTranslator-unsigned.ipa`。
4. 把 IPA 传到 iPhone（隔空投送、网盘、数据线均可），
   用**全能签**导入，选择你的证书签名后安装。
5. 安装后首次打开如提示不受信任，去「设置 → 通用 → VPN 与设备管理」信任证书。

### 免费证书的限制（重要）

- 本 App 带**屏幕广播扩展（BroadcastExtension）**并使用 **App Group**
  在主 App 与扩展之间共享数据。免费 Apple ID 证书（个人团队）对
  App Group 和扩展签名的支持有限：全能签用免费证书签名时，
  可能出现扩展签不上、广播选择器里找不到「屏幕翻译」、
  或广播能开但译文传不回主 App 的情况。
- 用**付费开发者证书**（全能签里常见的付费证书）签名一般没这些问题，
  App Group 能力可以正常保留。
- 免费证书签名有效期通常 7 天，到期需重新签名安装；
  付费证书一般 1 年。
- 如果签名后广播不可用，先在全能签里确认没有删掉扩展（PlugIns）
  和 App Group 权限；仍不行就需要换付费证书，或用 Mac + Xcode
  按上文步骤改好 Bundle ID / App Group 后真机运行。

### 说明

- 云端打包的是未签名 IPA（`CODE_SIGNING_ALLOWED=NO`），
  Bundle ID 仍是占位值 `com.example.ScreenTranslator`；
  全能签签名时可以改 Bundle ID，但扩展 Bundle ID 必须是
  主 App Bundle ID 加 `.BroadcastExtension`，且代码里
  `Shared/SharedStore.swift` 的 `broadcastExtensionBundleID`
  要与之对应，否则广播选择器默认选中可能失效（仍可手动选扩展）。
- 若 Actions 编译报错，把日志发给开发者排查；
  本工程未在真实 Xcode 环境验证编译。
