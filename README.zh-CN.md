# 亡灵主宰起源与重铸扩展

[English](README.md)

当前源码对应早期开发版本 V1.7.0（2026-12-05），包含亡灵主宰 1.7.16、背景专属特技 1.6.20、死灵 × 配件兄弟 1.6.5、配件兄弟 × 潘多拉兼容补丁 1.2.6 以及自动战斗 AI Gen 80 正式版。

这是一个围绕《战场兄弟》（Battle Brothers）亡灵主宰起源及 Reforged（重铸）扩展制作的模组合集。玩家扮演一位重建战团的死灵法师，招募常驻亡灵，体验分支成长、原创事件、技能、美术和战役机制。

## 玩法特色

- 在勇士与天灾两条路线中作出选择，各自拥有不同的亡灵成长方式和资源机制；常驻亡灵升阶为勇士路线专属。
- 征召并培养常驻亡灵，体验其专属特技、特质、身世和升阶分支。
- 探索原创事件、野心、美术、技能及战役机制，包括建立亡灵古堡。
- 各起源攻打达库尔崛起营地或遭遇野外教徒时，进战和返回大地图分别显示对应的油画载入图（现行共 75 张 2K 载入图）。
- 野兽与亡灵宠物平衡（V1.6.0+）：野生野兽宠物与亡灵宠物默认生命上限相比模板降低 40%，且经「驯服」或「驱役亡灵」获得的新宠物均随机附带 1 处永久伤（支持在 MSU 设置「配件兄弟 → 驯兽」中开关 `PetTamePermanentInjury`，默认开启；独立红字展示，100% 兼容旧档；可在「亡者的营地」消耗 8 点防腐尸骸移除永久伤；商店战犬、炼金战狼/恐惧战狼、白灵及锁链单位不变）。
- 使用整合包改进后的自动战斗（Gen 80 全生态统一 RTX 4090 架构：`~4.15M` 单轨 `1B` 真实后继网络 `HexAfterstateNetGen79(d=256, H=8, L=4, ff=1024)` TensorRT FP16 八档推理引擎［`gen80_afterstate_4m.pt` / `gen80_afterstate_4m.onnx` / `gen80_afterstate_head.bin`，`N=32 B=64 Min=1.28 ms`、`N=64 B=64 Min=2.75 ms`，GPU 精确反对称 `0.00e+00`，`CRN64 PairAUC=67.22%`、`CRN32=59.76%`、`ValMAE=0.2008`、`1B-vs-2B MAE=0.0111`］，取消生态特判并在苍白/纯活人/野兽/19v19 镜像全生态统一启用 2–6 ply 访问门控树内先验 + 严格零和归一化对称终局奖励 `Q_sym` + 完整 Reforged 0.9.3 / MV / 亡灵主宰三端规则核查修复与 Sim-to-Real 对齐［战中面板去重算、弓手无弹换刀、盾牌精确序列化］+ 退役 `Player 1` 重构代表性纯活人 Track B［`snapshots_living_track_b_v1.json`，100 图］+ Rust PyO3 24 核引擎 `tools/headless_bb_rs/` + 冻结 Plan A 纯 Squirrel 底座［五门全过 Gen 75 + `G78ShieldBashUnban` + `rf_second_wind` 同步］+ 真机实接 CoherentGT HTTP/1.1 `tools/headless_bb/rollout_server.py` 协处理器［Holdout 162 `50.62%→58.02% (+9.19)`、Track D 72 `+0.27`（0 翻输）、Mirror_HO 10 `60.0%/59.74 (+9.22)`、390ms 压测 `Max=366.2 ms <= 400 ms / 860 sims`；ONE-SHOT `Blind80` 62 场全 PvE 56 场 `60.7%→66.1% (+5.76 vs Plan A, +2.30 vs Gen 79)`、纯活人+野兽 20 场 `75.0%→85.0% (+10.78 vs Plan A, +17.46 vs Gen 79)`；10+1 全生态实机 `1,007/1,007` 全命中、服务器 `Max=286.5 ms / AvgSims=834.0`、实机公平 19v19/20v20 镜像 `4/4 (100% 胜)`、独立野兽 `2/2 (0 死)`、离线回退 `planB=0 / stepMax=4.28 ms`］），支持严格零迷雾越界公开观测、多步跨回合微推演、首回合盾卫前顶挡箭诱射、零掉射速安全 1 格先移再射、2 格长柄防秒杀先移包围、平地纯近战首回合后退 2 格风筝、职责安全换位、前线热点召唤、智能脱困延后、安全导师回气破锁及多阵营专项反制。
- 修复大地图可见的野兽/吸血鬼冠军（蛇、蜘蛛、吸血鬼、狂暴恐狼、3 阶食尸鬼、林德蠕龙）进战降级为普通怪的问题（已移除黑金字塔 200 天门槛与同场堆叠降级门槛）。
- 提供 22 项内置模块 MSU 开关与 4 条分地形大地图视野滑块，可按需调整玩法规则、界面工具与战役模块。

