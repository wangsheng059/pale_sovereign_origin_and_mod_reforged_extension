// Injected only by the full roster diagnostic into units.nut.
    /*OFFLINE_SERIALIZERS*/
    local PF=::BGP.Autopilot.Frontline;
    local function exportSheet(hero,unit,n)
    {
        local map=::Tactical.getMapSize(), tile=unit.getTile(), ids={}, sk=unit.getSkills();
        ids[hero.getID()] <- true;ids[unit.getID()] <- true;
        unit.setHitpoints(unit.getHitpointsMax());
        unit.setActionPoints(unit.getActionPointsMax());
        unit.setFatigue(0);
        local ctx={
            u=unit,ut=tile,tx=tile.SquareCoords.X,ty=tile.SquareCoords.Y,isAlly=false,
            uSk=sk,uFlags=unit.getFlags(),cp=unit.getCurrentProperties(),actor=hero,agent=hero.getAIAgent(),
            rootID=hero.getID(),curRound=::Time.getRound(),mapW=map.X,mapH=map.Y,visIds=ids,
            visActors=[hero,unit],cmbIsActive=false,offTrUnspent=false
        };
        local wire=PF.serializeSnapshotActor(ctx,sk.getSkillByID("effects.pale_necropolis_ride"));
        local chunk="", index=0;
        for (local i=0;i<wire.len();++i)
        {
            local ch=wire.slice(i,i+1);
            chunk+=ch==" "?"%20":ch=="%"?"%25":ch;
            if (chunk.len()>=375 || i+1==wire.len())
            {
                T.logPair("row_"+n,{seq=index++,wire=chunk});
                chunk="";
            }
        }
    }