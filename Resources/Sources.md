# 麦芽商店目录数据来源

## 应用分类

[分类数据](https://raw.githubusercontent.com/alielsokary/CaskFlow/master/categories.json)来自 [CaskFlow](https://github.com/alielsokary/CaskFlow)。`Categories.json` 仅保留每个软件包标识符对应的主分类，即 `tokenToCategory[token].primary`。分类数据可能包含已更名或停用的条目。随附 [CaskFlow 的 MIT 许可证](CaskFlow-LICENSE.txt)。

## 近 30 天的安装次数

`Top.json` 按 [Homebrew 官方统计](https://formulae.brew.sh/api/analytics/cask-install/30d.json)的原始顺序保留前 300 条。起止日期取自 `start_date` 和 `end_date`。每条记录将 `cask` 记为 `token`，去除 `count` 的千位分隔符并转换为整数。第三方仓库的完整名称也会保留，方便与本地目录精确匹配。

根据 [Homebrew 匿名统计说明](https://docs.brew.sh/Analytics)，安装次数包含升级和重新安装。一个用户可能贡献多次记录，退出统计的用户也不会计入。

## 应用图标

`Icons/` 中的厂商 PNG 原样取自 [CaskFlow 的 icons 分支](https://github.com/alielsokary/CaskFlow/tree/icons)。图标用于识别对应的软件，相关品牌和图标归各自权利人所有。

刷新脚本从优先应用和排行榜中选取图标，其中排行榜按顺序选取分支根目录有对应文件的前 100 项。文件地址格式为 `https://raw.githubusercontent.com/alielsokary/CaskFlow/icons/<token>.png`。根据 [Homebrew Cask 目录](https://formulae.brew.sh/api/cask.json)的 `old_tokens`，HandBrake 和 mpv 的旧名文件使用 `handbrake-app.png` 和 `stolendata-mpv.png` 的原始副本。[mas](https://formulae.brew.sh/formula/mas) 是命令行程序，该分支未提供对应图标。

在项目目录运行 `python3 Tools/fetch_assets.py` 可重新获取分类、统计及图标。脚本用 [GitHub 文件清单](https://api.github.com/repos/alielsokary/CaskFlow/git/trees/icons)校验 PNG 的 Git 对象标识，已有文件内容一致时跳过下载。
