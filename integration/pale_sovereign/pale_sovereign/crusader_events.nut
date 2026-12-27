// Finalized prose, crisis-branch selector, and outcome settlement helpers for Pale Crusader events.
local S = ::PaleSovereign;

S.CrusaderEdictOpenings <- {
    CivilWar = "北方诸侯的内战刚刚落下帷幕，焦黑的田垄、倒塌的哨塔与尚未凉透的尸坑都还来不及清扫，各家贵族原本还在为领地与赔款扯皮，却被一桩更诡异的噩耗惊掉了手里的酒杯。无论哪一方刚刚打完的战场，入夜后总会响起铁铲翻土与马车辘辘的声响——一支举着苍白战旗、由沉默枯骨与冷血随从组成的古怪战团趁乱纵横战地，连阵亡的重步兵与披甲骑士都没能入土为安，反倒把整场贵族内战硬生生打成了它的征兵场。",
    Greenskins = "绿皮大潮终于退回荒原，可劫后余生的北方城镇却半点没迎来安宁。本该在酒馆、集市与礼拜堂里传颂的，是哪位领主守住了要塞、哪支骑士团斩下了兽人军阀的头颅，如今人们压低嗓音反复念叨的，却是一幅令活人脊背发凉的景象：在兽人巨斧与狼骑肆虐的焦土之上，一支打着苍白战旗的亡者军团非但寸步不退，反倒顶着血雾与尸山越打越多，寻常佣兵见了便魂飞魄散的绿皮狂潮，倒像是替它送上门的骨料与战果。",
    Undead = "席卷诸邦的亡灵天灾终于平息，古老石棺与荒冢接连沉寂，可北方城镇的丧钟却迟迟没能停下。活人们惊恐地发现，乱世之中竟有一支截然不同的枯骨战团非但未随灾厄消散，反而比无智尸潮更冷静、更有章法。他们趁着四境混乱掘开无数荒坟古墓，不仅搜罗走失落的禁忌秘术与古帝国宝物，甚至敢用黄铜锁链拘缚古代精锐与残魂，活像一头披着战团皮囊、在尸山血海里专门吞噬其他亡者的苍白巨兽。",
    HolyWar = "南北圣战的硝烟与硫磺味尚未散尽，沙漠与荒原交界的商道上仍满是狼狈北逃的溃兵、烧焦的战旗与惊魂未定的随军修士。他们带回北方城堡的，不再是镀金者火炮轰塌城墙的惨状，而是一个令骑士与主教同样毛骨悚然的噩耗：在那场席卷两境的血肉磨盘里，一支举着苍白战旗的死灵战团频频现身战地，无论是北方领主的精锐步卒还是南方城邦的战士，只要倒在黄沙里，尸骨便会被成车拖进浸透盐水的木桶与寒雾之中。",
    DayFallback = "数月以来，关于苍白战旗与枯骨军团的传闻早已顺着泥泞商道、驿站与偏僻村镇传遍北方诸邦。起初坐在暖炉旁的领主与老爷们只当是农夫和旅商酒醉后的胡话，笑骂几句便抛在脑后；直到荒野上的盗匪窝点、古墓废墟乃至零星巡逻队接连离奇蒸发，战场上只留下一地被盐水泡过的碎布与折断骨刺，一封封盖着焦黑封蜡、字迹颤抖的求援信雪片般飞进各大主城，活人们才终于从安逸中惊醒，意识到大祸早已逼近城垣。"
};

S.CrusaderEdictBody <- "逃难的乡绅、断臂的民兵与浑身发抖的随军修士，把染血的证词一路递进了戒备森严的枢机院。老迈的主教们在烛火下翻开积满尘灰的旧卷宗，只一眼便认出了那根裹着幽蓝魂火的骷髅法杖——当年由北方领主与圣职联手焚骨围剿、连名讳都已被从编年史中刮去的苍白旧主，竟真的从无名荒冢里爬回了人间。\n\n愤怒与恐惧迅速压过了诸侯间的旧怨。次日清晨，北方数座主城与圣殿同时敲响沉闷的丧钟，盖着金红火漆的《净世讨伐敕令》随之钉上了每一处城镇的告示牌。\n\n北方领主向圣教军彻底敞开了城门、粮仓与官道，成编制的圣殿骑士、高阶圣骑士与披誓执誓者已经整甲出营，身穿红袍的大审判官随军布道，连最擅长远距斩首、手持圣银重弩的猎巫人冠军也已领命南下。他们不再把你当成寻常荒野流寇，而是誓要趁这股死灰再度燎原之前，将你与你的亡者军团连同那段旧仇一并碾作尘埃。";

