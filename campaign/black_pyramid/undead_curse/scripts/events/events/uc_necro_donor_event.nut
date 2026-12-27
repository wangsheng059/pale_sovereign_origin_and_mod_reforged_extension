// «Добровольный донор»: флагеллянт предлагает некросаванту свою кровь «во искупление».
this.uc_necro_donor_event <- this.inherit("scripts/events/event", {
	m = { Necro = null, Donor = null },
	function create()
	{
		this.m.ID = "event.uc_necro_donor";
		this.m.Title = ::UndeadCurse.L("A Willing Donor", "Добровольный донор", "自愿献血者");
		this.m.Cooldown = 60.0 * ::World.getTime().SecondsPerDay;

		this.m.Screens.push({
			ID = "A",
			Text = ::UndeadCurse.L("[img]gfx/ui/events/event_26.png[/img]{%donor% walks up to %necro% by the fire, rolls up his sleeve and holds out an arm criss-crossed with scars from the scourge.\n\n“Drink,” he says. “My blood flows every day for atonement anyway. Let it be of some use for once.”\n\n%necro% looks at the arm. Then at you. In his eyes there is hunger and courtesy — and the hunger is winning.}", "[img]gfx/ui/events/event_26.png[/img]{%donor% подходит к %necro% у костра, закатывает рукав и протягивает руку — испещрённую шрамами от плети.\n\n«Пей, — говорит он. — Моя кровь и так льётся каждый день во искупление. Пусть хоть раз прольётся с пользой».\n\n%necro% смотрит на руку. Потом на тебя. В его глазах — голод и вежливость, но голод побеждает.}", "[img]gfx/ui/events/event_26.png[/img]{%donor%走到篝火旁的%necro%面前，卷起袖子，伸出布满鞭痕的手臂。\n\n“喝吧，”他说，“反正我每天都要流血赎罪，不如偶尔让这些血派上点用场。”\n\n%necro%看了看那条手臂，又看向你。他眼中既有饥渴，也有礼貌——但饥渴正占上风。}"),
			Image = "", List = [], Characters = [],
			Options = [
				{ Text = ::UndeadCurse.L("“If he's offering, drink. But in moderation.”", "«Раз предлагает — пей. Но в меру».", "“既然他主动献血，那就喝吧，但要适量。”"), function getResult( _event ) { return "Accept"; } },
				{ Text = ::UndeadCurse.L("“Don't. Roll your sleeve back down.”", "«Не надо. Опусти рукав».", "“别喝。把袖子放下来。”"), function getResult( _event ) { return "Refuse"; } }
			],
			function start( _event )
			{
				this.Characters.push(_event.m.Donor.getImagePath());
				this.Characters.push(_event.m.Necro.getImagePath());
			}
		});

		this.m.Screens.push({
			ID = "Accept",
			Text = ::UndeadCurse.L("[img]gfx/ui/events/event_26.png[/img]{%necro% drinks — carefully, almost reverently, and pulls away on his own, sooner than anyone expected. %donor% turns pale, sways and smiles the blissful smile of a martyr.\n\nFor several days afterward, %necro% doesn't reach for the medicine chest.}", "[img]gfx/ui/events/event_26.png[/img]{%necro% пьёт — осторожно, почти благоговейно, и отрывается сам, раньше, чем этого ожидали. %donor% бледнеет, шатается и улыбается блаженной улыбкой мученика.\n\nНесколько дней после этого %necro% не тянется к ящику с медикаментами.}", "[img]gfx/ui/events/event_26.png[/img]{%necro%小心翼翼地喝着，几乎带着虔敬，随后主动松开，远比所有人预想的更早。%donor%脸色苍白，身体摇晃，却露出殉道者般幸福的微笑。\n\n此后的几天里，%necro%都没有再去拿药箱里的药。}"),
			Image = "", List = [], Characters = [],
			Options = [{ Text = ::UndeadCurse.L("We're a strange family.", "Странная у нас семья.", "我们真是个奇怪的大家庭。"), function getResult( _event ) { return 0; } }],
			function start( _event )
			{
				local donor = _event.m.Donor;
				donor.setHitpoints(::Math.max(1, donor.getHitpoints() - 15));
				this.List.push({ id = 10, icon = "ui/icons/days_wounded.png", text = donor.getName() + ::UndeadCurse.L(" loses [color=", " теряет [color=", "失去[color=") + ::Const.UI.Color.NegativeValue + ::UndeadCurse.L("]15[/color] hitpoints", "]15[/color] здоровья", "]15[/color]点生命值") });
				donor.improveMood(1.5, ::UndeadCurse.L("Shed blood for atonement", "Пролил кровь во искупление", "流血赎罪"));
				this.List.push(::UndeadCurse.moodLine(donor));
				_event.m.Necro.getFlags().set(::UndeadCurse.Const.FlagStabilizedUntil, ::World.getTime().Days + 3);
				this.List.push({ id = 11, icon = "ui/icons/asset_medicine.png", text = _event.m.Necro.getName() + ::UndeadCurse.L(" needs no medicine for Thirst for 3 days", " 3 дня не тратит медикаменты на Жажду", "的饥渴状态在接下来3天内不消耗药物") });
			}
		});

		this.m.Screens.push({
			ID = "Refuse",
			Text = ::UndeadCurse.L("[img]gfx/ui/events/event_26.png[/img]{%donor% slowly rolls his sleeve back down. He takes the refusal as a personal insult: his sacrifice has been rejected. All evening he flogs himself with redoubled zeal.}", "[img]gfx/ui/events/event_26.png[/img]{%donor% медленно опускает рукав. Он воспринимает отказ как личное оскорбление: его жертву отвергли. Весь вечер он хлещет себя плетью с двойным усердием.}", "[img]gfx/ui/events/event_26.png[/img]{%donor%慢慢放下袖子。他把拒绝视为对自己的侮辱：他的牺牲被拒绝了。整个晚上，他都以加倍的热忱鞭打自己。}"),
			Image = "", List = [], Characters = [],
			Options = [{ Text = ::UndeadCurse.L("His business.", "Его дело.", "那是他自己的事。"), function getResult( _event ) { return 0; } }],
			function start( _event )
			{
				local donor = _event.m.Donor;
				donor.worsenMood(1.0, ::UndeadCurse.L("His sacrifice was rejected", "Его жертву отвергли", "他的牺牲遭到拒绝"));
				this.List.push(::UndeadCurse.moodLine(donor));
				local injury = null;
				try { injury = donor.addInjury(::Const.Injury.Flagellation); } catch (err) {}
				if (injury != null)
					this.List.push({ id = 11, icon = injury.getIcon(), text = donor.getName() + ::UndeadCurse.L(" suffers ", " получает ", "受到伤害：") + injury.getNameOnly() });
				else
				{
					donor.setHitpoints(::Math.max(1, donor.getHitpoints() - 10));
					this.List.push({ id = 11, icon = "ui/icons/days_wounded.png", text = donor.getName() + ::UndeadCurse.L(" loses [color=", " теряет [color=", "失去[color=") + ::Const.UI.Color.NegativeValue + ::UndeadCurse.L("]10[/color] hitpoints", "]10[/color] здоровья", "]10[/color]点生命值") });
				}
			}

		});
	}

	function onUpdateScore()
	{
		this.m.Score = 0;
		local necro = ::UndeadCurse.getFormBros("uc_form_necrosavant_effect");
		local donors = ::UndeadCurse.getBrosWithBackground(["background.flagellant"]);
		if (necro.len() == 0 || donors.len() == 0) return;
		this.m.Necro = ::MSU.Array.rand(necro);
		this.m.Donor = ::MSU.Array.rand(donors);
		this.m.Score = 6;
	}
	function onPrepare() { if (this.m.Necro == null) this.onUpdateScore(); }
	function onPrepareVariables( _vars )
	{
		_vars.push(["necro", this.m.Necro.getName()]);
		_vars.push(["donor", this.m.Donor.getName()]);
	}
	function onClear() { this.m.Necro = null; this.m.Donor = null; }
});