本仓库包含四个本地合集的源码与构建工具：

| 合集 | 内容 |
| --- | --- |
| `zz_local_integration.zip` | 亡灵主宰起源及跨模组联动 |
| `zz_local_rules.zip` | 本地玩法规则，包括背景专属特技 |
| `zz_local_campaign.zip` | 战役与内容模组，包括攻城内容 |
| `zz_local_interface.zip` | 界面与工具模组 |

本合集基于 GOG 版《战场兄弟》1.5.2.3、Reforged 0.9.3 和 Modern Hooks（现代钩子）0.7.0 开发；其他前置依赖见 [Readme.txt](Readme.txt)。现有的 `Readme.txt` 描述的是单独的预构建发行包，其安装说明和所含文件不代表本源码仓库的内容。

## 发行版本

V1.7.0 预构建完整分发包同步发布于本仓库的 [GitHub Releases](https://github.com/wangsheng059/pale_sovereign_origin_and_mod_reforged_extension/releases)（觉得有意思的话，希望大家能点一个 GitHub star），详细说明见 [Readme.txt](Readme.txt)。推荐使用需启动器版（附带启动器与 `zdata_cn.zip`）。预构建整合包及其第三方前置依赖不直接存放在源码树内，统一通过 Releases 随最近更新发布。V1.6.0 → V1.7.0 完整更新记录、环境要求与安装步骤请查阅 `Readme.txt`。

## 源码目录

- `integration/`、`rules/`、`campaign/`、`interface/`：维护中的模组模块与联动（含 `rules/perks/mod_bg_unique_perks/autopilot/` 下的模块化自动战斗子脚本）。
- `patches/`：构建时应用的补丁。
- `art/`：美术素材与参考资料。
- `tools/`：AI 基准诊断脚本、`headless_bb/` 无头战术推演与 RTX 4090 排序网络框架（含 `policies/`、`ml/ranker_net.py`、`plan_b_policy.py`、`rollout_server.py`），以及 `headless_bb_rs/` Rust（PyO3/maturin）24 核 Belief-State IS-MCTS 与程序化战场生成引擎。
- `manifest.json`：来源压缩包名称、校验值、文件冲突、模块与输出合集。
- `build.py`、`deploy.py`：构建和本地部署工具。

## 构建

需要 Python 3.11 或更高版本。构建还需要 `manifest.json` 中列出的原始来源 ZIP 压缩包，且 SHA-256（安全哈希算法）校验值须与清单一致。相对于本仓库的上一级目录，这些压缩包应位于：

```text
data_removed_mods/整合前_20261120/packages/
```

**这些来源压缩包和游戏前置依赖不包含在本仓库中。** 脚本要求仓库目录与 `data_removed_mods` 位于同一父目录下；仅克隆仓库无法完整重建合集。准备好所需输入后，执行：

```bash
python build.py audit --profile modular
python build.py build --profile modular
python build.py verify --profile modular
```

构建结果写入 `dist/modular/`。`deploy.py` 面向原本的本地游戏目录结构，会修改已安装的游戏文件；在其他环境使用前，请先检查脚本，并备份存档和已有模组。

## 许可证与第三方内容

版权持有人有权授权的原创内容采用 [MIT 许可证](LICENSE)。本合集还包含第三方模组及其修改内容，仍受各自作者的条款约束。详见 [THIRD_PARTY_NOTICES.txt](THIRD_PARTY_NOTICES.txt) 和 `manifest.json`；各第三方组件的再分发及重新授权许可尚未逐一核实。

《战场兄弟》和 Reforged 归各自权利人所有。本项目为非官方粉丝作品。
