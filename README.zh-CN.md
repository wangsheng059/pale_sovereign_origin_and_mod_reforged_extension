# 亡灵主宰起源与重铸扩展

[English](README.md)

围绕《战场兄弟》（Battle Brothers `1.5.2.3` GOG）**亡灵主宰起源**、**Reforged（重铸）0.9.3 扩展**、原创油画美术与**全起源通用类 AlphaZero 战术自动战斗 AI** 构建的模组合集。

当前版本：**V2.6**（2026-12-17）｜基于 Reforged 0.9.3、MSU 与 Modern Hooks（现代钩子）0.7.0。详细版本更新记录与安装步骤请查阅 [Readme.txt](Readme.txt) 与 [GitHub Releases](https://github.com/wangsheng059/pale_sovereign_origin_and_mod_reforged_extension/releases)。

## 核心内容

- **亡灵主宰起源**：扮演死灵法师导师重建战团，配备**宽屏双栏高密度「亡者的营地 / 亡灵古堡 / 亡者之城」管理界面**（左栏 1:1 油画横幅挂旗与实时悬停详情预览 + 右栏每页 10 项紧凑动作条，并修复营火随从雇佣界面多行效果与要求文字重叠问题，全 18 名随从零重叠），在**勇士路线**（常驻行尸、骷髅、远程骷髅与无根幽魂多分支升阶，配可跳过蜕变演出动画与全部 28 种常驻亡灵 T1→T2→T3 血脉延续背景故事）与**天灾路线**（锁魂者与尸骸战术）之间抉择；包含 5 名重做专属随从、亡灵古堡、32 项原创大地图事件与 9 项专属野心。
- **宿敌阵营「净世圣教军」**：随战役推进派出编入北方贵族与南方城邦正规协军（占比 30%–60%）的多档联合讨伐巡逻队与 120+ 天后期递增野外部队/营地（攻破圣廷后削减），包含 12 类专属敌军与首领（全属性 +5%、10 项主动技能效果约 +10%）、圣火地形机制与高清技能粒子特效、圣教军祝圣尸体禁复活、可亵渎转化的传奇装备，以及扩编至 **33 名守军（+3 冠军）** 的终局唯一传奇总部**「净世圣廷」**。
- **原创美术、后期优化与跨模组扩展**：收录 81 张 2K（`2560×1440`）叙事油画载入图、尸妖王专属 9 枚古冢之王分层贴图与亡灵战犬/猎犬专属 24 枚精灵图集、统一重绘事件插画、提色重绘 5 名营火随从（10 张）与 6 座古堡建筑（24 张）、100+ 天中后期卡顿深度优化、战犬/猎犬/战狼/合成恐狼与全部活体宠物阵亡死灵复活支持、全 64 种亡灵宠物 7 类解剖永久伤过滤与驯服野兽/亡灵宠物非种族初始特技剥离、24 项 MSU 模块化开关（含 `UI_SeedTool` 与 BBForge v9.1 全热键门控），以及重铸、配件兄弟、黑色金字塔与暗黑融合的深度联动与修复。
- **全起源通用自动战斗 AI（Gen 90）**：不限于亡灵主宰，**原版起源、重铸起源与扩展起源均可直接使用**；提供左下角实时战术 HUD，支持零依赖内置 Plan A 与本地 **Gen 90** 神经网络 + 零拷贝 Rust 信念状态 IS-MCTS 独立后端 Plan B（保留冻结 `gen88_afterstate` + `G88H`，正式晋级 **11 族 L1 常驻单激活 MoE 对手脑 `enemy_bc_v5.bin`**［24 宏候选覆盖 `92.63%`、端到端 Top-1 `+19.04pp`、11/11 族 NLL 胜出、单核快 `5.86×`、同外敌固定时间配对实战 `+13.33pp / ΔCD -1.530`］；新增 Gen 90 四组战术与亡灵主宰非武器躯体技修复：R1 无盾二排长柄禁裸抢高地、满血盾卫低防诱饵与 1v1 止举盾、开局/接敌零风险合围与先破甲协同 `Wait`［含 `Step→Wait` 连步］、沉重践踏/撕裂扑击禁扣武器耐久与缴械追踩/空副手双持剥离；`68/36` 向下兼容引擎、`348/348` Rust 库单测 + 服务端入站单测全绿，`blind_5fam_60` `90.00%`、`blind60_g88` `90.00%`，5+1 隔离沙箱实机 `6/6` 零报错零超时完赛且 `seed=880102` 贵族镜像 `11:0` 完胜 `PARITY delta=0`）。

## 自动战斗 AI 快速上手（全起源通用）

| 模式 | 依赖与文件 | 启动方式 | 特点 |
| --- | --- | --- | --- |
| **内置 Plan A** | 内置于 `data\zz_local_rules.zip`（纯 Squirrel，无外部进程） | 直接运行 `bb-launcher-gog.exe` | 严格公开观测阵线协同、高地/枪墙/远程与施法纪律，以及低开销离线微推演（单步峰值约 `1.8 ms`）。 |
| **Plan B 独立后端（Gen 90）** | 独立 `plan_b_server.exe` + `onnxruntime.dll` + 冻结 Gen 88 权重（`Model Soup Blend` + `G88H`）+ 11 专家 MoE 敌方行为克隆 v5（`enemy_bc_v5.bin`，保留 `v4.5`/`v4` 回退；**免装 Python / Rust / PyTorch**） | 双击根目录 `启动战场兄弟_含AI后端.bat`（退出游戏自动清理进程树与后端） | 零拷贝 `PublicBoardView` 24 核 Rust 信念状态 IS-MCTS + `9.13M` 反对称真实后继网络 + L1 常驻 11 专家 MoE 对手脑 + Gen 90 四组战术/亡灵主宰修复与方案 A 实机协同 + 低 AP 撤火窄覆盖 + 友军穿行寻路 + 默认分级宽预算（`700/1450/2800–3400 ms`，`--standard-budget` 可切回标准预算）+ 实机 HUD；自动启用 **TensorRT FP16 / CUDA** 或回退 **CPU** 推理。 |

- **验证 Plan B 在线**：启动后访问 `http://127.0.0.1:18765/health`，看到 `"ok": true` 与 `"ranker_ready": true` 即表示后端已就绪。

## 下载与 Release 附带资料

预构建完整整合包与配套技术/美术文档统一发布于 [GitHub Releases](https://github.com/wangsheng059/pale_sovereign_origin_and_mod_reforged_extension/releases)（觉得有意思的话，欢迎点一个 GitHub star）：

- **V2.6 完整整合包**：内置全部模组、前置依赖、中文汉化（`zdata_cn.zip`）、补丁启动器（`bb-launcher-gog.exe`）与开箱即用的 Gen 90 `plan_b_ai\` 独立后端（含 11 专家 MoE `enemy_bc_v5.bin` 及 `v4.5`/`v4` 回退）。
- **自动战斗 AI 技术报告 · 中文版（PDF）**：《战场兄弟自动战斗 AI 全景导览与架构技术报告（Gen 88）》。
- **自动战斗 AI 技术报告 · 英文版（PDF）**：*Battle Brothers Auto-Battle AI Panorama & Architecture Technical Report (Gen 88)*。
- **模组美术总档案（PDF）**：《亡灵主宰起源和重铸扩展美术总档案》（81 页 / 798 项实装美术资产）。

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
