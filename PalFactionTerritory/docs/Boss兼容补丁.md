# 《幻兽帕鲁全面战争》Boss 兼容补丁 1

适用于 GitHub 的 v1.0.5 正式版和 v1.0.6-mp-test.1 联机预览版，原发行包标注的 Steam Build 为 24575825。此补丁需要已安装的 PalFactionTerritory0。

### 修复内容

旧版在所有角色初始化时检查活动资格，可能直接删除塔主、野外首领、任务首领和其他模组的 Boss。新版只观察初始化，保留未确认归属的角色。只有本模组本次活动生成并确认的实例可以触发捕获和击败结算。相同种类的野外 Boss 可以和活动 Boss 同时存在。

### 安装

1. 单人请退出游戏。联机请先让玩家退出并停服，优先更新实际运行此模组的主机或专用服。装有此模组的客户端同步更新。
2. 找到 UE4SS 正在加载的目录。Windows 客户端通常在 `Palworld\Pal\Binaries\Win64\ue4ss\`。专用服以现有的 `Mods\PalFactionTerritory0\Scripts\pwft\` 所在位置为准。
3. 把以下三个原文件备份到模组目录之外。如果曾自行修改这些脚本，先比对并保留自己的改动。

   - `unique_pal_boss_native_production.lua`
   - `unique_pal_boss_provider_bus.lua`
   - `unique_pal_campaign.lua`

4. 合并补丁中的 `Mods` 文件夹到上述 `ue4ss` 目录，只替换这三个同名脚本。不要删除整个模组或创建双层 `Mods\Mods`。保留原来的 `config.lua`、`State` 和游戏存档，无需新增开关。
5. 重启后检查本次 UE4SS 日志。模块注册时会输出 `preserveNonEventNativeBosses=true`，识别到未绑定的 Boss 时会输出 `BOSS_PRESERVED` 和角色名。若新日志仍出现该模块的 `BOSS_SUPPRESSED`，检查是否还有旧副本在加载。

### 验证与回退

补丁只预防后续误删，不能恢复已消失的角色。请在测试世界或存档副本中新开一次高塔挑战，确认塔主出现、能战斗、能结算并正常离塔。再检查野外首领、任务目标和混装模组的 Boss，确认它们能正常交战。日志只能证明回调做了什么，不能代替通关验证。

如需回退，先停服或退出游戏，再把备份的三个文件一起还原。回退会恢复旧版的误删风险。
