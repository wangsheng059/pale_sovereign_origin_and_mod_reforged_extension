local S = ::PaleSovereign;

// Permanent undead biography generator:
// - Tier-1 zombie / skeleton / skeleton_archer keep their classic Origin (15) + Form (5) + Camp (10).
// - All 28 mid/high-tier skeleton, zombie, and permanent ghost units pair the brother's locked Tier-1 Origin
//   (or FormerComrade origin for converted living veterans) + optional Tier-2 predecessor bridge (%prev% on Tier-3)
//   with 10 unit-specific Forms and 10 unit-specific Camp vignettes (~190-260 chars across every combination).
S.UndeadLore <- {
    Origins = {
        zombie = [
            "饥荒那年，它在磨坊里替人扛麦袋，欠下的债越滚越多，最后被债主吊死在磨坊的横梁上。脖子上那道发黑的勒痕至今没有褪去，缝合的人只好用一圈粗麻布把它裹住，免得吓着营地里的活人。",
            "它生前是村里的民兵，守着一道木栅栏和一把生锈的草叉。强盗来的那一夜，它是最后一个倒下的，身上的刀口多得连缝尸人都懒得一道道去数，只好整片整片地缝。",
            "矿道塌方时，它被埋在碎石底下整整三天，没有人来挖。等到被挖出来的时候，它的指甲全掀翻了，手心里还死死攥着一块没来得及交上去的银矿石，掰都掰不开。",
            "它做了半辈子走私的买卖，最后一趟夜里渡河时被巡逻的弩手射落水中。尸体在芦苇荡里泡了一个春天才被人捞起，至今摸上去还带着一股河泥的凉意，怎么腌也腌不掉。",
            "瘟疫年里，它是镇上替人抬尸的屠夫学徒，一车一车地往石灰坑里送，从早到晚不得歇息。等到它自己也发着高烧倒在车辕旁的时候，镇上已经没有一个活人肯来抬它了。",
            "它是个老实的佃农，在一个大雪封路的冬天冻死在去集市的半道上。被人发现时，它冻僵的手里还紧紧攥着几枚铜币，那是给家里生病的孩子买药的钱，一枚也没舍得花。",
            "它曾在一支早已解散的战团里吃饭，替人卖了好几年的命。战团长拖欠了三个月军饷，它带头去讨，当晚的炖菜里就多了一把毒蘑菇，第二天早上再也没能爬起来。",
            "它生前是个靠海吃饭的渔夫，一场突来的风暴掀翻了渔船。被海浪冲上岸时，它浑身泡得发白，腰上还缠着半截断掉的渔网，缝尸人花了一整晚才把它们从皮肉里剔干净。",
            "它在铁匠铺里抡了二十年大锤，一次熔炉炸裂烫伤了半边身子，高烧七天后咽了气。如今它半边脸上还留着发亮的烫疤，那条抡锤的右臂也依旧比左臂粗壮结实得多。",
            "它是个徒步赶路的朝圣者，死在离圣地还有三天路程的驿道旁。一位路过的修士替它合上了眼，草草埋在路边，谁也没有想到，这座浅浅的土坟有一天会被人重新挖开。",
            "它当过逃兵，被抓回去后吊在十字路口示众了整整七天，好让过路的新兵都看个清楚。乌鸦啄走了它的一只眼睛，缝尸人只好往那只空洞里塞了一团浸过盐水的麻絮，再用黑线缝上。",
            "它生前也干过盗墓的营生，某个雨夜被分赃不均的同伙一铲子拍进了刚挖开的墓坑，连同那口没撬开的棺材一起埋了。说来讽刺，如今它又被同一种人从土里挖了出来。",
            "它是个伐木工，在林子里砍了一辈子的树，最后那棵老橡树却朝错误的方向倒了下来。它的胸口至今凹下去一大块，缝合的黑线在那里来回绕了好几圈，才勉强把断掉的肋骨固定住。",
            "它在南方的角斗场里流过血，替看台上的老爷们赢过不少赌注，也挨过无数次鞭子。最后一场比试它输给了一头北方来的熊，被铁钩拖出沙地时，连名字都没有一个人记下。",
            "它曾举着火把，替一位猎巫人走遍各地追捕亡灵法师，烧过不少坟、也烧过不少人。在一场围剿里，它被自己追捕的人诅咒而死，如今却成了被缝合、被驱使的那一个。",
            "它生前是盐场里赤膊拉车的苦夫，常年背负渗卤的麻袋，汗盐早已把皮肉腌得发硬。大雪封路那夜，它连人带车翻进了盐棚外的沟渠，僵硬的身子直到开春才被人撬出来。",
            "围城那一夜，它在城头替守军熬煮滚沸的沥青和热油，结果被城外冷箭射翻进了炭盆。半边皮肉烤成了乌黑坚硬的焦痂，高烧熬到天明便咽了气，如今刀锋劈上去反倒发闷。",
            "它在港口码头扛了一辈子百斤盐包与木桶，双肩磨出厚如铁板的死茧，手臂沉得像两根铁栓。某个冻雨夜里它脚下一滑坠入冰港，泡得发胀的尸身三日后才浮出水面。",
            "它曾是镇上挥砍剔骨刀三十年的老屠户，下刀专挑牲口软肋与筋缝，从不落空。一场牲口炭疽袭来，它暴毙在沾满黑血的木案前，如今见着带伤的活人依旧本能地往要害劈。",
            "它是采石场里戴着铁镣凿岩的苦役，日复一日抡着十斤大锤砸穿山壁，练出一副沉实的肩背。山崖崩落时滚石砸断了它的脚筋，工头懒得救治，直接将它丢进了乱石深沟。",
            "它生前在刑场上当过十几年刽子手，亲手送走上百名死囚，听惯了求饶与哀嚎，脸上一贯冷得像块石头。晚年卸任回乡途中，它被死囚亲族堵在荒坡乱刀砍死，至死都没闭眼。",
            "它是荒原上专打大号铁夹的猎熊匠，通晓一切咬死猎物的机关与狠劲。寒冬巡夹那夜，它在雪窝里一脚踏空，被自家埋下的铁齿熊夹死死咬断小腿，流尽了最后一滴血。",
            "它原是城南酿酒坊的糟夫，某夜贪杯一头栽进了滚热发酸的大麦糟池里活活闷死。酸醪与酒气早把它的皮肉泡得透彻，缝尸人惊讶地发现，这具躯壳埋了半年竟几乎不招蛆虫。",
            "它生前跟着佣兵团赶收尸车讨饭吃，专把战死者的尸骸往车板上码。一场夜袭里流矢穿腹，它爬上自家尸车咽了气，结果天明清点时被当成无名残骸一并拉回了营地。",
            "它曾是老药师手下最不受待见的学徒，常被逼着以身试煎来路不明的毒草。最后一次试药毒发僵死在药房角落，指尖与齿缝至今染着暗绿草汁，连腐血里都透着呛人毒气。"
        ],
        skeleton = [
            "这副骨架曾属于古帝国的一名军团辅兵，常年戍守北方那道早已倾颓的长墙。它的肩骨和前臂上留着被重盾磨出的凹痕，那是几十年风雪里站岗留下的记号，至今清晰可辨。",
            "它生前是修建陵墓的工匠，墓室竣工的那一天，和其他工匠一起被封死在了里面，好让墓道的秘密永远无人知晓。它的指骨末端磨得很短，像是在石门上抓挠了很久很久。",
            "它是帝国的一名传令兵，带着一封早已无人记得内容的急信穿越南方荒漠，最终被沙暴吞没。它的骨头被风沙打磨得光滑发亮，几乎看不出曾经包裹过血肉的痕迹，摸上去像一截温润的玉。",
            "这具枯骨来自帝国鼎盛时的竞技场，曾在万人的欢呼声里搏杀过野兽与囚徒。它的肋骨上有三处愈合又断裂的痕迹，看来它在沙地上活下来的次数，远比死去的那一次多。",
            "它曾是宫廷卫士，奉命守护一位早夭王子的棺椁，直到自己也老死在幽暗的墓道里，再也没有人来换岗。如今它依然习惯站在门口，仿佛还在等候那道迟迟不来的号令。",
            "它是一名被处决的叛军百夫长，颈骨上那道整齐的切口说明了一切。帝国把它的头颅挂在城门上示众了一整年，它的骨头却被忠诚的部下趁夜偷走，偷偷埋进了荒山。",
            "它生前替古老的祭司们抬过棺，一辈子都在给别人送葬，见过的死人比活人还多。也许正因为如此，它对缝合台和防腐药水的刺鼻气味，表现得比别的骷髅都更加温顺。",
            "帝国末年兵源枯竭，它这样的边境农兵被强行征召入伍，没过一个冬天就倒在了第一场战斗里。它那细瘦的手腕骨，看起来从没握过比锄头更重的东西，却依然握紧了兵器。",
            "它在帝国舰队里当过水手，跟着战船走遍了南方的每一座港口。它的骨缝间至今嵌着细小的海盐结晶，每当刮起潮湿的海风，它的关节就会发出比平时更响的咯吱声。",
            "它是戴着镣铐修筑帝国大道的苦役，日复一日地搬运石板，死后就被埋在了自己亲手铺下的路面底下。它的两根脚踝骨上，至今还留着两道被沉重的铁镣磨出来的深沟。",
            "这副骨架是从一处乱葬岗里拼凑出来的，严格说来至少属于两个不同的人：左臂明显比右臂长出一截，头骨也比肩膀窄小。缝合的人只好在肩膀和腰间多缠了几道铜索，才让它勉强站得稳当。",
            "它生前是军团里最年轻的旗手，骨架纤细得像个半大的孩子，却扛着比自己还高的军旗。残存的古籍上说，那支军团全军覆没的那一天，军旗是最后一个倒下的。",
            "它是一名打了三十年仗的老兵，骨头上满是刀砍斧劈后重新愈合的痕迹，几乎找不到一块完好的地方。死神找了它很多次，最终也只是等到它安安静静地老死在了床上。",
            "它下葬时是一位显赫的贵族，周身缀满了金饰与宝石，棺椁四周还摆着成箱的陪葬。盗墓贼早就把这些东西剥得干干净净，只在它的指骨间漏掉了一枚被铜锈染绿的小戒指。",
            "一场瘟疫横扫了它所在的古城，城民被成批地推进石灰坑里，连名字都来不及登记。它的骨头至今带着一层怎么也洗不掉的灰白，敲上去声音发闷，像敲一块干透的石膏。",
            "它生前是古帝国兵营里的重盾矛阵教头，二十年里逼着一茬又一茬新兵顶盾出枪，半步不许后退。城破战死时，它那条左臂骨仍死死扣在沉重盾带里，连死灵术都掰不直那股劲。",
            "这副骸骨出自古王陵的殉葬卫队，下葬前浑身关节便被打进了青铜销钉与重甲铁箍。百年深墓阴气浸进了骨髓，让它比寻常骷髅沉重得多，走起路来每一步都砸得地皮作响。",
            "它曾是古城地下石渠的守栅兵，在暗无天日、臭水横流的涵洞里站了二十年岗。经年不散的阴湿水汽蚀空了它的指节与骨膜，连髋骨都歪了几分，可只要握住兵刃便纹丝不动。",
            "它在古帝国攻城营里常年扛着包铁冲车撞击城门，肩锁骨生得宽厚异常，双腕骨节粗大如锤。死在城墙滚木之下后，它那股专砸重甲与铁盾的蛮横劲头依旧留在了骨头里。",
            "它生前是古战场上驾驭四马战车的御手，冲阵时战马受惊翻车，摔碎了半边髋骨。缝尸人用粗铜环替它硬生生箍紧了错位的骨盆，步态虽略显歪斜，挥刃转身的迅捷却分毫不减。",
            "它在古帝国军需锻坊里敲了三十年铁甲与矛头，闭着眼都摸得出板甲铆钉和锁链最脆弱的接缝。化作枯骨后，它仍习惯把兵器往敌甲接缝里狠砸，每一击都透着老铁匠的毒辣。",
            "它曾是北境冰川山口的哨骑，大雪封道那年连人带马冻毙在绝岭风口。千年不化的寒气顺着裂隙灌进了它的骨髓，哪怕在盛夏摸上去也冰得刺手，挨它一刀的活人总觉浑身发僵。",
            "它生前是帝国盛世里连赢三十七场无盾死斗的贵族剑师，一生未曾败在他人剑下，最终孤寂老死在府邸。它的腕骨生得细长轻灵，提单手剑出招依旧刁钻凌厉，只是实在不爱举盾。",
            "这副残骨原被邪教徒按在荒野祭坛上割走了半边胸骨献祭，死灵师只好从旁边乱冢拣来杂骨草草拼齐。胸廓虽留着难看的缝隙，眼窝里那团不甘赴死的魂火却烧得比谁都旺。",
            "它替一座无名军团石碑守了四十年荒驿，风吹雨打磨去了一切急躁，最后安安静静坐化在石碑底座前。几百年后被唤醒时，它关节虽已发涩，举盾迎敌却稳得像一块寒石。"
        ],
        archer = [
            "这具枯骨曾是古帝国长墙箭楼上的弓手，一辈子都在俯视墙外那片荒凉的原野，等待永远不会停止的蛮族袭扰。它右手的三根指骨磨得发亮，那是千万次扣弦留下的痕迹。",
            "它生前是林子里的猎户，一次追猎时被受伤的野猪顶穿了肚子，在灌木丛里流尽了血。多年以后，伐木人在树根下挖出它的时候，它的手里还握着那张早已朽烂的猎弓。",
            "它曾是个偷猎者，在领主的猎场里射杀了一头雄鹿，被看守当场抓住，吊死在那棵最高的橡树上。它的颈骨至今歪向一边，看人的时候总像是在侧着头瞄准，让被它盯着的人浑身不自在。",
            "它是帝国城门的守卫弩手，据说凭一架重弩就守住过一整个夜晚，射退了三次夜袭。它的左肩骨比右肩厚实得多，那是常年抵住弩托的缘故，缝尸人一摸就摸得出来。",
            "它属于荒原上一支早已消亡的部落，生前靠投掷骨矛猎杀野马和羚羊。缝尸人在它的腕骨上发现了一圈细细的刻痕，每一道大概都代表着一次成功的狩猎，密密麻麻数不过来。",
            "它曾在帝国宫廷里教授射艺，那些王子贵胄都要恭恭敬敬地称它一声老师，连皇帝也来观摩过它的课。即使变成了一副枯骨，它开弓的姿势依然端正得近乎刻板。",
            "它是驿道旁一座瞭望塔的守兵，独自在塔上守了十几年，最后病死在塔顶，直到下一个换岗的人到来才被发现。也许是看惯了远方，它那空洞的眼窝总是习惯性地望向地平线。",
            "它在帝国战船上当过弩手，专射敌船甲板上的舵手和桨手，一场海战能射空三个箭囊。它的骨头上残留着淡淡的海盐，只要一到潮湿的天气，它的弓弦就会松上半分。",
            "它生前是城里的民兵弓手，攻城战时被城头滚落的巨石砸断了腿，在城墙根下躺了三天才咽气。它的左腿骨上至今箍着一圈缝尸人后来加上去的铁片，走起路来一高一低，咯噔作响。",
            "它曾跟着一伙盗墓贼钻进古墓，负责在后面放箭掩护，结果被墓道里的机关弩一箭穿喉，同伙连尸体都没顾得上带走。如今它的喉骨上还留着一个整整齐齐的小洞。",
            "它是南方沙漠里的骑射手，能在飞驰的马背上回身射落追兵，在一次追击中却坠了马，被自己的马拖行了半里地。骨头上有许多细碎的裂纹，都被铜索仔仔细细地箍住了。",
            "它死时还只是个学徒弓手，骨架尚未长成，个头比其他骷髅矮了一截，连弓都比别人短一些。教它射箭的那位严厉的师父，大概也早已埋进了某处无人记得的土坑里，连墓碑都没有立。",
            "它生前是一位技艺出众的女猎手，曾独自追踪狼群穿过整片雪原，带回了七张狼皮。如今它的指骨依旧灵巧，搭箭的速度比营地里许多活人弓手都快，连猎户都自叹不如。",
            "它在一伙拦路强盗里当射手，专射商队领头的那匹马，好让整支车队停下来。后来强盗团被领主的骑兵剿灭，它和同伙们一起被吊死在了大路边上，晾了整整一个秋天。",
            "它是一名受雇的弩手，死在一场早已无人记得起因的边境战争里，拿到手的军饷还不够买一口棺材。那场仗打了七年，到头来连两边的领主都忘了当初为什么要开战。",
            "它曾是古帝国攻城营里的重弩手，一辈子蹲在包铁大盾后头，专瞄城垛缺口与头盔眼缝放冷箭。化作白骨后，那股死盯铠甲缝隙的狠辣准头丝毫未减，总能把箭簇送进最要命的死角。",
            "它生前是荒原上养苍鹰捕兔的驯鹰人，能在百步外凭草尖微动辨出猎物去向。如今两个眼眶早已空空荡荡，可那点凝在深处的苍白魂火，反倒把地平线尽头的动静照得一清二楚。",
            "它在南方毒雾弥漫的泥沼里靠伏击猎兽讨生活，每支箭簇出筒前总要蘸一遍黑泥腐汁。哪怕埋在湿地里烂成枯骨，它右手指骨上仍残留着洗不净的暗绿毒痕，搭箭便带一股腥风。",
            "它独守荒峰烽火台整整十年，狂风沙砾早磨瞎了它的右眼，只凭左眼死盯着关外山谷。如今它抬弓时依旧微微侧首，单眶里跳动的魂火仿佛还在替一座早成瓦砾的边城放哨。",
            "它曾是古军团里专练越阵抛射的齐射弓手，能隔着三排自家重盾把羽箭分毫不差地砸进敌阵后排。那双常年控弦的骨腕稳得像铁铸支座，就算箭雨漫天也绝不乱半分节拍。",
            "它在老制弓匠铺子里做了半辈子学徒，摸透了紫衫木的弧度与牛角弓弦的每一分张力。死后这副枯骨拉弓搭箭竟比活人更懂省力，连射十余箭也罕见骨节发涩的疲态。",
            "它生前是商船南下护航的轻弓手，遇上海盗接舷战时被一支冷箭贯裂了右肩锁骨，连人带弓坠入深港。打捞拼合后，它的右肩骨拉弦总带一丝滞涩，却练出了在海雾里远眺的眼力。",
            "它是北境寒林里专猎紫貂的老射手，习惯在滴水成冰的雪夜里趴在雪窝一动不动，只等雪洞露头的一瞬松弦。冻硬的指骨早已不知颤抖为何物，扣弦出手干脆得像冰凌折断。",
            "它曾是雇佣军里的短弩斥候，最拿手在林间一边后撤换位一边回头点射追兵。最后一次替大队断后时它陷进深泥沟被乱枪挑死，骨盆虽摔歪了几分，游射换弦的本能却仍在。",
            "它原是贵族猎苑里替老爷背箭囊的箭童，夜里偷练射艺被管事抓个正着，活生生折断了左手食指赶出庄园，最终饿毙荒坡。如今断指虽用铜丝接牢，拉满弓弦时仍隐约吃力。"
        ],
        former_comrade = [
            "它原本是这支战团里并肩浴血的活人老弟兄，咽下最后一口气后没有入土为安，而是带着生前的名姓、旧伤与杀意，在导师的黑雾里重新站回了熟悉的队列之中。",
            "生前它曾在这面苍白战旗下吃过干粮、分过酒囊，也曾为身边的老伙计挡过冷箭。如今温热的血早已凉透，那副不会再喊疼的死躯却依旧牢牢记得该替谁守住侧翼。",
            "它不是从路边乱葬岗里掘出来的无名尸骨，而是曾经和弟兄们同睡一张火堆旁的战团旧人。死亡没能把它的名字从花名册上划掉，只是替它换了一副不再畏惧伤痛的躯壳。",
            "活人时代留下的陈年旧伤与疲惫，全都在那场冷酷的转化仪式里化作了灰。它记得自己替谁拼过命、又在谁身旁倒下，如今魂火点亮眼窝，第一件事仍是去摸自己用惯的兵器。",
            "它曾亲口答应过哪怕死了也要跟着老弟兄们走完剩下的路。防腐黑盐与死灵咒文兑现了这份沉重契约，让这名战团老卒挣脱凡人血肉的极限，继续站在活人袍泽身侧迎敌。"
        ]
    },
    Forms = {
        zombie = [
            "厚重发硬的粗盐痂下，依然保留着生前结实的筋肉。粗糙的黑线勉强缝住了致命的创口，它拖着僵硬的步子，却能死死钉住阵线的缺口。",
            "盐和药草腌透了它的皮肉，让它闻起来像一块放了太久的熏肉。它不懂什么招式，只会举起兵器一下下往前砸，直到对面的人倒下为止。",
            "它的皮肤是一种不健康的灰绿色，被纵横交错的缝合线分割成一块一块。它走得很慢，可一旦站定，就算被长枪捅穿了肚子也不会后退半步。",
            "一层又一层的裹尸布缠住了它身上最难看的伤口，只露出一双浑浊发白的眼睛。它对疼痛毫无反应，挨上一刀，只会迟钝地低头看一眼。",
            "缝尸人在它的关节里塞满了浸过死灵药水的麻絮，让这具躯壳勉强能够弯曲。它挥动兵器的动作笨拙而沉重，却从来不知道疲倦。"
        ],
        skeleton = [
            "几根浸过死灵药水与黑盐的铜索，把这副发黄的枯骨牢牢捆扎在一起。它行军时咔哒作响，眼窝里只跳动着一缕微弱的幽蓝魂火。",
            "它的骨头被墓土染成了暗褐色，每处关节都箍着一圈铜丝。它举盾的姿势标准得像是从古老兵书上拓下来的，一板一眼，从不出错。",
            "这副骨架轻得出奇，仿佛一阵大风就能把它吹散成一地碎骨。可当它端起兵器站进阵线时，却稳得像一根深深打进地里的木桩。",
            "它的下颌骨用一根细铁丝勉强挂着，走路时总会轻轻碰响上排的牙齿。它听不懂活人的语言，却对导师法杖的每一次起落都了如指掌。",
            "它的肋骨间塞着几团盐封的符纸，替那缕魂火挡住寒风。它不需要喘息，也不知道害怕，只会在号令下达时机械地举起兵刃。"
        ],
        skeleton_archer = [
            "指骨扣弦的姿势还和生前一模一样，空洞的眼窝里，那缕魂火替它瞄准。它拉弓时没有呼吸，也就没有一丝颤抖，箭总是射得又平又稳。",
            "它的弓背上缠着一圈褪色的布条，弓弦是导师用浸过盐的筋腱重新绞过的。它开弓时骨节轻响，射出的箭却总能稳稳钉进目标。",
            "它习惯站在队伍的最后面，脑袋微微偏着，像是在侧耳倾听风向。等它终于松开弓弦，那支箭往往已经落在了敌人的喉咙上。",
            "箭囊被它用铜丝牢牢绑在了脊骨上，一伸手便能摸到。它射箭的节奏缓慢而均匀，像一台不知疲倦、永远不会停歇的老旧水车。",
            "缝尸人替它换过两根断掉的指骨，可它扣弦的手法一点也没走样。它在夜里看得比活人更清楚，只是射得没有白天那么准。"
        ]
    },
    Camp = {
        zombie = [
            "干结的粗盐颗粒随着步伐从 %name% 的衣缝间簌簌滑落。营地里的活人总在抱怨它身上挥之不去的咸腥味，但你很清楚它的价值：它不吃不喝，不讨薪水，更不会临阵脱逃。",
            "每当夜幕降临，营地里的活人兄弟总会下意识地离 %name% 远远的，生怕它那双空洞的眼睛突然转向自己。可只要号角一响，所有人都得承认，这个死人比佣兵更守规矩。",
            "%name% 是从一口洒满粗盐的旧木棺里缓缓坐起来的。它早已记不清自己的名姓和家乡，可当冰冷的兵刃被塞进手里时，那副躯壳里的本能便立刻苏醒了过来。",
            "对 %name% 来说，死亡并没有带来安息，不过是换了一个更冷酷、也更慷慨的雇主罢了。它在你的缝合台上重新睁开了浑浊的双眼，从此再也没有闭上过。",
            "伙夫每天都要绕着 %name% 走，因为它总喜欢站在锅边，盯着翻滚的肉汤一动不动。没有人知道它是在回忆生前的味道，还是忘了自己早已不需要吃饭。",
            "盗墓贼们在 %name% 身上打过赌，看谁能先让它眨一下眼睛。他们扮鬼脸、吹口哨、往它脸上弹泥巴，到现在赌注已经涨到了三十克朗，还没有一个人赢过。",
            "%name% 每次挨刀之后，都会默默走到缝尸人跟前，低着头等他补线，乖得像一头被牵回圈里的老牛。缝尸人说，这是他这辈子见过最省心的病人。",
            "下雨的夜里，%name% 会独自站在营地边缘淋雨，任凭雨水冲刷身上的盐痂。活人兄弟们说它是在想家，可谁也说不清，一个死人究竟还能想起些什么。",
            "%name% 不会说话，只会偶尔从喉咙里挤出一声含糊的低吼。新来的活人兄弟起初被吓得半死，后来才发现，那只是它在提醒你别挡住它的路。",
            "行军的时候，%name% 总是走在队伍的最后面，替大家扛着最重的那口箱子。它从不抱怨，也从不放慢脚步，就像一头永远不会累倒的驮兽。"
        ],
        skeleton = [
            "%name% 是被导师从一座塌了半边的古墓里唤醒的。它在黑暗中站了几百年，对重见天日似乎并不惊讶，只是默默拍掉肩上的墓土，站进了队列。",
            "营地里的活人兄弟喜欢在 %name% 的头骨上挂斗篷和水壶，它也从不介意，任由他们折腾。直到有一次号角响起，它直接顶着三只水壶冲进了敌阵。",
            "%name% 有个奇怪的习惯：每天黎明时分，它都会面朝东方笔直地站上一会儿，一动不动，像是在等待一场早已结束了几百年的晨操点名。",
            "夜里守营的时候，%name% 是最可靠的哨兵。它从不打瞌睡，也从不抱怨寒冷，只是那副骨头偶尔发出的咔哒声，会把新来的活人吓得跳起来。",
            "盗墓贼们发现，只要在 %name% 面前喊一声古帝国的军令，它就会立刻挺直骨架立正站好。可惜那几句口令太过古老，营地里谁也说不全。",
            "%name% 没有舌头，也没有声带，却总能用骨头的咔哒声表达出一些意思。时间久了，活人兄弟们甚至能分辨出它是在催促，还是在抗议。",
            "每次战斗结束后，%name% 都会仔细地把自己掉落的碎骨捡回来，一块一块交给缝尸人。缝尸人笑着说，它对自己这副骨架爱惜得近乎小气，一块碎渣都舍不得丢。",
            "%name% 对活人的食物毫无兴趣，却会在篝火旁一坐就是一整夜，静静地看着跳动的火苗。没有人知道，那缕魂火是否也能感受到一丝温暖。",
            "营地里的狗起初总冲着 %name% 狂吠，后来发现它从不还手，渐渐就把它当成了一根会走路的骨头。现在，那条狗每天都要叼着它的腿骨磨牙。",
            "%name% 的兵器从来都擦得一尘不染，即使上面的锈迹早已渗进了铁里，再也擦不掉。看来不论过去多少年，军团的规矩都还刻在它的骨头里。"
        ],
        archer = [
            "%name% 每天都要花上一个时辰检查箭矢，把弯掉的箭杆一根根挑出来，再按长短排好。活人弓手们起初嘲笑它多此一举，后来都偷偷学了起来。",
            "营地里的猎户和 %name% 比过一次射靶，输掉了整整一个月的酒钱。从那以后，他再也不在篝火边吹嘘自己当年在林子里的那些光荣事迹了。",
            "%name% 总是挑营地里最高的地方站岗，一站就是一整夜。它那空洞的眼窝一直望着漆黑的远方，总能比任何活人哨兵都更早发现来犯的敌人。",
            "%name% 不需要睡觉，于是活人兄弟们把夜里削箭杆的活全交给了它。第二天早上，营地里总会多出一大捆削得整整齐齐、羽毛也粘好的新箭。",
            "下雨天，%name% 会把弓藏进自己的肋骨间护着，宁可让雨水打湿骨头，也不肯让弓弦受潮。缝尸人说，它对那张弓比对它自己还要上心。",
            "%name% 射箭的时候从不需要屏住呼吸，因为它根本就没有呼吸，手也从来不抖。活人弓手们都很嫉妒这一点，私下里抱怨说，它这根本就是在作弊。",
            "盗墓贼们最喜欢和 %name% 打赌，看它能不能射中远处树枝上的乌鸦。它每次都射中，附近林子里的乌鸦很快就被射光了，这场赌局只好无限期暂停。",
            "%name% 在营地里很少走动，总是独自坐在箭靶旁边，一遍又一遍地擦拭弓臂。活人兄弟们私下猜测，它大概是在怀念生前某片早已消失在荒草里的猎场。",
            "%name% 每次射空一箭，都会歪着头盯着那支箭看上好一会儿，像是不敢相信自己竟然会失手。所幸这样的场面并不多见，大家也就由它去了。",
            "行军途中，%name% 总会在路边捡些合用的木枝和鸟羽，塞进自己的箭囊里。营地里用的弓箭，差不多有一半都出自它那双灵巧的指骨，连伙夫的烧火棍都被它削过。"
        ]
    }
};

