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
local S = {Version=1, Macros={}, Mappings={}, Selected="", MappingMap="", Mode="Wave + time", Name="", Webhook="",AutoExecute=true,Scale=0,Blur=true,
    AutoMaxSpeed=false,AutoSkip=false,AfterMatch="Off",LobbyMode="Story",LobbySelections={}}
local afterMatchOptions={"Off","Next stage or replay","Replay","Leave to lobby"}
local fs = type(readfile)=="function" and type(writefile)=="function" and type(isfile)=="function"
local window, widgets = nil, {}
local bus
local playbackSync=false
function H.Destroy()
    if not H.Alive then return end
    H.Alive=false;H.Serial+=1;H.Playing=false
    if bus and bus.Listener==H.Capture then bus.Listener=nil end
    for _,link in ipairs(H.Connections) do link:Disconnect() end
    if window then pcall(function() window:Unload() end) end
end
local function status(message)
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
            for _,key in ipairs({"Selected","MappingMap","Mode","Name","Webhook"}) do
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
    dirty=true
    if saving or not fs then
        if not fs then status("File APIs unavailable. Changes last for this session.") end
        return
    end
    saving=true
    task.defer(function()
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
local function skipWave()
    if not S.AutoSkip or not remote or state("GameFinished") or os.clock()<nextSkipAt then return end
    nextSkipAt=os.clock()+2
    packets.SkipVoteRequest:Fire(true)
end
local function matchAutomation()
    if not remote or state("GameFinished") then return end
    if S.AutoMaxSpeed and speedRemote and (tonumber(state("GameSpeed")) or 1)<2 and os.clock()>=nextSpeedAt then
        nextSpeedAt=os.clock()+4
        speedRemote:FireServer(2)
    end
    if state("CanSkip")==true then skipWave() end
end
if packets.SkipVoteState and packets.SkipVoteState.OnClientEvent then
    connect(packets.SkipVoteState.OnClientEvent,function(message)
        if message=="CanSkip" then skipWave() end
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
    if not result or H.EndSubmitted or S.AfterMatch=="Off" or os.clock()-result.At<2 then return end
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
    setPlaying(true)
    task.spawn(function()
        local placed={}
        local started=os.clock()
        local function run()
            for index,action in ipairs(macro.Actions) do
                local ok,reason=waitUntil(function()
                    return os.clock()-started>=action.Time and
                        (S.Mode=="Time" or (tonumber(state("CurrentWave")) or 0)>=action.Wave)
                end,600,serial)
                if not ok then return false,reason end
                widgets.Action:UpdateName(("%d / %d · %s · %s"):format(index,#macro.Actions,action.Kind,action.UnitName or "Unit"))
                local model=placed[action.Id]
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
for _,name in ipairs({"Lobby","Match","Macros","Webhook","UI Settings"}) do tabs[name]=group:Tab({Name=name}) end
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
    S.AutoSkip=value;nextSkipAt=0;save()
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
playback:Dropdown({Name="Replay mode",Options={"Wave + time","Time"},Default=S.Mode=="Time" and 2 or 1,Callback=function(value)
    if not sync then S.Mode=value;save() end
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
    local stats={"User: "..player.Name,"Level: "..tostring(field("Level") or "Unavailable")}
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
settings:Slider({Name="UI scale",Minimum=0.45,Maximum=1,Default=window:GetScale(),Precision=2,Callback=function(value) S.Scale=value;window:SetScale(value);save() end})
settings:Toggle({Name="Acrylic blur",Default=S.Blur,Callback=function(value) S.Blur=value;window:SetAcrylicBlurState(value);save() end})
settings:Toggle({Name="Auto exec",Default=S.AutoExecute,Callback=function(value) S.AutoExecute=value;save() end})
settings:Button({Name="Unload hub",Callback=function() window:Unload() end})
if player.OnTeleport and type(queue_on_teleport)=="function" then
    connect(player.OnTeleport,function()
        if not S.AutoExecute or H.Queued then return end
        local loader=string.format([[local ok,s=pcall(function()return game:GetService("HttpService"):JSONDecode(readfile(%q))end)
if not ok or s.AutoExecute~=false then
loadstring(game:HttpGet("https://raw.githubusercontent.com/lancedimailig/keroitic/refs/heads/main/AnimeReborn.luau?t="..os.time()))()
end]],stateFile)
        local ok,problem=pcall(queue_on_teleport,loader)
        if ok then H.Queued=true else status("Teleport reload: "..tostring(problem)) end
    end)
end

window.onUnloaded(H.Destroy)
H.UI=widgets
H.State=S
H.Play=play
H.ToggleRecording=toggleRecording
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
        local ok,problem=pcall(function()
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
                if id and not H.Recording then S.Selected=id;save();refreshMacros();play(id) end
            end
            previousStarted=started;previousFinished=finished
            matchAutomation()
            if finished then finishAutomation() end
        end)
        if not ok then status("Update: "..tostring(problem)) end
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
