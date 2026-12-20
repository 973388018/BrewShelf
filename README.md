# 麦芽商店 · BrewShelf

一款基于 Homebrew 的中文 macOS 软件商店。按 ⌘F 搜索软件，点开详情查看版本、来源与依赖，在安装前预览将要发生的操作。

[下载通用版 DMG](https://github.com/973388018/BrewShelf/releases/download/v1.0.0/BrewShelf-1.0.0-macOS-universal.dmg) · [下载 ZIP](https://github.com/973388018/BrewShelf/releases/download/v1.0.0/BrewShelf-1.0.0-macOS-universal.zip) · [更新说明与校验值](https://github.com/973388018/BrewShelf/releases/tag/v1.0.0)

![麦芽商店首页插画](Resources/Hero.png)

> v1.0.0 采用本地临时签名，尚未通过 Apple Developer ID 签名及公证。其他 Mac 可能阻止打开下载的应用。你可以审阅源码后在目标 Mac 上自行构建。

## 开始使用

需要 macOS 14 或更高版本，以及位于 `/opt/homebrew/bin/brew` 或 `/usr/local/bin/brew` 的 [Homebrew](https://brew.sh/zh-cn/)。本版本使用 Homebrew 7.0.21 验证。安装包包含 arm64 和 x86_64 两种架构，只在 Apple 芯片 Mac 上实测过。

1. 从「应用程序」启动麦芽商店。若使用 DMG，打开磁盘映像后把应用拖入 Applications。若使用 ZIP，先解压，再拖入「应用程序」。两个安装包内容相同。
2. 在「探索」逛专题和精选，或按 ⌘F 搜索。试试「微信」「视频播放器」「VS Code」或 `ffmpeg`。常用应用提供中文搜索词和简介，其他条目保留上游名称和介绍。
3. 在「全部应用」中切换 Mac 应用、字体和其他安装包。按 Homebrew 的 .app 文件声明分类，某些通过 pkg 安装的图形应用会归入其他安装包。
4. 点应用名称进入详情，核对软件源、版本、官网与依赖。「预览安装计划」会请求 Homebrew 计算安装内容，可能联网或写入缓存。点击「获取」或「安装」，核对确认框后才会执行安装。部分应用需要单独的商业许可、账户或订阅。
5. 打开「任务中心」查看输出、取消或重试。取消不会回滚已完成的步骤。任务日志在退出应用时清除，收藏保存在当前用户的本地偏好中。

## 管理软件

- **我的收藏**　列表或详情页点击爱心，支持跨启动保留。仅显示当前目录中仍存在的项目。
- **已安装**　Homebrew 管理的软件可以打开详情进行锁定、重装、卸载。单独装在系统或用户「应用程序」文件夹里的软件仅按已知文件名匹配。商店会提示同名占用，不会主动接管或删除这些应用。
- **更新**　⌘R 刷新本机目录与安装状态。「同步目录」会执行 `brew update`，随后可单独或批量更新未锁定软件。更新范围遵循 Homebrew 的版本检测，软件自身的自动更新可能独立运行。
- **管理工具**　提供环境信息、诊断、缓存清理和依赖清理预览、服务启停、第三方软件源管理与按全名查询。添加第三方源和安装软件前要核实来源。启动服务可能注册为登录时自动运行。
- **设置**　按 ⌘, 切换系统、浅色、深色外观。联网补充图标默认关闭，开启时缺失的图标会按软件标识向 GitHub 上的 CaskFlow 获取。右上角回转箭头刷新本地数据，排行榜可单独联网刷新。按 ⌘[ 返回上一页。

## 使用范围与排查

应用通过系统中已有的 Homebrew 运行。若同时使用多个管理器，请等待当前任务结束后再操作同一份 Homebrew。

商店以普通用户身份调用 Homebrew，不收集管理员密码。需要交互授权或特定系统权限的安装器可能无法在应用内完成。可核对软件来源和任务中心的具体命令后，在终端操作。

若目录为空，先用「管理工具」中的「同步目录」。若下载清单或更新提示连接失败，检查网络并尝试从访达重新打开应用。通过终端或开发工具启动时，程序可能继承启动器设置的代理。请在重试中断的安装前核实已安装状态。

## 构建与验证

构建需要完整 Xcode、Swift 5.9 或更高版本和 Python 3。源代码可通过 Xcode 打开 Package.swift。资源位于 Resources，工程内调试时可直接读取。分发请使用构建脚本。

```sh
swift test
SHELF_LOCAL_TEST=1 swift test
./build.sh
./Tools/package.sh
```

第一条命令运行自动化测试，第二条同时检查本机 Homebrew 目录，需预先存在相应本机缓存。构建脚本会在 `dist/public/` 中生成通用版应用和 ZIP。最后一条命令可选，用于生成 DMG、源码压缩包及 SHA-256 校验文件。图标、分类和排行数据可按需通过 `python3 Tools/fetch_assets.py` 获取。构建不依赖联网刷新这些素材。

## 下载校验

将同一版本的三个文件和 SHA256.txt 保存到同一目录，在该目录执行以下命令。若只下载 DMG，可单独计算摘要并与 SHA256.txt 中的同名文件对比。

```sh
shasum -a 256 -c SHA256.txt
shasum -a 256 BrewShelf-1.0.0-macOS-universal.dmg
```

## 资源

软件信息来自 [Homebrew](https://formulae.brew.sh/)，安装榜筛选 [近 30 天 Cask 安装统计](https://formulae.brew.sh/api/analytics/cask-install/30d.json) 前 300 条中能匹配本机目录且声明 .app 文件的条目，包含升级与重装次数。分类及部分厂商图标来自 [CaskFlow](https://github.com/alielsokary/CaskFlow)。详见 [来源记录](Resources/Sources.md) 和 [MIT 许可](Resources/CaskFlow-LICENSE.txt)。品牌图标归各自权利人所有。首页插图及麦芽商店图标使用内置 image_gen 工具制作，提示词见 [创作说明](Artwork/创作说明.md)。
