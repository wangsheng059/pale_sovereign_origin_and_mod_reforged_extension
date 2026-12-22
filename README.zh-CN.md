# 亡灵主宰起源与重铸扩展

[English](README.md)

围绕《战场兄弟》（Battle Brothers `1.5.2.3` GOG）**亡灵主宰起源**、**Reforged（重铸）0.9.3 扩展**、原创油画美术与**全起源通用类 AlphaZero 战术自动战斗 AI** 构建的模组合集。

当前版本：**V3.1**（2026-12-21）｜基于 Reforged 0.9.3、MSU 与 Modern Hooks（现代钩子）0.7.0。详细版本更新记录与安装步骤请查阅 [Readme.txt](Readme.txt) 与 [GitHub Releases](https://github.com/wangsheng059/pale_sovereign_origin_and_mod_reforged_extension/releases)。

## 核心内容

- **亡灵主宰起源**：扮演死灵法师导师重建战团，配备**宽屏双栏高密度「亡者营地 / 亡灵古堡 / 亡者之城」管理界面**（左栏 1:1 油画横幅挂旗与实时悬停详情预览 + 右栏每页 9 项紧凑动作条 + 营火 18 随从流式滚动防重叠），在**勇士路线**（常驻行尸、骷髅、远程骷髅与无根幽魂多分支升阶，玉髓重铸上限 3 层，配可跳过蜕变演出动画）与**天灾路线**（3 阶「死灵精炼」含行尸 3 阶 AP 7→8、无上限实时「亡潮列阵」、强化「魂玉统领」上限 3/5 支持无根幽魂与 2 格共通光环、天灾飞升强化、5 类锁魂者含血族天生「暗夜飞行」及天灾尸妖王晋升）之间抉择；涵盖 **100 种生前身世 × 24 项专属正负特性（5.0× 强绑定）× 联动头衔 × 38 项原创大地图事件**、贵族合同接取、技能栏实时属性状态图标、9 项专属野心（第 80 天开放建堡与攻城野心），以及配备 **1–4 级渐进外观、三地貌全亡灵阶梯驻军（4 级唯一 T5 必出真冠军）、大地图 `Ctrl+K` 巡逻队随军征调、分级攻城波次、5 天 1–4 槽并行魂炉（离城照常运转）、盐窖产盐与 5 场秘仪联动，以及 8+3 项「冥府军令」专属合同**的亡灵古堡和亡者之城。
- **骑兵系统（开发中，P1 底座）**：全起源可用的骑乘战斗核心，含冲锋（冲撞 + 武器两段）、坐骑耐久与鞍甲分担伤害、坠马、迎刺与斩马、投网规则和 5 项骑术特技。目前只登记 4 种样板坐骑与 4 件样板鞍甲，**战役里还没有坐骑来源**；矛、长柄和射程 2 双手武器对骑兵的伤害加成已对原版地精狼骑生效。
- **宿敌阵营「净世圣教军」**：各阶段营地与巡逻队数量 **+3**、近圣教军营地城镇驻军与巡逻队生成时混编 **10%–25%** 圣教军单位，巡逻队编入北方贵族与南方城邦正规协军（占比 30%–60%）并随 120+ 天后期缩放；12 类专属敌军与首领对亡灵增伤 **25%**、强化高阶护甲/盾牌与 13 把圣教军武器（双端同步 Rust 引擎，开放「圣廷辉耀大权杖」掉落），配圣火地形、高清技能粒子特效、祝圣尸体禁复活与 **33 名守军（+3 冠军）** 传奇总部**「净世圣廷」**。
- **原创美术、平衡调优与跨模组扩展**：收录 81 张 2K（`2560×1440`）叙事油画载入图、按原版平视两眼 3/4 视角统一重绘的全部亡灵头颅与 3/4 双肩身体（放大高阶亡灵与无根幽魂体型并同步校准 318 款受伤层）、尸妖王专属 9 枚分层贴图与亡灵犬 24 枚精灵图集、古典油画事件横幅、营火随从（10 张）与古堡建筑（24 张），**美术总档案 PDF 同步更新至 91 页 / 900 项实装资产**；上阵锁魂者与宠物疲劳上限 `−10`、捕奴招募上限 5 级且圣教军俘虏禁招可转僵尸、蒙尘冠军重平衡（僵尸版免决心惩罚）、100+ 天中后期卡顿优化、24 项 MSU 模块化开关（含 `UI_SeedTool` 与 BBForge v9.1 全热键门控）及多模组深度联动修复。
- **全起源通用自动战斗 AI（Gen 91）**：不限于亡灵主宰，**原版起源、重铸起源与扩展起源均可直接使用**；提供左下角实时战术 HUD、**23 子模块零行为重构 Squirrel 客户端**（内置零依赖 Plan A）与本地 **Gen 91** 神经网络 + 零拷贝 Rust 信念状态 IS-MCTS 独立后端 Plan B（保留最优冻结 `9.13M gen88_afterstate` + `G88H`，正式晋级 **45 双隐层微专家 L1d 常驻 MoE 对手脑 `enemy_bc_v6.bin`**［`322,065` 参数、`76` 维相对特征、留出覆盖 **`98.67%`**、NLL **`0.8138`** vs `v5 1.1824`、11/11 族及营地/矛墙子集全胜、`215.2 ns/cand`、同引擎 36g 配对 `86.11% (+2.78pp, TO 3→1)`］；落地矛盾兵四联修复、5 级高地纪律与推落占高、旗手 `+3 AP` 最大友军锚定、三窗口安全放狗 + `faction=2` + 活体犬士气、`Riposte`/【诉罪】`-22`/工事缺口掩体/精确 `blos` 与 reach-2 近战 LOS 对齐；`378+1` Rust 单测全绿，360 场离线终考 `156g 82.05%`［攻营 `97.22%`、矛盾 `91.67%`］、`dev120 84.17%`、`blind60 91.67%`、`24g Mirror 52.08% PASS`，`7+1` 与 V2.7 隔离沙箱实机零 AI 报错零超时通过）。

## 自动战斗 AI 快速上手（全起源通用）

| 模式 | 依赖与文件 | 启动方式 | 特点 |
| --- | --- | --- | --- |
| **内置 Plan A** | 内置于 `data\zz_local_rules.zip`（23 个模块化 Squirrel 子脚本，无外部进程） | 直接运行 `bb-launcher-gog.exe` | 严格公开观测阵线协同、高地/枪墙/远程与施法纪律，以及低开销离线微推演（单步峰值约 `1.8 ms`）。 |
| **Plan B 独立后端（Gen 91+）** | 独立 `plan_b_server.exe` + `onnxruntime.dll` + 冻结 Gen 88 权重（`Model Soup Blend` + `G88H`）+ 45 双隐层微专家 MoE 敌方行为克隆 v6.1（`enemy_bc_v6.1.bin`；**免装 Python / Rust / PyTorch**） | 双击根目录 `启动战场兄弟_含AI后端.bat`（退出游戏自动清理进程树与后端） | 零拷贝 `PublicBoardView` 24 核 Rust 信念状态 IS-MCTS + `9.13M` 反对称真实后继网络 + L1d 常驻 45 微专家 MoE 对手脑 + Gen 91 攻营/矛墙/高地/安全放狗/Riposte/reach-2 LOS 与第 14 轮 `#148–#163` 双端对齐及方案 A 实机协同 + 默认分级宽预算（`700/1450/2800–3400 ms`，`--standard-budget` 可切回标准预算）+ 实机 HUD；自动启用 **TensorRT FP16 / CUDA** 或回退 **CPU** 推理。 |

- **验证 Plan B 在线**：启动后访问 `http://127.0.0.1:18765/health`，看到 `"ok": true`、`"enemy_bc_loaded": true` 与 `"ranker_ready": true` 即表示后端已就绪。

## 下载与 Release 附带资料

预构建完整整合包与配套美术档案统一发布于 [GitHub Releases](https://github.com/wangsheng059/pale_sovereign_origin_and_mod_reforged_extension/releases)（觉得有意思的话，欢迎点一个 GitHub star）：

- **V3.1 完整整合包**：内置全部模组、前置依赖、中文汉化（`zdata_cn.zip`）、补丁启动器（`bb-launcher-gog.exe`）与开箱即用的 Gen 91+ `plan_b_ai\` 独立后端（含 45 微专家 MoE `enemy_bc_v6.1.bin`）。
- **模组美术总档案（PDF）**：《亡灵主宰起源和重铸扩展美术总档案》（91 页 / 900 项实装美术资产）。
- **自动战斗 AI 技术报告（PDF，历史 Release 存档）**：见先前 Release 附带的中英文技术报告 PDF。

## 仓库结构

| 源码目录 / 输出合集 | 内容 |
| --- | --- |
| `integration/` → `zz_local_integration.zip` | 亡灵主宰起源及跨模组联动 |
| `rules/` → `zz_local_rules.zip` | 玩法规则、背景专属特技、死灵体系与自动战斗客户端 |
| `campaign/` → `zz_local_campaign.zip` | 战役扩展、攻城内容、遗产重构与黑色金字塔补丁 |
| `interface/` → `zz_local_interface.zip` | 界面辅助、工具提示与体验优化 |
| `tools/headless_bb/` 与 `tools/headless_bb_rs/` | 无头战术模拟器、训练评测框架与独立 Rust Plan B 后端 |
| `patches/`、`art/`、`manifest.json`、`build.py`、`deploy.py` | 构建补丁、美术资源与模块化构建/部署脚本 |

## 从源码构建

- **构建模组合集**：需要 Python 3.11+，以及与 `manifest.json` 校验值一致的原始第三方压缩包（位于 `../data_removed_mods/整合前_20261120/packages/`，不包含在本仓库内）：
  ```bash
  python build.py audit --profile modular
  python build.py build --profile modular
  python build.py verify --profile modular
  ```
- **编译零依赖 Plan B 服务端**：在 `tools/headless_bb_rs/` 目录下执行：
  ```bash
  cargo build --release --no-default-features --bin plan_b_server
  ```

## 许可证与第三方内容

版权持有人有权授权的原创内容采用 [MIT 许可证](LICENSE)。本合集包含第三方模组及其修改内容，仍受各自作者条款约束；详见 [THIRD_PARTY_NOTICES.txt](THIRD_PARTY_NOTICES.txt) 与 `manifest.json`。

《战场兄弟》和 Reforged 归各自权利人所有。本项目为非官方粉丝作品。
