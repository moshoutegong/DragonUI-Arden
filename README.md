# DragonUI-Arden

面向 Arden（飞升）客户端的 DragonUI 整合版，基于 DragonUI CoA 4.1.1（当前版本：`4.1.1-Arden.10`）。
- DragonUI CoA 4.1.1 上游版本：https://github.com/moshoutegong/DragonUI-CoA-CN
- **推荐搭配任务与 NPC 中文数据库**：[pfQuest-CoA-ArdenWoW](https://github.com/moshoutegong/pfQuest-CoA-ArdenWoW)（`https://github.com/moshoutegong/pfQuest-CoA-ArdenWoW`）

## 安装

退出游戏，备份现有的 `DragonUI` 和 `DragonUI_Options` 插件目录，再把本包同名的两个文件夹放进 `Interface/AddOns/`。建议一并备份 WTF 下的 `DragonUI.lua` 配置文件。两版使用同一个 `DragonUIDB`，本包会读取已有配置。进入游戏后用 `/dui` 打开设置。

## 推荐搭配与词库瘦身说明

- **移除内置独立 NPC 词库，全面减负**：自 `Arden.9` 起已移除了原本内置的独立 NPC 词库文件（`modules/NPC_Name_Map.lua`，约 1.8 MB），避免与任务插件重复加载两份数万条 NPC 表造成冗余内存占用。
- **与 `pfQuest-CoA-ArdenWoW` 共享统一词库**：姓名板 NPC/怪物名称翻译改为直接复用 [pfQuest-CoA-ArdenWoW](https://github.com/moshoutegong/pfQuest-CoA-ArdenWoW) 的 O(1) 中文数据库（已覆盖 37,400+ 条 ArdenWoW 真实 NPC 与怪物），让**头顶血条、地图标点、任务提示与任务怪识别的中文译名 100% 保持一致**。
- **兼容说明**：`pfQuest` 仅为可选依赖（`OptionalDeps`）。强烈建议两者搭配使用以获得完整姓名板中文体验；若单独启用 DragonUI 也不会报错或影响界面功能，仅姓名板上的 NPC 名称保持服务器原版英文。

## 整合内容

- 保留 CoA 4.1.1 的世界地图、法术书、专业技能、个人资源条和 WoW Forever 界面。天赋继续由游戏客户端提供。
- 加入飞升自动交接任务、错误提示过滤、删除确认自动填充、定制团队框体、BetterBlizzFrames 框体增强和攻击计时条。启用攻击计时条时由它接管平砍计时，包含敌方目标计时。
- 姓名板接入共享 NPC 名翻译（优先调用 `pfQuest`）、目标放大、显示距离和仅名称模式的受伤血条，以及聊天表情、时间戳、帧率延迟显示、背包反向整理、光环排序和自定义姿态按钮。
- 使用飞升的简中字体和框体位置保护。上游签名版本广播在整合版中停用。

## 验证范围

已检查 Lua 5.1 语法、插件清单和天赋模块的加载状态。飞升客户端内的登录、战斗和团队场景仍需实测。

原项目及第三方授权见 `DragonUI/THIRD_PARTY_NOTICES.md` 和各插件文件夹内的许可证。
