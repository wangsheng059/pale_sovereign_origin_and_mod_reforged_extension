// Zero-friendly-fire AoE geometry, expected skill damage, kill-equivalent EV, Step-and-Reap, Decapitate, and Knock Out.
local A = ::BGP.Autopilot;
local F = A.Frontline;

foreach (_k, _v in {
    // =========================================================================
    // Gen 35: Zero-Friendly-Fire AoE Geometry, Step-and-Reap, Precision Decapitate & Mace Stun Discipline
    // =========================================================================

    // Return the exact engine-verified list of tiles hit by melee AoE skills from _origin aiming at _targetTile.
    // Verified against live Battle Brothers tactical execution:
    //   - Dist-1 3-tile arcs (shatter, swing, rf_cleaving_swing, sweep, tail_slam, ghost_swing, censer_castigate, dist-1 reap):
    //       dir d0 = origin.getDirectionTo(target), hits d0, (d0+5)%6, (d0+4)%6 (counterclockwise).
    //   - Dist-2 reap:
    //       12-tile clockwise dist-2 ring where ring[2*d] = origin->d->d and ring[2*d+1] = origin->d->(d+1)%6;
    //       targeting ring[k] hits ring[k], ring[(k+11)%12], ring[(k+10)%12] (counterclockwise).
    //   - Line split (split, rf_cleaving_split, split_axe, ignite_firelance, excalibur_split):
    //       targetTile + (_lineLen - 1) sequential steps along dir = origin.getDirectionTo(target).
    //   - 360-degree swings (thresh, round_swing, tail_slam_big):
    //       all 6 adjacent tiles around _origin.
    function getAoEAffectedTiles( _origin, _targetTile, _skillID, _maxLevelDiff = 1, _lineLen = 2 )
    {
        local out = [];
        if (_origin == null || _targetTile == null)
            return out;

        if (_skillID == "actives.thresh" || _skillID == "actives.round_swing" || _skillID == "actives.tail_slam_big")
        {
            for (local d = 0; d < 6; ++d)
            {
                if (!_origin.hasNextTile(d)) continue;
                local t = _origin.getNextTile(d);
                if (::Math.abs(t.Level - _origin.Level) <= _maxLevelDiff)
                    out.push(t);
            }
            return out;
        }

        if (_skillID == "actives.split" || _skillID == "actives.rf_cleaving_split"
            || _skillID == "actives.split_axe" || _skillID == "actives.ignite_firelance"
            || _skillID == "actives.tail_slam_split" || _skillID == "actives.uproot"
            || _skillID == "actives.ghost_split" || _skillID == "actives.excalibur_split")
        {
            local dir = _origin.getDirectionTo(_targetTile);
            local cur = _targetTile;
            local steps = ::Math.max(2, _lineLen);
            for (local i = 0; i < steps; ++i)
            {
                if (cur == null) break;
                if (::Math.abs(cur.Level - _origin.Level) <= _maxLevelDiff)
                    out.push(cur);
                if (i + 1 < steps && cur.hasNextTile(dir))
                    cur = cur.getNextTile(dir);
                else
                    break;
            }
            return out;
        }

        local dist = _origin.getDistanceTo(_targetTile);
        if (_skillID == "actives.reap" && dist == 2)
        {
            local ring2 = array(12, null);
            local hitIdx = -1;
            for (local d = 0; d < 6; ++d)
            {
                if (!_origin.hasNextTile(d)) continue;
                local mid = _origin.getNextTile(d);
                if (mid.hasNextTile(d))
                {
                    local c = mid.getNextTile(d);
                    ring2[2 * d] = c;
                    if (c.ID == _targetTile.ID) hitIdx = 2 * d;
                }
                local dn = (d + 1) % 6;
                if (mid.hasNextTile(dn))
                {
                    local e = mid.getNextTile(dn);
                    ring2[2 * d + 1] = e;
                    if (e.ID == _targetTile.ID) hitIdx = 2 * d + 1;
                }
            }
            if (hitIdx >= 0)
            {
                foreach (off in [0, 11, 10])
                {
                    local t = ring2[(hitIdx + off) % 12];
                    if (t != null && ::Math.abs(t.Level - _origin.Level) <= _maxLevelDiff)
                        out.push(t);
                }
            }
            return out;
        }

        // Default: dist-1 3-tile counterclockwise arc (reap at dist 1, shatter, swing, rf_cleaving_swing, sweep, censer_castigate, etc.)
        if (dist == 1)
        {
            local d0 = _origin.getDirectionTo(_targetTile);
            foreach (off in [0, 5, 4])
            {
                local dir = (d0 + off) % 6;
                if (!_origin.hasNextTile(dir)) continue;
                local t = _origin.getNextTile(dir);
                if (::Math.abs(t.Level - _origin.Level) <= _maxLevelDiff)
                    out.push(t);
            }
        }
        return out;
    },

    // Evaluate enemy melee AoE exposure on a candidate Reach-2 tile (aligned 1:1 with Rust policy.rs):
    //   1) Collinear 2-tile Split ray behind an engaged ally (+52) or open hex (+20)
    //   2) 2-tile Reap arc hitting _tile + >=1 other ally (+34)
    //   3) Unengaged enemy (>=8 AP) 1-step 2H Swing/Shatter/Thresh/Round Swing hitting _tile + >=1 other ally (+22)
    function evaluateEnemyAoEReach2Risk( _actor, _tile, _info )
    {
        if (_actor == null || _tile == null || _info == null || !("Enemies" in _info) || _info.Enemies == null)
            return 0.0;
        local myID = _actor.getID();
        local risk = 0.0;
        foreach (foe in _info.Enemies)
        {
            if (foe == null || ::MSU.isNull(foe) || !foe.isAlive() || foe.isDying() || !foe.isPlacedOnMap()) continue;
            if (foe.getMoraleState() == ::Const.MoraleState.Fleeing || foe.getCurrentProperties().IsStunned) continue;
            local ft = foe.getTile();
            if (ft == null) continue;
            local d = ft.getDistanceTo(_tile);
            if (d > 2) continue;
            local fSk = foe.getSkills();

            // (1) 2-tile line Split ray
            if (d == 2 && (fSk.hasSkill("actives.split") || fSk.hasSkill("actives.rf_cleaving_split")
                || fSk.hasSkill("actives.split_axe") || fSk.hasSkill("actives.ignite_firelance")
                || fSk.hasSkill("actives.excalibur_split")))
            {
                for (local d0 = 0; d0 < 6; ++d0)
                {
                    if (!ft.hasNextTile(d0)) continue;
                    local mid = ft.getNextTile(d0);
                    if (::Math.abs(mid.Level - ft.Level) > 1 || !mid.hasNextTile(d0)) continue;
                    local t2 = mid.getNextTile(d0);
                    if (t2.ID == _tile.ID && ::Math.abs(t2.Level - ft.Level) <= 1)
                    {
                        if (mid.IsOccupiedByActor && mid.getEntity() != null && !::MSU.isNull(mid.getEntity())
                            && mid.getEntity().isAlliedWith(_actor) && mid.getEntity().getID() != myID)
                            risk += 52.0;
                        else if (mid.IsEmpty)
                            risk += 20.0;
                        break;
                    }
                }
            }

            // (2) 2-tile Reap multi-ally arc
            if (d == 2 && fSk.hasSkill("actives.reap") && ::Math.abs(_tile.Level - ft.Level) <= 1)
            {
                local reapHit = false;
                local aims = [_tile];
                if ("Brothers" in _info)
                {
                    foreach (bro in _info.Brothers)
                    {
                        if (bro == null || ::MSU.isNull(bro) || !bro.isAlive() || !bro.isPlacedOnMap() || bro.getID() == myID) continue;
                        local bt = bro.getTile();
                        if (bt != null && ft.getDistanceTo(bt) == 2)
                            aims.push(bt);
                    }
                }
                foreach (aimT in aims)
                {
                    local rTiles = this.getAoEAffectedTiles(ft, aimT, "actives.reap", 1, 2);
                    local hitsMe = false;
                    local hitsAlly = false;
                    foreach (rt in rTiles)
                    {
                        if (rt.ID == _tile.ID) hitsMe = true;
                        else if (rt.IsOccupiedByActor && rt.getEntity() != null && !::MSU.isNull(rt.getEntity())
                            && rt.getEntity().isAlliedWith(_actor) && rt.getEntity().getID() != myID)
                            hitsAlly = true;
                    }
                    if (hitsMe && hitsAlly)
                    {
                        reapHit = true;
                        break;
                    }
                }
                if (reapHit)
                    risk += 34.0;
            }

            // (3) Unengaged 1-step 2H Swing/Shatter/Round Swing/Thresh hitting _tile + >=1 other ally
            if (d == 2 && !foe.getCurrentProperties().IsRooted && foe.getActionPointsMax() >= 8
                && ft.getZoneOfControlCountOtherThan(foe.getAlliedFactions()) == 0)
            {
                local has360 = fSk.hasSkill("actives.thresh") || fSk.hasSkill("actives.round_swing");
                local hasArc = fSk.hasSkill("actives.swing") || fSk.hasSkill("actives.rf_cleaving_swing")
                    || fSk.hasSkill("actives.shatter") || fSk.hasSkill("actives.sweep");
                if (has360 || hasArc)
                {
                    local stepHit = false;
                    for (local ds = 0; ds < 6 && !stepHit; ++ds)
                    {
                        if (!ft.hasNextTile(ds)) continue;
                        local st = ft.getNextTile(ds);
                        if (!st.IsEmpty || ::Math.abs(st.Level - ft.Level) > 1) continue;
                        if (st.getDistanceTo(_tile) != 1 || ::Math.abs(st.Level - _tile.Level) > 1) continue;
                        for (local da = 0; da < 6; ++da)
                        {
                            if (!st.hasNextTile(da)) continue;
                            local nb = st.getNextTile(da);
                            if (nb.ID == _tile.ID || ::Math.abs(nb.Level - st.Level) > 1) continue;
                            if (!nb.IsOccupiedByActor || nb.getEntity() == null || ::MSU.isNull(nb.getEntity())) continue;
                            local occ = nb.getEntity();
                            if (!occ.isAlive() || !occ.isAlliedWith(_actor) || occ.getID() == myID) continue;
                            if (has360)
                            {
                                stepHit = true;
                                break;
                            }
                            foreach (arcAim in [_tile, nb])
                            {
                                local aTiles = this.getAoEAffectedTiles(st, arcAim, "actives.swing", 1, 2);
                                local h1 = false, h2 = false;
                                foreach (at in aTiles)
                                {
                                    if (at.ID == _tile.ID) h1 = true;
                                    if (at.ID == nb.ID) h2 = true;
                                }
                                if (h1 && h2)
                                {
                                    stepHit = true;
                                    break;
                                }
                            }
                            if (stepHit) break;
                        }
                    }
                    if (stepHit)
                        risk += 22.0;
                }
            }
        }
        return ::Math.minf(85.0, risk);
    },

    // Enumerate all candidate aim tiles in range around _origin for an AoE skill (including empty tiles for clean friendly-fire shift aiming).
    function collectAoEAimTiles( _origin, _skill )
    {
        local out = [];
        if (_origin == null || _skill == null)
            return out;
        local minR = _skill.getMinRange();
        local maxR = _skill.getMaxRange();
        local seen = {};
        for (local d = 0; d < 6; ++d)
        {
            if (!_origin.hasNextTile(d)) continue;
            local t1 = _origin.getNextTile(d);
            if (minR <= 1 && maxR >= 1 && !(t1.ID in seen))
            {
                seen[t1.ID] <- true;
                out.push(t1);
            }
            if (maxR >= 2)
            {
                foreach (d2 in [d, (d + 1) % 6])
                {
                    if (!t1.hasNextTile(d2)) continue;
                    local t2 = t1.getNextTile(d2);
                    if (_origin.getDistanceTo(t2) == 2 && !(t2.ID in seen))
                    {
                        seen[t2.ID] <- true;
                        out.push(t2);
                    }
                }
            }
        }
        return out;
    },

    // Compute exact part-aware mathematical expected damage for _skill against _target from _originTile:
    //   - Uses live hit chance P(hit) (with elevation delta when evaluating stepped origins)
    //   - Uses live headshot probability p_head & headshot crit mult (respecting Steel Brow / IsImmuneToCriticals / IsHeadless)
    //   - Evaluates Body and Head hits separately against live Head Armor vs Body Armor (plus Battle Forged / Nimble)
    //   - Discounts armor chipping on a thick secondary armor bar (e.g. 300 helm when body armor is already broken)
    //   - Models Head vs Body Temporary Injury value on living targets (crossing live light 25% / heavy 50% injury thresholds,
    //     respecting Crippling Strikes & target injury resistance, weighting severe head trauma higher than body injuries!)
    //   - Models 2H Axe actives.split_man exact 100% primary-part + 50% secondary-part split damage!
    function computeSkillExpectedDamage( _actor, _skill, _target, _originTile = null, _armorScale = 1.0 )
    {
        local hit = 55;
        try {
            hit = _skill.getHitchance(_target);
            if (_originTile != null && _originTile.ID != _actor.getTile().ID)
            {
                local tt = _target.getTile();
                local curLvlDiff = _actor.getTile().Level - tt.Level;
                local newLvlDiff = _originTile.Level - tt.Level;
                hit = ::Math.max(5, ::Math.min(95, hit + (newLvlDiff - curLvlDiff) * 10));
            }
        } catch (e) {}
        local hitF = hit * 0.01;

        local hp = ::Math.maxf(1.0, _target.getHitpoints().tofloat());
        local maxHP = ::Math.maxf(hp, _target.getHitpointsMax().tofloat());
        local bodyArm = _target.getArmor(::Const.BodyPart.Body).tofloat()*_armorScale;
        local headArm = _target.getArmor(::Const.BodyPart.Head).tofloat()*_armorScale;

        local usedExact = false;
        local onHitRawHP = 0.0;
        local onHitHP = 0.0;
        local onHitArm = 0.0;
        local onHitVal = 0.0;
        local pKill = 0.0;

        try {
            local p = _actor.getSkills().buildPropertiesForUse(_skill, _target);
            local tp = _target.getCurrentProperties();
            local regDmg = (p.DamageRegularMin + p.DamageRegularMax) * 0.5 * p.DamageRegularMult * p.DamageTotalMult;
            if (regDmg > 0.01)
            {
                local armDmgRaw = regDmg * p.DamageArmorMult;
                local skillDir = 0.0;
                try { skillDir = _skill.m.DirectDamageMult; } catch (e2) {}
                local dirMult = ::Math.maxf(0.0, ::Math.minf(1.0, (skillDir + p.DamageDirectAdd) * p.DamageDirectMult));

                local canHeadshot = !tp.IsImmuneToHeadshots;
                try { if (_target.m.IsHeadless) canHeadshot = false; } catch (e2) {}
                local headP = canHeadshot ? ::Math.maxf(0.0, ::Math.minf(1.0, p.getHitchance(::Const.BodyPart.Head) * 0.01)) : 0.0;
                local bodyP = 1.0 - headP;
                local headMult = tp.IsImmuneToCriticals ? 1.0 : p.DamageAgainstMult[::Const.BodyPart.Head];
                local bodyMult = p.DamageAgainstMult[::Const.BodyPart.Body];

                local styleRecv = _skill.isRanged() ? tp.DamageReceivedRangedMult : tp.DamageReceivedMeleeMult;
                local armRecv = tp.DamageReceivedArmorMult * tp.DamageReceivedTotalMult * styleRecv;
                local hpRecv = tp.DamageReceivedRegularMult * tp.DamageReceivedTotalMult * styleRecv;
                local dirRecv = tp.DamageReceivedDirectMult;
                local tSkills = _target.getSkills();
                if (tSkills.hasSkill("perk.battle_forged"))
                    armRecv *= ::Math.maxf(0.10, 1.0 - 0.0005 * (bodyArm + headArm));
                if (_skill.isAttack() && _skill.isUsingHitchance() && _actor.getID()!=_target.getID())
                {
                    local defense=A.defenseFactors(tSkills);
                    hpRecv*=defense.HP;
                    armRecv*=defense.Wear;
                }

                // Temporary injury thresholds (respecting Crippling Strikes & target injury resistance; undead are immune).
                local canInjure = false;
                local lightInjThr = maxHP * 0.25;
                local heavyInjThr = maxHP * 0.50;
                try {
                    canInjure = tp.IsAffectedByInjuries;
                    if (canInjure)
                    {
                        local injMult = p.ThresholdToInflictInjuryMult * tp.ThresholdToReceiveInjuryMult;
                        lightInjThr = ::Math.maxf(10.0, maxHP * 0.25 * injMult);
                        heavyInjThr = ::Math.maxf(20.0, maxHP * 0.50 * injMult);
                    }
                } catch (e2) { canInjure = false; }

                // Helper: evaluate hitting one body part with live armor _partArm vs opposite bar _otherArm.
                local channels="Elemental" in ::getroottable() && ::Elemental.enabled();
                local resistance=channels ? ::Elemental.sheet(_target) : null;
                local function evalPart( _partArm, _otherArm, _partMult, _scale, _isHead ) {
                    local r = regDmg * _scale;
                    local aRaw = armDmgRaw * _scale * armRecv;
                    // Native damage settles whole physical wear before channel wear.
                    local armHit = dirMult>=1.0 ? 0.0 : ::Math.floor(::Math.minf(_partArm,aRaw));
                    local armAfter = ::Math.maxf(0.0, _partArm - armHit);

                    local received=::Math.maxf(0.0,r-tp.DamageRegularReduction)*hpRecv;
                    local pierce=dirMult*dirRecv;
                    local dirHP=::Math.maxf(0.0,received*pierce-0.10*(dirMult>=1.0?0:armAfter));
                    local overflow=(armAfter<=0.01 || dirMult>=1.0) ? ::Math.maxf(0.0,received*::Math.maxf(0.0,1.0-pierce)-armHit) : 0.0;
                    local rawHP=(dirHP+overflow)*_partMult;
                    local effects=0.0;
                    if (channels)
                    {
                        local v=::Elemental.preview(_actor,_target,_skill,rawHP,armHit,_partArm,r,_isHead,resistance,_scale<1.0);
                        rawHP=v.HP; armHit=v.Wear; armAfter=::Math.maxf(0.0,_partArm-armHit);
                        effects=v.Extra+v.Mount*0.45;
                    }
                    local effHP = ::Math.minf(rawHP, hp * 1.05);

                    // Smart armor-strip weight: chipping an intact thick bar (e.g. 300 helm) while the opposite bar
                    // (e.g. 20 body) is already broken/much thinner contributes far less to killing the target!
                    local armW = 0.50;
                    if (armHit > 0.01)
                    {
                        if (_partArm >= _otherArm + 140.0 && armAfter > 60.0)
                            armW = 0.15;
                        else if (_partArm >= _otherArm + 75.0 && _otherArm <= 50.0 && armAfter > 30.0)
                            armW = 0.22;
                        else if (armAfter <= 0.01)
                            armW = 0.60;
                    }

                    // Head vs Body Temporary Injury bonus when target survives the hit:
                    // head trauma (Severe Concussion, Fractured Skull, Brain Damage, Cut Artery) inflicts far harsher combat debuffs
                    // than average body injuries, provided HP damage actually gets past Head Armor!
                    local injBonus = 0.0;
                    if (canInjure && rawHP < hp * 0.95)
                    {
                        if (rawHP >= heavyInjThr)
                            injBonus = _isHead ? 22.0 : 12.0;
                        else if (rawHP >= lightInjThr)
                            injBonus = _isHead ? 11.0 : 6.0;
                    }

                    // Per-part kill probability on hit (1.0 if guaranteed kill, partial ramp if close to lethal roll).
                    local partKillP = 0.0;
                    if (rawHP >= hp * 0.96) partKillP = 1.0;
                    else if (rawHP >= hp * 0.78) partKillP = 0.55;

                    return {
                        RawHP = rawHP,
                        EffHP = effHP,
                        ArmHit = armHit,
                        InjBonus = injBonus,
                        KillP = partKillP,
                        Val = effHP + armHit * armW + injBonus + effects
                    };
                };

                local sid = _skill.getID();
                if (sid == "actives.split_man")
                {
                    // 2H Axe Split Man strikes primary part at 100% and opposite part at 50%!
                    local b1 = evalPart(bodyArm, headArm, bodyMult, 1.0, false);
                    local h2 = evalPart(headArm, bodyArm, headMult, 0.5, true);
                    local h1 = evalPart(headArm, bodyArm, headMult, 1.0, true);
                    local b2 = evalPart(bodyArm, headArm, bodyMult, 0.5, false);
                    local rawIfBody = b1.RawHP + h2.RawHP;
                    local rawIfHead = h1.RawHP + b2.RawHP;
                    local hpIfBody = ::Math.minf(rawIfBody, hp * 1.05);
                    local hpIfHead = ::Math.minf(rawIfHead, hp * 1.05);
                    local injIfBody = rawIfBody >= hp * 0.95 ? 0.0 : (b1.InjBonus + h2.InjBonus * 0.75);
                    local injIfHead = rawIfHead >= hp * 0.95 ? 0.0 : (h1.InjBonus + b2.InjBonus * 0.75);
                    local valIfBody = hpIfBody + (b1.Val - b1.EffHP - b1.InjBonus) + (h2.Val - h2.EffHP - h2.InjBonus) + injIfBody;
                    local valIfHead = hpIfHead + (h1.Val - h1.EffHP - h1.InjBonus) + (b2.Val - b2.EffHP - b2.InjBonus) + injIfHead;
                    local kBody = rawIfBody >= hp * 0.96 ? 1.0 : (rawIfBody >= hp * 0.78 ? 0.55 : 0.0);
                    local kHead = rawIfHead >= hp * 0.96 ? 1.0 : (rawIfHead >= hp * 0.78 ? 0.55 : 0.0);
                    onHitRawHP = bodyP * rawIfBody + headP * rawIfHead;
                    onHitHP = bodyP * hpIfBody + headP * hpIfHead;
                    onHitArm = bodyP * (b1.ArmHit + h2.ArmHit) + headP * (h1.ArmHit + b2.ArmHit);
                    onHitVal = bodyP * valIfBody + headP * valIfHead;
                    pKill = hitF * (bodyP * kBody + headP * kHead);
                }
                else
                {
                    local bRes = evalPart(bodyArm, headArm, bodyMult, 1.0, false);
                    local hRes = evalPart(headArm, bodyArm, headMult, 1.0, true);
                    onHitRawHP = bodyP * bRes.RawHP + headP * hRes.RawHP;
                    onHitHP = bodyP * bRes.EffHP + headP * hRes.EffHP;
                    onHitArm = bodyP * bRes.ArmHit + headP * hRes.ArmHit;
                    onHitVal = bodyP * bRes.Val + headP * hRes.Val;
                    pKill = hitF * (bodyP * bRes.KillP + headP * hRes.KillP);
                }
                usedExact = true;
            }
        } catch (e) { usedExact = false; }

        if (!usedExact)
        {
            local expHP = 25.0, expArm = 20.0, channelValue=0.0;
            try {
                local dmg = _skill.getExpectedDamage(_target);
                expHP = dmg.HitpointDamage + dmg.DirectDamage;
                expArm = dmg.ArmorDamage;
            } catch (e) {}
            if ("Elemental" in ::getroottable() && ::Elemental.enabled())
            {
                local v=::Elemental.scoreBlow(_actor,_target,_skill,expHP,expArm);
                expHP=v.HP;expArm=v.Wear;channelValue=v.Extra+0.45*v.Mount;
            }
            onHitRawHP = expHP;
            onHitHP = ::Math.minf(expHP, hp * 1.05);
            onHitArm = ::Math.minf(expArm, bodyArm + headArm);
            onHitVal = onHitHP + onHitArm * 0.50 + channelValue;
            pKill = hitF * (onHitRawHP >= hp * 0.96 ? 1.0 : (onHitRawHP >= hp * 0.78 ? 0.55 : 0.0));
        }

        return {
            Hit = hit,
            HitF = hitF,
            OnHitRawHP = onHitRawHP,
            OnHitHP = onHitHP,
            OnHitArm = onHitArm,
            OnHitVal = onHitVal,
            PKill = pKill,
            ExpHP = hitF * onHitHP,
            ExpArm = hitF * onHitArm,
            ExpVal = hitF * onHitVal
        };
    },

    // Equivalent tactical damage value of actually killing _foe this swing:
    // accounts for board/action removal, living-army Morale Cascade checks on nearby enemies,
    // unacted-turn denial, Berserk / Killing Frenzy tempo, and Mentor-breach / high-priority threat removal.
    // Gen 36 Slot-Denial / Crippled-Blocker Preservation:
    // Estimate the net defensive penalty of killing an adjacent weakened/crippled enemy _foe whose vacated tile
    // can immediately be stepped into by a much stronger mobile enemy behind it ("releasing a tiger into the slot").
    // Continuous penalty (never an absolute veto): strongest vs morale-immune Undead & unacted heavy replacements;
    // offset by Berserk tempo, living morale cascades, or high-priority targets (casters/champions/berserkers/Mentor breachers).
    function computeReplacementThreatPenalty( _actor, _foe, _info = null )
    {
        if (_actor == null || _foe == null || ::MSU.isNull(_actor) || ::MSU.isNull(_foe))
            return 0.0;
        local myTile = _actor.getTile();
        local ft = _foe.getTile();
        if (myTile == null || ft == null || myTile.getDistanceTo(ft) != 1 || ::Math.abs(myTile.Level - ft.Level) > 1)
            return 0.0;

        // Only applies when our actor is under real frontline pressure (surrounded or damaged armor/HP).
        local myZoc = myTile.getZoneOfControlCountOtherThan(_actor.getAlliedFactions());
        local myArmMax = _actor.getArmorMax(::Const.BodyPart.Body);
        local myDamaged = _actor.getHitpointsPct() <= 0.72 || (myArmMax >= 60 && _actor.getArmor(::Const.BodyPart.Body) <= myArmMax * 0.50);
        if (myZoc < 2 && !myDamaged)
            return 0.0;

        // Never protect priority enemy casters, Berserkers, Champions, or anyone threatening Mentor!
        local fs = _foe.getSkills();
        if (fs.hasSkill("racial.champion") || fs.hasSkill("actives.raise_undead")
            || fs.hasSkill("actives.horror") || fs.hasSkill("actives.miasma")
            || fs.hasSkill("effects.berserker_rage") || _foe.ClassName == "orc_berserker")
            return 0.0;
        local enemies = (_info != null && "Enemies" in _info) ? _info.Enemies : this.collectEnemies(_actor, null);
        if (enemies.len() <= 2)
            return 0.0;
        // Gen 37: Never preserve zombie blockers while an Enemy Necromancer is alive (Necromancer possesses them and stalls our push!).
        foreach (eChk in enemies)
        {
            if (eChk != null && !::MSU.isNull(eChk) && eChk.getSkills().hasSkill("actives.raise_undead"))
                return 0.0;
        }

        // Compute current offensive threat of the occupying enemy _foe (heavily discounted by injuries, Dazed, exhaustion, or already having acted!).
        local stFoe = this.enemyLiveStats(_foe);
        local foeHit = this.enemyEffectiveHitOn(_foe, _actor);
        local foeDmgMult = 1.0;
        try { foeDmgMult = _foe.getCurrentProperties().DamageTotalMult; } catch (e) { foeDmgMult = 1.0; }
        local injCount = 0;
        try {
            foreach (sk in fs.m.Skills)
                if (sk != null && sk.isType(::Const.SkillType.TemporaryInjury)) ++injCount;
        } catch (e) {}
        local foeThreat = foeHit * foeDmgMult;
        local foeWep = _foe.getMainhandItem();
        if (foeWep != null && foeWep.isItemType(::Const.Items.ItemType.TwoHanded) && foeWep.isItemType(::Const.Items.ItemType.MeleeWeapon))
            foeThreat *= 1.28;
        if (fs.hasSkill("effects.dazed") || fs.hasSkill("effects.overwhelmed"))
            foeThreat *= 0.65;
        if (injCount >= 2) foeThreat *= 0.58;
        else if (injCount == 1) foeThreat *= 0.76;
        if (stFoe.IsExhausted) foeThreat *= 0.78;
        if (stFoe.TurnDone) foeThreat *= 0.58; // Already acted this round -> keeping alive costs 0 attacks this round!
        if (_foe.getMoraleState() == ::Const.MoraleState.Breaking) foeThreat *= 0.65;

        // Scan mobile/unengaged enemies within 1-2 tiles of _foe's tile who can step into ft if _foe dies!
        local bestRepThreat = 0.0;
        local bestRepUnacted = false;
        foreach (y in enemies)
        {
            if (y == null || ::MSU.isNull(y) || y.getID() == _foe.getID()) continue;
            if (!this.isDangerousMeleeEnemy(y)) continue;
            local yt = y.getTile();
            if (yt == null) continue;
            // Skip enemies already adjacent to _actor (they are already hitting us!).
            if (myTile.getDistanceTo(yt) <= 1) continue;
            local dToSlot = ft.getDistanceTo(yt);
            if (dToSlot > 2 || ::Math.abs(yt.Level - ft.Level) > 1) continue;
            // Replacement must be free of ZoC to step cleanly into ft.
            if (yt.getZoneOfControlCountOtherThan(y.getAlliedFactions()) > 0) continue;
            local stY = this.enemyLiveStats(y);
            local yHit = this.enemyEffectiveHitOn(y, _actor, ft);
            local yDmgMult = 1.0;
            try { yDmgMult = y.getCurrentProperties().DamageTotalMult; } catch (e) { yDmgMult = 1.0; }
            local yThreat = yHit * yDmgMult;
            local yWep = y.getMainhandItem();
            if (yWep != null && yWep.isItemType(::Const.Items.ItemType.TwoHanded) && yWep.isItemType(::Const.Items.ItemType.MeleeWeapon))
                yThreat *= 1.32;
            local ys = y.getSkills();
            if (ys.hasSkill("racial.champion")) yThreat *= 1.35;
            if (ys.hasSkill("effects.berserker_rage") || y.ClassName == "orc_berserker") yThreat *= 1.40;
            if (stY.CanActThisRound) yThreat *= 1.25;
            if (yThreat > bestRepThreat)
            {
                bestRepThreat = yThreat;
                bestRepUnacted = stY.CanActThisRound;
            }
        }

        if (bestRepThreat < foeThreat * 1.55 || (bestRepThreat - foeThreat) < 22.0)
            return 0.0;

        local delta = bestRepThreat - foeThreat;
        local pen = ::Math.minf(36.0, delta * 0.42);
        if (bestRepUnacted && stFoe.TurnDone)
            pen *= 1.30; // Killing an already-acted cripple hands an unacted heavy hitter a FREE swing THIS round!
        // Against morale-immune Undead, killing the blocker gives 0 morale cascade; against living enemies, scale down slightly to respect morale checks.
        if (!_foe.getFlags().has("undead"))
            pen *= 0.58;
        // Berserk killers can turn a kill into +4 AP for shield/retreat/counter-swing.
        if (_actor.getSkills().hasSkill("perk.berserk"))
            pen *= 0.45;
        // Gen 39/40 Regime scaling: disable slot-denial in CRUSHING (blitz finish!), reinforce in PRESSURE, soften in FAVORABLE.
        if (_info != null && ("IsCrushing" in _info) && _info.IsCrushing)
            return 0.0;
        if (_info != null && ("IsPressure" in _info) && _info.IsPressure)
            pen *= 1.20;
        else if (_info != null && ("IsFavorable" in _info) && _info.IsFavorable)
            pen *= 0.50;
        return ::Math.minf(44.0, pen);
    },

    function computeKillEquivalentValue( _actor, _foe, _info = null )
    {
        if (_foe == null || ::MSU.isNull(_foe) || _foe.getMoraleState() == ::Const.MoraleState.Fleeing)
            return 0.0;

        local val = 32.0; // Base board removal & action-economy gain.

        // Living-army Morale Cascade: killing a non-undead enemy triggers morale drops on nearby living enemies!
        if (!_foe.getFlags().has("undead"))
        {
            val += 14.0;
            if (_info != null && "Enemies" in _info)
            {
                local ft = _foe.isPlacedOnMap() ? _foe.getTile() : null;
                local nearLiving = 0;
                if (ft != null)
                {
                    foreach (e in _info.Enemies)
                    {
                        if (!this.isLivePlacedActor(e) || e.getID() == _foe.getID() || e.getMoraleState() == ::Const.MoraleState.Fleeing) continue;
                        local et = e.getTile();
                        if (et != null && !e.getFlags().has("undead") && ft.getDistanceTo(et) <= 4)
                            ++nearLiving;
                    }
                }
                val += ::Math.min(3, nearLiving) * 4.0;
            }
        }

        // Turn-order action denial: killing an enemy BEFORE they act this round saves immediate incoming attacks.
        local st = this.enemyLiveStats(_foe);
        if (st.CanActThisRound)
            val += (st.TurnsUntil <= 3 ? 15.0 : 10.0);

        // Attacker on-kill tempo perks (Berserk +4 AP, Killing Frenzy +25% dmg).
        local aSk = _actor.getSkills();
        if (aSk.hasSkill("perk.berserk")) val += 16.0;
        if (aSk.hasSkill("perk.killing_frenzy") && !aSk.hasSkill("effects.killing_frenzy")) val += 8.0;

        // Threat & Mentor-breach multiplier.
        local fs = _foe.getSkills();
        local isHigh = fs.hasSkill("racial.champion") || fs.hasSkill("actives.raise_undead")
            || fs.hasSkill("actives.horror") || fs.hasSkill("actives.miasma")
            || fs.hasSkill("effects.berserker_rage") || _foe.ClassName == "orc_berserker";
        if (!isHigh && _info != null && "Brothers" in _info)
        {
            local ft = _foe.isPlacedOnMap() ? _foe.getTile() : null;
            if (ft != null)
            {
                foreach (bro in _info.Brothers)
                {
                    if (!this.isLivePlacedActor(bro)) continue;
                    local bt = bro.getTile();
                    if (bt != null && this.isCasterRole(bro) && ft.getDistanceTo(bt) <= 2)
                    {
                        isHigh = true;
                        break;
                    }
                }
            }
        }
        if (isHigh) val *= 1.45;
        // Subtract continuous Slot-Denial replacement penalty if killing a weak/crippled blocker invites a stronger killer into the hex!
        val -= this.computeReplacementThreatPenalty(_actor, _foe, _info);
        return ::Math.maxf(-8.0, val);
    },

    // Evaluate one concrete AoE strike from _originTile aiming at _targetTile.
    // Strictly detects ANY allied unit on affected tiles so friendly fire is cleanly eliminated.
    function evaluateAoEStrike( _actor, _originTile, _targetTile, _skill, _info = null, _lineLen = 2 )
    {
        local maxLvl = 1;
        try { maxLvl = _skill.getMaxLevelDifference(); } catch (e) { maxLvl = 1; }
        local sid = _skill.getID();
        local tiles = this.getAoEAffectedTiles(_originTile, _targetTile, sid, maxLvl, _lineLen);

        local alliesHit = 0;
        local alliesSkipped = 0;
        local allyImmuneArc = (sid == "actives.sweep" || sid == "actives.uproot")
            && (_actor.isAlliedWithPlayer()
                || _actor.getFaction() == ::Const.Faction.Player
                || _actor.getFaction() == ::Const.Faction.PlayerAnimals
                || _actor.getFlags().has("bgp_necro_minion"));
        local activeEnemies = 0;
        local fleeingEnemies = 0;
        local fleeingValue = 0.0;
        local lethalKills = 0;
        local priorityKills = 0;
        local totalExpHP = 0.0;
        local totalExpArm = 0.0;
        local totalEffDmg = 0.0;
        local totalCompVal = 0.0;
        local totalExpKills = 0.0;
        local totalValue = 0.0;
        local hitSum = 0.0;
        local nonDefBuffEnemies = 0;
        local unsafeRiposteHits = 0;
        local hitIDs = {};

        local chiefTile = null;
        if (_info != null && "Brothers" in _info)
        {
            foreach (bro in _info.Brothers)
                if (this.isCasterRole(bro)) { chiefTile = bro.getTile(); break; }
        }

        foreach (t in tiles)
        {
            if (t == null || !t.IsOccupiedByActor) continue;
            local occ = t.getEntity();
            if (occ == null || ::MSU.isNull(occ) || !occ.isAlive() || occ.isDying()) continue;
            if (occ.getID() == _actor.getID()) continue;
            if (occ.isAlliedWith(_actor))
            {
                if (allyImmuneArc)
                    ++alliesSkipped;
                else
                    ++alliesHit;
                continue;
            }
            if (!occ.isAttackable() || occ.isHiddenToPlayer() || !t.IsVisibleForPlayer)
                continue;

            local isFleeing = (occ.getMoraleState() == ::Const.MoraleState.Fleeing);
            if (isFleeing)
            {
                ++fleeingEnemies;
                local edFl = this.computeSkillExpectedDamage(_actor, _skill, occ, _originTile);
                fleeingValue += edFl.ExpVal * 0.60;
                continue;
            }
            ++activeEnemies;
            hitIDs[occ.getID()] <- true;

            // Exact headshot-rate, head/body-armor & head/body-injury weighted expected damage!
            local ed = this.computeSkillExpectedDamage(_actor, _skill, occ, _originTile);
            local killEq = ed.PKill > 0.0 ? this.computeKillEquivalentValue(_actor, occ, _info) : 0.0;
            hitSum += ed.Hit;
            totalExpHP += ed.ExpHP;
            totalExpArm += ed.ExpArm;
            totalEffDmg += ed.ExpVal;
            totalExpKills += ed.PKill;
            totalCompVal += ed.ExpVal + ed.PKill * killEq;

            local os = occ.getSkills();
            if (!os.hasSkill("effects.shieldwall") && !os.hasSkill("effects.riposte"))
                ++nonDefBuffEnemies;

            local kills = (ed.OnHitRawHP >= occ.getHitpoints() * 0.92 && ed.Hit >= 40);
            if (kills)
            {
                ++lethalKills;
                local isUrg = os.hasSkill("racial.champion") || os.hasSkill("actives.raise_undead")
                    || os.hasSkill("actives.horror") || os.hasSkill("actives.miasma")
                    || os.hasSkill("effects.berserker_rage") || occ.ClassName == "orc_berserker"
                    || (chiefTile != null && t.getDistanceTo(chiefTile) <= 2);
                if (isUrg) ++priorityKills;
            }

            // Compute tactical value per enemy hit using focus-target multipliers.
            local baseVal = ed.ExpVal + ed.PKill * killEq * 0.65;
            if (kills) baseVal *= 1.35;
            if (os.hasSkill("effects.riposte"))
            {
                local ripSafeAoE = this.evaluateRiposteAttackSafety(_actor, occ, _skill, _originTile);
                if (!ripSafeAoE.Allow)
                    ++unsafeRiposteHits;
                baseVal *= ripSafeAoE.Mult;
            }
            else if (os.hasSkill("effects.shieldwall") && ed.Hit < 55) baseVal *= 0.55;
            if (os.hasSkill("racial.champion") || os.hasSkill("effects.berserker_rage")
                || os.hasSkill("actives.raise_undead") || os.hasSkill("actives.horror") || os.hasSkill("actives.miasma"))
                baseVal *= 1.35;
            if (chiefTile != null && t.getDistanceTo(chiefTile) <= 2)
                baseVal *= 1.45;
            if (sid == "actives.shatter")
            {
                // Gen 61 (`g61_smart_aoe_skill1`): Guard against Shatter knockback shoving a wounded enemy out of an allied surround!
                local adjOtherAllies = 0;
                for (local dsh = 0; dsh < 6; ++dsh)
                {
                    if (!t.hasNextTile(dsh)) continue;
                    local ntsh = t.getNextTile(dsh);
                    if (ntsh.IsOccupiedByActor && ::Math.abs(ntsh.Level - t.Level) <= 1)
                    {
                        local ash = ntsh.getEntity();
                        if (ash != null && !::MSU.isNull(ash) && ash.isAlive() && ash.isAlliedWith(_actor) && ash.getID() != _actor.getID())
                            ++adjOtherAllies;
                    }
                }
                if (!kills && occ.getHitpointsPct() <= 0.58 && adjOtherAllies >= 2)
                    baseVal *= 0.72;
                else if (!os.hasSkill("effects.staggered") && !occ.getCurrentProperties().IsImmuneToStun)
                    baseVal += 10.0 * ed.HitF;
            }
            totalValue += baseVal;
        }

        local avgHit = activeEnemies > 0 ? (hitSum / activeEnemies) : 0.0;
        if (alliesSkipped > 0)
            totalValue = ::Math.maxf(0.1, totalValue - alliesSkipped * 0.5);

        return {
            AimTile = _targetTile,
            AlliesHit = alliesHit,
            AlliesSkipped = alliesSkipped,
            ActiveEnemies = activeEnemies,
            FleeingEnemies = fleeingEnemies,
            FleeingValue = fleeingValue,
            LethalKills = lethalKills,
            PriorityKills = priorityKills,
            TotalExpHP = totalExpHP,
            TotalExpArm = totalExpArm,
            EffDmg = totalEffDmg,
            CompVal = totalCompVal,
            ExpKills = totalExpKills,
            AvgHit = avgHit,
            NonDefBuffEnemies = nonDefBuffEnemies,
            UnsafeRiposteHits = unsafeRiposteHits,
            TotalValue = totalValue,
            HitIDs = hitIDs
        };
    },

    // Measure the highest AP-normalized mathematical expected damage AND kill+morale competitive value achievable
    // by ANY usable non-AoE primary weapon attack (Skill 1) from _originTile (e.g. overhead_strike, pound, split_man,
    // smite, strike, cleave), ensuring a high-hit Skill-1 finish on a wounded enemy properly competes against AoE!
    function bestSingleTargetMetric( _actor, _originTile, _info, _aoeSkill = null )
    {
        local aoeID = _aoeSkill != null ? _aoeSkill.getID() : null;
        local aoeAP = _aoeSkill != null ? _aoeSkill.getActionPointCost() : 6;

        local primSkills = [];
        foreach (s in _actor.getSkills().m.Skills)
        {
            if (s == null || !s.m.IsActive || !s.m.IsAttack || !s.m.IsTargeted || s.m.IsRanged || !s.m.IsWeaponSkill)
                continue;
            local sid = s.getID();
            if (s.m.IsAOE || sid == aoeID) continue;
            if (sid == "actives.knock_out" || sid == "actives.strike_down"
                || sid == "actives.split_shield" || sid == "actives.disarm"
                || sid == "actives.hook" || sid == "actives.repel" || sid == "actives.knock_back"
                || sid == "actives.rf_hook_shield" || sid == "actives.rf_deep_impact"
                || sid == "actives.decapitate" || sid == "actives.exesword_decapitate"
                || sid == "actives.golem_decapitate" || sid == "actives.lash")
                continue;
            if (s.isHidden() || !s.isUsable()) continue;
            primSkills.push(s);
        }
        if (primSkills.len() == 0)
            return { Skill = null, BestEffDmg = 0.0, BestCompVal = 0.0, BestPKill = 0.0, PrimAP = 6, PrimFat = 15, UrgentKillID = -1, AnyKillID = -1 };

        local chiefTile = null;
        if (_info != null && "Brothers" in _info)
        {
            foreach (bro in _info.Brothers)
                if (this.isCasterRole(bro)) { chiefTile = bro.getTile(); break; }
        }

        local bestSkill = null;
        local bestNormDmg = 0.0;
        local bestNormComp = 0.0;
        local bestPKill = 0.0;
        local bestPrimAP = 6;
        local bestPrimFat = 15;
        local urgentKillID = -1;
        local anyKillID = -1;
        local enemies = (_info != null && "Enemies" in _info) ? _info.Enemies : this.collectEnemies(_actor, null);

        foreach (prim in primSkills)
        {
            local minR = prim.getMinRange();
            local maxR = prim.getMaxRange();
            local pAP = ::Math.max(1, prim.getActionPointCost());
            local pFat = prim.getFatigueCost();
            local apScale = ::Math.maxf(1.0, aoeAP.tofloat() / pAP.tofloat());

            foreach (foe in enemies)
            {
                if (_originTile == null || !this.isLivePlacedActor(foe) || foe.getMoraleState() == ::Const.MoraleState.Fleeing) continue;
                local ft = foe.getTile();
                if (ft == null) continue;
                local d = _originTile.getDistanceTo(ft);
                if (d < minR || d > maxR) continue;
                local ok = false;
                try { ok = prim.isUsableOn(ft, _originTile); } catch (e) { ok = false; }
                if (!ok) continue;

                local ed = this.computeSkillExpectedDamage(_actor, prim, foe, _originTile);
                local killEq = ed.PKill > 0.0 ? this.computeKillEquivalentValue(_actor, foe, _info) : 0.0;
                local normEff = ed.ExpVal * apScale;
                local normComp = (ed.ExpVal + ed.PKill * killEq) * apScale;

                if (normEff > bestNormDmg) bestNormDmg = normEff;
                if (ed.PKill > bestPKill) bestPKill = ed.PKill;
                if (normComp > bestNormComp)
                {
                    bestNormComp = normComp;
                    bestSkill = prim;
                    bestPrimAP = pAP;
                    bestPrimFat = pFat;
                }

                if (ed.OnHitRawHP >= foe.getHitpoints() * 0.95 && ed.Hit >= 48)
                {
                    anyKillID = foe.getID();
                    local fs = foe.getSkills();
                    local st = this.enemyLiveStats(foe);
                    local isUrg = (chiefTile != null && ft.getDistanceTo(chiefTile) <= 2)
                        || fs.hasSkill("racial.champion") || fs.hasSkill("actives.raise_undead")
                        || fs.hasSkill("actives.horror") || fs.hasSkill("actives.miasma")
                        || fs.hasSkill("effects.berserker_rage") || foe.ClassName == "orc_berserker"
                        || (st.CanActThisRound && this.isHeavyMeleeThreat(foe, _actor));
                    if (isUrg) urgentKillID = foe.getID();
                }
            }
        }
        return {
            Skill = bestSkill,
            BestEffDmg = bestNormDmg,
            BestCompVal = bestNormComp,
            BestPKill = bestPKill,
            PrimAP = bestPrimAP,
            PrimFat = bestPrimFat,
            UrgentKillID = urgentKillID,
            AnyKillID = anyKillID
        };
    },

    // Compute the minimum expected-damage ratio (AoE E[Dmg] / AP-normalized Skill-1 E[Dmg]) required to justify
    // spending an AoE skill's higher Fatigue/AP cost over focused Skill-1 damage (covers Greatsword split/swing,
    // 2H Flail thresh, 2H Axe round_swing/split_axe, 2H Hammer shatter, Polearm reap, and Reforged AoE swings/splits).
    function computeAoERequiredMult( _actor, _aoeSkill, _single, _ev, _kind, _moveAP = 0 )
    {
        local aoeFat = _aoeSkill.getFatigueCost();
        local primFat = (_single != null && _single.PrimFat > 0) ? _single.PrimFat : 15;
        local fatDelta = ::Math.max(0, aoeFat - primFat);
        local fatPct = _actor.getFatigueMax() > 0 ? (_actor.getFatigue().tofloat() / _actor.getFatigueMax().tofloat()) : 0.0;

        // Require AoE expected damage to significantly beat focused Skill-1 expected damage:
        // base 1.35x + extra fatigue surcharge (+1.2% per extra Fat up to +0.25) + tiredness surcharge + step AP surcharge.
        // (Extra AP cost of AoE vs Skill 1 is already folded into _single.BestEffDmg via apScale = aoeAP / primAP.)
        local reqMult = 1.35 + ::Math.minf(0.25, fatDelta * 0.012);
        local isUndead = _actor.getFlags().has("undead");
        if (!isUndead && fatPct >= 0.35)
            reqMult += (fatPct - 0.35) * 0.65;
        else if (fatPct >= 0.40)
            reqMult += (fatPct - 0.40) * 0.55;
        if (_moveAP > 0)
            reqMult += _moveAP * 0.03;

        // Gen 61 (`g61_smart_aoe_skill1`): Discrete turn-attack count preservation for living brothers
        // (e.g. 9-10 AP Polearm `2 x 5-AP Impale` or 8-9 AP 1H/Cleaver `2 x 4-AP Strike` vs 1 non-lethal 2-target AoE),
        // keeping zero-fatigue Undead (`p6`) and 3-target sweeps unthrottled!
        if (!isUndead && _single != null && _ev.ActiveEnemies <= 2 && _ev.LethalKills == 0)
        {
            local curAP = ::Math.max(0, _actor.getActionPoints() - _moveAP);
            local primAP = ::Math.max(1, _single.PrimAP);
            local aoeAP = ::Math.max(1, _aoeSkill.getActionPointCost());
            local nPrim = curAP / primAP;
            local nAfter = curAP >= aoeAP ? ((curAP - aoeAP) / primAP) : 0;
            if (nPrim > 1 + nAfter)
                reqMult *= 1.14;
        }

        // High-risk 360-degree -15% hitchance AoEs (Thresh, Round Swing) require an even clearer edge (>= 1.60x).
        if (_kind == "thresh")
            reqMult = ::Math.maxf(reqMult, 1.60);

        // Modest relaxation when AoE delivers a multi-kill (>= 2) or secures a kill Skill 1 cannot get,
        // while still requiring a clear expected-damage advantage over Skill 1.
        if (_ev.LethalKills >= 2)
            reqMult = ::Math.maxf(1.20, reqMult - 0.22);
        else if (_ev.LethalKills >= 1 && (_single == null || _single.AnyKillID == -1))
            reqMult = ::Math.maxf(1.25, reqMult - 0.14);

        // Reforged Sweeping Strikes grants +3 Reach against every AoE target (hit or miss); credit this tactical control value.
        if ((_kind == "swing" || _kind == "split") && _actor.getSkills().hasSkill("perk.rf_sweeping_strikes"))
        {
            local sweepFloor = (_ev.ActiveEnemies >= 3) ? 1.12 : 1.18;
            reqMult = ::Math.maxf(sweepFloor, reqMult - 0.18);
        }

        return reqMult;
    },

    // Unified Zero-Friendly-Fire optimizer & expected-damage gate for standing melee AoE behaviors:
    //   kind = "reap"   (ai_attack_reap: actives.reap, actives.censer_castigate)
    //   kind = "swing"  (ai_attack_swing: actives.shatter, actives.swing, actives.rf_cleaving_swing, actives.sweep, ...)
    //   kind = "split"  (ai_attack_split: actives.split, actives.rf_cleaving_split, actives.split_axe, ...)
    //   kind = "thresh" (ai_attack_thresh: actives.thresh, actives.round_swing, ...)
    function evaluateSmartMeleeAoE( _behavior, _actor, _origScore, _kind )
    {
        _behavior.m.TargetTile = null;
        _behavior.m.Skill = null;
        if (!this.isLivePlacedActor(_actor)
            || _actor.getActionPoints() < ::Const.Movement.AutoEndTurnBelowAP
            || _actor.getMoraleState() == ::Const.MoraleState.Fleeing
            || _actor.getCurrentProperties().IsStunned)
            return ::Const.AI.Behavior.Score.Zero;

        local info = this.assessBattle(_actor, _behavior.getAgent());
        if (info.Enemies.len() == 0)
            return ::Const.AI.Behavior.Score.Zero;

        // Respect ironclad Phase-1 tactical combo / buff-expire wait for Autopilot player brothers.
        if (::Autopilot.isUnderAIControl(_actor) && ::Tactical.TurnSequenceBar.canEntityWait(_actor))
        {
            local wPlan = this.evaluateTacticalWait(_actor, info, _behavior.getAgent());
            if (wPlan != null && wPlan.SuppressAttack)
                return ::Const.AI.Behavior.Score.Zero;
        }

        local skill = _behavior.selectSkill(_behavior.m.PossibleSkills);
        if (skill == null || skill.isHidden() || !skill.isUsable() || !skill.isAffordable())
            return ::Const.AI.Behavior.Score.Zero;

        local myTile = _actor.getTile();
        local lineLen = 2;
        if (_kind == "split")
        {
            try { if (_behavior.m.Length > 0) lineLen = _behavior.m.Length; } catch (e) { lineLen = 2; }
        }

        local availFat = _actor.getFatigueMax() - _actor.getFatigue();
        local fatAfter = availFat - skill.getFatigueCost();
        local single = this.bestSingleTargetMetric(_actor, myTile, info, skill);
        // Monster AoE-only fighters (e.g. Unhold actives.sweep, Schrat actives.uproot) have no non-AoE weapon Skill 1.
        local isPrimaryAoEOnly = (single.Skill == null);

        local bestEval = null;
        local aimCandidates = (_kind == "thresh") ? [myTile.hasNextTile(0) ? myTile.getNextTile(0) : null] : this.collectAoEAimTiles(myTile, skill);

        foreach (aimTile in aimCandidates)
        {
            if (aimTile == null) continue;
            if (_kind != "thresh")
            {
                local usable = false;
                try { usable = skill.isUsableOn(aimTile, myTile); } catch (e) { usable = false; }
                if (!usable) continue;
            }
            else
            {
                // For 360-degree thresh/round_swing, find any valid target tile to execute the skill on.
                local validAim = null;
                for (local d = 0; d < 6; ++d)
                {
                    if (!myTile.hasNextTile(d)) continue;
                    local nt = myTile.getNextTile(d);
                    local ok = false;
                    try { ok = skill.isUsableOn(nt, myTile); } catch (e) { ok = false; }
                    if (ok) { validAim = nt; break; }
                }
                if (validAim == null) continue;
                aimTile = validAim;
            }

            local ev = this.evaluateAoEStrike(_actor, myTile, aimTile, skill, info, lineLen);
            // HARD ZERO FRIENDLY-FIRE RULE: never hit ANY ally (brothers, Mentor, Lich King, pets, undead allies)!
            if (ev.AlliesHit > 0)
                continue;
            if (isPrimaryAoEOnly)
            {
                if (ev.ActiveEnemies < 1 && ev.FleeingEnemies < 1)
                    continue;
                if (ev.ActiveEnemies == 0)
                    ev.TotalValue = ::Math.maxf(1.0, ev.FleeingValue - ev.AlliesSkipped * 0.5);
                if (_kind != "reap" && ("UnsafeRiposteHits" in ev) && ev.UnsafeRiposteHits > 0)
                    ev.TotalValue *= 0.65;
            }
            else
            {
                // Do not swing/split/thresh at dist 1 into an active enemy Riposte at unsafe hit chance (2-tile Reap is exempt).
                if (_kind != "reap" && ("UnsafeRiposteHits" in ev) && ev.UnsafeRiposteHits > 0)
                    continue;
                // Require at least 2 active non-fleeing enemies hit (3+ for 360-degree thresh/round_swing unless multi-kill).
                if (_kind == "thresh")
                {
                    if (ev.ActiveEnemies < 3 && !(ev.ActiveEnemies == 2 && ev.LethalKills >= 2 && fatAfter >= 14))
                        continue;
                }
                else
                {
                    if (ev.ActiveEnemies < 2)
                        continue;
                }
                // Do not waste 2x fatigue grazing Shieldwall/Riposte turtles at poor hit chance with zero kills,
                // while allowing 3-target sweeps and Reforged Sweeping Strikes (+3 Reach debuff even on miss) against shield lines.
                local hasSweeping = (_kind == "swing" || _kind == "split") && _actor.getSkills().hasSkill("perk.rf_sweeping_strikes");
                local defFloor = (ev.ActiveEnemies >= 3) ? 34 : (hasSweeping ? 40 : 52);
                if (ev.LethalKills == 0 && ev.NonDefBuffEnemies == 0 && ev.AvgHit < defFloor)
                    continue;
                if (ev.ActiveEnemies == 2 && ev.LethalKills == 0 && ev.AvgHit < (hasSweeping ? 34 : 38))
                    continue;
                // Fatigue headroom gate for non-lethal 2-target AoEs.
                if (ev.ActiveEnemies == 2 && ev.LethalKills == 0 && fatAfter < 10)
                    continue;

                // UNIVERSAL UNIFIED EXPECTED-VALUE COMPETITION GATE:
                // Compares AoE CompVal = Sum(part-aware ExpDmg + Head/Body Injury + P(kill)*KillMorale)
                // directly against Skill-1 AP-normalized BestCompVal * reqMult (scaled by extra Fatigue, tiredness, and 360 risk).
                // Smooth & continuous (never absolute): a reliable Skill-1 wounded finish beats marginal 2-man AoEs,
                // while a multi-kill AoE or overwhelming 3-man sweep still cleanly wins over a routine single finish!
                local reqMult = this.computeAoERequiredMult(_actor, skill, single, ev, _kind, 0);
                if (single.UrgentKillID != -1 && ev.LethalKills == 0)
                    reqMult += (hasSweeping || ev.ActiveEnemies >= 3) ? 0.08 : 0.18;
                if (single.BestCompVal > 0.0 && ev.CompVal < single.BestCompVal * reqMult)
                    continue;
            }

            if (bestEval == null || ev.TotalValue > bestEval.TotalValue)
                bestEval = ev;
        }

        if (bestEval == null)
            return ::Const.AI.Behavior.Score.Zero;

        _behavior.m.Skill = skill;
        _behavior.m.TargetTile = bestEval.AimTile;

        local bMult = 1.0;
        try { bMult = _behavior.getProperties().BehaviorMult[_behavior.m.ID]; } catch (e) {}
        if (bMult <= 0.0) bMult = 1.0;

        // Calibrate score so clean 0-FF high-expected-damage sweeps reliably beat single-target Attack.Default (~180-550)
        // while staying cleanly below wounded_retreat (820) and emergency rescues / kiting / Shieldwall (850-1650).
        local targetScore = ::Const.AI.Behavior.Score.Attack * bMult
            * (bestEval.ActiveEnemies >= 3 ? 4.8 : (bestEval.LethalKills >= 1 ? 3.8 : 2.8))
            + bestEval.TotalValue * 2.2
            + bestEval.LethalKills * 140.0 + bestEval.PriorityKills * 110.0;
        if (_origScore > 0.0)
            targetScore = ::Math.maxf(targetScore, _origScore * (bestEval.ActiveEnemies >= 3 ? 1.35 : 1.10));
        local scoreCap = (bestEval.ActiveEnemies >= 3 || bestEval.LethalKills >= 1) ? 780.0 : 620.0;
        return ::Math.minf(scoreCap, targetScore);
    },

    // Find the best zero-friendly-fire actives.reap plan for a 2-tile polearm wielder (standing OR after a 1-2 tile safe non-ZoC step),
    // using live previewSkillCostsAfterMove() so Polearm Mastery (5 AP) & Vigorous Assault (-1 AP / 2 tiles) work seamlessly,
    // and enforcing the mathematical expected-damage margin over Skill-1 strike!
    function findBestReapPlan( _behavior, _actor, _info )
    {
        if (_actor == null || _info == null || _info.Enemies.len() < 2)
            return null;
        if (this.isRangedRole(_actor) || this.isCasterRole(_actor) || _actor.getCurrentProperties().IsStunned)
            return null;
        local reap = _actor.getSkills().getSkillByID("actives.reap");
        if (reap == null || reap.isHidden() || !reap.isUsable())
            return null;

        local myTile = _actor.getTile();
        local inZoC = myTile.getZoneOfControlCountOtherThan(_actor.getAlliedFactions()) > 0;
        local ap = _actor.getActionPoints();
        local availFat = _actor.getFatigueMax() - _actor.getFatigue();
        local reapAP = reap.getActionPointCost();
        local reapFat = reap.getFatigueCost();

        // Optimistic minimum AP after move-discount perks (Vigorous Assault / Vanquisher).
        local skills = _actor.getSkills();
        local hasMoveDiscount = skills.hasSkill("perk.rf_vigorous_assault") || skills.hasSkill("perk.rf_vanquisher");
        local optimisticAP = hasMoveDiscount ? ::Math.max(1, reapAP - 2) : reapAP;
        if (ap < optimisticAP)
            return null;

        // Check standing single-target baseline (and urgent kill check).
        local singleHere = this.bestSingleTargetMetric(_actor, myTile, _info, reap);
        local canStep = (!inZoC && !_actor.getCurrentProperties().IsRooted && !this.shouldWoundedRetreat(_actor, _info));

        local origins = [{ Tile = myTile, MoveAP = 0, MoveFat = 0, EffAP = reapAP, EffFat = reapFat }];
        if (canStep && (ap - optimisticAP) >= 2)
        {
            local maxStepTiles = (ap - optimisticAP) >= 4 ? 2 : 1;
            local navigator = ::Tactical.getNavigator();
            local settings = this.navSettings(_actor, navigator);
            local cands = this.tilesInRange(myTile, 1, maxStepTiles);
            foreach (dest in cands)
            {
                if (!dest.IsEmpty || dest.ID == myTile.ID) continue;
                if (dest.getZoneOfControlCountOtherThan(_actor.getAlliedFactions()) > 0) continue;
                if (_behavior != null && _behavior.hasNegativeTileEffect(dest, _actor)) continue;
                // Do not step into an uphill polearm/melee trap or isolated forward danger for a reap.
                local uphill = this.isUphillMeleeTrap(dest, _actor, _info);
                if (uphill.IsTrap || uphill.PolearmTrap) continue;
                if (!navigator.findPath(myTile, dest, settings, 0)) continue;
                local cost = navigator.getCostForPath(_actor, settings, ap, availFat);
                if (!cost.IsComplete || cost.End == null || cost.End.ID != dest.ID || cost.Tiles > maxStepTiles) continue;
                local eff = this.previewSkillCostsAfterMove(_actor, reap, cost);
                if (ap - cost.ActionPointsRequired < eff.AP || availFat - cost.FatigueRequired < eff.Fat)
                    continue;
                // Avoid stepping directly adjacent to an unengaged dangerous melee killer when current tile was safer.
                local curThreatD = this.nearestDangerousMeleeDist(_actor, _info.Enemies);
                local newThreatD = this.nearestDangerousMeleeDistAt(dest, _info.Enemies);
                if (curThreatD >= 3 && newThreatD <= 1) continue;
                origins.push({
                    Tile = dest,
                    MoveAP = cost.ActionPointsRequired,
                    MoveFat = cost.FatigueRequired,
                    EffAP = eff.AP,
                    EffFat = eff.Fat
                });
            }
        }

        local bestPlan = null;
        local bestRank = -9999.0;

        foreach (org in origins)
        {
            local oTile = org.Tile;
            if (ap - org.MoveAP < org.EffAP || availFat - org.MoveFat < org.EffFat)
                continue;
            local fatAfter = availFat - org.MoveFat - org.EffFat;
            local singleOrg = (oTile.ID == myTile.ID) ? singleHere : this.bestSingleTargetMetric(_actor, oTile, _info, reap);
            local refSingle = (singleOrg.BestCompVal >= singleHere.BestCompVal) ? singleOrg : singleHere;
            local aimTiles = this.collectAoEAimTiles(oTile, reap);

            foreach (aim in aimTiles)
            {
                local usable = false;
                try { usable = reap.isUsableOn(aim, oTile); } catch (e) { usable = false; }
                if (!usable) continue;

                local ev = this.evaluateAoEStrike(_actor, oTile, aim, reap, _info, 2);
                // STRICT ZERO FRIENDLY FIRE!
                if (ev.AlliesHit > 0 || ev.ActiveEnemies < 2)
                    continue;
                if (ev.LethalKills == 0 && ev.NonDefBuffEnemies == 0 && ev.AvgHit < 52)
                    continue;
                if (ev.ActiveEnemies == 2 && ev.LethalKills == 0)
                {
                    if (fatAfter < 10) continue;
                    if (ev.AvgHit < 40) continue;
                }
                // Unified mathematical expected-value margin over Skill-1 strike (damage + head/body injury + kill/morale competition + fatigue + step AP)!
                local reqMult = this.computeAoERequiredMult(_actor, reap, refSingle, ev, "reap", org.MoveAP);
                if (singleHere.UrgentKillID != -1 && ev.LethalKills == 0)
                    reqMult += 0.18;
                if (refSingle.BestCompVal > 0.0 && ev.CompVal < refSingle.BestCompVal * reqMult)
                    continue;

                // Rank candidate (origin, aim) plans: 3-man clean sweeps >> 2-man lethal sweeps > 2-man clean sweeps; prefer staying on high ground.
                local rank = ev.TotalValue
                    + (ev.ActiveEnemies >= 3 ? 85.0 : 0.0)
                    + ev.LethalKills * 55.0 + ev.PriorityKills * 45.0
                    + (oTile.Level - myTile.Level) * 14.0
                    - org.MoveAP * 2.5
                    - (oTile.IsBadTerrain ? 12.0 : 0.0);
                if (rank > bestRank)
                {
                    bestRank = rank;
                    local behScore = (ev.ActiveEnemies >= 3) ? 740.0 : (ev.LethalKills >= 1 ? 660.0 : 590.0);
                    bestPlan = {
                        OriginTile = oTile,
                        AimTile = aim,
                        Skill = reap,
                        Eval = ev,
                        Score = behScore,
                        NeedsMove = (oTile.ID != myTile.ID)
                    };
                }
            }
        }
        return bestPlan;
    },

    // Precision timing optimizer for actives.decapitate (Cleaver Duelists & Lich King):
    //   1. Execution: use when Decapitate secures a kill that primary Cleave cannot reliably confirm.
    //   2. Anti-Resurrection Behead: use to permanently behead Zombies / Wiedergangers / Fallen Heroes.
    //   3. Overkill Prevention: VETO when Cleave already kills a non-zombie cleanly (saves +67% fatigue!).
    //   4. 1-2 Combo & Wounded Burst: on full/high-HP targets, swing Cleave FIRST (2x bleed + drop HP + cheap fat),
    //      then follow up with Decapitate on swing 2 once HP is wounded and armor is low (or on bleed-immune wounded targets!).
    function evaluateSmartDecapitate( _behavior, _actor, _origScore )
    {
        _behavior.m.TargetTile = null;
        _behavior.m.Skill = null;
        if (!this.isLivePlacedActor(_actor)
            || _actor.getActionPoints() < ::Const.Movement.AutoEndTurnBelowAP
            || _actor.getMoraleState() == ::Const.MoraleState.Fleeing
            || _actor.getCurrentProperties().IsStunned)
            return ::Const.AI.Behavior.Score.Zero;

        local info = this.assessBattle(_actor, _behavior.getAgent());
        if (info.Enemies.len() == 0)
            return ::Const.AI.Behavior.Score.Zero;

        if (::Autopilot.isUnderAIControl(_actor) && ::Tactical.TurnSequenceBar.canEntityWait(_actor))
        {
            local wPlan = this.evaluateTacticalWait(_actor, info, _behavior.getAgent());
            if (wPlan != null && wPlan.SuppressAttack)
                return ::Const.AI.Behavior.Score.Zero;
        }

        local decap = _behavior.selectSkill(_behavior.m.PossibleSkills);
        if (decap == null || decap.isHidden() || !decap.isUsable() || !decap.isAffordable())
            return ::Const.AI.Behavior.Score.Zero;

        local cleave = _actor.getSkills().getSkillByID("actives.cleave");
        if (cleave != null && (cleave.isHidden() || !cleave.isUsable() || !cleave.isAffordable()))
            cleave = null;

        local myTile = _actor.getTile();
        if (myTile == null)
            return ::Const.AI.Behavior.Score.Zero;
        local ap = _actor.getActionPoints();
        local decapAP = decap.getActionPointCost();
        local decapFat = decap.getFatigueCost();
        local availFat = _actor.getFatigueMax() - _actor.getFatigue();
        local fatPct = _actor.getFatigue().tofloat() / ::Math.maxf(1.0, _actor.getFatigueMax().tofloat());
        local canSwingTwice = (ap >= decapAP * 2);
        local isPlayerBro = (_actor.getFaction() == ::Const.Faction.Player);

        local enemyHasNecro = false;
        foreach (e in info.Enemies)
        {
            if (e.getMoraleState() != ::Const.MoraleState.Fleeing && e.getSkills().hasSkill("actives.raise_undead"))
            {
                enemyHasNecro = true;
                break;
            }
        }

        local bestTile = null;
        local bestScore = 0.0;

        foreach (foe in info.Enemies)
        {
            if (!this.isLivePlacedActor(foe) || foe.getMoraleState() == ::Const.MoraleState.Fleeing) continue;
            local ft = foe.getTile();
            if (ft == null) continue;
            local d = myTile.getDistanceTo(ft);
            if (d < decap.getMinRange() || d > decap.getMaxRange()) continue;
            local usable = false;
            try { usable = decap.isUsableOn(ft, myTile); } catch (e) { usable = false; }
            if (!usable) continue;

            local hp = foe.getHitpoints();
            local hpPct = foe.getHitpointsPct();
            local bleedImmune = foe.getCurrentProperties().IsImmuneToBleeding;
            local cn = foe.ClassName;
            local isZombieRes = foe.getFlags().has("zombie_minion")
                || cn == "zombie" || cn == "zombie_yeoman" || cn == "zombie_knight"
                || cn == "rf_zombie_hero" || cn == "zombie_betrayer";

            local dEd = this.computeSkillExpectedDamage(_actor, decap, foe, myTile);
            local dHit = dEd.Hit;
            local dExpHP = dEd.OnHitHP;
            local dRawHP = dEd.OnHitRawHP;
            if (dHit < 32) continue;

            local cHit = dHit, cExpHP = 0.0, cRawHP = 0.0;
            if (cleave != null)
            {
                local cEd = this.computeSkillExpectedDamage(_actor, cleave, foe, myTile);
                cHit = cEd.Hit;
                cExpHP = cEd.OnHitHP;
                cRawHP = cEd.OnHitRawHP;
            }

            local decapKills = (dRawHP >= hp * 0.92 && dHit >= 38);
            local cleaveCleanKills = (cleave != null && cRawHP >= hp * 1.12 && cHit >= 45);

            local modeMult = 0.0;
            // Mode A: True Execution (Decapitate kills what Cleave cannot reliably kill!).
            if (decapKills && !cleaveCleanKills)
            {
                modeMult = 1.65;
            }
            // Mode B: Anti-Resurrection Zombie / Fallen Hero Behead!
            else if (isZombieRes && dExpHP >= hp * (enemyHasNecro ? 0.72 : 0.85) && dHit >= 38
                && (availFat >= decapFat + 6 || enemyHasNecro || foe.getHitpointsMax() >= 115))
            {
                modeMult = (enemyHasNecro || foe.getHitpointsMax() >= 115) ? 1.65 : 1.40;
            }
            // Mode C: Overkill Prevention (never waste +67% fatigue overkilling non-resurrecting low-HP foes Cleave already kills!).
            else if (cleaveCleanKills)
            {
                continue;
            }
            // Mode D: Wounded HP Burst (strictly after target HP & armor are opened; swing Cleave first on full-HP targets!).
            else
            {
                local hpGate = bleedImmune ? 0.72 : (canSwingTwice ? 0.50 : 0.58);
                if (hpPct > hpGate) continue;
                if (dHit < 48) continue;
                local fatBuf = isPlayerBro ? 16 : 12;
                if (_actor.getFatigueMax() > 0 && (availFat < decapFat + fatBuf || (isPlayerBro && fatPct > 0.68))) continue;
                if (cleave != null)
                {
                    local minGain = bleedImmune ? 12.0 : 22.0;
                    local minRatio = bleedImmune ? 1.15 : 1.24;
                    if (dExpHP < cExpHP + minGain || dExpHP < cExpHP * minRatio)
                        continue;
                }
                modeMult = 1.32;
            }

            // Score using vanilla queryTargetValue (which already incorporates our scoreFocusTarget multipliers!).
            local tv = 1.0;
            try { tv = _behavior.queryTargetValue(_actor, foe, decap); } catch (e) { tv = 1.0; }
            local sc = ::Const.AI.Behavior.Score.Attack * tv * modeMult * (dHit * 0.01);
            if (decapKills) sc = ::Math.maxf(sc, 420.0 * modeMult);
            if (sc > bestScore)
            {
                bestScore = sc;
                bestTile = ft;
            }
        }

        if (bestTile == null)
            return ::Const.AI.Behavior.Score.Zero;

        _behavior.m.Skill = decap;
        _behavior.m.TargetTile = bestTile;
        return bestScore;
    },

    // Precision gate for 2H Mace actives.strike_down & 1H Mace actives.knock_out:
    // eliminates routine / overkill / low-value / surrounded-fodder / low-fatigue stun spam (preserving full-dmg Dazing Cudgel
    // + Reforged Concussive Strikes headshot stuns!), while firing cleanly on genuine clutch stuns (Champions, Berserkers,
    // Knights, Warlords, Executioners, Mentor-breachers, and active Riposte/Spearwall cancels).
    function evaluateSmartKnockOut( _behavior, _actor, _origScore )
    {
        if ((typeof _origScore != "integer" && typeof _origScore != "float") || _origScore <= 0.0 || _behavior.m.Skill == null)
            return _origScore;

        local info = this.assessBattle(_actor, _behavior.getAgent());
        if (::Tactical.TurnSequenceBar.canEntityWait(_actor))
        {
            local wPlan = this.evaluateTacticalWait(_actor, info, _behavior.getAgent());
            if (wPlan != null && wPlan.SuppressAttack)
            {
                _behavior.m.TargetTile = null;
                _behavior.m.Skill = null;
                _behavior.m.BestTarget = null;
                return ::Const.AI.Behavior.Score.Zero;
            }
        }

        local skill = _behavior.m.Skill;
        local sid = skill.getID();
        // Only govern Mace stun skills (leave Disarm, RF Hook Shield, and RF Deep Impact unaffected).
        if (sid != "actives.strike_down" && sid != "actives.knock_out")
            return _origScore;

        local foe = null;
        if (_behavior.m.TargetTile != null && _behavior.m.TargetTile.IsOccupiedByActor)
            foe = _behavior.m.TargetTile.getEntity();
        else if (_behavior.m.BestTarget != null)
        {
            if (typeof _behavior.m.BestTarget == "table" && ("Target" in _behavior.m.BestTarget))
                foe = _behavior.m.BestTarget.Target;
            else
                foe = _behavior.m.BestTarget;
        }

        local veto = false;
        if (!this.isLivePlacedActor(foe)
            || foe.getMoraleState() == ::Const.MoraleState.Fleeing
            || foe.getCurrentProperties().IsStunned
            || foe.getCurrentProperties().IsImmuneToStun)
        {
            veto = true;
        }

        local isEmergencyPeel = false;
        local isApexKiller = false;
        local isCancelStance = false;

        if (!veto)
        {
            local is2H = (sid == "actives.strike_down");
            local prim = _actor.getSkills().getSkillByID(is2H ? "actives.cudgel" : "actives.bash");
            if (prim == null || prim.isHidden() || !prim.isUsable() || !prim.isAffordable())
                prim = this.cheapestMeleeSkill(_actor);

            local ft = foe.getTile();
            local fs = foe.getSkills();
            local cn = foe.ClassName;
            local st = this.enemyLiveStats(foe);
            local elite = this.enemyEliteScore(foe, info);
            local availFat = _actor.getFatigueMax() - _actor.getFatigue();
            local fatPct = _actor.getFatigue().tofloat() / ::Math.maxf(1.0, _actor.getFatigueMax().tofloat());
            local skillFat = skill.getFatigueCost();

            // Check emergency peel: enemy breaching Mentor (dist <= 2) or adjacent to a ranged / wounded (<48% HP) unshielded brother.
            foreach (bro in info.Brothers)
            {
                if (!this.isLivePlacedActor(bro)) continue;
                local bt = bro.getTile();
                if (bt == null || ft == null) continue;
                local bd = ft.getDistanceTo(bt);
                if (this.isCasterRole(bro) && bd <= 2)
                {
                    isEmergencyPeel = true;
                    break;
                }
                if (bd <= 1 && (this.isRangedRole(bro) || (!::BGP.hasShield(bro) && bro.getHitpointsPct() <= 0.48)))
                {
                    isEmergencyPeel = true;
                    break;
                }
            }

            isApexKiller = fs.hasSkill("racial.champion") || fs.hasSkill("effects.berserker_rage")
                || cn == "orc_berserker" || cn == "orc_warlord"
                || cn == "knight" || cn == "rf_knight_anointed"
                || cn == "executioner" || cn == "desert_devil"
                || cn == "barbarian_chosen" || cn == "barbarian_champion"
                || cn == "swordmaster" || cn == "blade_dancer"
                || cn == "rf_marshal" || cn == "nomad_leader" || cn == "hedge_knight";

            isCancelStance = (fs.hasSkill("effects.riposte") || fs.hasSkill("effects.spearwall") || fs.hasSkill("effects.shieldwall"))
                && elite >= 1.25 && foe.getHitpointsPct() >= 0.50;

            local stunHit = 50;
            try { stunHit = skill.getHitchance(foe); } catch (e) {}

            // 1. Kill > Stun: never spend 2x fatigue for 0.5x damage when primary Cudgel/Bash already kills or target is dying!
            if (prim != null && prim.getID() != sid)
            {
                local pEd = this.computeSkillExpectedDamage(_actor, prim, foe, _actor.getTile());
                if (pEd.OnHitRawHP >= foe.getHitpoints() * 0.90 && pEd.Hit >= 40)
                    veto = true;
            }
            if (!veto && !isEmergencyPeel && foe.getHitpointsPct() <= 0.42 && foe.getHitpoints() <= 60)
                veto = true;

            // 2. Hit chance & Fatigue discipline.
            if (!veto)
            {
                if (isEmergencyPeel)
                {
                    if (stunHit < 42 || availFat < skillFat + 6)
                        veto = true;
                }
                else
                {
                    if (stunHit < 52 || availFat < skillFat + 22 || fatPct > 0.58)
                        veto = true;
                }
            }

            // 3. Surround discipline: do not stun enemies already surrounded by 3+ allies (just smash them down!).
            local adjAllies = 0;
            if (!veto)
            {
                for (local d = 0; d < 6; ++d)
                {
                    if (!ft.hasNextTile(d)) continue;
                    local nt = ft.getNextTile(d);
                    if (nt.IsOccupiedByActor && ::Math.abs(nt.Level - ft.Level) <= 1 && nt.getEntity().isAlliedWith(_actor))
                        ++adjAllies;
                }
                if (adjAllies >= 3 && !isEmergencyPeel && (!isApexKiller || foe.getHitpointsPct() <= 0.60))
                    veto = true;
            }

            // 4. Target threat tier & Daze/Concussive-Strikes discipline:
            //    2H Cudgel already deals 2x damage + auto-Daze 2T + free headshot Stun (rf_concussive_strikes).
            //    Reserve Strike Down / Knock Out strictly for Apex Killers, Emergency Peels, Stance Cancels, or high-elite unacted undazed 2H threats!
            if (!veto)
            {
                local hasConcussive = _actor.getSkills().hasSkill("perk.rf_concussive_strikes");
                local highElite = this.isHeavyMeleeThreat(foe, _actor) && elite >= (hasConcussive ? 1.80 : 1.65)
                    && foe.getHitpointsPct() >= 0.58 && adjAllies <= 2
                    && st.CanActThisRound && (!hasConcussive || st.TurnsUntil <= 4)
                    && !fs.hasSkill("effects.dazed");
                if (!isEmergencyPeel && !isApexKiller && !isCancelStance && !highElite)
                    veto = true;
            }

            // 5. Turn-order & late-battle cleanup discipline.
            if (!veto && !st.CanActThisRound)
            {
                if (!is2H)
                {
                    if (!isEmergencyPeel && !isCancelStance)
                        veto = true;
                }
                else
                {
                    // Even for 2-turn Strike Down, only stun an already-acted enemy if it's a healthy Apex Killer or Emergency Peel with abundant stamina.
                    if (!((isEmergencyPeel || isApexKiller) && foe.getHitpointsPct() >= 0.58 && availFat >= skillFat + 26))
                        veto = true;
                }
            }
            if (!veto && info.ActiveEnemies <= 3 && !isEmergencyPeel && !isApexKiller)
                veto = true;
        }

        if (veto)
        {
            _behavior.m.TargetTile = null;
            _behavior.m.Skill = null;
            _behavior.m.BestTarget = null;
            return ::Const.AI.Behavior.Score.Zero;
        }

        if (isEmergencyPeel || isApexKiller || isCancelStance)
            return ::Math.maxf(_origScore, 340.0);
        return _origScore * 0.85;
    },

    // Predict whether enemies will actually make 1-tile melee swings against `_actor` before `_actor`'s next turn.
    // Mirrors Rust `evaluate_riposte_window_rs`: suppresses manual 4-AP/25-Fat Riposte when `perk.rf_en_garde`
    // triggers it for free on turn end, when nearby enemies already acted & are slower next round, against dist-2
    // polearms, or when adjacent enemies have a softer unshielded/low-MDef ally decoy to focus instead.
    function evaluateRiposteThreatWindow( _actor, _info )
    {
        if (_actor == null || _info == null || _info.Enemies == null || _info.Enemies.len() == 0)
            return { Allow = false, Swings = 0.0, Misses = 0.0, Reason = "no_foes" };
        local myTile = _actor.getTile();
        if (myTile == null)
            return { Allow = false, Swings = 0.0, Misses = 0.0, Reason = "no_tile" };
        local sks = _actor.getSkills();
        local ripSk = sks.getSkillByID("actives.riposte");
        if (ripSk == null || ripSk.isHidden() || !ripSk.isUsable() || !ripSk.isAffordable() || sks.hasSkill("effects.riposte"))
            return { Allow = false, Swings = 0.0, Misses = 0.0, Reason = "unusable" };

        local isUndead = _actor.getFlags().has("undead");
        local availFat = isUndead ? 999 : ::Math.max(0, _actor.getFatigueMax() - _actor.getFatigue());
        local isMeisterhau = false;
        try {
            local mhSt = sks.getSkillByID("actives.rf_swordmaster_stance_meisterhau");
            if (mhSt != null && ("IsOn" in mhSt.m) && mhSt.m.IsOn) isMeisterhau = true;
        } catch (eMH) {}
        try {
            local egSk = sks.getSkillByID("actives.rf_en_garde_toggle");
            if (egSk != null && ("IsOn" in egSk.m) && egSk.m.IsOn && egSk.isEnabled()
                && (isUndead || availFat >= 15 || isMeisterhau))
                return { Allow = false, Swings = 0.0, Misses = 0.0, Reason = "en_garde_free" };
        } catch (eEG) {}

        local ripAP = ripSk.getActionPointCost();
        local ripFat = ripSk.getFatigueCost();
        local isShield = ::BGP.hasShield(_actor);
        local myZoc = myTile.getZoneOfControlCountOtherThan(_actor.getAlliedFactions());
        local myMDef = 0;
        try { myMDef = _actor.getCurrentProperties().getMeleeDefense(); } catch (eMD) { myMDef = 0; }
        local myHpPct = _actor.getHitpointsPct();
        local myFatRec = 15;
        try { myFatRec = _actor.getCurrentProperties().getFatigueRecoveryRate(); } catch (eFR) { myFatRec = 15; }
        local myFatM = sks.hasSkill("perk.relentless") ? 0.5 : 1.0;
        local fatAfterRip = isUndead ? _actor.getFatigue() : ::Math.min(_actor.getFatigueMax(), _actor.getFatigue() + ripFat);
        local myNextInit = _actor.getInitiative().tofloat()
            - (fatAfterRip - _actor.getFatigue()).tofloat() * myFatM
            + ::Math.min(fatAfterRip, myFatRec).tofloat() * myFatM;
        try {
            if (_actor.isWaitActionSpent() && !sks.hasSkill("perk.relentless"))
                myNextInit *= 0.75;
        } catch (eMW) {}

        local expectedSwings = 0.0;
        local expectedMisses = 0.0;
        local maxDedEHit = 0.0;

        foreach (foe in _info.Enemies)
        {
            if (foe == null || ::MSU.isNull(foe) || !foe.isAlive() || foe.isDying() || !foe.isPlacedOnMap()) continue;
            if (foe.getMoraleState() == ::Const.MoraleState.Fleeing) continue;
            if (foe.getCurrentProperties().IsStunned || foe.isDisarmed() || foe.isArmedWithRangedWeapon() || !foe.hasZoneOfControl())
                continue;
            local ft = foe.getTile();
            if (ft == null) continue;
            local eFatRec = 15;
            try { eFatRec = foe.getCurrentProperties().getFatigueRecoveryRate(); } catch (eEFR) { eEFR = 15; }
            local eFatM = foe.getSkills().hasSkill("perk.relentless") ? 0.5 : 1.0;
            local eNextInit = foe.getInitiative().tofloat()
                + ::Math.min(foe.getFatigue(), eFatRec).tofloat() * eFatM
                + (foe.getSkills().hasSkill("effects.adrenaline") ? 200.0 : 0.0);
            try {
                if (foe.isWaitActionSpent() && !foe.getSkills().hasSkill("perk.relentless"))
                    eNextInit *= 0.75;
            } catch (eEW) {}
            local actsBeforeNext = !foe.isTurnDone() || (eNextInit > myNextInit + 2.0);
            if (!actsBeforeNext) continue;

            local eSk = this.cheapestMeleeSkill(foe, true);
            local eMinR = eSk != null ? eSk.getMinRange() : 1;
            local eMaxR = eSk != null ? eSk.getMaxRange() : foe.getIdealRange();
            local eAtkAP = eSk != null ? eSk.getActionPointCost() : 4;
            local df = myTile.getDistanceTo(ft);
            local dl = ::Math.abs(myTile.Level - ft.Level);

            if (df == 1 && dl <= 1)
            {
                if (eMinR > 1) continue;
                local hasSofterDecoy = false;
                for (local d = 0; d < 6; ++d)
                {
                    if (!ft.hasNextTile(d)) continue;
                    local nt = ft.getNextTile(d);
                    if (!nt.IsOccupiedByActor || ::Math.abs(nt.Level - ft.Level) > 1) continue;
                    local al = nt.getEntity();
                    if (al == null || ::MSU.isNull(al) || !al.isAlive() || al.getID() == _actor.getID() || !al.isAlliedWith(_actor))
                        continue;
                    local alMDef = 0;
                    try { alMDef = al.getCurrentProperties().getMeleeDefense(); } catch (eAMD) { alMDef = 0; }
                    if ((isShield && !::BGP.hasShield(al)) || alMDef <= myMDef - 12 || al.getHitpointsPct() + 0.25 < myHpPct)
                    {
                        hasSofterDecoy = true;
                        break;
                    }
                }
                local swings = (isShield && hasSofterDecoy) ? 0.20
                    : ((eAtkAP <= 4 && (foe.isTurnDone() || foe.getActionPoints() >= 8)) ? 1.35 : 1.0);
                local eHit = 0.50;
                if (eSk != null)
                {
                    try { eHit = ::Math.maxf(0.05, ::Math.minf(0.95, eSk.getHitchance(_actor) * 0.01)); } catch (eEH) {}
                }
                else
                {
                    local eMSk = 60;
                    try { eMSk = foe.getCurrentProperties().getMeleeSkill(); } catch (eEM) {}
                    eHit = ::Math.maxf(0.05, ::Math.minf(0.95, (eMSk - myMDef) * 0.01));
                }
                expectedSwings += swings;
                expectedMisses += swings * (1.0 - eHit);
                if (!hasSofterDecoy && eHit > maxDedEHit)
                    maxDedEHit = eHit;
            }
            else if (myZoc == 0 && df == 2 && !foe.isTurnDone()
                && ft.getZoneOfControlCountOtherThan(foe.getAlliedFactions()) == 0
                && eMaxR == 1)
            {
                local closerOrSofter = false;
                foreach (al in _info.Brothers)
                {
                    if (al == null || ::MSU.isNull(al) || !al.isAlive() || al.getID() == _actor.getID()) continue;
                    local at = al.getTile();
                    if (at == null) continue;
                    local da = at.getDistanceTo(ft);
                    if (da <= 1) { closerOrSofter = true; break; }
                    if (da == 2 && isShield)
                    {
                        local alMDef2 = 0;
                        try { alMDef2 = al.getCurrentProperties().getMeleeDefense(); } catch (eAMD2) {}
                        if (!::BGP.hasShield(al) || alMDef2 <= myMDef - 12)
                        {
                            closerOrSofter = true;
                            break;
                        }
                    }
                }
                if (!closerOrSofter)
                {
                    // Avoid calling `eSk.getHitchance(_actor)` at dist 2 for a 1-tile melee skill (returns 0 out-of-range in BB).
                    local eHit2 = 0.50;
                    try {
                        local eMSk2 = foe.getCurrentProperties().getMeleeSkill();
                        local addAcc2 = 0;
                        if (eSk != null && ("AdditionalAccuracy" in eSk.m))
                            addAcc2 = eSk.m.AdditionalAccuracy;
                        local lvlDiff2 = ft.Level - myTile.Level;
                        eHit2 = ::Math.maxf(0.05, ::Math.minf(0.95, (eMSk2 + addAcc2 + lvlDiff2 * 10 - myMDef) * 0.01));
                    } catch (eEH2) {}
                    expectedSwings += 0.75;
                    expectedMisses += 0.75 * (1.0 - eHit2);
                    if (eHit2 > maxDedEHit) maxDedEHit = eHit2;
                }
            }
        }

        local minSwings = isShield ? 0.95 : 0.70;
        local minMisses = isShield ? 0.35 : 0.30;
        if (expectedSwings < minSwings || expectedMisses < minMisses)
            return { Allow = false, Swings = expectedSwings, Misses = expectedMisses, Reason = "low_incoming_swings" };

        if (isShield && myZoc == 1 && expectedSwings < 1.5)
        {
            if (!isUndead && availFat < ripFat + 12)
                return { Allow = false, Swings = expectedSwings, Misses = expectedMisses, Reason = "low_fat_1v1" };
            local priSk = this.cheapestMeleeSkill(_actor, true);
            if (priSk != null && _actor.getActionPoints() < ripAP + priSk.getActionPointCost() && myHpPct >= 0.60 && maxDedEHit > 0.38)
            {
                local hasGoodSwing = false;
                foreach (foe in _info.Enemies)
                {
                    if (foe == null || ::MSU.isNull(foe) || !foe.isAlive() || foe.isDying()) continue;
                    local ft = foe.getTile();
                    if (ft == null || myTile.getDistanceTo(ft) != 1 || ::Math.abs(myTile.Level - ft.Level) > 1) continue;
                    if (!this.evaluateRiposteAttackSafety(_actor, foe, priSk, myTile).Allow) continue;
                    local ed = this.computeSkillExpectedDamage(_actor, priSk, foe, myTile);
                    if (ed.Hit >= 52 || (ed.OnHitRawHP >= foe.getHitpoints() * 0.90 && ed.Hit >= 40))
                    {
                        hasGoodSwing = true;
                        break;
                    }
                }
                if (hasGoodSwing)
                    return { Allow = false, Swings = expectedSwings, Misses = expectedMisses, Reason = "prefer_attack_1v1" };
            }
        }
        return { Allow = true, Swings = expectedSwings, Misses = expectedMisses, Reason = "ok" };
    }
}) F[_k] <- _v;
