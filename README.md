# Free（iOS 复刻版）

> **⚠️ 警告：仓库必须设为私有！**
>
> **工程里含有自动登录密码（`Free/App/Secrets.swift`），公开仓库会外泄密码。建仓库时务必选 Private（私有），不要公开传播本仓库，也不要公开传播本工程的 zip 包。**

## ② 前置条件

- 一个 GitHub 账号
- 一台 iPhone，系统 iOS 16.0，已安装巨魔商店（TrollStore）

## ③ 建仓库

在 GitHub 上新建一个仓库，**务必选 Private（私有）**，名字随意，例如 `Free-iOS`。

## ④ 推代码

把本工程全部文件推到上面建好的仓库（默认分支 `main`）：

```bash
git init
git add .
git commit -m "Free iOS 1.1.7"
git remote add origin https://github.com/<你的用户名>/Free-iOS.git
git push -u origin main
```

> 把上面命令里的 `<你的用户名>` 和 `Free-iOS` 换成你自己的用户名和仓库名。

> 关于图片文件：`glacier.jpg` 和 `AppIcon-1024.png` 是二进制文件，推送工具只能传文本，所以仓库里放的是它们的 base64 文本版（`assets-b64/` 下的两个 `.b64` 文件），编译工作流会在编译前把它们还原回原位置。如果你以后自己用 git 推代码，可以直接把这两个真图片文件放回原位置，并删掉 `assets-b64/` 和工作流里的 Restore binary assets 那一步。

## ⑤ 编译

在仓库页面点 **Actions** → 左侧选 **Build IPA** → 点 **Run workflow**（也可以直接 push 代码后等它自动触发）。

等运行出现绿色对勾，即编译成功；出现红色叉号即编译失败。

## ⑥ 下载 IPA

进那次运行的页面，拉到底部 **Artifacts**，下载 **Free-ipa**，解压得到 `Free.ipa`。

## ⑦ 安装

把 `Free.ipa` 传到 iPhone，用巨魔商店打开安装。

## ⑧ 首次使用说明

- 打开即用，无需额外设置。
- 音乐分区第一次进入时要等插件初始化完成，稍等片刻再搜索。
- 有问题请把现象、截图、日志发回来，不要只说“不行”。

## ⑨ 常见问题

- **编译失败**：把 Actions 里那次运行的完整日志贴回来，按日志里的报错定位，不要只贴“失败了”。
- **安装失败**：先检查巨魔商店版本与 iOS 版本是否匹配（iOS 16.0 可用）；确认下载的是本次编译出的 `Free.ipa`，且文件没有损坏。
- **音乐后台播、视频不后台播**：是设计如此，不是 bug。音乐分区支持后台播放，视频只在前台播放，切后台会停。