// Load unit-specific Forms & Camp pools for all 28 mid/high-tier skeleton, zombie, and permanent ghost units,
// plus randomized multi-paragraph biographies for all 5 Soulbound classes.
::include("pale_sovereign/undead_lore_skeletons");
::include("pale_sovereign/undead_lore_zombies");
::include("pale_sovereign/undead_lore_ghosts");
::include("pale_sovereign/undead_lore_soulbound");

// Lore schema version: saves below this version (or with empty Description/RawDescription) are rebuilt on load.
S.UndeadLoreVersion <- 7;

S.Tier3PhysicalBridges <- [
    "此后它褪去%mid%旧貌，",
    "自%mid%更进一步之后，",
    "在经历%mid%的浴血征战后，",
    "离开%mid%的旧躯壳后，",
    "自%mid%再度破境之后，"
];

S.Tier3GhostBridges <- [
    "此后它褪去%mid%旧影，",
    "自%mid%更进一步之后，",
    "在经历%mid%的沙场历练后，",
    "脱离%mid%的旧灵形后，",
    "自%mid%再度凝魂之后，"
];

S.Tier3FallbackBridges <- {
    physical = ["再度破境成形之后，", "经由最终蜕变之后，"],
    ghost = ["再度凝魂成形之后，", "经由最终蜕变之后，"]
};