S.CrusaderHQEnterBody <- "翻过最后一道覆满霜雪的灰白山脊，净世圣廷的高耸尖塔赫然刺破铅灰天幕。要塞依峭壁而建，层层宽阔的石阶两侧燃着滚烫的圣火铜盆，金红十字战旗沿着箭垛排成一条刺眼火线，乳香混着铁锈味随寒风扑面而来。\n\n厚重的铁木城门此刻非但没有紧闭，反倒挑衅般向你的军阵轰然大敞。石阶之上早已排开森严防线：披挂圣光板甲的圣骑士举盾持剑、纹丝不动；主祭坛前，红衣主教塞巴斯蒂安正高举辉耀大权杖低声诵祷，金色微光沿石面缓缓流淌，护住整片高地；两侧垛口阴影里，首席猎巫人马尔科姆与成排猎巫人早已架好泛着寒光的圣银重弩，准星死死咬住了你的咽喉。\n\n最前排的圣廷大团长瓦勒里安缓缓拔出双手圣剑，冷冷望向你手中跳动着幽蓝魂火的骷髅法杖——当年北方领主与圣职未能将你烧成灰烬，是圣廷数十年洗不掉的耻辱；今日诸侯盟约已重续，他们绝不容你活着踏出这道石阶。\n\n你身后，骷髅无声地抬起锈蚀刀盾，马车里浸透盐水的防腐尸骸与荒坟战阵在北风中齐齐震颤，正静待你挥杖下令。";

S.CrusaderHQWinBody <- "当最后一名圣殿骑士倒在崩裂的圣火主祭坛前，整座净世圣廷终于陷入死一般的寂静。熊熊圣火被滚滚黑烟彻底吞没，高悬主尖塔之巅的金红十字旗被斩断绳索摔落石阶，被行尸与骷髅一脚踩进混着血水与灰烬的泥泞里。\n\n瓦勒里安那身耀眼的永昼板甲已布满剑痕与裂口，红衣主教塞巴斯蒂安的辉耀大权杖余焰尚温，完好地滚落在经卷残页之间，高墙上曾令无数亡者胆寒的圣银重弩阵地如今只剩散落的银箭、熄灭的火盆与冰冷尸首。空气中再无圣歌祈祷，唯有北风穿过破碎彩窗发出呜咽。\n\n手下们撬开地下密室沉重的铁锁，将一箱箱金银、仍在隐隐发光的传奇祝圣甲胄，以及封存着精纯魂光的古代魂玉搬上马车。往昔神圣不可侵犯的宝库，此刻只剩冷清的脚步声与铁器碰撞的回响。\n\n导师独自踏上浸透鲜血的石阶，亲手把苍白战旗插进了圣坛正中的裂隙。远方北方领主的烽火已经接连亮起，残存的圣教军与诸侯绝不会罢休；但经此一役，尘世终将铭记——圣火已熄，白骨与死寂才是这片大地真正的主人。";

S.buildCrusaderEdictText <- function()
{
    local key = "DayFallback";
    try
    {
        local crisisDone = ::World.Statistics.getFlags().getAsInt("GreaterEvilsDefeated") >= 1;
        if (crisisDone && ("FactionManager" in ::World) && ::World.FactionManager != null)
        {
            local ge = ::World.FactionManager.getGreaterEvil();
            local lt = ge != null && ("LastType" in ge) ? ge.LastType : 0;
            if (lt == 1) key = "CivilWar";
            else if (lt == 2) key = "Greenskins";
            else if (lt == 3) key = "Undead";
            else if (lt == 4) key = "HolyWar";
            else key = "CivilWar";
        }
    }
    catch (e) {}
    return "[img]gfx/ui/events/pale/crusader_edict.jpg[/img]" + this.CrusaderEdictOpenings[key] + "\n\n" + this.CrusaderEdictBody;
};

S.applyCrusaderEdictChoice <- function( _revealHQ )
{
    this.set("CrusaderStage", 1);
    this.set("CrusaderEdictFired", 1);
    local fac = this.ensureCrusadersInitialized(false);
    this.syncCrusaderAlliances(fac);
    this.spawnEdictCrusadeForces();
    this.setCrusaderPatrolCooldown(2.0);
    this.setCrusaderHuntCooldown(5.0);
    this.setCrusaderCampCooldown(8.0);

    if (_revealHQ)
    {
        local hq = this.ensureCrusaderHQ(fac);
        if (hq != null)
        {
            hq.setDiscovered(true);
            try { ::World.uncoverFogOfWar(hq.getTile().Pos, 550.0); } catch (e) {}
            try { ::World.getCamera().moveTo(hq); } catch (e3) {}
        }
    }
    else
    {
        if (this.isActive())
            this.changeReserve(10);
        try
        {
            foreach (bro in ::World.getPlayerRoster().getAll())
            {
                if (bro != null && !::MSU.isNull(bro) && !this.isUndeadTarget(bro))
                    bro.improveMood(1.0, "直面圣廷的讨伐令");
            }
        }
        catch (e4) {}
    }
};

S.onCrusaderHQDestroyedSettlement <- function()
{
    if (this.crusaderStage()==2) return;
    this.set("CrusaderStage", 2);
    if ("FH" in this && this.FH.Ready) this.FH.retireCommand();
    this.setCrusaderPatrolCooldown(3.5);
    this.setCrusaderHuntCooldown(3.5);
    this.setCrusaderCampCooldown(12.0);
};
