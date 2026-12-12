-- Bastion Hub | Anime Reborn | Client build
-- MacLib by Proton Utilities, release 9.Maclib.
--[[
MIT License

Copyright (c) 2024 Proton Utilities

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
]]
local function createMacLib()
    local source = game:HttpGet("https://github.com/biggaboy212/Maclib/releases/download/9.Maclib/maclib.txt")
    source = source:gsub('local newGui = Instance.new%("ScreenGui"%)', 'local newGui = Instance.new("ScreenGui")\nnewGui.Name = "BastionAnimeReborn"', 1)
    local compiled, problem = loadstring(source, "Bastion.MacLib")
    assert(compiled, problem)
    return compiled()
end
-- Lobby reward collector. Eligibility and requests mirror the supplied game client.
local function installLobbyCollector(C)
    local H,RS,P=C.H,C.RS,C.Player
    local R={Alive=true,Busy=false,InitialDone=false,Started=os.clock(),Requested=0,Confirmed=0,Errors={},Pending={},Next={}}
    local ui=C.Events:FindFirstChild("UiCommunication")
    local loaded={}
    local function alive()return R.Alive and H.Alive and game.PlaceId==17046374415 end
    local function field(key)local value=C.Field(key);return type(value)=="table" and value or {}end
    local function module(parent,name)
        if loaded[name] then return loaded[name]end
        local source=parent and parent:FindFirstChild(name)
        if not source then return nil end
        setthreadidentity(2)
        local ok,value=pcall(require,source)
        setthreadidentity(8)
        if ok then loaded[name]=value;return value end
        R.Errors[name]=tostring(value)
    end
    local function protected(label,fn)
        local ok,reason=pcall(fn)
        setthreadidentity(8)
        if not ok then R.Errors[label]=tostring(reason)else R.Errors[label]=nil end
    end
    local function invoke(remote,...)
        assert(remote,"Claim service unavailable")
        local args=table.pack(...)
        local done,ok,response=false,false,nil
        task.spawn(function()
            if not alive()then done=true;return end
            ok,response=pcall(remote.InvokeServer,remote,table.unpack(args,1,args.n));done=true
        end)
        local deadline=os.clock()+10
        repeat task.wait(0.1)until done or not alive() or os.clock()>deadline
        assert(alive(),"Collection stopped")
        assert(done,"Claim service timed out")
        assert(ok,response)
        return response
    end
    local function submit(key,stamp,send,confirmed)
        if not alive()then return end
        key=key..":"..tostring(stamp)
        if R.Pending[key] or os.clock()<(R.Next[key] or 0)then return end
        R.Pending[key]={Check=confirmed,At=os.clock()}
        R.Requested+=1;R.LastClaim=key
        local ok,response=pcall(send)
        setthreadidentity(8)
        if not ok or response==false or (type(response)=="table" and response.Result==false)then
            R.Pending[key]=nil;R.Next[key]=os.clock()+60
            R.Errors[key]=ok and tostring(type(response)=="table" and response.Message or "Claim not accepted")or tostring(response)
        elseif type(response)=="table" and response.Result==true then
            R.Pending[key]=nil;R.Next[key]=os.clock()+60;R.Confirmed+=1;R.Errors[key]=nil
        end
        if alive()then task.wait(0.35)end
    end
    local function send(path,...)
        assert(ui,"Lobby claim requests unavailable")
        if alive()then ui:FireServer(path,...)end
    end
    local function reconcile()
        for key,pending in pairs(R.Pending)do
            local ok,done=pcall(pending.Check)
            if ok and done then
                R.Pending[key]=nil;R.Next[key]=os.clock()+60;R.Confirmed+=1;R.Errors[key]=nil
            elseif os.clock()-pending.At>45 then
                R.Pending[key]=nil;R.Next[key]=os.clock()+60;R.Errors[key]="Claim not confirmed yet"
            end
        end
    end
    local function claimedAll(list,level)
        for i=1,level do if not table.find(list,i)then return false end end
        return true
    end
    local function levels()
        local level=math.max(0,math.floor(tonumber(C.Field("Level"))or 0))
        local claimed=field("ClaimedLevelRewards")
        if level>0 and not claimedAll(claimed,level)and not P:GetAttribute("ClaimingLevelPrizes")then
            submit("Level",level..":"..#claimed,function()send("LevelRewards/ClaimEverything")end,
                function()return claimedAll(field("ClaimedLevelRewards"),level)end)
        end
        local index=field("IndexData")
        local max=math.max(0,math.floor(tonumber(index.IndexLevel)or 0))
        local rewards=type(index.ClaimedLevelRewards)=="table" and index.ClaimedLevelRewards or {}
        if max>0 and not claimedAll(rewards,max)and not P:GetAttribute("ClaimingIndexPrizes")then
            submit("Unit index",max..":"..#rewards,function()send("UnitIndex/ClaimAllPrizes")end,
                function()local data=field("IndexData");return claimedAll(data.ClaimedLevelRewards or {},max)end)
        end
    end
    local function daily()
        for _,entry in ipairs({{"DailyRewardsData","DailyRewards"},{"WelcomeBackData","WelcomeBack"}})do
            local name,path=entry[1],entry[2]
            local data=field(name)
            local current,claimed=tonumber(data.CurrentDay)or 0,tonumber(data.ClaimedDays)or 0
            if current>claimed then
                submit(path,tostring(data.LastDay)..":"..current,function()send(path.."/ClaimCurrentDay")end,
                    function()return (tonumber(field(name).ClaimedDays)or 0)>=current end)
            end
        end
    end
    local function quests()
        local data=field("Quests")
        local registry=module(RS.Libs,"RegistryAPI")
        local definitions=registry and registry.registry and registry.registry.Quests or {}
        local remote=C.Events:FindFirstChild("Quests")
        if not remote then return end
        for name,progress in pairs(type(data.ActiveQuests)=="table" and data.ActiveQuests or {})do
            local definition=definitions[name]
            local cfg=definition and definition.configuration
            local needed=cfg and tonumber(cfg.PointsNeeded)
            if needed and (tonumber(progress)or 0)>=math.max(0,needed)then
                submit("Quest "..name,tostring(data.Day)..":"..tostring(data.Week),function()return invoke(remote,"ClaimQuest",name)end,
                    function()return (field("Quests").ActiveQuests or {})[name]==nil end)
            end
        end
        local board=C.Events:FindFirstChild("JJKQuestBoard")
        local jjk=board and type(data.JJKBoard)=="table" and module(RS.Libs,"JJKQuests")
        if jjk then
            local day,week=jjk.clock()
            local normalized=jjk.normalize(data.JJKBoard,day,week)
            for _,quest in ipairs(jjk.QUESTS)do
                if jjk.progress(quest,normalized).ready then
                    submit("Quest board "..quest.id,day..":"..week,function()return invoke(board,"Claim",quest.id)end,
                        function()return not jjk.progress(quest,jjk.normalize(field("Quests").JJKBoard,day,week)).ready end)
                end
            end
        end
    end
    local function guide()
        local data=field("Guidebook")
        if not next(data)then return end
        local config=module(RS.Libs,"GuidebookConfig")
        if not config then return end
        for _,quest in ipairs(config.Quests)do
            local _,complete,claimed=config.stateOf(data,quest)
            if complete and not claimed and not config.isLocked(data,quest)then
                submit("Guide "..quest.Id,data.Version or 1,function()send("Guidebook/Claim",quest.Id)end,
                    function()return field("Guidebook").Claimed and field("Guidebook").Claimed[quest.Id]==true end)
            end
        end
        local _,ready,claimed=config.finalState(field("Guidebook"))
        if ready and not claimed then
            submit("Guide final",data.Version or 1,function()send("Guidebook/Claim",config.Final.Id)end,
                function()return field("Guidebook").FinalClaimed==true end)
        end
    end
    local function passes()
        for _,entry in ipairs({{"BattlepassData","Battlepass/ClaimRewards"},{"EventBattlepassData","Battlepass/ClaimEventRewards"}})do
            local name,path=entry[1],entry[2]
            local data=field(name)
            local level=tonumber(data.Level)or 0
            if (tonumber(data.ClaimedFree)or 0)<level or (data.HasPremium==true and (tonumber(data.ClaimedPremium)or 0)<level)then
                submit(path,tostring(data.BattlepassName)..":"..level..":"..tostring(data.ClaimedFree)..":"..tostring(data.ClaimedPremium),function()send(path)end,
                    function()local now=field(name);return (tonumber(now.ClaimedFree)or 0)>=level and (data.HasPremium~=true or (tonumber(now.ClaimedPremium)or 0)>=level)end)
            end
        end
    end
    local function bingo()
        local data=field("BingoData")
        if type(data.Quests)~="table"then return end
        local registry=module(RS.Libs,"RegistryAPI")
        local definitions=registry and registry.registry and registry.registry.BingoQuests or {}
        for id,quest in pairs(data.Quests)do
            local cfg=definitions[quest.QuestName]
            if cfg and not quest.Claimed and (tonumber(quest.Progress)or 0)>=(tonumber(cfg.MaxProgress)or math.huge)then
                submit("Bingo square "..id,data.NextBingoIn,function()send("Bingo/ClaimSquare",id)end,
                    function()return (field("BingoData").Quests or {})[id] and field("BingoData").Quests[id].Claimed==true end)
            end
        end
        local function complete(points)
            for _,id in ipairs(points)do if not(data.Quests[id]and data.Quests[id].Claimed)then return false end end
            return true
        end
        local rows={}
        for i=1,3 do
            rows["H_"..i]={i..",1",i..",2",i..",3"}
            rows["V_"..i]={"1,"..i,"2,"..i,"3,"..i}
        end
        rows.D_1={"1,1","2,2","3,3"};rows.D_2={"1,3","2,2","3,1"}
        for id,points in pairs(rows)do
            if complete(points)and not table.find(data.Claimed or {},id)then
                submit("Bingo row "..id,data.NextBingoIn,function()send("Bingo/ClaimRow",{id})end,
                    function()return table.find(field("BingoData").Claimed or {},id)~=nil end)
            end
        end
    end
    local function ranked()
        for id,entry in pairs(field("LeaderboardData").PendingRewards or {})do
            submit("Leaderboard "..id,tostring(entry.Season)..":"..tostring(entry.Rank),function()send("LeaderboardRewards/ClaimPrize",id)end,
                function()return (field("LeaderboardData").PendingRewards or {})[id]==nil end)
        end
        for id,entry in pairs(field("TournamentsData").PreviousResults or {})do
            if entry.RewardsToClaim and not entry.ClaimedRewards then
                submit("Tournament "..id,"reward",function()send("TournamentRewards/ClaimPrize",id)end,
                    function()local current=(field("TournamentsData").PreviousResults or {})[id];return not current or current.ClaimedRewards==true end)
            end
        end
        local tower=field("HellTowerData")
        local data=module(RS:FindFirstChild("Registry"),"HellTowerData")
        local remote=C.Events:FindFirstChild("HellTowerClaimRewards")
        if data and remote then
            if type(tower.HeldRewards)=="table"and next(tower.HeldRewards)then
                local count=#tower.HeldRewards
                submit("Castle held rewards",tostring(tower.SeasonId)..":"..count,function()if alive()then remote:FireServer()end end,
                    function()return #(field("HellTowerData").HeldRewards or {})<count end)
            end
            local candidates={}
            for floor in pairs(data.MilestoneRewards or {})do
                if type(floor)=="number"then table.insert(candidates,floor)end
            end
            if type(data.MilestoneAt)=="function"then
                for floor=110,tonumber(tower.HighestRoom)or 0,tonumber(data.PostMilestoneEvery)or 10 do
                    if data.MilestoneAt(floor)then table.insert(candidates,floor)end
                end
            end
            table.sort(candidates)
            for _,floor in ipairs(candidates)do
                if floor<=(tonumber(tower.HighestRoom)or 0)and not(tower.ClaimData or {})[tostring(floor)]then
                    submit("Castle milestones",tostring(tower.SeasonId)..":"..tower.HighestRoom,function()if alive()then remote:FireServer()end end,
                        function()return (field("HellTowerData").ClaimData or {})[tostring(floor)]==true end)
                    break
                end
            end
        end
    end
    local inbox,nextInbox={},0
    local function gifts()
        local remote=C.Events:FindFirstChild("GetGiftInboxData")
        if not remote then return end
        if os.clock()>=nextInbox and not P:GetAttribute("GiftInboxRequestCooldown")then
            nextInbox=os.clock()+30
            local response=invoke(remote)
            if type(response)=="table"then inbox={};for _,gift in pairs(response)do if gift.UUID then inbox[gift.UUID]=gift end end end
        end
        for uuid in pairs(inbox)do
            if not P:GetAttribute("ClaimGiftCooldown")then
                submit("Gift "..uuid,"inbox",function()send("GiftInbox/ClaimGift",uuid)end,function()return inbox[uuid]==nil end)
            end
        end
    end
    local function teamEvents()
        local team=field("TeamEventData")
        if not next(team)then return end
        for _,entry in ipairs({{"Battlepass","TeamEventData","TeamEvent/ClaimRewards"},{"GlobalBattlepass","GlobalTeamEventData","TeamEvent/ClaimGlobalRewards"}})do
            local pass=team[entry[1]]
            if type(pass)=="table"then
                local config=module(RS.Registry,entry[2])
                local souls=tonumber(team.ContributedSouls)or 0
                local count=RS:FindFirstChild("TeamEventCount")
                local global=count and tonumber(count:GetAttribute(team.Team))or 0
                for id,level in pairs(config and config.LevelData or {})do
                    if type(id)=="number"and souls>=(tonumber(level.Exp)or math.huge)and (entry[1]~="GlobalBattlepass"or global>=(tonumber(level.Global)or math.huge))then
                        local claimed=pass.Claimed or {}
                        if not table.find(claimed.Regular or {},id)or(pass.HasPremium and not table.find(claimed.Premium or {},id))then
                            submit(entry[3],tostring(pass.BattlepassName)..":"..id,function()send(entry[3])end,function()
                                local now=field("TeamEventData")[entry[1]]or {};local done=now.Claimed or {}
                                return table.find(done.Regular or {},id)~=nil and(not pass.HasPremium or table.find(done.Premium or {},id)~=nil)
                            end)
                            break
                        end
                    end
                end
            end
        end
    end
    function R.Scan()
        if not alive()or R.Busy then return end
        R.Busy=true
        reconcile()
        for _,entry in ipairs({{"Daily rewards",daily},{"Quests",quests},{"Guide",guide},{"Level and index",levels},
            {"Battle passes",passes},{"Bingo",bingo},{"Ranked rewards",ranked},{"Event rewards",teamEvents},{"Gifts",gifts}})do
            if not alive()then break end
            protected(entry[1],entry[2])
        end
        reconcile();R.Busy=false;R.InitialDone=true
        if C.Label and alive()then
            setthreadidentity(8)
            C.Label:UpdateName(R.Requested==0 and "Auto collect · no claimable rewards"or "Auto collect · "..R.Confirmed.." claims confirmed")
        end
    end
    function R.Destroy()R.Alive=false end
    local function refresh()
        if next(field("Guidebook"))then protected("Guide refresh",function()send("Guidebook/Refresh")end)end
        for _,entry in ipairs({{"DailyRewardsData","DailyRewards"},{"WelcomeBackData","WelcomeBack"}})do
            if next(field(entry[1]))then protected(entry[2].." refresh",function()send(entry[2].."/UpdateDays")end)end
        end
    end
    if alive()then task.spawn(function()
        setthreadidentity(8)
        -- Refresh the same progress/day records that the native windows refresh on opening.
        refresh()
        local refreshAt=os.clock()+60
        R.Scan()
        -- Short follow-up passes pick up rewards unlocked by earlier claims (including Guide quests).
        for _=1,3 do if not alive()then return end;task.wait(1);R.Scan()end
        while alive()do task.wait(15);if alive()then
            if os.clock()>=refreshAt then refreshAt=os.clock()+60;refresh()end
            R.Scan()
        end end
    end)end
    return R
end

-- Session and lobby extensions. All game actions use Anime Reborn's own requests.
local function installFeatures(C)
    local H,S,P,RS,HTTP=C.H,C.S,C.Player,C.RS,C.HTTP
    local F={Alive=true,Started=os.clock(),Runs=0,Wins=0,Losses=0,Rewards={},Errors={},Restores={}}
    local sessionFile=C.Folder.."/session.json"
    local sessionStarted=os.time()
    if C.FS then pcall(function()
        if not isfile(sessionFile) then return end
        local saved=HTTP:JSONDecode(readfile(sessionFile))
        if type(saved)~="table" or saved.Version~=1 then return end
        for _,key in ipairs({"Runs","Wins","Losses"})do
            if type(saved[key])=="number" and saved[key]>=0 and saved[key]<1e9 then F[key]=saved[key]end
        end
        if type(saved.Started)=="number" and saved.Started>0 and saved.Started<=os.time() then sessionStarted=saved.Started end
        if type(saved.Rewards)=="table" then for key,value in pairs(saved.Rewards)do
            if type(key)=="string" and type(value)=="number" and math.abs(value)<1e12 then F.Rewards[key]=value end
        end end
    end)end
    local function saveSession()
        if not C.FS then return end
        local data={Version=1,Started=sessionStarted,Runs=F.Runs,Wins=F.Wins,Losses=F.Losses,Rewards=F.Rewards}
        local raw=HTTP:JSONEncode(data)
        writefile(sessionFile..".pending",raw)
        assert(readfile(sessionFile..".pending")==raw,"Session save verification failed")
        writefile(sessionFile,raw)
    end
    local widgets=C.Widgets
    local run=game:GetService("RunService")
    local tp=game:GetService("TeleportService")
    local lighting=game:GetService("Lighting")
    local function attempt(label,fn)
        local ok,value=pcall(fn)
        if not ok then
            local message=tostring(value)
            if F.Errors[label]~=message then F.Errors[label]=message;C.Status(label..": "..message) end
        else F.Errors[label]=nil end
        return ok,value
    end
    local function toggle(sec,label,key,changed)
        local control
        control=sec:Toggle({Name=label,Default=S[key],Callback=function(value)
            S[key]=value;C.Save()
            if changed then attempt(label,function() changed(value) end) end
        end})
        widgets[key]=control
        return control
    end
    local function delay(sec,label,key)
        widgets[key]=sec:Slider({Name=label,Minimum=0,Maximum=120,Default=S[key],Precision=1,Callback=function(value)
            S[key]=math.clamp(value,0,120);C.Save()
        end})
    end
    local function job(label,fn)
        if F[label] then return end
        F[label]=true
        task.spawn(function()
            setthreadidentity(8)
            if F.Alive then attempt(label,fn) end
            F[label]=nil
        end)
    end
    local nextJoin,nextStart,nextSummon,nextReady=0,0,0,0
    local queueState
    local queueRemote=C.Events:FindFirstChild("PlayQueue")
    local uiRemote=C.Events:FindFirstChild("UiCommunication")
    local function joinSelection()
        local choice=C.LobbyChoice()
        if S.LobbyMode=="Tower" then
            local event=C.Events:FindFirstChild("HellTower")
            assert(event,"Infinity Castle requests unavailable here")
            event:FireServer(choice.Floor or 1,choice.Difficulty or "Normal")
            C.Status("Infinity Castle entry requested")
            return
        end
        assert(uiRemote,"Join requests are available in the lobby")
        assert(choice.Map and choice.Act and table.find(C.ScenarioIds(choice.Map,S.LobbyMode),choice.Act),"Select a map and stage first")
        local payload={GameScenarioID=tonumber(choice.Act),GameType=S.LobbyMode,MapName=choice.Map,
            MapDisplayName=choice.Map,Difficulty=choice.Difficulty,FriendsOnly=true}
        -- The same requirement checks used by the native map selector preserve locks and entry costs.
        local requirements=RS.Libs:FindFirstChild("QueueLibrary")
        if requirements then
            local lib=C.GameModule(requirements)
            payload.Owner=P;payload.Currency="CandyKey"
            local allowed,reason=lib:CheckRequirements(P,payload)
            setthreadidentity(8)
            payload.Owner=nil
            assert(allowed==true,type(allowed)=="string" and allowed or tostring(reason or "Stage is locked or requires an entry item"))
        end
        if not S.AutoJoin or not H.Alive then return end
        uiRemote:FireServer("PlayQueue/Create",payload)
        setthreadidentity(8)
        C.Status("Queue requested: "..choice.Map.." · Act "..choice.Act)
    end
    if queueRemote then C.Connect(queueRemote.OnClientEvent,function(kind,data)
        if kind=="State" and type(data)=="table" then
            if not queueState then nextStart=os.clock()+S.StartDelay end
            queueState=data
        elseif kind=="Closed" then queueState=nil;nextJoin=os.clock()+math.max(5,S.JoinDelay) end
    end) end
    local autoLobby=C.Section("Lobby","Auto join & start","Right")
    widgets.JoinStatus=autoLobby:Label({Text="Uses your saved game mode, map, stage and difficulty"})
    toggle(autoLobby,"Auto join & start","AutoJoin",function()nextJoin=os.clock()+S.JoinDelay;nextStart=os.clock()+S.StartDelay end)
    delay(autoLobby,"Join delay (seconds)","JoinDelay")
    delay(autoLobby,"Start delay (seconds)","StartDelay")
    autoLobby:Button({Name="Leave queue",Callback=function()
        if uiRemote then uiRemote:FireServer("PlayQueue/Leave") end
        S.AutoJoin=false;widgets.AutoJoin:UpdateState(false);C.Save()
    end})
    local summonFolder=C.Events:FindFirstChild("Summoning")
    local summonEvent=summonFolder and summonFolder:FindFirstChild("SummonEvent")
    local summonPlanModule=RS.Libs:FindFirstChild("SummonPlan")
    local summonPlan=summonPlanModule and C.GameModule(summonPlanModule)
    local functionsModule=RS.Libs:FindFirstChild("GameFunctions")
    local gameFunctions=functionsModule and C.GameModule(functionsModule)
    local summonPending
    local function inventoryCount()
        local inventory=C.Field("Inventory")
        local count=0
        for _ in pairs(inventory and inventory.Units or {}) do count+=1 end
        return inventory,count
    end
    local function summon()
        assert(summonEvent,"Summoning is available in the lobby")
        if P:GetAttribute("Summoning")==true then return end
        local inventory,count=inventoryCount()
        local n=S.SummonCount=="x10" and 10 or 1
        assert(inventory and tonumber(inventory.MaxUnitStorage),"Inventory data unavailable")
        assert(count+n<=inventory.MaxUnitStorage,"Unit storage is full")
        local vip=gameFunctions and gameFunctions:HasVIP(C.Profile) or false
        local cost=summonPlan and summonPlan.split(n,vip).cost or (n==10 and (vip and 400 or 500) or 50)
        local gems=(C.Field("Currencies") or {}).Gems
        assert(type(gems)=="number" and gems>=cost,"Not enough gems")
        if not S.AutoSummon or not H.Alive then return end
        summonPending={At=os.clock(),Gems=gems,Count=count}
        summonEvent:FireServer(n==10 and "Summon10" or "Summon1")
        C.Status("Summon requested · "..S.SummonCount)
    end
    local summonSection=C.Section("Lobby","Auto summon","Right")
    toggle(summonSection,"Auto summon","AutoSummon",function()nextSummon=os.clock()+S.SummonDelay;summonPending=nil end)
    widgets.SummonCount=summonSection:Dropdown({Name="Summon amount",Options={"x1","x10"},Default=S.SummonCount=="x10" and 2 or 1,Callback=function(value)
        if table.find({"x1","x10"},value) then S.SummonCount=value;C.Save() end
    end})
    delay(summonSection,"Summon delay (seconds)","SummonDelay")
    summonSection:Label({Text="Standard gem banner · stops on insufficient gems, full storage or timeout"})
    local match=C.Section("Match","Match timing","Right")
    toggle(match,"Auto ready","AutoReady",function()nextReady=os.clock()+S.ReadyDelay end)
    delay(match,"Ready delay (seconds)","ReadyDelay")
    delay(match,"Skip wave delay (seconds)","SkipDelay")
    delay(match,"After-match delay (seconds)","EndDelay")
    local macros=C.Section("Macros","Automatic playback","Right")
    toggle(macros,"Auto playback every match","AutoPlayback",function(enabled)
        if enabled then H.AutoDone=false;H.AutoAt=os.clock()+2
        else H.Serial+=1;C.StopPlayback() end
    end)
    macros:Label({Text="Uses Macro Map assignments. Recordings save when stopped and at match end."})
    local importSection=C.Section("Macros","Import / export macros","Right")
    local importLink,importName="",""
    importSection:Input({Name="Discord macro link",Placeholder="[Kero]https://cdn.discordapp.com/attachments/…",Callback=function(value)importLink=value end})
    importSection:Input({Name="Imported macro name",Placeholder="Optional",Callback=function(value)importName=value end})
    local function importMacro(link,name)
        assert(not H.Recording and not H.Playing,"Stop recording and playback first")
        assert(C.FS,"File APIs are required to save an imported macro")
        assert(type(link)=="string","Paste a Discord attachment link")
        local url=link:match("^%s*(.-)%s*$"):gsub("^%[Kero%]","")
        assert(#url<=4096 and not url:find("[%s%c<>\\]"),"Paste one complete Discord attachment link")
        local host,path=url:match("^https://([^/%?#]+)(/[^#]*)$")
        assert((host=="cdn.discordapp.com" or host=="media.discordapp.net") and path:match("^/attachments/%d+/%d+/[^%?#]+"),"Use a Discord file attachment link")
        local response=request({Url=url,Method="GET",Headers={Accept="application/json"}})
        assert(type(response)=="table" and tonumber(response.StatusCode)==200,"Macro download failed; the Discord link may have expired")
        assert(type(response.Body)=="string" and #response.Body<=200*1024,"Macro exceeds 200 KB")
        local data=HTTP:JSONDecode(response.Body:gsub("^\239\187\191",""))
        assert(type(data)=="table" and data.Game=="Anime Reborn","Import an Anime Reborn macro; other games are incompatible")
        assert(C.ValidMacro(data) and #data.Actions>0,"Unsupported or invalid Anime Reborn macro format")
        local count=0
        local placed={}
        for key,action in pairs(data.Actions) do
            count+=1
            assert(type(key)=="number" and key%1==0 and key>=1 and key<=#data.Actions,"Actions must be a list")
            if action.Kind=="Place" then assert(not placed[action.Id],"Duplicate unit placement ID");placed[action.Id]=true
            else assert(placed[action.Id],"Action references a missing unit placement") end
        end
        assert(count==#data.Actions,"Actions must be a contiguous list")
        assert(RS.Registry.Maps:FindFirstChild(data.Map),"Macro map is unavailable in this game")
        assert(not H.Recording and not H.Playing and H.Alive,"Import cancelled while macro state changed")
        name=tostring(name or ""):match("^%s*(.-)%s*$")
        if name=="" then name=data.Name end
        assert(#name>0 and #name<=100,"Macro names must contain 1–100 characters")
        local base,suffix=name,1
        local function exists()
            for _,m in pairs(S.Macros)do if m.Map==data.Map and m.Name==name then return true end end
        end
        while exists() do suffix+=1;name=base.." ("..suffix..")" end
        -- Copy only the supported schema; never execute downloaded text.
        local clean={Game="Anime Reborn",Version=1,Name=name,Map=data.Map,Actions=data.Actions}
        local id=HTTP:GenerateGUID(false)
        S.Macros[id]=clean;S.Selected=id;C.Save();C.RefreshMacros()
        C.Status("Imported "..name.." · "..#data.Actions.." actions")
        return id
    end
    F.ImportMacro=importMacro
    importSection:Button({Name="Import macro",Callback=function()job("Import macro",function()importMacro(importLink,importName)end)end})
    importSection:Button({Name="Export selected macro",Callback=function()attempt("Export macro",function()
        assert(not H.Recording,"Stop recording first")
        local m=assert(S.Macros[S.Selected],"Select a macro first")
        local export={Game="Anime Reborn",Version=1,Name=m.Name,Map=m.Map,Actions=m.Actions}
        local json=HTTP:JSONEncode(export)
        if C.FS then writefile(C.Folder.."/macro-export.json",json) end
        if type(setclipboard)=="function" then setclipboard(json) end
        C.Status("Macro exported"..(type(setclipboard)=="function" and " to clipboard" or " to macro-export.json"))
    end)end})
    -- Reversible client-only presentation. Originals are retained for off/unload.
    local function restoreAll(entries)
        for object,properties in pairs(entries)do
            for property,value in pairs(properties)do pcall(function()object[property]=value end)end
        end
        table.clear(entries)
    end
    local boosted={}
    local quality
    local function remember(entries,object,property,newValue)
        local values=entries[object]
        if not values then values={};entries[object]=values end
        if values[property]==nil then values[property]=object[property] end
        object[property]=newValue
    end
    local function boostObject(d)
        if d:IsA("ParticleEmitter") or d:IsA("Trail") or d:IsA("Beam") or d:IsA("Smoke") or d:IsA("Fire") or d:IsA("Sparkles") then
            remember(boosted,d,"Enabled",false)
        elseif d:IsA("PostEffect") then remember(boosted,d,"Enabled",false)
        elseif d:IsA("BasePart") then remember(boosted,d,"CastShadow",false) end
    end
    local function fpsBoost(enabled)
        if not enabled then
            restoreAll(boosted)
            if quality then pcall(function()settings().Rendering.QualityLevel=quality end);quality=nil end
            return
        end
        if not quality then pcall(function()quality=settings().Rendering.QualityLevel;settings().Rendering.QualityLevel=Enum.QualityLevel.Level01 end)end
        remember(boosted,lighting,"GlobalShadows",false)
        for _,d in ipairs(workspace:GetDescendants())do boostObject(d)end
        for _,d in ipairs(lighting:GetChildren())do boostObject(d)end
    end
    C.Connect(workspace.DescendantAdded,function(d)if S.FPSBoost then attempt("FPS boost",function()boostObject(d)end)end end)
    C.Connect(lighting.ChildAdded,function(d)if S.FPSBoost then attempt("FPS boost",function()boostObject(d)end)end end)
    local hiddenNames={}
    local function hideNames(enabled)
        if not enabled then restoreAll(hiddenNames);return end
        local character=P.Character
        if not character then return end
        for _,d in ipairs(character:GetDescendants())do
            if d:IsA("Humanoid") then remember(hiddenNames,d,"DisplayDistanceType",Enum.HumanoidDisplayDistanceType.None)
            elseif d:IsA("BillboardGui") then remember(hiddenNames,d,"Enabled",false)end
        end
    end
    local root=game:GetService("CoreGui"):FindFirstChild("BastionAnimeReborn",true)
    local hiddenText={}
    local nameSync=false
    local function conceal(d)
        if not S.HideUser or nameSync or not (d:IsA("TextLabel") or d:IsA("TextButton") or d:IsA("TextBox")) then return end
        if root and d:IsDescendantOf(root) then return end -- MacLib has its own user-info switch.
        local text=d.Text
        local replacement=text
        for _,name in ipairs({P.Name,P.DisplayName})do
            if name and name~="" then local escaped=name:gsub("([^%w])","%%%1");replacement=replacement:gsub(escaped,"Player")end
        end
        if replacement~=text then nameSync=true;remember(hiddenText,d,"Text",replacement);nameSync=false end
    end
    local watched=setmetatable({},{__mode="k"})
    local function watchText(d)
        if watched[d] or not (d:IsA("TextLabel") or d:IsA("TextButton") or d:IsA("TextBox"))then return end
        watched[d]=true
        C.Connect(d:GetPropertyChangedSignal("Text"),function()if S.HideUser then conceal(d)end end)
        conceal(d)
    end
    local playerGui=P:WaitForChild("PlayerGui")
    C.Connect(playerGui.DescendantAdded,watchText)
    local function hideUser(enabled)
        C.Window:SetUserInfoState(not enabled)
        if not enabled then nameSync=true;restoreAll(hiddenText);nameSync=false;return end
        for _,d in ipairs(playerGui:GetDescendants())do watchText(d);conceal(d)end
    end
    C.Connect(P.CharacterAdded,function(character)
        if S.HideName then task.defer(function()if F.Alive then hideNames(true)end end)end
        C.Connect(character.DescendantAdded,function()if S.HideName then hideNames(true)end end)
    end)
    local screen=Instance.new("ScreenGui")
    screen.Name="BastionSession";screen.ResetOnSpawn=false;screen.IgnoreGuiInset=true;screen.DisplayOrder=2147483646
    screen.Parent=(type(gethui)=="function" and gethui()) or game:GetService("CoreGui")
    local cover=Instance.new("Frame");cover.Name="Cover";cover.Size=UDim2.fromScale(1,1);cover.BackgroundColor3=Color3.new(0,0,0);cover.BorderSizePixel=0;cover.Visible=false;cover.Parent=screen
    local dashboard=Instance.new("TextLabel");dashboard.Name="Dashboard";dashboard.Size=UDim2.new(1,-40,1,-100);dashboard.Position=UDim2.fromOffset(20,20)
    dashboard.BackgroundTransparency=1;dashboard.TextColor3=Color3.fromRGB(235,235,245);dashboard.Font=Enum.Font.GothamMedium;dashboard.TextSize=22;dashboard.TextWrapped=true;dashboard.Parent=cover
    local restoreButton=Instance.new("TextButton");restoreButton.Name="Restore";restoreButton.Text="Restore screen";restoreButton.Size=UDim2.fromOffset(180,42);restoreButton.Position=UDim2.new(0.5,-90,1,-62)
    restoreButton.BackgroundColor3=Color3.fromRGB(30,30,40);restoreButton.TextColor3=Color3.new(1,1,1);restoreButton.TextSize=16;restoreButton.Parent=cover
    local renderingDisabled=false
    local windowWasOpen
    local function overlay()
        cover.Visible=S.BlackScreen or S.AFKDashboard
        dashboard.Visible=S.AFKDashboard
        if cover.Visible~=renderingDisabled then
            if cover.Visible then windowWasOpen=C.Window:GetState();C.Window:SetState(false)
            elseif windowWasOpen~=nil then C.Window:SetState(windowWasOpen);windowWasOpen=nil end
            run:Set3dRenderingEnabled(not cover.Visible);renderingDisabled=cover.Visible
        end
    end
    C.Connect(restoreButton.MouseButton1Click,function()
        S.BlackScreen=false;S.AFKDashboard=false
        widgets.BlackScreen:UpdateState(false);widgets.AFKDashboard:UpdateState(false);C.Save();overlay()
    end)
    local session=C.Section("Session","Session controls")
    toggle(session,"AFK dashboard","AFKDashboard",overlay)
    toggle(session,"Black screen","BlackScreen",overlay)
    toggle(session,"Hide name","HideName",hideNames)
    toggle(session,"Hide user","HideUser",hideUser)
    toggle(session,"FPS boost","FPSBoost",fpsBoost)
    local moveKey="BastionRebornMove"
    local moveRoot,moveCenter,moveHumanoid,movePoint
    local function stopMoving()
        run:UnbindFromRenderStep(moveKey)
        if moveHumanoid and moveHumanoid.Parent then pcall(function()moveHumanoid:Move(Vector3.new(0,0,0),false)end)end
        moveRoot=nil;moveCenter=nil;moveHumanoid=nil
    end
    local function moveAround(enabled)
        stopMoving()
        if not enabled then return end
        run:BindToRenderStep(moveKey,201,function()
            if not F.Alive or not H.Alive then stopMoving();return end
            if H.Recording or H.Queued or C.State("GameFinished") then
                if moveHumanoid and moveHumanoid.Parent then moveHumanoid:Move(Vector3.new(0,0,0),false)end
                return
            end
            local character=P.Character
            local humanoid=character and character:FindFirstChildOfClass("Humanoid")
            local part=character and character:FindFirstChild("HumanoidRootPart")
            if not humanoid or not part or humanoid.Health<=0 or humanoid.Sit then return end
            if part~=moveRoot then moveRoot=part;moveHumanoid=humanoid;moveCenter=part.Position;movePoint=0 end
            local function direction()
                local angle=movePoint*math.pi/4
                local delta=moveCenter+Vector3.new(math.cos(angle)*4,0,math.sin(angle)*4)-part.Position
                return Vector3.new(delta.X,0,delta.Z)
            end
            local delta=direction()
            if delta.Magnitude<1 then movePoint=(movePoint+1)%8;delta=direction()end
            humanoid:Move(delta.Magnitude>0.1 and delta.Unit or Vector3.new(0,0,0),false)
        end)
    end
    toggle(session,"Move around","MoveAround",moveAround)
    toggle(session,"Anti-AFK","AntiAFK")
    toggle(session,"Auto rejoin","AutoRejoin",function()F.DisconnectedAt=nil;F.RejoinAttempts=0 end)
    delay(session,"Rejoin delay (seconds)","RejoinDelay")
    session:Label({Text="Rejoins the lobby after a disconnect; Auto join can resume your saved match selection"})
    session:Button({Name="Reset dashboard session",Callback=function()
        F.Runs=0;F.Wins=0;F.Losses=0;F.Rewards={};sessionStarted=os.time()
        attempt("Save session",saveSession);C.Status("Dashboard session reset")
    end})
    C.Connect(P.Idled,function()
        if not S.AntiAFK then return end
        attempt("Anti-AFK",function()
            local user=game:GetService("VirtualUser")
            user:CaptureController();user:ClickButton2(Vector2.new())
        end)
    end)
    C.Connect(game:GetService("GuiService").ErrorMessageChanged,function(message)
        local lower=tostring(message):lower()
        if lower:find("disconnect",1,true) or lower:find("connection",1,true) or lower:find("kicked",1,true) then
            F.DisconnectedAt=F.DisconnectedAt or os.clock();F.RejoinAttempts=0
        end
    end)
    C.Connect(tp.TeleportInitFailed,function(player)
        if player==P then H.Queued=false;F.RejoinAt=os.clock()+10;nextJoin=os.clock()+10 end
    end)
    local autoScale=C.Section("UI Settings","Automatic layout")
    local function fitScale()
        local camera=workspace.CurrentCamera
        if not camera then return end
        local size=camera.ViewportSize
        C.Window:SetScale(math.clamp(math.min((size.X-30)/850,(size.Y-50)/620),0.45,1))
    end
    toggle(autoScale,"Auto UI scale","AutoScale",function(enabled)if enabled then fitScale()end end)
    autoScale:Label({Text="Fits the hub to the current viewport"})
    local themes=C.Section("UI Settings","Theme sharing","Right")
    local presets={Default={Name="Default",Background="#0f0f0f",Text="#ffffff",Accent="#ffffff"},
        Midnight={Name="Midnight",Background="#141827",Text="#dbe6ff",Accent="#8dafff"},
        Violet={Name="Violet",Background="#1d1428",Text="#f1e2ff",Accent="#c595ff"}}
    local themeOriginals={}
    local function hex(value)return Color3.fromHex(value:gsub("^#",""))end
    local function applyThemeObject(d)
        if not d:IsA("GuiObject") then return end
        local original=themeOriginals[d]
        if not original then
            original={};themeOriginals[d]=original
            for _,key in ipairs({"BackgroundColor3","TextColor3","ImageColor3"})do
                pcall(function()original[key]=d[key]end)
            end
        end
        for key,color in pairs(original)do
            local value=color
            if key=="TextColor3" and color.R>0.8 and color.G>0.8 and color.B>0.8 then value=hex(S.Theme.Text)
            elseif key=="BackgroundColor3" and color.R>0.015 and color.R<0.15 and math.abs(color.R-color.G)<0.01 and math.abs(color.G-color.B)<0.01 then value=hex(S.Theme.Background)
            elseif key=="ImageColor3" and color==Color3.new(1,1,1) and (d.Name:lower():find("slider") or d.Name:lower():find("toggle")) then value=hex(S.Theme.Accent)end
            pcall(function()d[key]=value end)
        end
    end
    local function applyTheme()
        if root then for _,d in ipairs(root:GetDescendants())do applyThemeObject(d)end end
        C.Save()
    end
    if root then C.Connect(root.DescendantAdded,function(d)task.defer(function()if F.Alive then applyThemeObject(d)end end)end)end
    widgets.Theme=themes:Dropdown({Name="Theme",Options={"Default","Midnight","Violet"},Default=table.find({"Default","Midnight","Violet"},S.Theme.Name) or 1,Callback=function(value)
        if presets[value] then S.Theme=table.clone(presets[value]);applyTheme()end
    end})
    local themeJson=""
    themes:Input({Name="Theme JSON",Placeholder="Paste a shared theme",Callback=function(value)themeJson=value end})
    themes:Button({Name="Import theme",Callback=function()attempt("Import theme",function()
        assert(#themeJson<4096,"Theme is too large")
        local value=HTTP:JSONDecode(themeJson)
        assert(type(value)=="table" and value.Format=="BastionTheme" and value.Version==1,"Invalid theme format")
        local theme={Name=tostring(value.Name or "Custom"):sub(1,40)}
        for _,key in ipairs({"Background","Text","Accent"})do
            assert(type(value[key])=="string" and value[key]:match("^#%x%x%x%x%x%x$"),"Invalid theme color")
            theme[key]=value[key]
        end
        S.Theme=theme;applyTheme();C.Status("Theme imported and saved")
    end)end})
    themes:Button({Name="Export theme",Callback=function()attempt("Export theme",function()
        local value=table.clone(S.Theme);value.Format="BastionTheme";value.Version=1
        local json=HTTP:JSONEncode(value)
        if C.FS then writefile(C.Folder.."/theme.json",json)end
        assert(type(setclipboard)=="function" or C.FS,"Clipboard and file APIs unavailable")
        if type(setclipboard)=="function" then setclipboard(json)end
        C.Status("Theme exported")
    end)end})
    local debug=C.Section("Session","Diagnostics","Right")
    debug:Button({Name="Export debug",Callback=function()attempt("Export debug",function()
        local count=0;for _ in pairs(S.Macros)do count+=1 end
        local report={Version=2,Game="Anime Reborn",PlaceId=game.PlaceId,PlaceVersion=game.PlaceVersion,
            Status=H.Status,Map=C.MapName(),Wave=C.State("CurrentWave"),Playing=H.Playing==true,Recording=H.Recording~=nil,
            Macros=count,AutoJoin=S.AutoJoin,AutoSummon=S.AutoSummon,AutoReady=S.AutoReady,
            AutoSkip=S.AutoSkip,AfterMatch=S.AfterMatch,AutoPlayback=S.AutoPlayback,AutoExec=S.AutoExecute,
            Runs=F.Runs,Wins=F.Wins,Losses=F.Losses,Errors=F.Errors,FileAPIs=C.FS,
            Clipboard=type(setclipboard)=="function",TeleportQueue=type(queue_on_teleport)=="function",
            AutoCollect=F.Collector and {Requested=F.Collector.Requested,Confirmed=F.Collector.Confirmed,Errors=F.Collector.Errors}}
        local json=HTTP:JSONEncode(report)
        if C.FS then writefile(C.Folder.."/debug.json",json)end
        if type(setclipboard)=="function" then setclipboard(json)end
        C.Status("Debug exported; webhook URL and account identity omitted")
    end)end})
    function F.Result(won,rewards,bonus)
        F.Runs+=1;if won then F.Wins+=1 else F.Losses+=1 end
        for _,group in ipairs({rewards or {},bonus or {}})do
            for _,key in ipairs({"Currencies","Items"})do
                for name,amount in pairs(type(group[key])=="table" and group[key] or {})do
                    if type(amount)=="number" then F.Rewards[name]=(F.Rewards[name] or 0)+amount end
                end
            end
        end
        attempt("Save session",saveSession)
    end
    local displayAt,themeAt=0,0
    local readySent=false
    function F.Tick(started,finished)
        local now=os.clock()
        local match=C.Events:FindFirstChild("Unit")~=nil
        if not match and S.AutoJoin and (not F.Collector or F.Collector.InitialDone or now-F.Collector.Started>=30) then
            if queueState then
                if queueState.owner==P.UserId and not queueState.starting and now>=nextStart then
                    nextStart=now+math.max(5,S.StartDelay)
                    if uiRemote then uiRemote:FireServer("PlayQueue/Start");C.Status("Queue start requested")end
                end
            elseif now>=nextJoin then
                nextJoin=now+math.max(15,S.JoinDelay)
                job("Auto join",joinSelection)
            end
        end
        if not match and S.AutoSummon then
            if summonPending then
                local _,count=inventoryCount()
                local gems=(C.Field("Currencies") or {}).Gems
                if count~=summonPending.Count or gems~=summonPending.Gems then
                    summonPending=nil;nextSummon=now+math.max(1,S.SummonDelay)
                elseif now-summonPending.At>30 then
                    S.AutoSummon=false;widgets.AutoSummon:UpdateState(false);C.Save()
                    summonPending=nil;C.Status("Summon was not confirmed; auto summon stopped")
                end
            elseif now>=nextSummon then
                nextSummon=now+math.max(1,S.SummonDelay)
                job("Auto summon",function()
                    local ok,reason=pcall(summon)
                    if not ok then S.AutoSummon=false;widgets.AutoSummon:UpdateState(false);C.Save();error(reason,0)end
                end)
            end
        end
        if not started and not finished and match and S.AutoReady and not readySent and now>=nextReady then
            if C.Packets.StartVoteRequest then C.Packets.StartVoteRequest:Fire();readySent=true;C.Status("Ready vote sent")end
        elseif started then readySent=false;nextReady=now+S.ReadyDelay end
        if S.AutoRejoin and F.DisconnectedAt and now>=math.max(F.DisconnectedAt+S.RejoinDelay,F.RejoinAt or 0) and (F.RejoinAttempts or 0)<3 then
            F.RejoinAttempts=(F.RejoinAttempts or 0)+1;F.RejoinAt=now+15
            job("Auto rejoin",function()
                if H.QueueTeleport then H.QueueTeleport()end
                tp:Teleport(17046374415,P)
            end)
        end
        if now>=displayAt then
            displayAt=now+1
            if S.AutoScale then fitScale()end
            if S.HideName then hideNames(true)end
            local rewards={};for name,count in pairs(F.Rewards)do table.insert(rewards,name..": "..count)end;table.sort(rewards)
            local elapsed=math.max(0,os.time()-sessionStarted)
            dashboard.Text=("Bastion · Anime Reborn\n%s\n%s · Wave %s / %s\nSession %02d:%02d:%02d\n%d runs · %d victories · %d defeats\n%s\n%s"):format(
                S.HideUser and "Player" or P.DisplayName,C.MapName() or "Lobby",tostring(C.State("CurrentWave") or 0),tostring(C.State("MaxWaves") or "?"),
                elapsed//3600,(elapsed//60)%60,elapsed%60,F.Runs,F.Wins,F.Losses,table.concat(rewards," · "),H.Status)
        end
        if now>=themeAt then themeAt=now+2;if root then for _,d in ipairs(root:GetDescendants())do applyThemeObject(d)end end end
    end
    function F.Destroy()
        F.Alive=false
        if F.Collector then F.Collector.Destroy()end
        pcall(stopMoving)
        if renderingDisabled then pcall(function()run:Set3dRenderingEnabled(true)end)end
        pcall(fpsBoost,false);pcall(hideNames,false);pcall(hideUser,false);pcall(restoreAll,themeOriginals)
        if screen then screen:Destroy()end
    end
    attempt("Session display",overlay)
    if S.FPSBoost then attempt("FPS boost",function()fpsBoost(true)end)end
    if S.HideName then attempt("Hide name",function()hideNames(true)end)end
    if S.HideUser then attempt("Hide user",function()hideUser(true)end)end
    if S.MoveAround then attempt("Move around",function()moveAround(true)end)end
    applyTheme()
    local collectSection=C.Section("Lobby","Automatic collection")
    widgets.AutoCollect=collectSection:Label({Text=game.PlaceId==17046374415 and "Auto collect · checking lobby rewards"or "Auto collect · available in lobby"})
    F.Collector=installLobbyCollector({H=H,RS=RS,Player=P,Events=C.Events,Field=C.Field,Label=widgets.AutoCollect})
    nextJoin=os.clock()+S.JoinDelay;nextSummon=os.clock()+S.SummonDelay;nextReady=os.clock()+S.ReadyDelay
    return F
end

local function start()
-- Anime Reborn client adapter, derived from the supplied lobby and match exports.
local Players = game:GetService("Players")
local RS = game:GetService("ReplicatedStorage")
local HTTP = game:GetService("HttpService")
local player = Players.LocalPlayer
assert(player, "Run Anime Reborn Hub in the Roblox client.")
assert(game.GameId == 5844593548, "This build supports Anime Reborn only.")
if not game:IsLoaded() then game.Loaded:Wait() end

local previous = shared.BastionReborn
if previous and previous.Destroy then previous.Destroy() end
local H = {Alive=true, Connections={}, Units={}, Pending={}, MacroUnits={}, Serial=0, Status="Ready", Recording=nil}
shared.BastionReborn = H
local folder = "Bastion/AnimeReborn/" .. player.UserId
local stateFile = folder .. "/state.json"
local S = {Version=1, Macros={}, Mappings={}, Selected="", MappingMap="", ReplayModes={Wave=true,Time=true}, Name="", Webhook="",AutoExecute=true,Scale=0,Blur=true,
    AutoMaxSpeed=false,AutoSkip=false,AfterMatch="Off",LobbyMode="Story",LobbySelections={}}
local afterMatchOptions={"Off","Next stage or replay","Replay","Leave to lobby"}
local featureDefaults={AutoJoin=false,JoinDelay=3,StartDelay=2,AutoSummon=false,SummonCount="x1",SummonDelay=5,
    AutoReady=false,ReadyDelay=1,SkipDelay=0,EndDelay=2,AutoPlayback=true,AutoRejoin=false,RejoinDelay=5,
    AFKDashboard=false,BlackScreen=false,HideName=false,HideUser=false,FPSBoost=false,MoveAround=false,
    AntiAFK=false,AutoScale=true,Theme={Name="Default",Background="#0f0f0f",Text="#ffffff",Accent="#ffffff"}}
for key,value in pairs(featureDefaults) do S[key]=value end
local fs = type(readfile)=="function" and type(writefile)=="function" and type(isfile)=="function"
local window, widgets = nil, {}
local bus
local playbackSync=false
function H.Destroy()
    if not H.Alive then return end
    if H.Recording and H.ToggleRecording then pcall(H.ToggleRecording) end
    if H.Flush then pcall(H.Flush) end
    H.Alive=false;H.Serial+=1;H.Playing=false
    if H.Features then H.Features.Destroy() end
    if bus and bus.Listener==H.Capture then bus.Listener=nil end
    for _,link in ipairs(H.Connections) do link:Disconnect() end
    if window then pcall(function() window:Unload() end) end
end
local function status(message)
    setthreadidentity(8)
    H.Status = tostring(message)
    if widgets.Status then widgets.Status:UpdateName(H.Status) end
end
local function connect(signal, callback)
    local connection = signal:Connect(function(...)
        if H.Alive then callback(...) end
    end)
    table.insert(H.Connections, connection)
    return connection
end
local function finite(n) return type(n)=="number" and n==n and math.abs(n)<1e12 end
local function validSlot(slot)
    return type(slot)=="string" and slot:match("^Slot[1-6]$")~=nil or
        type(slot)=="number" and slot>=1 and slot<=6 and slot%1==0
end
local function validMacro(m)
    if type(m)~="table" or m.Version~=1 or type(m.Name)~="string" or type(m.Map)~="string"
        or type(m.Actions)~="table" or #m.Actions>20000 then return false end
    for _,a in ipairs(m.Actions) do
        if type(a)~="table" or not finite(a.Time) or a.Time<0 or not finite(a.Wave) or a.Wave<0
            or type(a.Id)~="string" or not table.find({"Place","Upgrade","Priority","Sell"},a.Kind) then return false end
        if a.Kind=="Place" then
            if not validSlot(a.Slot) or type(a.UnitName)~="string" or type(a.Position)~="table"
                or not table.find({"Vector3","CFrame"},a.Position.Kind) or type(a.Position.Values)~="table"
                or #a.Position.Values~=(a.Position.Kind=="CFrame" and 12 or 3) or not finite(a.Rot) then return false end
            for _,v in ipairs(a.Position.Values) do if not finite(v) then return false end end
        elseif a.Kind=="Upgrade" and not finite(a.Level) then return false
        elseif a.Kind=="Priority" and type(a.Priority)~="string" then return false end
    end
    return true
end
if fs then
    pcall(function()
        if type(makefolder)=="function" then makefolder(folder) end
        if isfile(stateFile) then
            local saved=HTTP:JSONDecode(readfile(stateFile))
            assert(type(saved)=="table" and saved.Version==1)
            for key,default in pairs(featureDefaults) do
                local value=saved[key]
                if type(default)=="boolean" and type(value)=="boolean" then S[key]=value
                elseif type(default)=="number" and finite(value) and value>=0 and value<=120 then S[key]=value end
            end
            if table.find({"x1","x10"},saved.SummonCount) then S.SummonCount=saved.SummonCount end
            if type(saved.Theme)=="table" then
                local theme={Name=tostring(saved.Theme.Name or "Custom"):sub(1,40)}
                local valid=true
                for _,key in ipairs({"Background","Text","Accent"}) do
                    local value=saved.Theme[key]
                    if type(value)~="string" or not value:match("^#%x%x%x%x%x%x$") then valid=false;break end
                    theme[key]=value
                end
                if valid then S.Theme=theme end
            end
            if type(saved.AutoExecute)=="boolean" then S.AutoExecute=saved.AutoExecute end
            if type(saved.Scale)=="number" and saved.Scale>=0.45 and saved.Scale<=1 then S.Scale=saved.Scale end
            if type(saved.Blur)=="boolean" then S.Blur=saved.Blur end
            for _,key in ipairs({"AutoMaxSpeed","AutoSkip"}) do
                if type(saved[key])=="boolean" then S[key]=saved[key] end
            end
            if table.find(afterMatchOptions,saved.AfterMatch) then S.AfterMatch=saved.AfterMatch end
            if type(saved.LobbyMode)=="string" then S.LobbyMode=saved.LobbyMode end
            if type(saved.LobbySelections)=="table" then
                for mode,choice in pairs(saved.LobbySelections) do
                    if type(mode)=="string" and type(choice)=="table" then
                        local clean={}
                        for _,key in ipairs({"Map","Act","Difficulty"}) do
                            if type(choice[key])=="string" then clean[key]=choice[key] end
                        end
                        if finite(choice.Floor) and choice.Floor>=1 and choice.Floor<=1000000 and choice.Floor%1==0 then clean.Floor=choice.Floor end
                        S.LobbySelections[mode]=clean
                    end
                end
            end
            if type(saved.ReplayModes)=="table" then
                local modes={}
                for _,key in ipairs({"Wave","Cash","Time"}) do if saved.ReplayModes[key]==true then modes[key]=true end end
                if next(modes) then S.ReplayModes=modes end
            elseif saved.Mode=="Time" then S.ReplayModes={Time=true} end
            for _,key in ipairs({"Selected","MappingMap","Name","Webhook"}) do
                if type(saved[key])=="string" then S[key]=saved[key] end
            end
            if type(saved.Macros)=="table" then
                for id,m in pairs(saved.Macros) do
                    if type(id)=="string" and validMacro(m) then S.Macros[id]=m end
                end
            end
            if type(saved.Mappings)=="table" then
                for map,id in pairs(saved.Mappings) do
                    if type(map)=="string" and S.Macros[id] and S.Macros[id].Map==map then S.Mappings[map]=id end
                end
            end
        end
    end)
end
local saving = false
local dirty = false
local function save()
    if not H.Alive then return end
    dirty=true
    if saving or not fs then
        if not fs then status("File APIs unavailable. Changes last for this session.") end
        return
    end
    saving=true
    task.defer(function()
        if not H.Alive then saving=false;return end
        repeat
            dirty=false
            local ok=pcall(function()
                local raw=HTTP:JSONEncode(S)
                writefile(stateFile..".pending",raw)
                assert(readfile(stateFile..".pending")==raw)
                writefile(stateFile,raw)
            end)
            if not ok then status("Could not save settings. Recording remains in memory.") end
        until not dirty
        saving=false
    end)
end
function H.Flush()
    if fs and dirty then
        local raw=HTTP:JSONEncode(S)
        writefile(stateFile..".pending",raw)
        assert(readfile(stateFile..".pending")==raw)
        writefile(stateFile,raw);dirty=false
    end
end
local function gameModule(module)
    status("Loading "..module.Name)
    local identity=getthreadidentity()
    setthreadidentity(2)
    local ok,result=pcall(require,module)
    setthreadidentity(identity)
    assert(ok,result)
    return result
end
local store = gameModule(RS:WaitForChild("GameStore",20))
local profileModule = gameModule(RS:WaitForChild("Libs"):WaitForChild("DataAccessAPIClient"))
local profile = profileModule:GetAPI():GetLocalProfileClass()
local buff = gameModule(RS.Libs:WaitForChild("BuffLib"))
local events = RS:WaitForChild("Events")
local remote = events:FindFirstChild("Unit")
local function state(key)
    local ok,value=pcall(store.get,key)
    if ok then return value end
end
local packets=gameModule(RS:WaitForChild("Packets"))
if state("GameFinished")==true and previous then
    H.LastResult=previous.LastResult;H.ReportComplete=previous.ReportComplete
    H.EndSubmitted=previous.EndSubmitted
end
local speedRemote=events:FindFirstChild("GameSpeedRequest")
local voteRemote=events:FindFirstChild("VoteEvent")
local lobbyRemote=events:FindFirstChild("LobbyTeleport")
local nextSpeedAt,nextSkipAt=0,0
local skipDue
local function skipWave()
    if not S.AutoSkip or not remote or state("GameFinished") or os.clock()<nextSkipAt then return end
    skipDue=skipDue or os.clock()+S.SkipDelay
    if os.clock()<skipDue then return end
    skipDue=nil
    nextSkipAt=os.clock()+2
    packets.SkipVoteRequest:Fire(true)
end
local function matchAutomation()
    if not remote or state("GameFinished") then return end
    if S.AutoMaxSpeed and speedRemote and (tonumber(state("GameSpeed")) or 1)<2 and os.clock()>=nextSpeedAt then
        nextSpeedAt=os.clock()+4
        speedRemote:FireServer(2)
    end
    if state("CanSkip")==true or H.SkipWindow then skipWave() else skipDue=nil end
end
if packets.SkipVoteState and packets.SkipVoteState.OnClientEvent then
    connect(packets.SkipVoteState.OnClientEvent,function(message)
        H.SkipWindow=message=="CanSkip"
        if H.SkipWindow then skipWave() else skipDue=nil end
    end)
end
local function endOptionAvailable(name,won)
    local gui=player:FindFirstChildOfClass("PlayerGui")
    local main=gui and gui:FindFirstChild("Main")
    local screen=main and main:FindFirstChild(won and "Victory" or "Lose")
    local page=screen and screen:FindFirstChild("Page")
    local info=page and page:FindFirstChild("InfoDisplay")
    local list=info and info:FindFirstChild("List")
    local options=list and list:FindFirstChild("Options")
    local button=options and options:FindFirstChild(name)
    return button and button.Visible==true
end
local function finishAutomation()
    local result=H.LastResult
    if not result or H.EndSubmitted or S.AfterMatch=="Off" or os.clock()-result.At<S.EndDelay then return end
    if not H.ReportComplete and os.clock()-result.At<10 then return end
    local action
    if S.AfterMatch=="Leave to lobby" then
        if not lobbyRemote then return end
        H.EndSubmitted=true
        lobbyRemote:FireServer("request")
        status("Returning to lobby")
        return
    end
    local votes=RS:FindFirstChild("Votes")
    local finishVote=votes and votes:FindFirstChild("GameFinish")
    local playerVotes=finishVote and finishVote:FindFirstChild("PlayerVote")
    local playerVote=playerVotes and playerVotes:FindFirstChild(player.Name)
    if not voteRemote or not playerVote then return end
    if S.AfterMatch=="Next stage or replay" and result.Won and RS:GetAttribute("NextStageLocked")~=true and endOptionAvailable("NextButton",result.Won) then
        action="Next"
    elseif endOptionAvailable("ReplayButton",result.Won) then
        action="Restart"
    end
    if action then
        if playerVote.Value==action then H.EndSubmitted=true;return end
        if os.clock()<(H.NextEndVoteAt or 0) then return end
        if (H.EndVoteAttempts or 0)>=5 then
            H.EndSubmitted=true;status("After-match vote was not accepted");return
        end
        H.NextEndVoteAt=os.clock()+1;H.EndVoteAttempts=(H.EndVoteAttempts or 0)+1
        voteRemote:FireServer("GameFinish",action)
        status(action=="Next" and "Next stage requested" or "Replay requested")
    end
end
local function field(key)
    local ok,value=pcall(function() return profile:GetField(key) end)
    if ok then return value end
end
local function mapName()
    local value=state("MapName")
    return type(value)=="string" and value~="" and value or nil
end
local function config(model,name)
    local c=model:FindFirstChild("configuration")
    return c and c:FindFirstChild(name)
end
local function owned(model)
    local owner=config(model,"Owner")
    return owner and (owner.Value==player.Name or owner.Value==player or owner.Value==player.UserId)
end
local function slotFor(model)
    local uuid=model:GetAttribute("UUID")
    for slot,unit in pairs(field("Slotbar") or {}) do
        if unit.UUID==uuid then return slot,unit end
    end
end
local function packPosition(position)
    if typeof(position)=="Vector3" then return {Kind="Vector3",Values={position.X,position.Y,position.Z}} end
    if typeof(position)=="CFrame" then return {Kind="CFrame",Values={position:GetComponents()}} end
end
local function unpackPosition(position)
    if position.Kind=="CFrame" then return CFrame.new(table.unpack(position.Values)) end
    return Vector3.new(table.unpack(position.Values))
end
local function point(position)
    local decoded=unpackPosition(position)
    return typeof(decoded)=="CFrame" and decoded.Position or decoded
end
local function pivot(model)
    return model:GetPivot().Position
end
local function append(action)
    local recording=H.Recording
    if not recording then return end
    if #recording.Actions>=20000 then status("Recording reached 20,000 actions. Stop to save it."); return end
    action.Time=os.clock()-recording.Start
    action.Wave=tonumber(state("CurrentWave")) or 0
    table.insert(recording.Actions,action)
    if action.Kind=="Place" then H.MacroUnits[action.UnitName]=(H.MacroUnits[action.UnitName] or 0)+1 end
    widgets.Action:UpdateName(("%d · %s · %s"):format(#recording.Actions,action.Kind,action.UnitName or action.Id))
end
local function emit(kind,payload)
    if not remote then status("Unit controls become available in a match.");return end
    if H.Alive then remote:FireServer(kind,payload) end
end

-- One forwarding hook is reused across hub reloads. It observes only the Unit remote.
bus=shared.BastionRebornCapture
if bus and bus.Version~=2 then bus.Listener=nil;bus=nil end
if not bus and remote then
    assert(type(hookmetamethod)=="function" and type(getnamecallmethod)=="function","This executor cannot record placement payloads.")
    bus={Listener=nil,Version=2}
    shared.BastionRebornCapture=bus
    local original
    original=hookmetamethod(game,"__namecall",newcclosure(function(self,...)
        local method=getnamecallmethod()
        if self==remote and method=="FireServer" and bus.Listener then
            pcall(bus.Listener,...)
            setnamecallmethod(method)
        end
        return original(self,...)
    end))
end
bus=bus or {Listener=nil}
bus.Listener=function(kind,payload)
    if not H.Recording or type(payload)~="table" then return end
    if kind=="Place" then
        local position=packPosition(payload.position)
        local slot=payload.slot
        local slots=field("Slotbar") or {}
        local data=slots[slot] or slots[tostring(slot)]
        if not validSlot(slot) or not position or type(data)~="table" then return end
        table.insert(H.Pending,{At=os.clock(),Slot=slot,UUID=data.UUID,UnitName=data.UnitName,Position=position,Rot=tonumber(payload.rot) or 0})
        while #H.Pending>64 do table.remove(H.Pending,1) end
    elseif kind=="Sell" and H.Units[payload.unit] then
        H.Units[payload.unit].SellRequested=true
    end
end
H.Capture=bus.Listener

local unitNumber=0
local function attach(model,isNew)
    if H.Units[model] or not model:IsA("Model") then return end
    local c=model:WaitForChild("configuration",5)
    if not H.Alive or not c or not model.Parent then return end
    local deadline=os.clock()+5
    repeat
        if owned(model) then break end
        task.wait(0.1)
    until not H.Alive or not model.Parent or os.clock()>deadline
    if not H.Alive or not model.Parent or not owned(model) then return end
    local slot,data=slotFor(model)
    while not data and H.Alive and model.Parent and os.clock()<deadline do
        task.wait(0.1)
        slot,data=slotFor(model)
    end
    if not data then return end
    unitNumber+=1
    local entry={Id=tostring(unitNumber),Name=data.UnitName,Model=model,Slot=slot,Links={}}
    H.Units[model]=entry
    local function watch(name,kind)
        local value=c:FindFirstChild(name)
        if not value then return end
        local last=value.Value
        table.insert(entry.Links,connect(value.Changed,function()
            local now=value.Value
            if now==last then return end
            last=now
            local action={Kind=kind,Id=entry.Id,UnitName=entry.Name}
            if kind=="Upgrade" then action.Level=now else action.Priority=now end
            append(action)
        end))
    end
    if isNew and H.Recording then
        local pendingIndex
        local distance=math.huge
        for index,attempt in ipairs(H.Pending) do
            if os.clock()-attempt.At<10 and attempt.UUID==model:GetAttribute("UUID") then
                local d=(pivot(model)-point(attempt.Position)).Magnitude
                if d<distance then distance=d;pendingIndex=index end
            end
        end
        if pendingIndex then
            local attempt=table.remove(H.Pending,pendingIndex)
            append({Kind="Place",Id=entry.Id,UnitName=entry.Name,Slot=attempt.Slot,Position=attempt.Position,Rot=attempt.Rot})
        else
            H.Recording.Invalid=true
            status("A placement payload was missed. Stop and re-record this match.")
        end
    end
    watch("CurrentUpgrade","Upgrade")
    watch("priority","Priority")
end

local function setPlaying(active)
    H.Playing=active
    if not active then H.PlayingId=nil end
    if widgets.Play and widgets.Play:GetState()~=active then
        setthreadidentity(8)
        playbackSync=true
        widgets.Play:UpdateState(active)
        playbackSync=false
    end
end
local function stopPlayback()
    H.Serial+=1
    H.AutoDone=true
    setPlaying(false)
    status("Playback stopped")
end
local function waitUntil(test,limit,serial)
    local deadline=os.clock()+limit
    repeat
        if not H.Alive or H.Serial~=serial or state("GameFinished") then return false,"Playback stopped" end
        if test() then return true end
        task.wait(0.1)
    until os.clock()>deadline
    return false,"Timed out waiting for game confirmation"
end
local cashRegistry,traitPrices
local function actionPrice(action,model)
    if action.Kind=="Upgrade" then
        assert(model and model.Parent,"Recorded unit is unavailable for cash mode")
        local level=config(model,"CurrentUpgrade")
        if level and level.Value>=action.Level then return 0 end
        local price=buff:GetUpgradePrice(model)
        assert(finite(price) and price>=0,"Upgrade cost unavailable")
        return price
    elseif action.Kind~="Place" then return 0 end
    cashRegistry=cashRegistry or gameModule(RS.Libs:WaitForChild("RegistryAPI")).registry
    traitPrices=traitPrices or gameModule(RS.Libs:WaitForChild("TraitPrices"))
    local slot=(field("Slotbar") or {})[action.Slot]
    assert(slot and slot.UnitName==action.UnitName,"Loadout slot changed: "..tostring(action.Slot))
    local unit=cashRegistry.Units[action.UnitName]
    assert(unit and unit.configuration,"Placement cost unavailable")
    local base=traitPrices.nextBasePrice(unit.configuration,player.Name,action.UnitName)
    local price=traitPrices.placementPrice(base,slot.Traits,state("PriceMultiplier"))
    assert(finite(price) and price>=0,"Placement cost unavailable")
    return price
end
local function matchCash()
    local stats=player:FindFirstChild("notSavable")
    local value=stats and stats:FindFirstChild("money")
    local cash=value and tonumber(value.Value)
    assert(finite(cash),"Match cash is unavailable")
    return cash
end
local function play(id)
    if H.Playing then return true end
    if H.Recording then status("Stop recording first.");return false end
    local macro=S.Macros[id]
    if not macro or not validMacro(macro) then status("Choose a valid saved macro.");return false end
    if macro.Map~=mapName() then status("This macro belongs to "..macro.Map);return false end
    if next(H.Units) then status("Start playback before placing units.");return false end
    if state("GameFinished") then status("Wait for a new match.");return false end
    H.Serial+=1
    local serial=H.Serial
    local modes=table.clone(S.ReplayModes)
    H.PlayingId=id
    setPlaying(true)
    task.spawn(function()
        local placed={}
        local started=os.clock()
        local function run()
            for index,action in ipairs(macro.Actions) do
                local model=placed[action.Id]
                local price,priceAt=0,-math.huge
                local ok,reason=waitUntil(function()
                    if modes.Time and os.clock()-started<action.Time then return false end
                    if modes.Wave and (tonumber(state("CurrentWave")) or 0)<action.Wave then return false end
                    if modes.Cash and (action.Kind=="Place" or action.Kind=="Upgrade") then
                        if os.clock()>=priceAt then price=actionPrice(action,model);priceAt=os.clock()+0.5 end
                        if matchCash()<price then return false end
                    end
                    return true
                end,600,serial)
                if not ok then return false,reason end
                setthreadidentity(8)
                widgets.Action:UpdateName(("%d / %d · %s · %s"):format(index,#macro.Actions,action.Kind,action.UnitName or "Unit"))
                if action.Kind=="Place" then
                    local slots=field("Slotbar") or {}
                    local slotData=slots[action.Slot] or slots[tostring(action.Slot)]
                    if not slotData or slotData.UnitName~=action.UnitName then return false,"Loadout slot changed: "..action.Slot end
                    local seen={}
                    for unit in pairs(H.Units) do seen[unit]=true end
                    emit("Place",{slot=action.Slot,position=unpackPosition(action.Position),rot=action.Rot})
                    ok,reason=waitUntil(function()
                        for unit,entry in pairs(H.Units) do
                            if not seen[unit] and entry.Name==action.UnitName and unit:GetAttribute("UUID")==slotData.UUID
                                and (pivot(unit)-point(action.Position)).Magnitude<8 then model=unit;return true end
                        end
                    end,15,serial)
                    if ok then
                        placed[action.Id]=model
                        H.MacroUnits[action.UnitName]=(H.MacroUnits[action.UnitName] or 0)+1
                    end
                elseif not model or not model.Parent then
                    return false,"Recorded unit is missing"
                elseif action.Kind=="Upgrade" then
                    local value=config(model,"CurrentUpgrade")
                    if not value then return false,"Upgrade state missing" end
                    if value.Value<action.Level then emit("Upgrade",{unit=model}) end
                    ok,reason=waitUntil(function() return model.Parent and value.Value>=action.Level end,15,serial)
                elseif action.Kind=="Priority" then
                    local value=config(model,"priority")
                    if not value then return false,"This unit has no target priority" end
                    emit("Priority",{unit=model,priority=action.Priority})
                    ok,reason=waitUntil(function() return model.Parent and value.Value==action.Priority end,10,serial)
                else
                    emit("Sell",{unit=model})
                    ok,reason=waitUntil(function() return not model.Parent end,10,serial)
                end
                if not ok then return false,("Step %d: %s"):format(index,reason) end
            end
            return true,"Playback complete"
        end
        local success,completed,message=pcall(run)
        if serial==H.Serial and H.Alive then
            setPlaying(false)
            status(success and message or ("Playback error: "..tostring(completed)))
        end
    end)
    return true
end

local catalog={}
local mapsFolder=RS:WaitForChild("Registry"):WaitForChild("Maps")
for _,entry in ipairs(mapsFolder:GetChildren()) do
    if entry:IsA("ModuleScript") or entry:IsA("Folder") then table.insert(catalog,entry.Name) end
end
table.sort(catalog)
local function ensureMap()
    local current=mapName()
    if current and not table.find(catalog,current) then table.insert(catalog,current);table.sort(catalog) end
end
ensureMap()

status("Loading MacLib")
local MacLib=createMacLib()
window=MacLib:Window({Title="Bastion",Subtitle="Anime Reborn",Size=UDim2.fromOffset(850,620),
    DragStyle=1,ShowUserInfo=true,Keybind=Enum.KeyCode.RightShift,AcrylicBlur=S.Blur})
local viewport=workspace.CurrentCamera and workspace.CurrentCamera.ViewportSize or Vector2.new(900,700)
local fit=math.clamp(math.min((viewport.X-30)/850,(viewport.Y-50)/620),0.45,1)
window:SetScale(S.Scale>0 and math.min(S.Scale,fit) or fit)
local group=window:TabGroup()
local tabs={}
for _,name in ipairs({"Lobby","Match","Macros","Webhook","Session","UI Settings"}) do tabs[name]=group:Tab({Name=name}) end
local function section(tab,name,side)
    local result=tabs[tab]:Section({Side=side or "Left"})
    result:Header({Text=name})
    return result
end
local sync=false
local function refresh(dropdown,options,value)
    sync=true
    dropdown:ClearOptions()
    dropdown:InsertOptions(options)
    dropdown:UpdateSelection(value or options[1])
    sync=false
end
local macroLabels,macroIds={},{}
local function macroOptions(map)
    local labels,ids={},{}
    for id,m in pairs(S.Macros) do
        if not map or m.Map==map then
            local label=m.Name.." · "..m.Map.." ["..id:sub(1,6).."]"
            table.insert(labels,label);ids[label]=id
        end
    end
    table.sort(labels)
    return labels,ids
end
local function refreshMapping()
    local labels,ids=macroOptions(S.MappingMap)
    H.MappingIds=ids
    table.insert(labels,1,"No macro")
    local chosen="No macro"
    for label,id in pairs(ids) do if id==S.Mappings[S.MappingMap] then chosen=label end end
    refresh(widgets.Assigned,labels,chosen)
end
local function refreshMacros()
    macroLabels,macroIds=macroOptions()
    local selectedLabel
    for label,id in pairs(macroIds) do if id==S.Selected then selectedLabel=label end end
    refresh(widgets.Macro,#macroLabels>0 and macroLabels or {"No recordings"},selectedLabel)
    refreshMapping()
end
local lobby=section("Lobby","Match selection")
local lobbyMaps={}
local modeTitles={Story="Story",Raid="Raids",Dungeon="Dungeon",Infinite="Infinite",Legend="Legend stages",
    Adventure="Adventure",Challenge="Challenges",Elementals="Soul Caverns",Tower="Infinity Castle"}
local modeOrder={"Story","Raid","Dungeon","Infinite","Legend","Adventure","Challenge","Elementals"}
local function scenarioIds(map,mode)
    local entry=mapsFolder:FindFirstChild(map)
    local directory=entry and entry:FindFirstChild(mode)
    local ids={}
    if directory then
        for _,child in ipairs(directory:GetChildren()) do
            if child:IsA("ModuleScript") and tonumber(child.Name) then table.insert(ids,child.Name) end
        end
    end
    table.sort(ids,function(a,b)return tonumber(a)<tonumber(b)end)
    return ids
end
for _,mode in ipairs(modeOrder) do
    local choices={}
    for _,name in ipairs(catalog) do
        local entry=mapsFolder:FindFirstChild(name)
        local released=entry and entry:FindFirstChild("Released")
        if (not released or released.Value==true) and #scenarioIds(name,mode)>0 then table.insert(choices,name) end
    end
    if #choices>0 then lobbyMaps[mode]=choices end
end
local towerModule=RS.Registry:FindFirstChild("HellTowerData")
local towerData=towerModule and gameModule(towerModule)
if towerData then table.insert(modeOrder,"Tower") end
local modeLabels,modeIds={},{}
for _,mode in ipairs(modeOrder) do
    if lobbyMaps[mode] or mode=="Tower" then
        local label=modeTitles[mode];table.insert(modeLabels,label);modeIds[label]=mode
    end
end
if #modeLabels==0 then modeLabels={"No game modes available"} end
if not table.find(modeLabels,modeTitles[S.LobbyMode]) then S.LobbyMode=modeIds[modeLabels[1]] or "Story" end
local lobbySync=false
local lobbyDifficulties={}
local function lobbyChoice()
    S.LobbySelections[S.LobbyMode]=S.LobbySelections[S.LobbyMode] or {}
    return S.LobbySelections[S.LobbyMode]
end
local function updateLobby()
    lobbySync=true
    local choice=lobbyChoice()
    local castle=S.LobbyMode=="Tower" and towerData~=nil
    widgets.LobbyMap:SetVisibility(not castle)
    widgets.LobbyAct:SetVisibility(not castle)
    widgets.LobbyFloor:SetVisibility(castle)
    widgets.LobbyCastleMap:SetVisibility(castle)
    local difficulties
    if castle then
        choice.Floor=choice.Floor or 1
        local floor=towerData:GenerateFloor(choice.Floor)
        choice.Map=floor.Map
        if widgets.LobbyFloor.Text~=tostring(choice.Floor) then widgets.LobbyFloor:UpdateText(tostring(choice.Floor)) end
        widgets.LobbyCastleMap:UpdateName("Map: "..tostring(choice.Map).." · Floor "..choice.Floor)
        difficulties=towerData.IsBossFloor(choice.Floor) and {"Normal"} or {"Normal","Hardcore"}
    else
        local maps=lobbyMaps[S.LobbyMode] or {}
        if not table.find(maps,choice.Map) then choice.Map=maps[1] end
        refresh(widgets.LobbyMap,#maps>0 and maps or {"No maps available"},choice.Map)
        local acts=choice.Map and scenarioIds(choice.Map,S.LobbyMode) or {}
        if not table.find(acts,choice.Act) then choice.Act=acts[1] end
        refresh(widgets.LobbyAct,#acts>0 and acts or {"No stages available"},choice.Act)
        difficulties=S.LobbyMode=="Story" and {"Normal","Nightmare"}
            or {S.LobbyMode=="Infinite" and "Nightmare" or S.LobbyMode}
    end
    if not table.find(difficulties,choice.Difficulty) then choice.Difficulty=difficulties[1] end
    lobbyDifficulties=difficulties
    refresh(widgets.LobbyDifficulty,difficulties,choice.Difficulty)
    lobbySync=false
    save()
end
widgets.LobbyMode=lobby:Dropdown({Name="Game mode",Options=modeLabels,Default=table.find(modeLabels,modeTitles[S.LobbyMode]) or 1,Callback=function(value)
    if lobbySync or not modeIds[value] or not widgets.LobbyDifficulty then return end
    S.LobbyMode=modeIds[value];updateLobby()
end})
widgets.LobbyMap=lobby:Dropdown({Name="Map",Search=true,Options={"Loading maps"},Default=1,Callback=function(value)
    if lobbySync or sync or not table.find(lobbyMaps[S.LobbyMode] or {},value) then return end
    lobbyChoice().Map=value;updateLobby()
end})
widgets.LobbyAct=lobby:Dropdown({Name="Stage / act",Options={"Loading stages"},Default=1,Callback=function(value)
    if lobbySync or sync then return end
    local choice=lobbyChoice()
    if choice.Map and table.find(scenarioIds(choice.Map,S.LobbyMode),value) then choice.Act=value;save() end
end})
widgets.LobbyFloor=lobby:Input({Name="Castle floor",Placeholder="1",Callback=function(value)
    if lobbySync or S.LobbyMode~="Tower" then return end
    local floor=tonumber(value)
    if not finite(floor) or floor<1 or floor%1~=0 or floor>1000000 then return end
    if widgets.LobbyFloor.Text~=value or lobbyChoice().Floor==floor then return end
    lobbyChoice().Floor=floor;updateLobby()
end})
widgets.LobbyCastleMap=lobby:Label({Text="Map follows the selected floor"})
widgets.LobbyDifficulty=lobby:Dropdown({Name="Difficulty",Options={"Normal"},Default=1,Callback=function(value)
    if lobbySync or sync or not table.find(lobbyDifficulties,value) then return end
    lobbyChoice().Difficulty=value;save()
end})
updateLobby()
local live=section("Match","Match status")
widgets.Match=live:Label({Text="Waiting for match data"})
local automation=section("Match","Match automation")
widgets.AutoSpeed=automation:Toggle({Name="Auto max game speed",Default=S.AutoMaxSpeed,Callback=function(value)
    S.AutoMaxSpeed=value;nextSpeedAt=0;save()
end})
widgets.AutoSkip=automation:Toggle({Name="Auto skip waves",Default=S.AutoSkip,Callback=function(value)
    S.AutoSkip=value;nextSkipAt=0;skipDue=nil;save()
    if value and state("CanSkip")==true then skipWave() end
end})
widgets.AfterMatch=automation:Dropdown({Name="After match",Options=afterMatchOptions,Default=table.find(afterMatchOptions,S.AfterMatch) or 1,Callback=function(value)
    if table.find(afterMatchOptions,value) then
        if S.AfterMatch~=value then H.EndSubmitted=false;H.EndVoteAttempts=0;H.NextEndVoteAt=0 end
        S.AfterMatch=value;save()
    end
end})
local unitsSection=section("Match","Placed units")
widgets.Unit=unitsSection:Dropdown({Name="Your units",Search=true,Options={"No units placed"},Default=1,Callback=function(value)
    if not sync then H.SelectedUnit=H.UnitLabels and H.UnitLabels[value] end
end})
local control=section("Match","Unit controls","Right")
widgets.UnitInfo=control:Label({Text="Select a placed unit"})
control:Button({Name="Upgrade selected unit",Callback=function()
    local unit=H.SelectedUnit
    if unit and owned(unit) and not H.Playing then emit("Upgrade",{unit=unit}) end
end})
local priorities={"First","Last","Weakest","Strongest","Close","Far","Air","Boss","Shields"}
widgets.Target=control:Dropdown({Name="Target priority",Options=priorities,Default=1,Callback=function(value)
    if sync or H.Playing then return end
    local unit=H.SelectedUnit
    if unit and config(unit,"priority") and table.find(priorities,value) then emit("Priority",{unit=unit,priority=value}) end
end})
control:Button({Name="Sell selected unit",Callback=function()
    local unit=H.SelectedUnit
    if unit and owned(unit) and not H.Playing then emit("Sell",{unit=unit}) end
end})
local recording=section("Macros","Macro state")
widgets.Status=recording:Label({Text=H.Status})
widgets.Action=recording:Label({Text="No actions recorded"})
local playback=section("Macros","Playback","Right")
widgets.Name=playback:Input({Name="New macro name",Placeholder="Name your next recording",Default=S.Name,
    Callback=function(value) S.Name=tostring(value):sub(1,60);save() end})
widgets.Macro=playback:Dropdown({Name="Saved macro",Search=true,Options={"No recordings"},Default=1,Callback=function(value)
    if not sync and macroIds[value] then S.Selected=macroIds[value];save() end
end})
local replayOrder={"Wave","Cash","Time"}
local function replaySelections()
    local selected={}
    for _,key in ipairs(replayOrder) do if S.ReplayModes[key] then table.insert(selected,key) end end
    return selected
end
local replaySync=false
widgets.ReplayModes=playback:Dropdown({Name="Replay mode",Options=replayOrder,Multi=true,Required=true,Default=replaySelections(),Callback=function(value)
    if sync or replaySync or type(value)~="table" then return end
    local modes={}
    for _,key in ipairs(replayOrder) do if value[key]==true then modes[key]=true end end
    if not next(modes) then
        replaySync=true;widgets.ReplayModes:UpdateSelection(replaySelections());replaySync=false;return
    end
    S.ReplayModes=modes;save()
end})
widgets.DeleteMacro=playback:Button({Name="Delete selected macro",Callback=function()
    local id=S.Selected
    local macro=S.Macros[id]
    if not macro then status("Choose a saved macro to delete.");return end
    if H.PlayingId==id then stopPlayback() end
    S.Macros[id]=nil
    for map,assigned in pairs(S.Mappings) do if assigned==id then S.Mappings[map]=nil end end
    local labels,ids=macroOptions()
    S.Selected=labels[1] and ids[labels[1]] or ""
    save();refreshMacros();status("Deleted "..macro.Name)
end})
local function toggleRecording()
    if H.Playing then status("Stop playback first.");return end
    if H.Recording then
        local result=H.Recording
        H.Recording=nil;H.Pending={}
        if result.Invalid then status("Placement capture was incomplete. Recording was discarded.");return end
        if #result.Actions==0 then status("No actions recorded.");return end
        result.Start=nil
        local base=result.Name
        local suffix=1
        local function exists(name)
            for _,m in pairs(S.Macros) do if m.Map==result.Map and m.Name==name then return true end end
        end
        while exists(result.Name) do suffix+=1;result.Name=base.." ("..suffix..")" end
        local id=HTTP:GenerateGUID(false)
        S.Macros[id]=result;S.Selected=id;S.Name=""
        save();refreshMacros();status("Saved "..result.Name)
        widgets.Name:UpdateText("")
        return
    end
    local map=mapName()
    if not map or state("GameFinished") then status("Enter a new match before recording.");return end
    if next(H.Units) then status("Begin recording before your first placement.");return end
    H.Pending={}
    H.MacroUnits={}
    H.Recording={Version=1,Name=S.Name~="" and S.Name or (map.." recording"),Map=map,Actions={},Start=os.clock()}
    status("Recording on "..map)
end
playback:Button({Name="Record / stop and save",Callback=toggleRecording})
widgets.Play=playback:Toggle({Name="Play macro",Default=false,Callback=function(active)
    if playbackSync then return end
    if active then
        if not play(S.Selected) then setPlaying(false) end
    else
        stopPlayback()
    end
end})
local mapping=section("Macros","Macro Map")
if not table.find(catalog,S.MappingMap) then S.MappingMap=catalog[1] or "" end
widgets.Map=mapping:Dropdown({Name="Map",Search=true,Options=catalog,Default=table.find(catalog,S.MappingMap) or 1,Callback=function(value)
    if sync or not value then return end
    S.MappingMap=value;save()
    if widgets.Assigned then refreshMapping() end
end})
widgets.Assigned=mapping:Dropdown({Name="Saved macro",Options={"No macro"},Default=1,Callback=function(value)
    if sync then return end
    S.Mappings[S.MappingMap]=H.MappingIds and H.MappingIds[value] or nil
    save();status("Map selection saved")
end})
local webhook=section("Webhook","Discord")
local function validWebhook(value)
    return type(value)=="string" and #value<512 and value:match("^https://discord%.com/api/webhooks/%d+/[%w_%-]+$")
end
webhook:Input({Name="Discord webhook URL",Default=S.Webhook,Placeholder="https://discord.com/api/webhooks/…",Callback=function(value)
    S.Webhook=tostring(value):match("^%s*(.-)%s*$");save()
end})
local function sendReport(won,duration,rewards,bonus,test)
    if not validWebhook(S.Webhook) then return false,"Enter a valid Discord webhook URL" end
    local rewardLines={}
    for _,groupData in ipairs({rewards or {},bonus or {}}) do
        for _,key in ipairs({"Currencies","Items"}) do
            for name,amount in pairs(type(groupData[key])=="table" and groupData[key] or {}) do
                if type(amount)=="number" then table.insert(rewardLines,("＋%s %s"):format(amount,name)) end
            end
        end
    end
    table.sort(rewardLines)
    local unitLines={}
    for name,count in pairs(H.MacroUnits) do table.insert(unitLines,name.." ×"..count) end
    table.sort(unitLines)
    local stats={"User: "..((S.HideUser or S.HideName) and "Player" or player.Name),"Level: "..tostring(field("Level") or "Unavailable")}
    for name,value in pairs(field("Currencies") or {}) do
        if type(value)=="number" then table.insert(stats,name..": "..value) end
    end
    local seconds=math.max(0,math.floor(tonumber(duration) or 0))
    local fields={
        {name="Player stats",value=table.concat(stats,"\n"):sub(1,1024)},
        {name="Units used in macro",value=(#unitLines>0 and table.concat(unitLines,"\n") or "No macro placements this match"):sub(1,1024)},
        {name="Rewards",value=(#rewardLines>0 and table.concat(rewardLines,"\n") or "No rewards reported"):sub(1,1024)},
        {name="Match result",value=("%s · %s\nDuration: %02d:%02d:%02d\nWave %s / %s\n**%s**"):format(
            mapName() or "Lobby",tostring(state("Difficulty") or ""),math.floor(seconds/3600),math.floor(seconds/60)%60,seconds%60,
            tostring(state("CurrentWave") or 0),tostring(state("MaxWaves") or "?"),won and "VICTORY" or "DEFEAT")}
    }
    local payload={username="Bastion",allowed_mentions={parse={}},embeds={{title=test and "Webhook test" or "Anime Reborn · Match report",
        color=won and 0x34C978 or 0xF25363,fields=fields}}}
    local ok,response=pcall(request,{Url=S.Webhook.."?wait=true",Method="POST",Headers={["Content-Type"]="application/json"},Body=HTTP:JSONEncode(payload)})
    local code=ok and type(response)=="table" and tonumber(response.StatusCode)
    return code and code>=200 and code<300,code and ("Discord HTTP "..code) or "Discord request failed"
end
webhook:Button({Name="Test webhook",Callback=function()
    if H.Sending then return end
    H.Sending=true
    task.spawn(function()
        local ok,message=sendReport(true,0,nil,nil,true)
        status(ok and "Discord accepted the test message" or message)
        H.Sending=false
    end)
end})
local settings=section("UI Settings","Display")
widgets.Scale=settings:Slider({Name="UI scale",Minimum=0.45,Maximum=1,Default=window:GetScale(),Precision=2,Callback=function(value)
    S.Scale=value
    if H.Features then S.AutoScale=false;widgets.AutoScale:UpdateState(false) end
    window:SetScale(value);save()
end})
settings:Toggle({Name="Acrylic blur",Default=S.Blur,Callback=function(value) S.Blur=value;window:SetAcrylicBlurState(value);save() end})
settings:Toggle({Name="Auto exec",Default=S.AutoExecute,Callback=function(value) S.AutoExecute=value;save() end})
settings:Button({Name="Unload hub",Callback=function() window:Unload() end})
local function queueTeleport()
        if H.Recording and H.ToggleRecording then pcall(H.ToggleRecording) end
        if H.Flush then pcall(H.Flush) end
        if not S.AutoExecute or H.Queued then return end
        if type(queue_on_teleport)~="function" then status("Auto exec needs the executor's teleport queue API");return end
        local loader=string.format([[local ok,s=pcall(function()return game:GetService("HttpService"):JSONDecode(readfile(%q))end)
if not ok or s.AutoExecute~=false then
loadstring(game:HttpGet("https://raw.githubusercontent.com/lancedimailig/keroitic/refs/heads/main/AnimeReborn.luau?t="..os.time()))()
end]],stateFile)
        local ok,problem=pcall(queue_on_teleport,loader)
        if ok then H.Queued=true else status("Teleport reload: "..tostring(problem)) end
end
H.QueueTeleport=queueTeleport
if player.OnTeleport and type(queue_on_teleport)=="function" then
    connect(player.OnTeleport,queueTeleport)
end

window.onUnloaded(H.Destroy)
H.UI=widgets
H.State=S
H.Play=play
H.ToggleRecording=toggleRecording
H.Features=installFeatures({H=H,S=S,Player=player,RS=RS,HTTP=HTTP,Events=events,Packets=packets,Window=window,
    Widgets=widgets,Section=section,Connect=connect,Save=save,Status=status,State=state,Field=field,GameModule=gameModule,
    LobbyChoice=lobbyChoice,ScenarioIds=scenarioIds,ValidMacro=validMacro,RefreshMacros=refreshMacros,
    Folder=folder,StateFile=stateFile,FS=fs,MapName=mapName,Profile=profile,StopPlayback=stopPlayback})
refreshMacros()
status("Ready")
tabs.Macros:Select()

local unitsFolder=workspace:FindFirstChild("UnitsPlaced")
if unitsFolder then
    for _,model in ipairs(unitsFolder:GetChildren()) do task.spawn(attach,model,false) end
    connect(unitsFolder.ChildAdded,function(model) task.spawn(attach,model,true) end)
    connect(unitsFolder.ChildRemoved,function(model)
        local entry=H.Units[model]
        if not entry then return end
        if entry.SellRequested then append({Kind="Sell",Id=entry.Id,UnitName=entry.Name}) end
        for _,link in ipairs(entry.Links) do link:Disconnect() end
        H.Units[model]=nil
        if H.SelectedUnit==model then H.SelectedUnit=nil end
    end)
end
local reportJob=nil
local endEvent=events:FindFirstChild("EndGame")
if endEvent then connect(endEvent.OnClientEvent,function(won,duration,_,rewards,bonus)
    if reportJob==game.JobId..":"..tostring(H.MatchGeneration) then return end
    reportJob=game.JobId..":"..tostring(H.MatchGeneration)
    H.Serial+=1;setPlaying(false)
    H.LastResult={Won=won==true,At=os.clock()}
    if H.Features then H.Features.Result(won==true,rewards,bonus) end
    H.ReportComplete=false
    if H.Recording then toggleRecording() end
    task.spawn(function()
        local _,message=sendReport(won==true,duration,rewards,bonus,false)
        H.ReportComplete=true
        status(message)
    end)
end) end
H.MatchGeneration=0
local previousStarted=false
local previousFinished=false
task.spawn(function()
    local unitSignature=""
    local lastTarget
    while H.Alive do
        setthreadidentity(8)
        local ok,problem=xpcall(function()
            local labels,byLabel={},{}
            for model,entry in pairs(H.Units) do
                if model.Parent then
                    local label=entry.Name.." ["..entry.Id.."]"
                    table.insert(labels,label);byLabel[label]=model
                end
            end
            table.sort(labels)
            local signature=table.concat(labels,"|")
            H.UnitLabels=byLabel
            if signature~=unitSignature then
                unitSignature=signature
                local selectedLabel
                for label,model in pairs(byLabel) do if model==H.SelectedUnit then selectedLabel=label end end
                if not selectedLabel then selectedLabel=labels[1];H.SelectedUnit=selectedLabel and byLabel[selectedLabel] end
                refresh(widgets.Unit,#labels>0 and labels or {"No units placed"},selectedLabel)
            end
            local unit=H.SelectedUnit
            local priority=unit and config(unit,"priority")
            widgets.Target:SetVisibility(priority~=nil)
            if priority and priority.Value~=lastTarget then
                sync=true;widgets.Target:UpdateSelection(priority.Value);sync=false
                lastTarget=priority.Value
            elseif not priority then lastTarget=nil end
            local upgrade=unit and config(unit,"CurrentUpgrade")
            local price
            if unit then
                local success,value=pcall(function() return buff:GetUpgradePrice(unit) end)
                if success and type(value)=="number" then price=value end
            end
            if not H.Alive then return end
            setthreadidentity(8)
            widgets.UnitInfo:UpdateName(unit and (H.Units[unit].Name.." · Upgrade "..tostring(upgrade and upgrade.Value or "?")..(price and (" · Next: "..price) or "")) or "Select a placed unit")
            widgets.Match:UpdateName(("%s · Wave %s / %s"):format(mapName() or "Lobby",tostring(state("CurrentWave") or 0),tostring(state("MaxWaves") or "?")))
            local started=state("GameStarted")==true
            local finished=state("GameFinished")==true
            if (started and not previousStarted and not finished) or (previousFinished and not finished) then
                H.MatchGeneration+=1;H.AutoAt=os.clock()+2;H.AutoDone=false
                H.LastResult=nil;H.EndSubmitted=false;H.EndVoteAttempts=0;H.NextEndVoteAt=0
                if not H.Recording and not H.Playing then H.MacroUnits={} end
            end
            if started and not finished and not H.AutoDone and H.AutoAt and os.clock()>=H.AutoAt then
                H.AutoDone=true
                local id=S.Mappings[mapName()]
                if S.AutoPlayback and id and not H.Recording then S.Selected=id;save();refreshMacros();play(id) end
            end
            previousStarted=started;previousFinished=finished
            matchAutomation()
            if finished then finishAutomation() end
            if H.Features then H.Features.Tick(started,finished) end
        end,debug.traceback)
        if not ok and H.Alive then H.LastUpdateError=tostring(problem);setthreadidentity(8);status("Update: "..tostring(problem):match("^[^\n]+")) end
        task.wait(0.5)
    end
end)

end
local ok, problem = xpcall(start, debug.traceback)
if not ok then
    local hub = shared.BastionReborn
    if hub and hub.Destroy then pcall(hub.Destroy) end
    error(problem, 0)
end
