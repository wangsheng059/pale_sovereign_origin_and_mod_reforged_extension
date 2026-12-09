# 亡灵主宰起源与重铸扩展

[English](README.md)

当前源码对应早期开发版本 V1.9.0（2026-12-09 更新），包含亡灵主宰 1.9.0、背景专属特技 1.6.20、死灵 × 配件兄弟 1.6.5、配件兄弟 × 潘多拉兼容补丁 1.2.6 以及自动战斗 AI Gen 84 精简封板版。

这是一个围绕《战场兄弟》（Battle Brothers）亡灵主宰起源及 Reforged（重铸）扩展制作的模组合集。玩家扮演一位重建战团的死灵法师，招募常驻亡灵，体验分支成长、原创事件、技能、美术和战役机制。

## 玩法特色

- 在勇士与天灾两条路线中作出选择，各自拥有不同的亡灵成长方式和资源机制；常驻亡灵升阶为勇士路线专属。
- 征召并培养常驻亡灵，含 V1.8.0 新增常驻灵体「无根幽魂」（物理抗性、可握武器禁穿护甲与副手、10 项专属特质与联动头衔、7 层「幽冥本能」特技组、勇士路线 6 分支升阶、高清晰朝右灵体与女妖贴图及亡灵全员免疫「赤身裸体」）、按潘多拉体系重做的 5 名专属随从（6 级 3 阶经验制、行尸/骷髅/灵体分系强化）、全野外营地按红装概率独立掉锁链/魂玉/封魂灵匣与战后自动弹窗（「遗址古藏」「营地密藏」「两把军铲」）、一阶非血族锁魂者属性加强（`+10 HP / +8 近战 / +5 近防`）、复活 45% 血与生前剩余护甲、导师消耗防腐尸骸续召僵尸/骷髅降至 `2` 点（原 `3` 点）、千魂法杖衰弱术 4 AP、默认升阶尸骸消耗 12、以及暗黑融合近战武器触及距离词条（`−1` 至 `+3`）。
- 迎战 V1.9.0 新增宿敌阵营**「净世圣教军」（`PaleCrusaders`）**并攻克唯一传奇总部**「净世圣廷」**：仅在亡灵主宰战役立誓后激活（零污染其他常规起源），按战役天数与恶名分 6 档（`150–500` 资源）派出讨伐巡逻队；包含 11 类专属兵种（含传奇首领大审判官·奥勒留与护教圣骑士冠军）、专属战术地块 `pale_holy_fire`（灼烧亡灵并压制不死再生）、12 项圣教军专属技能、10 件传奇/具名武器盾甲（带亡灵禁穿与古堡亵渎转化机制）与 4 项新吞魂特质；攻破 24 人终局守军的「净世圣廷」后奖励 3 枚古代魂玉与传奇红装三件套，并永久终结主动追猎。
- 探索原创事件、野心、美术、技能及战役机制，包括建立亡灵古堡与 **79 张** `2560×1440`（2K）油画载入图（覆盖亡灵主宰全场景、全起源通用达库尔营地/野外教徒，以及 V1.9.0 圣教军野外讨伐与净世圣廷进退战）。
- 野兽与亡灵宠物平衡（V1.6.0+）：野生野兽宠物与亡灵宠物默认生命上限相比模板降低 40%，且经「驯服」或「驱役亡灵」获得的新宠物均随机附带 1 处永久伤（支持在 MSU 设置「配件兄弟 → 驯兽」中开关 `PetTamePermanentInjury`，默认开启；独立红字展示，100% 兼容旧档；可在「亡者的营地」消耗 8 点防腐尸骸移除永久伤；商店战犬、炼金战狼/恐惧战狼、白灵及锁链单位不变）。
- 使用整合包改进后的自动战斗（**Gen 83 跨起源 `500 ms` RTX 4090 架构**：`8.87M` 单轨 `1B` 真实后继网络 `HexAfterstateNetGen82(d=320, H=8, L=6, ff=1280)` TensorRT FP16 零分配并行 Pinned Direct Pack 引擎［`gen83_afterstate_9m.pt` / `gen83_afterstate_9m.onnx` / `gen83_afterstate_head.bin`，GPU 精确反对称 `0.00e+00`，FoW `4/4 PASS`］，打通三端公开回合行动队列 `tq`/`tqPart` 对齐［`150/150` 换序不变、`90/90` 等待一致］、快手 `kind=45`［`-2..-6`］三端统一解码［`0/26` 零错位］、按 `32R` PvE / `40R` 镜像对齐的相对回合视野、实时 `cPool` 与本场剩余自动尸弹配额 `csRem` 及显式 `is_mirror` 传输、`odd-q` 立方坐标 `hex::has_los` 视线对齐；落地 `extract_public_cands_meta_only` + 零拷贝棋盘批处理 + Python 静态几何与单步 `hc`/`ed` 缓存［`10/10` SHA-256 逐位等价，搜索吞吐提升 `+20%–32%`］及 `Dev-48` 配对消融晋级的 `strict_lcb` 非苍白开局宏策略；完整同步 V1.9.0 + Reforged 0.9.3 三端规则［`53/53` Rust 探针 + `27` 项 Python 规则审计全过］、异步遥测落盘 `--dump-telemetry-dir` 与保护集 MD5 隔离［`import_live_telemetry.py` 保护 `Train+Holdout+Dev+Blind`］、一键单 GPU 启动器 `启动战场兄弟_含AI后端.bat`、纯 Squirrel Plan A 正式底座［`G82LivingTactics = true`］与真机 CoherentGT HTTP/1.1 `plan_b_server.exe` / `rollout_server.py` 协处理器［历史基准：Holdout 162 `57.41%→60.49% (+4.76, CD 5.69→5.12, TrackC 早期苍白 56.25%)`、Track D 72 `44.44%→47.22% (+4.02, CD 5.18→4.93)`、封存 Blind82 `67.65% (天灾 77.78%, AvgSims 904.3 [+31.6%])`、500ms 压测 `P95=442.0 ms / Max=445.9 ms <= 500 ms / AvgSims=2,004.2 / maxD=8`；严格 ONE-SHOT `blind300` 300 场跨 6 大起源未见 PvE 盲测（`6 起源 × 50 场`、`36` 独立簇、与 44 份历史集 `overlap=0`，`500 ms`）：总胜率 `67.33%`（`202/300`，`Cluster95 [60.58%, 73.96%]`，非兽人 5 大敌族 `75.10%`［`187/249`］），永久阵亡 `CoreDead` 由 `4.540` 降至 `4.152 (-0.388/场)`，最弱起源下限由 `54.0%` 抬升至 `60.0% (+6.0pp)`（`Mercenaries 54%→60%`、`PaleSovereign 58%→62%`、`Gladiators 72% [CD 2.88]`、`PeasantMilitia 70% [CD 5.00]`、`DavkulCultists 80%`），平均模拟量由 `1,265.7` 升至 `1,545.4 (+22.1%)` 且 `Max=480.4 ms <= 500 ms`；`24+1` 场跨 6 起源单实例真机终验在线自然结算 `19/24 (79.17%)` 胜（`Mercenaries 4/4`、`PeasantMilitia 16人 4/4`、`DavkulCultists 4/4`、`LoneWolf 3/4`），服务器 `2,659/2,659 (100%)` 命中、`0` 超时、本地模组与 AI 脚本 `0` 报错、`P50=235.6 ms / P95=466.0 ms / Max=482.3 ms <= 500 ms`，离线回退 `planB=0 / stepMax=1.604 ms`］），支持严格零迷雾越界公开观测、多步跨回合微推演、首回合盾卫前顶挡箭诱射、零掉射速安全 1 格先移再射、2 格长柄防秒杀先移包围、平地纯近战首回合后退 2 格风筝、职责安全换位、前线热点召唤、智能脱困延后、安全导师回气破锁及多阵营专项反制。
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

