# 麦芽商店 v1.0.0 · 中文 Homebrew 软件商店

麦芽商店是一款基于 Homebrew 的原生 macOS 软件商店。按 ⌘F 搜索软件，打开详情即可查看版本、来源和依赖，也可以先预览安装计划。

## 下载安装

需要 macOS 14 或更高版本，并已安装 [Homebrew](https://brew.sh/zh-cn/)。通用版支持 Apple 芯片和 Intel 两种架构。

- [**下载 DMG 通用版**](https://github.com/973388018/BrewShelf/releases/download/v1.0.0/BrewShelf-1.0.0-macOS-universal.dmg)　推荐下载。打开后将「麦芽商店」拖到「应用程序」。
- [应用 ZIP](https://github.com/973388018/BrewShelf/releases/download/v1.0.0/BrewShelf-1.0.0-macOS-universal.zip)　同一应用的压缩包，解压后将应用移到「应用程序」。
- [完整源码 ZIP](https://github.com/973388018/BrewShelf/releases/download/v1.0.0/BrewShelf-1.0.0-source.zip)　包含 SwiftUI 工程、资源和测试。
- [SHA256.txt](https://github.com/973388018/BrewShelf/releases/download/v1.0.0/SHA256.txt)　上述三个文件的校验值。

> 此版本使用临时签名，未经 Apple Developer ID 签名或公证。macOS 可能阻止打开下载的应用。可按[构建说明](https://github.com/973388018/BrewShelf/blob/v1.0.0/README.md)审阅源码并在本机构建。已在 Apple 芯片 Mac 上实测，Intel 版本尚未实机验证。

## 首版功能

- 浏览精选、分类和应用安装榜，支持中英文关键词搜索、收藏与网格视图。
- 安装、更新、锁定版本和卸载软件，区分 Homebrew 管理与本机已有的应用。
- 在任务中心查看进度和日志，支持取消与重试。
- 管理后台服务与第三方软件源，预览缓存和依赖清理。