S.replaceLoreToken <- function( _text, _token, _value )
{
    if (_text == null || _token == null || _token == "")
        return _text;
    local out = "";
    local pos = 0;
    local tlen = _token.len();
    while (true)
    {
        local idx = _text.find(_token, pos);
        if (idx == null)
        {
            out += _text.slice(pos);
            break;
        }
        out += _text.slice(pos, idx) + _value;
        pos = idx + tlen;
    }
    return out;
};

S.undeadLoreFamily <- function( _bg )
{
    if (_bg.m.PaleGhost)
        return "ghost";
    return _bg.m.PaleRanged ? "archer" : _bg.m.PaleSkeleton ? "skeleton" : "zombie";
};

// Retrieve an index stored in actor flags; roll and persist one if absent, out of range, or forced.
S.getOrRollUndeadIndex <- function( _flags, _key, _len, _forceReroll = false )
{
    if (!_forceReroll && _flags != null && _flags.has(_key))
    {
        local i = _flags.getAsInt(_key);
        if (i >= 0 && i < _len)
            return i;
    }
    local i = ::Math.rand(0, _len - 1);
    if (_flags != null)
        _flags.set(_key, i);
    return i;
};

S.tier3PrevBridge <- function( _bg, _flags, _formIndex )
{
    local midKey = "";
    if (_flags != null && _flags.has("PaleMiddleBranch"))
    {
        local v = _flags.get("PaleMiddleBranch");
        if (typeof v == "string" && "TierBranches" in this && v in this.TierBranches)
            midKey = v;
    }
    if (midKey != "")
    {
        local midName = this.TierBranches[midKey].Name;
        local pool = _bg.m.PaleGhost ? this.Tier3GhostBridges : this.Tier3PhysicalBridges;
        return this.replaceLoreToken(pool[_formIndex % pool.len()], "%mid%", midName);
    }
    local fb = _bg.m.PaleGhost ? this.Tier3FallbackBridges.ghost : this.Tier3FallbackBridges.physical;
    return fb[_formIndex % fb.len()];
};

