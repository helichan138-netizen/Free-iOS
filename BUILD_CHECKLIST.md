# Free iOS — 编译前检查清单

供总协调组装时逐项核对，全部打勾后再推仓库 / 触发编译。

## 工程配置（project.yml）

- [ ] `name` 为 `Free`
- [ ] `PRODUCT_BUNDLE_IDENTIFIER` 写死为 `dev.pages.moontv_92w.twa.v2`（不是用 bundleIdPrefix 拼接）
- [ ] deployment target 为 iOS 16.0（`IPHONEOS_DEPLOYMENT_TARGET: "16.0"`）
- [ ] Swift 5（`SWIFT_VERSION: "5.0"`）
- [ ] Release 配置存在（`configs: Release: release`）
- [ ] target `Free` 为 `application` / `platform: iOS`
- [ ] `sources: [Free]`（glob，覆盖 Free 目录下全部 Swift 文件，以后加文件不用改 yml）
- [ ] `resources` 包含 `Free/Resources`
- [ ] `info.path` 为 `Free/Info.plist`
- [ ] `MARKETING_VERSION: "1.1.7"`，`CURRENT_PROJECT_VERSION: "10"`
- [ ] yml 里没有任何签名配置（签名只在 workflow 的 xcodebuild 参数里控制）
- [ ] 无任何第三方依赖（不用 CocoaPods / SPM）

## 资源文件（Free/Resources/）

- [ ] `aggregate-plugin.js` 在 Bundle 资源里
- [ ] `bilibili.js` 在 Bundle 资源里
- [ ] `gd.js` 在 Bundle 资源里
- [ ] `kuwo.js` 在 Bundle 资源里
- [ ] `maoerfm.js` 在 Bundle 资源里
- [ ] `sq-aggregate.js` 在 Bundle 资源里
- [ ] `ximalaya.js` 在 Bundle 资源里
- [ ] `glacier.jpg` 在 Bundle 资源里
- [ ] `Assets.xcassets/AppIcon.appiconset/Contents.json` 与 1024x1024 图标文件存在

## Info.plist（Free/Info.plist）

- [ ] `CFBundleDisplayName` 为 `Free`
- [ ] `CFBundleIdentifier` 为 `$(PRODUCT_BUNDLE_IDENTIFIER)`（由 project.yml 覆盖）
- [ ] `UISupportedInterfaceOrientations` 含 Portrait、LandscapeLeft、LandscapeRight
- [ ] `UIBackgroundModes` 含 `audio`（只音乐后台播）
- [ ] `NSAppTransportSecurity` / `NSAllowsArbitraryLoads` 为 true（有注释说明原因）
- [ ] `UIStatusBarStyle` 为浅色内容（`UIStatusBarStyleLightContent`，深色主题）
- [ ] `ITSAppUsesNonExemptEncryption` 为 false
- [ ] plist 是合法 XML（`python3 -c "import xml.etree.ElementTree; ..."` 解析通过）

## 工作流（.github/workflows/build-ipa.yml）

- [ ] 触发条件含 `workflow_dispatch` 与 push 到 `main` / `master`
- [ ] `runs-on: macos-15`（macos-14 已于 2026-11-02 退役，不可用；不用 `macos-latest`）
- [ ] 步骤顺序：checkout@v4 → brew install xcodegen（失败重试一次）→ xcodegen generate → xcodebuild -list 检查 scheme → 不签名编译 → 打包 IPA 并校验 `Payload/Free.app` 存在 → upload-artifact@v4
- [ ] 编译命令含 `CODE_SIGNING_ALLOWED=NO CODE_SIGN_IDENTITY=""`，configuration 为 Release，sdk 为 iphoneos
- [ ] 打包产物为 `Free.ipa`（`Payload/Free.app` + zip），artifact 名为 `Free-ipa`，`retention-days: 30`
- [ ] workflow 里没有任何密码值，也没有 Secrets.swift 的内容

## 仓库可见性

- [x] `Free/App/Secrets.swift` 已删除（2026-12-10：影视分区改原生 macCMS 聚合后，
      没有任何源需要登录，自动登录逻辑连同密码常量一起移除）
- [ ] GitHub 仓库设为 **Public（公开）** —— 公开仓库的 Actions 免费无限，
      私有仓库的 macOS 构建按 10 倍折算消耗额度
- [ ] 仓库内不含任何密码 / token / 私钥（已扫描确认）