V1.8.0 预构建完整分发包同步发布于本仓库的 [GitHub Releases](https://github.com/wangsheng059/pale_sovereign_origin_and_mod_reforged_extension/releases)（觉得有意思的话，希望大家能点一个 GitHub star），详细说明见 [Readme.txt](Readme.txt)。推荐使用需启动器版（附带启动器、`zdata_cn.zip` 以及开箱即用的 **Gen 81 Plan B 独立 AI 后端 `plan_b_ai\` + `启动战场兄弟_含AI后端.bat`**）。预构建整合包及其第三方前置依赖不直接存放在源码树内，统一通过 Releases 随最近更新发布。V1.7.0 → V1.8.0 完整更新记录、环境要求与安装步骤请查阅 `Readme.txt`。

## 自动战斗 AI：Plan A（Gen 82–84）与 Gen 84 Plan B 使用说明

**全起源通用**：自动战斗 AI（内置 Plan A 与 Gen 84 Plan B 均适用）**不限于「亡灵主宰」起源**，游玩任意**原版起源**、**Reforged（重铸）起源**或其他扩展起源（重建战团、农民起义军、角斗士、孤狼、达库尔、德鲁伊、剑宗等）均同样可以直接使用。

*（注：2026-12-05 已发布的 `V1.8.0` 预构建分发包内嵌的是 Gen 81 权重；从当前源码树构建部署即启用 V1.9.0 模组合集与 Gen 84 精简封板版 Plan B。）*

| 模式 | 所在位置与依赖 | 启动方式 | 特点与适用人群 |
| --- | --- | --- | --- |
| **内置 Plan A（Gen 82–84）** | 已打入 `data\zz_local_rules.zip`（纯 Squirrel，零外部进程） | 直接双击 `bb-launcher-gog.exe` | 晋级活人战术底座（`G82LivingTactics = true`）+ 冻结五门全过 Gen 75 + `G78ShieldBashUnban` + `rf_second_wind` 同步 + 公开观测集火黑板 |
| **Gen 84 Plan B 独立后端** | 原生 `plan_b_server.exe` + `onnxruntime.dll` + `gen84_afterstate_10m.onnx` / `gen84_afterstate_head.bin`（独立二进制**免装 Python / Rust / PyTorch**） | 双击根目录 `启动战场兄弟_含AI后端.bat`（或直接运行 `plan_b_server.exe --port 18765`） | Gen 84 `K=32` 24 核 Rust IS-MCTS（`Q_sym`、`leaf_mode=4`、`m=7.6`、`500/780 ms` 动态预算、默认关闭只读 `--dump-live-diff` 审计开关）+ `10.0M` 双头反对称真实后继网络（`1.69M` EI-1+EI-2 节点、`B=64 P50=3.228 ms` TRT FP16，跨 6 起源 `24` 场真机自然胜 **`21/24 = 87.5%`**、`0` 超时、`0` 脚本报错）；支持 **TensorRT FP16 / CUDA / CPU** 自动降级，中途关闭后端零延迟无感退回 Plan A |

- **验证 Plan B 已生效**：启动后访问 `http://127.0.0.1:18765/health`，看到 `"ok": true`、`"engine": "gen84_rust_4090_afterstate_10m"`、`"model": "gen84_afterstate_10m.onnx"`、`"ranker_ready": true` 即可（`"ep"` 显示当前执行的后端 `TensorrtExecutionProvider(FP16)` / `CUDAExecutionProvider` / `CPUExecutionProvider`）。
- **开发者自行编译与遥测模式**：
  - 自行编译零依赖独立服务端：在 `tools/headless_bb_rs` 下执行 `cargo build --release --no-default-features --bin plan_b_server`（生成 `target/release/plan_b_server.exe`）；
  - Python 遥测采集与评测模式：安装 `numpy / numba / torch / onnxruntime-gpu / maturin`，在 `tools/headless_bb_rs` 执行 `maturin develop --release`，再于仓库根目录运行 `python -m tools.headless_bb.rollout_server --port 18765 --dump-telemetry-dir tools/headless_bb/data/live_telemetry`。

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