S.undeadLore <- function( _bg )
{
    local family = this.undeadLoreFamily(_bg);
    local formKey = _bg.getID().slice("background.pale_".len());
    local origins = this.UndeadLore.Origins[family];
    local camps = formKey in this.UndeadLore.Camp ? this.UndeadLore.Camp[formKey] : this.UndeadLore.Camp[family];
    local forms = formKey in this.UndeadLore.Forms ? this.UndeadLore.Forms[formKey] : null;
    local flags = null;
    try
    {
        local actor = _bg.getContainer().getActor();
        if (actor != null && !::MSU.isNull(actor))
            flags = actor.getFlags();
    }
    catch (e)
    {
        flags = null;
    }

    // Lock Tier-1 Origin across promotions (or use FormerComrade origin for converted living brothers).
    local origin = "";
    if (flags != null && flags.has("PaleFormerLiving") && "former_comrade" in this.UndeadLore.Origins)
    {
        local fc = this.UndeadLore.Origins.former_comrade;
        origin = fc[this.getOrRollUndeadIndex(flags, "PaleLoreLivingOrigin", fc.len())];
    }
    else
    {
        origin = origins[this.getOrRollUndeadIndex(flags, "PaleLoreOrigin", origins.len())];
    }

    // Roll fresh branch-specific Form & Camp whenever the unit enters a new promotion branch,
    // while preserving existing Tier-1 zombie/skeleton/archer Form & Camp on pre-v3 saves.
    local rerollBranch = false;
    if (flags != null)
    {
        local savedBranch = flags.has("PaleLoreBranch") ? flags.get("PaleLoreBranch") : "";
        if (typeof savedBranch != "string")
            savedBranch = "";
        if (savedBranch == "")
        {
            if (_bg.m.PaleTier >= 2 || _bg.m.PaleGhost)
                rerollBranch = true;
            flags.set("PaleLoreBranch", formKey);
        }
        else if (savedBranch != formKey)
        {
            if ("TierBranches" in this && savedBranch in this.TierBranches
                && this.TierBranches[savedBranch].Tier == 2 && flags.has("PaleLoreForm"))
            {
                flags.set("PaleLoreMidForm", flags.getAsInt("PaleLoreForm"));
            }
            rerollBranch = true;
            flags.set("PaleLoreBranch", formKey);
        }
    }

    local formIdx = forms != null ? this.getOrRollUndeadIndex(flags, "PaleLoreForm", forms.len(), rerollBranch) : 0;
    if (_bg.m.PaleTier == 2 && flags != null && forms != null)
        flags.set("PaleLoreMidForm", formIdx);
    local form = forms != null ? forms[formIdx] : _bg.m.BackgroundDescription;
    if (form.find("%prev%") != null)
        form = this.replaceLoreToken(form, "%prev%", this.tier3PrevBridge(_bg, flags, formIdx));
    local camp = camps[this.getOrRollUndeadIndex(flags, "PaleLoreCamp", camps.len(), rerollBranch)];

    local midForm = "";
    if (_bg.m.PaleTier == 3 && flags != null && flags.has("PaleMiddleBranch"))
    {
        local midKey = flags.get("PaleMiddleBranch");
        if (typeof midKey == "string" && midKey in this.UndeadLore.Forms)
        {
            local midForms = this.UndeadLore.Forms[midKey];
            if (midForms != null && midForms.len() > 0)
            {
                local midIdx = this.getOrRollUndeadIndex(flags, "PaleLoreMidForm", midForms.len());
                midForm = midForms[midIdx];
            }
        }
    }

    if (flags != null)
        flags.set("PaleLoreVer", this.UndeadLoreVersion);
    if (midForm != "")
        return origin + "\n\n" + midForm + "\n\n" + form + "\n\n" + camp;
    return origin + "\n\n" + form + "\n\n" + camp;
};

// Vanilla character_background.buildDescription(_isFinal = true) skips onBuildDescription() and only expands
// m.RawDescription, so rebuilding lore MUST run buildDescription(false) before buildDescription(true).
S.rebuildUndeadDescription <- function( _bg )
{
    if (_bg == null)
        return;
    _bg.buildDescription(false);
    _bg.buildDescription(true);
};

// Save-load repair: rebuild descriptions for permanent undead below UndeadLoreVersion or with empty biography text.
S.refreshUndeadLore <- function()
{
    foreach (bro in ::World.getPlayerRoster().getAll())
    {
        if (!this.isUndead(bro))
            continue;
        local bg = bro.getBackground();
        if (bg == null || bg.getID().find("background.pale_") != 0 || bg.getID() == this.Chief)
            continue;
        local isSB = bg.getID().find("background.pale_sb_") == 0;
        local empty = false;
        try
        {
            empty = (bg.m.Description == null || bg.m.Description == "" || bg.m.RawDescription == null || bg.m.RawDescription == "");
        }
        catch (e)
        {
            empty = true;
        }
        if (!empty && bro.getFlags().getAsInt("PaleLoreVer") >= this.UndeadLoreVersion && (!isSB || bro.getFlags().has("PaleSBLoreOrigin")))
            continue;
        try
        {
            this.rebuildUndeadDescription(bg);
        }
        catch (e)
        {
            ::logError("[PaleSovereign] 重写常驻亡灵说明: " + e);
        }
    }
};
